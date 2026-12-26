-- Проба синхронізації: перевіряє, чи може скрипт установлювати скрипти й макроси з папки телефону.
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
  id = 'axygen.folder-sync-probe',
  name = 'Проба синхронізації',
  version = '2026.12.26',
  author = 'Ruslan Iskov',
  description = 'Тимчасовий скрипт для перевірки. Встановлює й видаляє маленький тестовий скрипт, додає один макрос, пише журнал у папку SandFly і копіює його в буфер обміну. Каже, коли перевірку розпочато й закінчено.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/folder-sync-probe.md',
  minApiVersion = 8,
  testedApiVersion = 10,
  -- input: додати команду в меню SandFly.
  -- clipboard: скопіювати журнал, коли перевірку закінчено.
  -- files: читати й записувати файли в папці SandFly.
  -- java: встановити скрипт і додати макрос. У sf цього немає.
  -- speech: сказати, що перевірку розпочато й закінчено.
  permissions = { 'input', 'clipboard', 'files', 'java', 'speech' },
  commands = {
    { id = 'probe', title = 'Проба синхронізації', menu = true },
  },
}

local ROOT = 'io.github.aaron_gh.sandfly.screenreader.'
local FOLDER = 'SandFly'
local LOG_FILE = FOLDER .. '/phone-log.txt'
local HAND_FILE = FOLDER .. '/from-computer.txt'
local TEST_FILE = FOLDER .. '/scripts/folder-sync-test.lua'
local MACRO_FILE = FOLDER .. '/macros/folder-sync-test.json'
local TEST_ID = 'axygen.folder-sync-test'
local MACRO_NAME = 'Тест синхронізації'
local MARK = 'тестовий скрипт працює, версія '
local CRASH = 'навмисна помилка для перевірки'

local running = false
local file_works = false
local lines = {}

