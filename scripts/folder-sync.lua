-- Синхронізація з папкою: стежить за папкою на телефоні й переносить із неї в SandFly скрипти, макроси й жести.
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
  version = '2026.12.26.4',
  author = 'Ruslan Iskov',
  description = 'Стежить за папкою на телефоні й відразу переносить у SandFly скрипти, макроси й жести, які в ній з\'явилися або змінилися. Згоди не питає. За командою записує в папку те, що є на телефоні. Для тих, хто пише скрипти.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/folder-sync.md',
  minApiVersion = 8,
  testedApiVersion = 10,
  -- files: читати папку, писати в неї журнал і те, що є на телефоні.
  -- java: встановлювати й читати скрипти, макроси й жести, читати журнали скриптів. У sf цього немає.
  -- speech: відповідати на команду.
  -- dialogs: показувати помилки у вікні.
  permissions = { 'files', 'java', 'speech', 'dialogs' },
  settings = {
    { key = 'folder', type = 'text', title = 'Папка на телефоні', default = 'SandFly',
      summary = 'У ній мають бути підпапки scripts, macros і gestures' },
  },
  commands = {
    { id = 'check', title = 'Перевірити папку зараз' },
    { id = 'save', title = 'Записати з телефону в папку' },
    { id = 'recent', title = 'Останні зміни' },
  },
}

local ROOT = 'io.github.aaron_gh.sandfly.screenreader.'
local SCRIPTING = ROOT .. 'scripting.'
local CHECK_EVERY = 3000
-- Файл беруть, лише коли дві перевірки поспіль він однаковий: так не потрапить недописаний.
local SETTLE = 1000
-- Стільки приймає SandFly. Більший файл не читаємо: він може зайняти всю пам'ять.
local MAX_SIZE = { lua = 1024 * 1024, zip = 5 * 1024 * 1024, json = 1024 * 1024 }
local LOG_KEEP = 200 * 1024
local MAX_TOLD = 10
-- У вікні SandFly може бути до 50 пунктів. Решту покаже наступне вікно.
local MAX_SHOWN = 40
-- Стільки зауважень до одного файлу показує вікно. Усі є в журналі.
local MAX_REMARKS = 10

-- Що вже оброблено: шлях -> { stamp, id, failed, told }. id мають лише скрипти.
-- failed: файл не взято або взято не весь. told: помилки, про які вже сказано.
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
-- Скільки файлів перенесено і скільки з помилками, відколи скрипт завантажено.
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
      service = service,
      items = java.import(ROOT .. 'backup.ItemFiles').INSTANCE,
      macros = java.import(ROOT .. 'macros.Macros'),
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

local function java_file(path)
  local File = java.import('java.io.File')
  return path:sub(1, 1) == '/' and java.new(File, path)
    or java.new(File, java.import('android.os.Environment'):getExternalStorageDirectory(), path)
end

local function read_bytes(path)
  return java.import('java.nio.file.Files'):readAllBytes(java_file(path):toPath())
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

local function stamp_of(file)
  return file.size .. ':' .. file.modified
end

local function save_done()
  sf.storage.set('done', done)
end

-- Помилки, які були в журналі скрипту раніше, до щойно встановленого чи записаного файлу не стосуються.
local function skip_old_log(id)
  seen[id] = seen[id] or os.time() * 1000
  sf.storage.set('seen', seen)
end

-- Якщо цей скрипт є і в іншому файлі, його журнал тепер належить файлу path.
local function own_log(path, id)
  for other_path, other in pairs(done) do
    if other_path ~= path and other.id == id then
      other.id = nil
    end
  end
end

-- Встановлює скрипт. Паузи потрібні, бо без перерви SandFly дозволяє працювати 2 секунди.
local function install_script(file, entry)
  local package = sandfly.package:read(read_bytes(file.path))
  sf.sleep(10)
  check_syntax(file.path, file.kind, package)
  sf.sleep(10)
  local manifest_of = package:getManifest()
  local id = tostring(manifest_of:getId())
  local granted = sandfly.question:grantedAfter(sandfly.store:find(id), manifest_of:getPermissions())
  skip_old_log(id)
  -- Без пауз до самого кінця: якщо це новий код цього скрипту, після паузи старий уже не працюватиме.
  sandfly.store:install(package, granted, true, nil)
  entry.id = id
  own_log(file.path, id)
  return 'версія ' .. tostring(manifest_of:getVersion())
    .. (sandfly.store:find(id):getEnabled() and '' or '. Скрипт вимкнено в SandFly, тому він не працює')
