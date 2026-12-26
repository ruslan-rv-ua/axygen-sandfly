-- Синхронізація з папкою: стежить за папкою на телефоні й сам установлює з неї скрипти.
-- Copyright (C) 2026 Ruslan Iskov
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

local manifest = {
  id = 'axygen.folder-sync',
  name = 'Синхронізація з папкою',
  version = '2026.12.26',
  author = 'Ruslan Iskov',
  description = 'Стежить за папкою на телефоні й відразу встановлює скрипти, які в ній з\'явилися або змінилися. Згоди не питає. Для тих, хто пише скрипти.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/folder-sync.md',
  minApiVersion = 8,
  testedApiVersion = 10,
  -- files: читати папку й писати в неї журнал.
  -- java: встановлювати скрипти й читати їхні журнали. У sf цього немає.
  -- speech: казати про помилки.
  permissions = { 'files', 'java', 'speech' },
  settings = {
    { key = 'folder', type = 'text', title = 'Папка на телефоні', default = 'SandFly',
      summary = 'Скрипти мають лежати в її підпапці scripts' },
  },
  commands = {
    { id = 'check', title = 'Перевірити папку зараз' },
  },
}

local SCRIPTING = 'io.github.aaron_gh.sandfly.screenreader.scripting.'
local CHECK_EVERY = 3000
-- Файл беруть, лише коли дві перевірки поспіль він однаковий: так не потрапить недописаний.
local SETTLE = 1000
-- Стільки приймає SandFly. Більший файл не читаємо: він може зайняти всю пам'ять.
local MAX_SIZE = { lua = 1024 * 1024, zip = 5 * 1024 * 1024 }
local LOG_KEEP = 200 * 1024
local MAX_TOLD = 10

-- Що вже оброблено: шлях -> { stamp, id, failed, told }. told: помилки, про які вже сказано.
local done = sf.storage.get('done', {})
-- Час останнього запису, перенесеного з журналу кожного скрипту: id -> мілісекунди.
local seen = sf.storage.get('seen', {})
local last_look = {}
local busy_since
-- Скільки файлів установлено і скільки не вдалося, відколи скрипт завантажено.
local installed, failed = 0, 0
local sandfly
local log_broken = false

local function clean(err)
  return (tostring(err):gsub('^[%w_.$]+Exception: ', ''))
end

local function root()
  local folder = sf.settings.get('folder'):gsub('\\', '/'):match('^%s*(.-)[%s/]*$')
  return folder ~= '' and folder or 'SandFly'
end

-- Дописує рядки у phone-log.txt. Завеликий журнал вкорочує: SandFly пише файли лише до 1 МБ.
local function write_log(text)
  local path = root() .. '/phone-log.txt'
  local ok, err = pcall(sf.files.write, path, text, { append = true })
  if not ok then
    ok, err = pcall(function()
      local old = sf.files.read(path) or ''
      if #old <= LOG_KEEP then
        error(err, 0)
      end
      sf.files.write(path, old:sub(-LOG_KEEP):gsub('^[^\n]*\n', '', 1) .. text)
    end)
  end
  if not ok and not log_broken then
    sf.log.error('Не вдалося записати phone-log.txt: ' .. clean(err))
  end
  log_broken = not ok
end

local function line(text, seconds)
  return os.date('%Y-%m-%d %H:%M:%S', seconds) .. ' ' .. text .. '\n'
end

local function note(text)
  sf.log.info(text)
  write_log(line(text))
end

-- Про ту саму біду, наприклад закритий доступ до файлів, каже один раз, доки вона не мине.
local function trouble(phrase, reason)
  if sf.storage.get('trouble') ~= phrase then
    sf.storage.set('trouble', phrase)
    sf.log.error(phrase .. '. ' .. reason)
    sf.speak(phrase)
  end
end

-- Внутрішні частини SandFly. Після її оновлення їх може не стати, тоді про це треба сказати.
local function connect()
  if sandfly then
    return true
  end
  if not java then
    trouble('Синхронізація з папкою не працює: вимкнено дозвіл на код Java', 'Увімкніть його на сторінці скрипту')
    return false
  end
  local ok, result = pcall(function()
    local service = java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
    return {
      store = java.import(SCRIPTING .. 'ScriptStore'):get(service),
      package = java.import(SCRIPTING .. 'ScriptPackage').Companion,
      question = java.import(SCRIPTING .. 'ScriptInstallQuestion').Companion,
      engine = java.import(SCRIPTING .. 'LuaEngine').Companion,
      log = java.import(SCRIPTING .. 'ScriptLog').INSTANCE,
    }
  end)
  if not ok then
    trouble('Синхронізація з папкою не працює з цією версією SandFly', clean(result))
    return false
  end
  sandfly = result
  return true
