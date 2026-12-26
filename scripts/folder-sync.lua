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
  version = '2026.12.26.1',
  author = 'Ruslan Iskov',
  description = 'Стежить за папкою на телефоні й відразу встановлює скрипти, які в ній з\'явилися або змінилися. Згоди не питає. Для тих, хто пише скрипти.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/folder-sync.md',
  minApiVersion = 8,
  testedApiVersion = 10,
  -- files: читати папку й писати в неї журнал.
  -- java: встановлювати скрипти й читати їхні журнали. У sf цього немає.
  -- speech: відповідати на команду.
  -- dialogs: показувати помилки у вікні.
  permissions = { 'files', 'java', 'speech', 'dialogs' },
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
-- У вікні SandFly може бути до 50 пунктів. Решту покаже наступне вікно.
local MAX_SHOWN = 40

-- Що вже оброблено: шлях -> { stamp, id, failed, told }. told: помилки, про які вже сказано.
local done = sf.storage.get('done', {})
-- Час останнього запису, перенесеного з журналу кожного скрипту: id -> мілісекунди.
local seen = sf.storage.get('seen', {})
-- Помилки, яких людина ще не закрила у вікні: { file, text }. Лишаються й після вимкнення екрана.
local unseen = sf.storage.get('unseen', {})
local window_open = false
local no_window_told = false
-- Команда: доступ до файлів SandFly тоді просить сама, друге вікно не потрібне.
local by_command = false
local folder_missing = false
local last_look = {}
local busy_since
-- Скільки файлів установлено і скільки не вдалося, відколи скрипт завантажено.
local installed, failed = 0, 0
local sandfly
local log_broken = false

local function clean(err)
  local text = tostring(err):gsub('^[%w_.$]+Exception: ', ''):gsub('%[string "code"%]:(%d+):', 'рядок %1:')
  return text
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