end

local function whole(value)
  return math.tointeger(tonumber(tostring(value))) or 0
end

-- SandFly мовчки відкидає кроки макросу, яких не знає, і не каже про незакриті умови й повтори.
-- Тому порівнює макроси з файлу з тим, що збереглося.
local function check_macros(list, remarks)
  local JSONObject = java.import('org.json.JSONObject')
  local saved = java.new(JSONObject, sandfly.items:exportMacros(sandfly.service, nil)):getJSONArray('macros')
  local by_name = {}
  for i = 0, whole(saved:length()) - 1 do
    local macro = saved:getJSONObject(i)
    by_name[macro:getString('name')] = macro
  end
  for i = 0, whole(list:length()) - 1 do
    local macro = list:optJSONObject(i)
    local name = macro and macro:optString('name'):match('^%s*(.-)%s*$')
    local kept = by_name[name]
    if kept then
      local steps, kept_steps = macro:optJSONArray('steps'), kept:getJSONArray('steps')
      local lost = (steps and whole(steps:length()) or 0) - whole(kept_steps:length())
      if lost > 0 then
        remarks[#remarks + 1] = name .. ': SandFly не зрозуміла кроків: ' .. lost
      end
      local parsed = sandfly.macros.INSTANCE:macroFromJson('[' .. kept:toString() .. ']')
      local problem = sandfly.macros:analyze(parsed:getSteps()):getProblem()
      if problem then
        remarks[#remarks + 1] = name .. ', крок ' .. whole(problem:getIndex()) + 1 .. ': '
          .. tostring(sandfly.service:getString(whole(problem:getMessage())))
      end
    end
  end
end

-- Переносить макроси або жести. Повертає підсумок і перелік того, що SandFly не взяла.
local function import_items(file)
  local text = sf.files.read(file.path) or error('файл зник', 0)
  -- SandFly теж не зважає на текст перед першою дужкою й після останньої.
  local inside = text:match('{.*}') or error('у файлі немає JSON', 0)
  local json = java.new(java.import('org.json.JSONObject'), inside)
  local allowed = { format = true, version = true, description = true }
  for _, key in ipairs(file.from.lists) do
    allowed[key] = true
  end
  for _, key in ipairs({ 'macros', 'gestureProfiles', 'keymaps', 'apps', 'settingsProfiles', 'speechDictionary',
    'symbolDictionary', 'brailleDictionary', 'brailleCharacters', 'voiceCommands' }) do
    local list = not allowed[key] and json:optJSONArray(key)
    if list and whole(list:length()) > 0 then
      error('у цій папці не може бути ' .. key, 0)
    end
  end
  local layout = file.from.folder == 'gestures' and file.name:lower() == 'main.json'
  if layout and not json:optJSONArray('gestureProfiles') then
    error('немає gestureProfiles, а main.json змінює основні жести', 0)
  end
  sf.sleep(10)
  local result = sandfly.items:import(sandfly.service, inside, layout)
  sf.sleep(10)
  local summary = tostring(sandfly.items:describe(sandfly.service, result))
  local ok, problems = pcall(function() return result:getProblems() end)
  if not ok then
    -- Файл не прочитано, і summary каже чому.
    error(summary, 0)
  end
  local remarks = {}
  for i = 0, whole(problems:size()) - 1 do
    remarks[#remarks + 1] = tostring(problems:get(i))
  end
  if whole(result:getGestures()) == 0 and whole(result:getCounts():size()) == 0 then
    error(summary, 0)
  end
  local macros = json:optJSONArray('macros')
  if macros then
    check_macros(macros, remarks)
  end
  return summary:match('^[^\n]*'), remarks
end

-- Підпапки в тому порядку, у якому їх обробляти: жести можуть запускати макроси, а макроси — скрипти.
local FOLDERS = {
  { folder = 'scripts', kinds = { lua = true, zip = true }, apply = install_script },
  { folder = 'macros', kinds = { json = true }, apply = import_items, lists = { 'macros' } },
  { folder = 'gestures', kinds = { json = true }, apply = import_items,
    lists = { 'gestureProfiles', 'apps', 'macros' } },
}

-- Обробляє файл. Повертає, чи все в ньому вдалося. Якщо взято не все, повертає ще функцію, яка про це
-- повідомляє: файл можуть обробити ще раз, а казати треба один раз.
local function process(file)
  local old = done[file.path]
  -- Записуємо до встановлення, щоб невдалий файл не встановлювати без кінця.
  local entry = { stamp = stamp_of(file), id = old and old.id, failed = true, told = {} }
  done[file.path] = entry
  save_done()
  local ok, summary, remarks = pcall(function()
    if file.size > MAX_SIZE[file.kind] then
      error('файл завеликий: .lua і .json можуть мати до 1 МБ, .zip до 5 МБ', 0)
    end
    return file.from.apply(file, entry)
  end)
  forget_problems(function(item) return item.file == file.label end)
  if not ok then
    note('ПОМИЛКА у ' .. file.label .. ', файл не встановлено: ' .. clean(summary))
    add_problem(file.label, 'не встановлено. ' .. clean(summary))
    return false
  end
  remarks = remarks or {}
  entry.failed = remarks[1] and true or nil
  save_done()
  if not remarks[1] then
    note('Встановлено ' .. file.label .. ', ' .. summary)
    return true
  end
  return false, function()
    note('Встановлено не все з ' .. file.label .. ', ' .. summary)
    for i, remark in ipairs(remarks) do
      note('НЕ ВСЕ у ' .. file.label .. ': ' .. remark)
      if i <= MAX_REMARKS then
        add_problem(file.label, 'взято не все. ' .. remark)
      end
    end
    if #remarks > MAX_REMARKS then
      add_problem(file.label, 'взято не все. Решта зауважень у журналі: ' .. #remarks - MAX_REMARKS)
    end
  end
end

local function kind_of(file, from)
  if file.folder or file.name:sub(1, 1) == '.' then
    return nil
  end
  local kind = file.name:lower():match('%.(%w+)$')
  return from.kinds[kind] and kind
end

-- Файли в підпапках. nil, якщо жодної немає або папку не прочитати.
local function look()
  local files, present, found = {}, {}, {}
  for _, from in ipairs(FOLDERS) do
    local folder = root() .. '/' .. from.folder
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
    if list then
      found[#found + 1] = folder .. '/'
    end
    for _, file in ipairs(list or {}) do
      file.kind = kind_of(file, from)
      if file.kind then
        file.from = from
        file.path = folder .. '/' .. file.name
        file.label = (from.folder == 'scripts' and '' or from.folder .. '/') .. file.name
        present[file.path] = true
        files[#files + 1] = file
      end
    end
  end
  folder_missing = not found[1]
  if folder_missing then
    return nil, 'У папці ' .. root() .. ' немає підпапок scripts, macros і gestures. Їх створить команда «Записати з телефону в папку»'
  end
  -- Видалений файл забуваємо: якщо він повернеться, його треба встановити знову.
  local forgot = false
  for path in pairs(done) do
    for _, folder in ipairs(found) do
      if path:sub(1, #folder) == folder and not present[path] then
        done[path] = nil
        forgot = true
      end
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
      for i = 0, whole(entries:size()) - 1 do
        local item = entries:get(i)
        local time = whole(item:getTimeMillis())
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
  local now, applied, incomplete = {}, 0, {}
  for _, file in ipairs(files or {}) do
    local stamp = stamp_of(file)
    local entry = done[file.path]
    now[file.path] = stamp
    if (not entry or entry.stamp ~= stamp) and last_look[file.path] == stamp then
      if file.name:find('sync-conflict', 1, true) then
        done[file.path] = { stamp = stamp, told = {} }
        save_done()
        note('Файл змінено на обох пристроях, копію не встановлено: ' .. file.label)
        add_problem((file.label:gsub('%.sync%-conflict[^.]*', '')),
          'файл змінено на обох пристроях. Другу версію збережено поруч, її не встановлено')
      else
        sf.sleep(10)
        applied = applied + 1
        local complete, report = process(file)
        if complete then
          installed = installed + 1
        elseif report then
          incomplete[#incomplete + 1] = { file = file, report = report }
        else
          failed = failed + 1
        end
        if done[file.path].id == manifest.id and not done[file.path].failed then
          -- Далі працюватиме новий код, він і візьме решту файлів.
          return true
        end
      end
    end
  end
  -- Файл міг згадувати макрос чи скрипт, який прийшов разом із ним, але оброблено його пізніше.
  for _, item in ipairs(incomplete) do
    local complete, report = false, item.report
    if applied > 1 then
      sf.sleep(10)
      complete, report = process(item.file)
    end
    if complete then
      installed = installed + 1
    else
      failed = failed + 1
      if report then
        report()
      end
    end
  end
  last_look = now
  collect_logs()
  if files and not files[1] then
    why = 'Файлів у папці немає. Їх додасть команда «Записати з телефону в папку»'
  end
  return files ~= nil or why ~= nil, why
end

-- Що записувати з телефону. name: поле, за яким SandFly впізнає той самий запис.
local KINDS = {
  { key = 'macros', export = 'exportMacros', name = 'name', folder = 'macros' },
  { key = 'gestureProfiles', export = 'exportGestureProfiles', name = 'name', folder = 'gestures' },
  { key = 'apps', export = 'exportApps', name = 'package', folder = 'gestures' },
}

local function new_json(text)
  return java.new(java.import('org.json.JSONObject'), text)
end

-- Замінює в командах внутрішні номери макросів і профілів назвами: номери діють лише на цьому телефоні.
local function with_names(text, names)
  return (text:gsub('"([%u_]+:)([^"\\]+)"', function(prefix, id)
    local name = names[prefix .. id]
    return name and '"' .. prefix .. name .. '"'
  end))
end

-- Додає в names назви записів зі списку: 'MACRO:номер' -> назва для JSON. Повертає назви, які повторюються.
local function add_names(names, prefix, list)
  local times = {}
  for _, item in ipairs(list or {}) do
    times[item.name] = (times[item.name] or 0) + 1
  end
  for _, item in ipairs(list or {}) do
    if item.id and times[item.name] == 1 and item.name == item.name:match('^%s*(.-)%s*$') then
      names[prefix .. item.id] = json.encode(item.name):sub(2, -2)
    end
  end
  return times
end

-- Макроси, профілі жестів, жести в додатках і основні жести, які зараз є на телефоні.
local function read_phone()
  local items, service = sandfly.items, sandfly.service
  local raw, names, times = {}, {}, {}
  for _, kind in ipairs(KINDS) do
    raw[kind.key] = tostring(items[kind.export](items, service, nil))
    sf.sleep(10)
  end
  local layout = tostring(items:exportGestureLayout(service))
  sf.sleep(10)
  times.macros = add_names(names, 'MACRO:', json.decode(raw.macros).macros)
  times.gestureProfiles = add_names(names, 'GESTURE_PROFILE:', json.decode(raw.gestureProfiles).gestureProfiles)
  local phone = { names = names }
  for _, kind in ipairs(KINDS) do
    local list, by_name = new_json(with_names(raw[kind.key], names)):getJSONArray(kind.key), {}
    phone[kind.key] = { list = {}, by_name = by_name }
    for i = 0, whole(list:length()) - 1 do
      local object = list:getJSONObject(i)
      local name = object:getString(kind.name)
      object:remove('id')
      local item = { name = name, title = object:optString('name'), text = object:toString(),
        twice = times[kind.key] and times[kind.key][name] > 1 }
      by_name[name] = item
      table.insert(phone[kind.key].list, item)
    end
    sf.sleep(10)
  end
  phone.layout = new_json(with_names(layout, names)):getJSONArray('gestureProfiles'):getJSONObject(0)
  return phone
end

local function same(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then
    return a == b
  end
  for key, value in pairs(a) do
    if not same(value, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

-- Жести без тих, які SandFly пропускає, бо вони нічого не змінюють.
local function gestures_of(text)
  local item = json.decode(text)
  for key, command in pairs(item.gestures or {}) do
    if command == '' or command == 'DEFAULT' or command == 'GESTURE_PROFILE_DEFAULT' then
      item.gestures[key] = nil
    end
  end
  item.id = nil
  return item
end

-- Чи те саме у файлі й на телефоні. Макроси порівнює сама SandFly: у файлі можна не писати всіх полів.
local function same_item(kind, text, item)
  if kind.key ~= 'macros' then
    return same(gestures_of(text), gestures_of(item.text))
  end
  local ours, theirs = new_json(text), new_json(item.text)
  ours:remove('id')
  ours:remove('shortcut')
  if not ours:has('folder') then
    theirs:remove('folder')
  end
  local function parsed(object)
    return sandfly.macros.INSTANCE:macroFromJson('[{"id":"x",' .. object:toString():sub(2) .. ']')
  end
  local a, b = parsed(ours), parsed(theirs)
  return a and b and a:equals(b)
end

-- Файл із заміненими записами. Решта його вмісту лишається. changes: список -> { номер -> текст запису }.
local function rebuilt(object, changes)
  local plain, parts = json.decode(object:toString()), {}
  local keys = object:names()
  for i = 0, whole(keys:length()) - 1 do
    local key = keys:getString(i)
    local list, inner, text = object:optJSONArray(key), object:optJSONObject(key), nil
    if changes[key] then
      local items = {}
      for n = 0, whole(list:length()) - 1 do
        items[#items + 1] = changes[key][n] or list:getJSONObject(n):toString()
      end
      text = '[' .. table.concat(items, ',') .. ']'
    elseif list or inner then
      text = (list or inner):toString()
    else
      text = plain[key] == nil and 'null' or json.encode(plain[key])
    end
    parts[#parts + 1] = json.encode(key) .. ':' .. text
  end
  return new_json('{' .. table.concat(parts, ',') .. '}'):toString(2) .. '\n'
end

local function new_file(key, text)
  return new_json('{"format":"sandfly-items","version":1,"' .. key .. '":[' .. text .. ']}'):toString(2) .. '\n'
end

-- Назва файлу без знаків, яких не приймає Windows.
local function file_name(name)
  name = name:gsub('[\\/:*?"<>|%c]', ' '):gsub('%s+', ' ')
  local cut = utf8.offset(name, 51)
  name = (cut and name:sub(1, cut - 1) or name):gsub('^[%s.]+', ''):gsub('[%s.]+$', '')
  local upper = name:upper():match('^[^.]*')
  if upper == 'CON' or upper == 'PRN' or upper == 'AUX' or upper == 'NUL' or upper:match('^COM%d$') or upper:match('^LPT%d$') then
    name = '_' .. name
  end
  return name ~= '' and name or 'Без назви'
end

-- Записує в папку те, що є на телефоні. Повертає назви записаних файлів і скільки не записано.
local function save(files)
  local saved, skipped = {}, 0

  -- Без пауз SandFly дозволяє працювати 2 секунди. Запис може тривати довше, ніж чекає busy.
  local function pause()
    busy_since = sf.clock()
    sf.sleep(10)
  end

  local function skip(label, reason)
    skipped = skipped + 1
    note('НЕ ЗАПИСАНО ' .. label .. ': ' .. reason)
    add_problem(label, 'не записано з телефону. ' .. reason)
  end

  -- Записує файл і відразу позначає обробленим, щоб не переносити його назад на телефон.
  local function put(folder, name, write, id)
    local path = root() .. '/' .. folder .. '/' .. name
    local label = (folder == 'scripts' and '' or folder .. '/') .. name
    local ok, err = pcall(function()
      write(path)
      for _, file in ipairs(sf.files.list(root() .. '/' .. folder)) do
        if file.name == name then
          done[path] = { stamp = stamp_of(file), id = id, told = {} }
        end
      end
      save_done()
    end)
    if not ok then
      return skip(label, clean(err))
    end
    forget_problems(function(item) return item.file == label end)
    saved[#saved + 1] = label
  end

  local function put_text(folder, name, text)
    put(folder, name, function(path) sf.files.write(path, text) end)
  end

  -- Файл з помилкою людина ще править, тому його не чіпаємо.
  local function broken(file)
    local entry = done[file.path]
    return not entry or entry.failed or entry.stamp ~= stamp_of(file)
  end

  for _, from in ipairs(FOLDERS) do
    java_file(root() .. '/' .. from.folder):mkdirs()
  end

  -- Скрипти.
  local TreeMap, String = java.import('java.util.TreeMap'), java.import('java.lang.String')
  local function same_code(path, code)
    local other = sandfly.package:read(read_bytes(path)):getFiles()
    if whole(other:size()) ~= whole(code:size()) then
      return false
    end
    local sorted = java.new(TreeMap, code)
    local name = sorted:firstKey()
    while name do
      local bytes = other:get(name)
      -- ISO-8859-1 має знак для кожного байта, тому порівняння точне.
      if not bytes or not java.new(String, sorted:get(name), 'ISO-8859-1'):equals(java.new(String, bytes, 'ISO-8859-1')) then
        return false
      end
      name = sorted:higherKey(name)
    end
    return true
  end
  local scripts = sandfly.store:all()
  for i = 0, whole(scripts:size()) - 1 do
    pause()
    local id = tostring(scripts:get(i):getManifest():getId())
    local ok, err = pcall(function()
      local code = sandfly.store:codeFilesOf(id)
      local count = whole(code:size())
      if count == 0 then
        return
      end
      local kind = count > 1 and 'zip' or 'lua'
      local target, namesake
      for _, file in ipairs(files) do
        if file.from.folder == 'scripts' and file.kind == kind then
          if done[file.path] and done[file.path].id == id then
            target = file
          elseif file.name:lower() == id .. '.' .. kind then
            namesake = file
          end
        end
      end
      if target and broken(target) then
        return skip(target.label, 'У файлі помилка. Виправте або видаліть його')
      elseif not target and namesake then
        return skip(namesake.label, 'У цьому файлі щось інше. Виправте, перейменуйте або видаліть його')
      elseif target and same_code(target.path, code) then
        return
      end
      local name = target and target.name or id .. '.' .. kind
      put('scripts', name, function(path)
        local buffer = java.new(java.import('java.io.ByteArrayOutputStream'))
        java.import(SCRIPTING .. 'ScriptFiles').INSTANCE:write(code, buffer)
        local stream = java.new(java.import('java.io.FileOutputStream'), java_file(path))
        buffer:writeTo(stream)
        stream:close()
        skip_old_log(id)
        own_log(path, id)
      end, id)
    end)
    if not ok then
      skip(id, clean(err))
    end
  end

  -- Макроси й жести. Спершу оновлюємо записи там, де вони вже є.
  pause()
  local phone = read_phone()
  local main
  for _, file in ipairs(files) do
    if file.kind == 'json' and not file.name:find('sync-conflict', 1, true) then
      pause()
      local is_main = file.from.folder == 'gestures' and file.name:lower() == 'main.json'
      main = main or is_main
      local ok, object = pcall(function()
        return new_json((sf.files.read(file.path) or ''):match('{.*}') or '')
      end)
      local changes, changed = {}, false
      local function change(key, index, text, old)
        -- Номер із файлу лишаємо: на нього можуть посилатися інші записи цього файлу.
        local id = old:optString('id')
        changes[key] = changes[key] or {}
        changes[key][index] = id ~= '' and '{"id":' .. json.encode(id) .. ',' .. text:sub(2) or text
        changed = true
      end
      local names = setmetatable({}, { __index = phone.names })
      if ok then
        add_names(names, 'MACRO:', json.decode(object:toString()).macros)
      end
      for _, kind in ipairs(KINDS) do
        local list = ok and object:optJSONArray(kind.key)
        for i = 0, list and whole(list:length()) - 1 or -1 do
          local old = list:optJSONObject(i)
          if old and is_main and kind.key == 'gestureProfiles' then
            if i == 0 and not same(gestures_of(with_names(old:toString(), names)).gestures,
                gestures_of(phone.layout:toString()).gestures) then
              change(kind.key, i, '{"name":' .. json.encode(old:optString('name')) .. ',"gestures":'
                .. phone.layout:getJSONObject('gestures'):toString() .. '}', old)
            end
          elseif old then
            local item = phone[kind.key].by_name[old:optString(kind.name):match('^%s*(.-)%s*$')]
            if item then
              item.kept = true
              if not item.twice and not same_item(kind, with_names(old:toString(), names), item) then
                change(kind.key, i, item.text, old)
              end
            end
          end
        end
      end
      if broken(file) then
        if changed or not ok then
          skip(file.label, 'У файлі помилка. Виправте або видаліть його')
        end
      elseif changed then
        put_text(file.from.folder, file.name, rebuilt(object, changes))
      end
    end
  end
  if not main then
    put_text('gestures', 'main.json', new_file('gestureProfiles', '{"name":' .. json.encode(phone.layout:getString('name'))
      .. ',"gestures":' .. phone.layout:getJSONObject('gestures'):toString() .. '}'))
  end

  -- Решта — кожен запис в окремий файл.
  for _, kind in ipairs(KINDS) do
    for _, item in ipairs(phone[kind.key].list) do
      if item.twice then
        skip(kind.folder .. '/' .. file_name(item.name), 'На телефоні кілька записів із назвою «' .. item.name
          .. '». Дайте їм різні назви')
      elseif not item.kept then
        pause()
        local base = file_name(item.title ~= '' and item.title or item.name)
        local name, number = base .. '.json', 1
        -- Телефон і Windows не розрізняють великих і малих літер, тому наявність файлу перевіряє сам телефон.
        while java_file(root() .. '/' .. kind.folder .. '/' .. name):exists() do
          number = number + 1
          name = base .. ' (' .. number .. ').json'
        end
        put_text(kind.folder, name, new_file(kind.key, item.text))
      end
    end
  end
  return saved, skipped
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
    sf.speak('Перенесено файлів: ' .. installed - installed_before)
  elseif why then
    sf.speak(why)
  elseif readable and failed == failed_before then
    sf.speak('Нового немає')
  end
end

-- Записує з телефону в папку. Спершу переносить на телефон те, що змінено в папці, щоб не затерти його.
local function save_now()
  sf.storage.remove('trouble')
  if not check_twice() then
    return
  end
  busy_since = sf.clock()
  local ok, saved, skipped = pcall(function()
    local files = look()
    if not files and not folder_missing then
      return {}, 1
    end
    return save(files or {})
  end)
  busy_since = nil
  if not ok then
    add_problem(nil, 'Не вдалося записати з телефону в папку. ' .. clean(saved))
    note('ПОМИЛКА запису з телефону: ' .. clean(saved))
  elseif saved[1] then
    write_log(line('Записано з телефону файлів: ' .. #saved) .. '  ' .. table.concat(saved, '\n  ') .. '\n')
    sf.speak('Записано файлів: ' .. #saved)
  elseif skipped == 0 then
    sf.speak('У папці вже все є')
  end
  show_problems()
end

-- Показує останні рядки журналу про перенесення й помилки, найновіші перші.
local function show_recent()
  local ok, text = pcall(sf.files.read, root() .. '/phone-log.txt')
  if not ok then
    sf.speak('Не вдалося прочитати журнал')
    return
  end
  local lines = {}
  for month, day, time, what in ('\n' .. (text or '')):gmatch('\n%d%d%d%d%-(%d%d)%-(%d%d) (%d%d:%d%d):%d%d ([^\n]+)') do
    if what:find('^Встановлено') or what:find('^ПОМИЛКА') or what:find('^НЕ ') or what:find('^Файл змінено')
      or what:find('^Записано') or what:find('^%S.-, ERROR: ') then
      lines[#lines + 1] = day .. '.' .. month .. ' ' .. time .. ', ' .. what
    end
  end
  if not lines[1] then
    sf.speak('Змін ще не було')
    return
  end
  local items = {}
  for i = #lines, math.max(1, #lines - MAX_SHOWN + 1), -1 do
    items[#items + 1] = { type = 'label', label = lines[i] }
  end
  items[#items + 1] = { type = 'button', label = 'OK', close = true }
  local shown, err = pcall(sf.ui.dialog, { title = 'Останні зміни', items = items })
  if not shown and tostring(err):find('own screens', 1, true) then
    sf.speak('Тут вікно не відкривається. Вийдіть із налаштувань SandFly')
  elseif not shown then
    sf.speak('Не вдалося показати вікно')
    sf.log.error('Не вдалося показати вікно: ' .. clean(err))
  end
end

sf.onCommand('check', function()
  by_command = true
  check_now()
  by_command = false
end)
sf.onCommand('save', function()
  by_command = true
  save_now()
  by_command = false
end)
sf.onCommand('recent', show_recent)
sf.onSettingChange(check_now)
sf.run(check_twice)
sf.setInterval(guarded, CHECK_EVERY)