-- Пише рядок у журнал скрипту, а якщо папка доступна, то й у файл.
local function note(text)
  sf.log.info(text)
  lines[#lines + 1] = text
  if file_works then
    local ok, err = pcall(sf.files.write, LOG_FILE,
      os.date('%Y-%m-%d %H:%M:%S') .. ' ' .. text .. '\n', { append = true })
    if not ok then
      file_works = false
      sf.log.error('Файл журналу більше не записується: ' .. tostring(err))
    end
  end
end

-- Каже про початок і кінець перевірки й чекає, доки фразу буде вимовлено. Результатів не промовляє.
local function say(text)
  local ok, spoken = pcall(sf.speak, text, { interrupt = true, wait = true })
  if not ok then
    note('Не вдалося сказати «' .. text .. '»: ' .. tostring(spoken))
  elseif not spoken then
    note('Фразу «' .. text .. '» перервано або мовлення вимкнено')
  end
end

local function fail(text)
  error(text, 0)
end

-- Виконує один крок. Початок записує окремо: якщо SandFly зупиниться, буде видно, на чому.
-- Пауза перед кроком потрібна, бо без перерви код може працювати не довше ніж 2 секунди.
local function step(name, fn)
  sf.sleep(20)
  note('Починаю: ' .. name)
  local started = sf.clock()
  local ok, result = pcall(fn)
  local spent = math.floor(sf.clock() - started)
  if ok then
    note('ВДАЛОСЯ: ' .. name .. ', ' .. spent .. ' мс' .. (type(result) == 'string' and '. ' .. result or ''))
    return true, result
  end
  note('НЕ ВДАЛОСЯ: ' .. name .. '. ' .. tostring(result))
  return false
end

-- Код тестового скрипту. Він пише рядок у свій журнал і один раз навмисно ламається.
local function test_code(version)
  return table.concat({
    'local manifest = {',
    "  id = '" .. TEST_ID .. "',",
    "  name = 'Тест синхронізації',",
    "  version = '" .. version .. "',",
    "  author = 'Ruslan Iskov',",
    '  minApiVersion = 1,',
    '  testedApiVersion = 10,',
    '}',
    "print('" .. MARK .. version .. "')",
    "sf.setTimeout(function() error('" .. CRASH .. "') end, 200)",
    '',
  }, '\n')
end

-- Читає файл як байти: так само доведеться читати архіви .zip.
local function read_bytes(path)
  local root = java.import('android.os.Environment'):getExternalStorageDirectory()
  local file = java.new(java.import('java.io.File'), root, path)
  return java.import('java.nio.file.Files'):readAllBytes(file:toPath())
end

local function store_of(service)
  return java.import(ROOT .. 'scripting.ScriptStore'):get(service)
end

-- Записує тестовий скрипт у папку, читає його звідти і встановлює.
local function install_test(service, version)
  sf.files.write(TEST_FILE, test_code(version))
  local package = java.import(ROOT .. 'scripting.ScriptPackage').Companion:read(read_bytes(TEST_FILE))
  local store = store_of(service)
  local wanted = package:getManifest():getPermissions()
  local granted = java.import(ROOT .. 'scripting.ScriptInstallQuestion').Companion:grantedAfter(
    store:find(TEST_ID), wanted)
  store:install(package, granted, true, nil)
  local installed = store:find(TEST_ID)
  if installed == nil then
    fail('після встановлення SandFly не знаходить скрипту')
  end
  local found = tostring(installed:getManifest():getVersion())
  if found ~= version then
    fail('очікувалася версія ' .. version .. ', а встановлено ' .. found)
  end
  return 'Встановлено версію ' .. found
end

-- Чекає, доки в журналі тестового скрипту з'явиться потрібний текст.
local function wait_in_log(text)
  local log = java.import(ROOT .. 'scripting.ScriptLog').INSTANCE
  local deadline = sf.clock() + 6000
  local count = 0
  while sf.clock() < deadline do
    local entries = log:entries(TEST_ID)
    count = math.tointeger(tonumber(tostring(entries:size()))) or 0
    for i = 0, count - 1 do
      local message = tostring(entries:get(i):getMessage())
      if message:find(text, 1, true) then
        return 'Знайдено запис'
      end
    end
    sf.sleep(200)
  end
  fail('за 6 секунд запису не з\'явилося, усього записів: ' .. count)
end

local function check_folder()
  local files = sf.files.list(FOLDER) or fail('папки немає')
  local names = {}
  for i = 1, math.min(#files, 20) do
    names[i] = files[i].name .. (files[i].folder and ' (папка)' or '')
  end
  return 'Усього: ' .. #files .. '. ' .. table.concat(names, ', ')
end

local function measure_listing()
  local started = sf.clock()
  for _ = 1, 20 do
    sf.files.list(FOLDER .. '/scripts')
  end
  return string.format('Одна перевірка папки триває %.1f мс', (sf.clock() - started) / 20)
end

local function check_syntax()
  local engine = java.import(ROOT .. 'scripting.LuaEngine').Companion
  local good = engine:syntaxError(test_code('1'))
  local bad = engine:syntaxError('local x = (1')
  if good ~= nil then
    fail('правильний код відхилено: ' .. tostring(good))
  end
  if bad == nil then
    fail('помилку в коді не помічено')
  end
  return 'Помилку знайдено: ' .. tostring(bad)
end

local function check_broken_manifest()
  sf.files.write(TEST_FILE, 'local manifest = { name = \'Без ідентифікатора\' }\n')
  local bytes = read_bytes(TEST_FILE)
  local companion = java.import(ROOT .. 'scripting.ScriptPackage').Companion
  local ok, err = pcall(function()
    return companion:read(bytes)
  end)
  if ok then
    fail('зіпсований файл прийнято')
  end
  return 'Файл відхилено: ' .. tostring(err)
end

local function import_macro(service)
  -- Макрос лише чекає пів секунди, тож випадковий запуск нічого не змінить.
  sf.files.write(MACRO_FILE, '{"format":"sandfly-items","version":1,"macros":[{"name":"' .. MACRO_NAME ..
    '","steps":[{"type":"wait","ms":500}]}]}')
  local text = sf.files.read(MACRO_FILE) or fail('файл макросу не прочитано')
  local items = java.import(ROOT .. 'backup.ItemFiles').INSTANCE
  local result = items:import(service, text, false)
  return 'SandFly відповів: ' .. tostring(items:describe(service, result))
end

-- Лише рахує й шукає тестовий макрос. Назв ваших макросів у журнал не записує.
local function export_macros(service)
  local items = java.import(ROOT .. 'backup.ItemFiles').INSTANCE
  local data = json.decode(tostring(items:exportMacros(service, nil)))
  local macros = data and data.macros or fail('у відповіді немає макросів')
  for _, macro in ipairs(macros) do
    if macro.name == MACRO_NAME then
      return 'Усього макросів: ' .. #macros .. ', тестовий серед них є'
    end
  end
  fail('тестового макросу немає, усього макросів: ' .. #macros)
end

local function export_gestures(service)
  local items = java.import(ROOT .. 'backup.ItemFiles').INSTANCE
  local data = json.decode(tostring(items:exportGestureLayout(service)))
  local profile = data and data.gestureProfiles and data.gestureProfiles[1] or fail('у відповіді немає жестів')
  local count = 0
  for _ in pairs(profile.gestures or {}) do
    count = count + 1
  end
  if count == 0 then
    fail('перелік жестів порожній')
  end
  return 'Жестів: ' .. count
end

local function clean_up(service)
  store_of(service):remove(TEST_ID)
  sf.files.delete(TEST_FILE)
  sf.files.delete(MACRO_FILE)
  if store_of(service):find(TEST_ID) ~= nil then
    fail('тестовий скрипт лишився в SandFly, видаліть його вручну')
  end
  return 'Тестовий скрипт і файли видалено'
end

local function run_checks()
  local ok = step('запис журналу в папку ' .. FOLDER, function()
    sf.files.write(LOG_FILE, '\n', { append = true })
    file_works = true
  end)
  if not ok then
    note('Без доступу до файлів продовжувати немає сенсу')
    return
  end

  local info = sf.device.info()
  note('SandFly ' .. tostring(info.sandflyVersion) .. ', API ' .. tostring(sf.apiVersion) ..
    ', Android ' .. tostring(info.androidVersion) .. ', ' .. tostring(info.manufacturer) .. ' ' .. tostring(info.model))

  step('перелік файлів у папці', check_folder)
  step('файл із комп\'ютера', function()
    local text = sf.files.read(HAND_FILE)
    return text and 'Файл from-computer.txt прочитано, байтів: ' .. #text or 'Файлу from-computer.txt немає, це не помилка'
  end)

  if not java then
    note('НЕ ВДАЛОСЯ: дозвіл java вимкнено. Увімкніть його на сторінці скрипту')
    return
  end
  local found, service = step('доступ до SandFly', function()
    return java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance() or fail('службу не знайдено')
  end)
  if not found then
    return
  end

  step('перевірка синтаксису', check_syntax)
  if step('встановлення скрипту', function() return install_test(service, '1') end) then
    step('запуск встановленого скрипту', function() return wait_in_log(MARK .. '1') end)
    step('читання помилки скрипту', function() return wait_in_log(CRASH) end)
    step('оновлення скрипту', function() return install_test(service, '2') end)
    step('запуск оновленого скрипту', function() return wait_in_log(MARK .. '2') end)
    step('зіпсований файл', check_broken_manifest)
  end
  step('вимірювання перевірки папки', measure_listing)
  step('додавання макросу', function() return import_macro(service) end)
  step('читання макросів', function() return export_macros(service) end)
  step('читання жестів', function() return export_gestures(service) end)
  step('прибирання', function() return clean_up(service) end)
  -- Останнім, бо може тривати довше за дозволені 2 секунди, і тоді SandFly зупинить скрипт.
  step('довідка з командами телефону', function()
    local text = tostring(java.import(ROOT .. 'backup.ItemFileReference').INSTANCE:build(service))
    return 'Байтів: ' .. #text
  end)
end

sf.onCommand('probe', function()
  if running then
    say('Перевірка ще триває')
    return
  end
  running = true
  file_works = false
  lines = {}
  say('Перевірку розпочато')
  local ok, err = pcall(run_checks)
  if not ok then
    note('Перевірка перервалася: ' .. tostring(err))
  end
  note('КІНЕЦЬ ПЕРЕВІРКИ')
  local copied, problem = pcall(sf.clipboard.set, table.concat(lines, '\n'))
  if not copied then
    note('Журнал не скопійовано в буфер обміну: ' .. tostring(problem))
  end
  running = false
  -- Вібрації не буде, якщо в SandFly вимкнено вібровідгук, тому головне повідомлення — голосом.
  sf.vibrate({ 80, 120, 80 })
  say(copied and 'Перевірку закінчено. Журнал скопійовано'
    or 'Перевірку закінчено, але журнал не скопійовано. Він є на сторінці скрипту')
end)