local function add_problem(file, text)
  text = file and file .. ': ' .. text or text
  for _, item in ipairs(unseen) do
    if item.text == text then
      return
    end
  end
  unseen[#unseen + 1] = { file = file, text = text }
  sf.storage.set('unseen', unseen)
end

-- Прибирає помилки, для яких matches(item) дає true.
local function forget_problems(matches)
  local left = {}
  for _, item in ipairs(unseen) do
    if not matches(item) then
      left[#left + 1] = item
    end
  end
  if #left < #unseen then
    unseen = left
    sf.storage.set('unseen', unseen)
  end
end

-- Показує помилки у вікні, кожну окремим рядком. Помилка лишається в списку, доки вікно не закриють:
-- якщо раніше вимкнеться екран, вікно відкриється знову.
local function show_problems()
  if window_open or not unseen[1] then
    return
  end
  local shown, items = {}, {}
  for i = 1, math.min(#unseen, MAX_SHOWN) do
    shown[unseen[i]] = true
    items[i] = { type = 'label', label = unseen[i].text }
  end
  items[#items + 1] = { type = 'button', label = 'OK', close = true }
  local ok, form = pcall(sf.ui.dialog, { title = 'Помилка', items = items })
  if ok then
    window_open = true
    sf.run(function()
      form:wait()
      window_open = false
      forget_problems(function(item) return shown[item] end)
      show_problems()
    end)
  elseif not tostring(form):find('own screens', 1, true) and not no_window_told then
    -- На екранах самої SandFly вікон не буває: наступна перевірка спробує ще раз. Інше треба сказати.
    no_window_told = true
    sf.log.error('Не вдалося показати вікно: ' .. clean(form))
    sf.speak('Синхронізація з папкою має помилки, але не може показати вікно. Причина в журналі скрипту')
  end
end

-- Про ту саму біду, наприклад закритий доступ до файлів, повідомляє один раз, доки вона не мине.
local function trouble(phrase, reason)
  if sf.storage.get('trouble') ~= phrase then
    sf.storage.set('trouble', phrase)
    sf.log.error(phrase .. '. ' .. reason)
    add_problem(nil, phrase .. '. ' .. reason)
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
      local source = java.new(java.import('java.lang.String'), files:get(name), 'UTF-8'):toString()
      local problem = sandfly.engine:syntaxError(source)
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

-- Обробляє файл. Повертає, чи встановлено його і чи замінив скрипт сам себе.
local function process(path, file, kind)
  local old = done[path]
  -- Записуємо до встановлення, щоб невдалий файл не встановлювати без кінця.
  local entry = { stamp = file.size .. ':' .. file.modified, id = old and old.id, failed = true, told = {} }
  done[path] = entry
  save_done()
  local ok, id, version, enabled = pcall(install, path, kind, file.size, entry)
  if not ok then
    note('ПОМИЛКА у ' .. file.name .. ', файл не встановлено: ' .. clean(id))
    add_problem(file.name, 'не встановлено. ' .. clean(id))
    return false
  end
  entry.failed = nil
  -- Якщо цей скрипт є і в іншому файлі, його журнал тепер належить цьому.
  for other_path, other in pairs(done) do
    if other_path ~= path and other.id == id then
      other.id = nil
    end
  end
  save_done()
  forget_problems(function(item) return item.file == file.name end)
  note('Встановлено ' .. file.name .. ', версія ' .. version
    .. (enabled and '' or '. Скрипт вимкнено в SandFly, тому він не працює'))
  return true, id == manifest.id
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
    local phrase, reason = 'Синхронізація з папкою не може прочитати папку', clean(list)
    if not reason:find('All files access', 1, true) then
      trouble(phrase, reason)
    elseif by_command then
      sf.storage.set('trouble', phrase)
    else
      trouble(phrase, 'Дозвольте SandFly доступ до всіх файлів: вийдіть із налаштувань SandFly і виконайте команду «Перевірити папку зараз»')
    end
    return nil
  end
  folder_missing = not list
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

-- Переносить нові записи з журналів установлених скриптів і помічає в них помилки.
local function collect_logs()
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
        fresh[#fresh + 1] = { time = time, level = tostring(item:getLevel():name()), text = tostring(item:getMessage()) }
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
          add_problem(name, 'помилка під час роботи. ' .. clean(key))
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

-- Одна перевірка. Повертає, чи вдалося прочитати папку, і пояснення, якщо файлів немає.
local function check()
  if not connect() then
    return false
  end
  local files, why = look()
  local now = {}
  for _, file in ipairs(files or {}) do
    local stamp = file.size .. ':' .. file.modified
    local entry = done[file.path]
    now[file.path] = stamp
    if (not entry or entry.stamp ~= stamp) and last_look[file.path] == stamp then
      if file.name:find('sync-conflict', 1, true) then
        done[file.path] = { stamp = stamp, told = {} }
        save_done()
        note('Файл змінено на обох пристроях, копію не встановлено: ' .. file.name)
        local name = file.name:gsub('%.sync%-conflict[^.]*', '')
        add_problem(name, 'файл змінено на обох пристроях. Другу версію збережено поруч, її не встановлено')
      else
        sf.sleep(10)
        local success, replaced_self = process(file.path, file, file.kind)
        if success then
          installed = installed + 1
        else
          failed = failed + 1
        end
        if replaced_self then
          -- Далі працюватиме новий код, він і візьме решту файлів.
          break
        end
      end
    end
  end
  last_look = now
  collect_logs()
  if files and not files[1] then
    why = 'Скриптів у папці немає'
  end
  return files ~= nil or why ~= nil, why
end

-- Якщо SandFly зупинила перевірку посередині, за хвилину вважаємо її закінченою.
local function busy()
  return busy_since and sf.clock() - busy_since < 60000
end

-- Не дає двом перевіркам іти водночас.
local function guarded()
  if busy() then
    return false
  end
  busy_since = sf.clock()
  local ok, readable, why = pcall(check)
  busy_since = nil
  if not ok then
    trouble('Помилка синхронізації з папкою', clean(readable))
  end
  show_problems()
  if not ok then
    return false
  end
  if readable and sf.storage.get('trouble') then
    sf.storage.remove('trouble')
    forget_problems(function(item) return not item.file end)
  end
  return readable, why
end

local function check_twice()
  guarded()
  sf.sleep(SETTLE)
  while busy() do
    sf.sleep(50)
  end
  return guarded()
end

-- Перевірка на прохання людини: пробує ще раз і невдалі файли. Помилки показує вікно, решту каже голосом.
local function check_now()
  sf.storage.remove('trouble')
  for _, entry in pairs(done) do
    if entry.failed then
      entry.stamp = nil
    end
  end
  local installed_before, failed_before = installed, failed
  folder_missing = false
  local readable, why = check_twice()
  if folder_missing then
    add_problem(nil, why)
    show_problems()
  elseif installed > installed_before then
    sf.speak('Встановлено скриптів: ' .. installed - installed_before)
  elseif why then
    sf.speak(why)
  elseif readable and failed == failed_before then
    sf.speak('Нового немає')
  end
end

sf.onCommand('check', function()
  by_command = true
  check_now()
  by_command = false
end)
sf.onSettingChange(check_now)
sf.run(check_twice)
sf.setInterval(guarded, CHECK_EVERY)