end

local function read_bytes(path)
  local File = java.import('java.io.File')
  local file = path:sub(1, 1) == '/' and java.new(File, path)
    or java.new(File, java.import('android.os.Environment'):getExternalStorageDirectory(), path)
  return java.import('java.nio.file.Files'):readAllBytes(file:toPath())
end

-- Перевіряє код Lua. ScriptPackage.read дивиться лише на маніфест.
local function check_syntax(path, kind, package)
  if kind == 'lua' then
    local problem = sandfly.engine:syntaxError(sf.files.read(path))
    if problem then
      error(tostring(problem), 0)
    end
    return
  end
  local files = java.new(java.import('java.util.TreeMap'), package:getFiles())
  local name = files:firstKey()
  while name do
    if tostring(name):lower():match('%.lua$') then
      local source = java.new(java.import('java.lang.String'), files:get(name), 'UTF-8')
      local problem = sandfly.engine:syntaxError(tostring(source))
      if problem then
        error(tostring(name) .. ': ' .. tostring(problem), 0)
      end
      sf.sleep(10)
    end
    name = files:higherKey(name)
  end
end

local function save_done()
  sf.storage.set('done', done)
end

-- Встановлює один файл. Паузи потрібні, бо без перерви SandFly дозволяє працювати 2 секунди.
local function install(path, kind, size, entry)
  if size > MAX_SIZE[kind] then
    error('файл завеликий: .lua може мати до 1 МБ, .zip до 5 МБ', 0)
  end
  local package = sandfly.package:read(read_bytes(path))
  sf.sleep(10)
  check_syntax(path, kind, package)
  sf.sleep(10)
  local manifest_of = package:getManifest()
  local id = tostring(manifest_of:getId())
  local granted = sandfly.question:grantedAfter(sandfly.store:find(id), manifest_of:getPermissions())
  -- Помилки, які були в журналі раніше, до цього файлу не стосуються.
  seen[id] = seen[id] or os.time() * 1000
  sf.storage.set('seen', seen)
  -- Без пауз до самого кінця: якщо це новий код цього скрипту, після паузи старий уже не працюватиме.
  sandfly.store:install(package, granted, true, nil)
  entry.id = id
  return id, tostring(manifest_of:getVersion()), sandfly.store:find(id):getEnabled()
end

-- Обробляє файл. Повертає фразу про помилку, якщо вона є, і чи замінив скрипт сам себе.
local function process(path, file, kind)
  local old = done[path]
  -- Записуємо до встановлення, щоб невдалий файл не встановлювати без кінця.
  local entry = { stamp = file.size .. ':' .. file.modified, id = old and old.id, failed = true, told = {} }
  done[path] = entry
  save_done()
  local ok, id, version, enabled = pcall(install, path, kind, file.size, entry)
  if not ok then
    note('ПОМИЛКА у ' .. file.name .. ', файл не встановлено: ' .. clean(id))
    return 'Помилка у ' .. file.name
  end
  entry.failed = nil
  save_done()
  note('Встановлено ' .. file.name .. ', версія ' .. version
    .. (enabled and '' or '. Скрипт вимкнено в SandFly, тому він не працює'))
  return nil, id == manifest.id
end

local function kind_of(file)
  if file.folder or file.name:sub(1, 1) == '.' then
    return nil
  end
  local kind = file.name:lower():match('%.(%w+)$')
  return MAX_SIZE[kind] and kind
end

-- Файли скриптів у папці. nil, якщо папки немає або її не відкрити.
local function look()
  local folder = root() .. '/scripts'
  local ok, list = pcall(sf.files.list, folder)
  if not ok then
    trouble('Синхронізація з папкою не може прочитати папку', clean(list))
    return nil
  end
  if not list then
    return nil, 'Папки ' .. folder .. ' немає'
  end
  local files, present = {}, {}
  for _, file in ipairs(list) do
    file.kind = kind_of(file)
    if file.kind then
      file.path = folder .. '/' .. file.name
      present[file.path] = true
      files[#files + 1] = file
    end
  end
  -- Видалений файл забуваємо: якщо він повернеться, його треба встановити знову.
  local forgot = false
  for path in pairs(done) do
    if path:sub(1, #folder + 1) == folder .. '/' and not present[path] then
      done[path] = nil
      forgot = true
    end
  end
  if forgot then
    save_done()
  end
  return files
end

-- Переносить нові записи з журналів установлених скриптів. Повертає фрази про нові помилки.
local function collect_logs(problems)
  local lines, changed = {}, false
  for path, entry in pairs(done) do
    if entry.id and entry.id ~= manifest.id then
      local name = path:match('[^/]+$')
      local entries = sandfly.log:entries(entry.id)
      local last = seen[entry.id] or 0
      local fresh = {}
      -- Найновіші записи йдуть першими.
      for i = 0, (math.tointeger(tonumber(tostring(entries:size()))) or 0) - 1 do
        local item = entries:get(i)
        local time = math.tointeger(tonumber(tostring(item:getTimeMillis())))
        if time <= last then
          break
        end
        fresh[#fresh + 1] = { time = time, level = tostring(item:getLevel()), text = tostring(item:getMessage()) }
      end
      if fresh[1] then
        seen[entry.id] = fresh[1].time
        changed = true
      end
      for i = #fresh, 1, -1 do
        local item = fresh[i]
        if item.level ~= 'DEBUG' then
          lines[#lines + 1] = line(name .. ', ' .. item.level .. ': ' .. item.text, item.time // 1000)
        end
        local key = item.text:match('^[^\n]*'):sub(1, 200)
        if item.level == 'ERROR' and not entry.told[key] and entry.count ~= MAX_TOLD then
          entry.told[key] = true
          entry.count = (entry.count or 0) + 1
          problems[#problems + 1] = 'Помилка у ' .. name
        end
      end
    end
  end
  if changed then
    sf.storage.set('seen', seen)
    save_done()
    if lines[1] then
      write_log(table.concat(lines))
    end
  end
end

local function speak_problems(problems)
  local unique, known = {}, {}
  for _, text in ipairs(problems) do
    if not known[text] then
      known[text] = true
      unique[#unique + 1] = text
    end
  end
  if #unique > 2 then
    sf.speak('Синхронізація з папкою. Файлів із помилками: ' .. #unique)
  else
    for _, text in ipairs(unique) do
      sf.speak(text)
    end
  end
end

-- Одна перевірка. Повертає, чи вдалося прочитати папку, і пояснення, якщо файлів немає.
local function check()
  if not connect() then
    return false
  end
  local files, why = look()
  local problems, now = {}, {}
  for _, file in ipairs(files or {}) do
    local stamp = file.size .. ':' .. file.modified
    local entry = done[file.path]
    now[file.path] = stamp
    if (not entry or entry.stamp ~= stamp) and last_look[file.path] == stamp then
      if file.name:find('sync-conflict', 1, true) then
        done[file.path] = { stamp = stamp, told = {} }
        save_done()
        note('Файл змінено на обох пристроях, копію не встановлено: ' .. file.name)
        problems[#problems + 1] = 'Дві різні версії файлу ' .. file.name:gsub('%.sync%-conflict[^.]*', '')
      else
        sf.sleep(10)
        local problem, replaced_self = process(file.path, file, file.kind)
        problems[#problems + 1] = problem
        if problem then
          failed = failed + 1
        else
          installed = installed + 1
        end
        if replaced_self then
          -- Далі працюватиме новий код, він і візьме решту файлів.
          break
        end
      end
    end
  end
  last_look = now
  collect_logs(problems)
  speak_problems(problems)
  if files and not files[1] then
    why = 'Скриптів у папці немає'
  end
  return files ~= nil or why ~= nil, why
end

-- Не дає двом перевіркам іти водночас. Якщо SandFly зупинила перевірку, за хвилину почнеться нова.
local function guarded()
  if busy_since and sf.clock() - busy_since < 60000 then
    return false, 'Перевірка вже триває'
  end
  busy_since = sf.clock()
  local ok, readable, why = pcall(check)
  busy_since = nil
  if not ok then
    trouble('Помилка синхронізації з папкою', clean(readable))
    return false
  end
  if readable and sf.storage.get('trouble') then
    sf.storage.remove('trouble')
  end
  return readable, why
end

local function check_twice()
  guarded()
  sf.sleep(SETTLE)
  return guarded()
end

-- Перевірка на прохання людини: пробує ще раз і невдалі файли, а про результат каже завжди.
local function check_now()
  sf.storage.remove('trouble')
  for _, entry in pairs(done) do
    if entry.failed then
      entry.stamp = nil
    end
  end
  local installed_before, failed_before = installed, failed
  local readable, why = check_twice()
  if installed > installed_before then
    sf.speak('Встановлено скриптів: ' .. installed - installed_before)
  elseif why then
    sf.speak(why)
  elseif readable and failed == failed_before then
    sf.speak('Нового немає')
  end
end

sf.onCommand('check', check_now)
sf.onSettingChange(check_now)
sf.run(check_twice)
sf.setInterval(guarded, CHECK_EVERY)
