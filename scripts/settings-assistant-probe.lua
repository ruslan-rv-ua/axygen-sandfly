-- Проба налаштувань: перевіряє, чи може скрипт прочитати налаштування SandFly та їхні назви.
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
  id = 'axygen.settings-assistant-probe',
  name = 'Проба налаштувань',
  version = '2026.12.24.1',
  author = 'Ruslan Iskov',
  description = 'Тимчасовий скрипт для перевірки. Лише читає налаштування SandFly і показує звіт. Нічого не змінює і нічого не надсилає.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/settings-assistant-probe.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- speech: говорити.
  -- dialogs: вікно зі звітом.
  -- clipboard: кнопка «Копіювати звіт».
  -- input: додати команду в меню SandFly.
  -- java: прочитати налаштування SandFly. У sf цього немає.
  permissions = { 'speech', 'dialogs', 'clipboard', 'input', 'java' },
  commands = {
    { id = 'probe', title = 'Перевірити налаштування', menu = true },
  },
}

local ROOT = 'io.github.aaron_gh.sandfly.'
local GESTURE_KEY = 'pref_shortcut_up'
local INDEX_WAIT_MS = 25000
local TOTAL_WAIT_MS = 60000

local running = false

-- SandFly зупиняє код, що працює без перерви понад 2 секунди. Відлік починається знову після
-- sf.sleep, тому довгі цикли регулярно роблять паузу.
local function make_breather()
  local last = sf.clock()
  return function()
    if sf.clock() - last > 300 then
      sf.sleep(5)
      last = sf.clock()
    end
  end
end

local function integer(value)
  return math.tointeger(tonumber(tostring(value))) or 0
end

-- Текст із Java або nil, якщо його немає.
local function text_of(value)
  if value == nil then
    return nil
  end
  local text = tostring(value)
  return text ~= '' and text or nil
end

local function length(text)
  return text and (utf8.len(text) or #text) or 0
end

-- Звіт. Кожен рядок потрапляє і в журнал: якщо SandFly зупинить скрипт, буде видно, на чому.
local function make_report()
  local lines = {}
  local report = {}
  function report.add(text)
    lines[#lines + 1] = text
    sf.log.info(text)
  end
  function report.text()
    return table.concat(lines, '\n')
  end
  -- Виконує один крок. Повертає його результат або nil, якщо крок не вдався.
  function report.step(name, fn)
    sf.sleep(10)
    sf.log.info('Починаю: ' .. name)
    local started = sf.clock()
    local ok, result = pcall(fn)
    local spent = math.floor(sf.clock() - started)
    if ok then
      report.add(name .. ': вдалося, ' .. spent .. ' мс.')
      return result
    end
    report.add(name .. ': НЕ ВДАЛОСЯ. ' .. tostring(result))
    return nil
  end
  return report
end

-- Просить у SandFly перелік, яким користується пошук у налаштуваннях. SandFly будує його у фоні.
local function request_index(context)
  local state = {}
  local SettingsIndex = java.import(ROOT .. 'screenreader.preference.search.SettingsIndex')
  SettingsIndex:buildInBackground(context, false, java.proxy('kotlin.jvm.functions.Function1', {
    -- Викликається в головному потоці, тому лише запам'ятовує результат.
    invoke = function(_, entries)
      state.entries = entries
      state.done = true
    end,
  }))
  local deadline = sf.clock() + INDEX_WAIT_MS
  while not state.done do
    if sf.clock() > deadline then
      error('SandFly не відповів за ' .. INDEX_WAIT_MS // 1000 .. ' секунд', 0)
    end
    sf.sleep(50)
  end
  if state.entries == nil or integer(state.entries:size()) == 0 then
    error('SandFly повернув порожній перелік', 0)
  end
  return state.entries
end

-- Перетворює перелік на таблиці Lua.
local function read_index(entries)
  local breathe = make_breather()
  local result = {}
  for i = 0, integer(entries:size()) - 1 do
    breathe()
    local entry = entries:get(i)
    local item = {
      title = text_of(entry:getTitle()),
      key = text_of(entry:getKey()),
      path = {},
    }
    local path = entry:getPath()
    for j = 0, integer(path:size()) - 1 do
      item.path[#item.path + 1] = tostring(path:get(j))
    end
    local choices = entry:getChoices()
    if choices ~= nil then
      item.choices = {}
      for j = 0, integer(choices:size()) - 1 do
        breathe()
        local pair = choices:get(j)
        item.choices[#item.choices + 1] = {
          value = tostring(pair:getFirst()),
          label = tostring(pair:getSecond()),
        }
      end
    end
    result[#result + 1] = item
  end
  return result
end

-- Рахує, скільки в переліку налаштувань і скільки тексту довелося б надіслати до ШІ.
local function describe_index(report, items)
  local with_key, with_choices, choice_count, size, choice_size = 0, 0, 0, 0, 0
  local by_key = {}
  for _, item in ipairs(items) do
    if item.key then
      with_key = with_key + 1
      by_key[item.key] = by_key[item.key] or item
      size = size + length(item.key) + length(item.title)
      for _, part in ipairs(item.path) do
        size = size + length(part)
      end
      if item.choices then
        with_choices = with_choices + 1
        choice_count = choice_count + #item.choices
        for _, choice in ipairs(item.choices) do
          choice_size = choice_size + length(choice.value) + length(choice.label)
        end
      end
    end
  end
  report.add('Записів у переліку: ' .. #items .. '.')
  report.add('З них налаштувань із внутрішнім іменем: ' .. with_key .. '.')
  report.add('Зі списком можливих значень: ' .. with_choices .. ', усього значень: ' .. choice_count .. '.')
  report.add('Знаків у назвах, шляхах та іменах: ' .. size .. ', у списках значень: ' .. choice_size .. '.')
  report.add('Приклади назв:')
  local shown = 0
  for _, item in ipairs(items) do
    if item.key and item.title and #item.path > 0 then
      shown = shown + 1
      report.add('- ' .. table.concat(item.path, ' > ') .. ' > ' .. item.title)
      if shown == 5 then
        break
      end
    end
  end
  return by_key
end

-- Читає поточні налаштування так, як це робить експорт. Значень у звіт не записує.
local function read_values(context)
  local backup = java.import(ROOT .. 'screenreader.backup.SettingsBackup').INSTANCE
  local text = tostring(backup:export(context))
  sf.sleep(10)
  local data = json.decode(text)
  sf.sleep(10)
  local values = data and data.files and data.files.device and data.files.device.default
  if type(values) ~= 'table' then
    error('У відповіді немає основних налаштувань', 0)
  end
  return { values = values, size = length(text) }
end

local function describe_values(report, current, by_key)
  local count, known = 0, 0
  for key in pairs(current.values) do
    count = count + 1
    if by_key and by_key[key] then
      known = known + 1
    end
  end
  report.add('Змінених або збережених налаштувань: ' .. count .. ', знаків разом: ' .. current.size .. '.')
  if by_key then
    report.add('З них мають назву в переліку: ' .. known .. ', не мають: ' .. count - known .. '.')
  end
end

-- Перевіряє один жест: його назву, поточну дію і те, чи SandFly сам відрізняє правильне значення.
local function check_gesture(report, context, by_key)
  local backup = java.import(ROOT .. 'screenreader.backup.SettingsBackup').INSTANCE
  local item = by_key and by_key[GESTURE_KEY]
  if item then
    report.add('Жест угору називається: ' .. table.concat(item.path, ' > ') .. ' > ' .. tostring(item.title) .. '.')
  else
    report.add('Назви жесту вгору в переліку немає.')
  end
  local profile_key = tostring(backup:profileKeyOf(context, GESTURE_KEY))
  local value = text_of(backup:currentOrDefault(context, profile_key))
  local title
  for _, command in ipairs(sf.commands.list()) do
    if command.id == value then
      title = command.title
    end
  end
  if title then
    report.add('Дія жесту вгору: ' .. title .. '.')
  elseif value then
    report.add('Дія жесту вгору є, але назви для неї не знайдено.')
  else
    report.add('Дії жесту вгору SandFly не повернув.')
  end
  -- Лише запитує, чи підійшло б значення. Нічого не записує.
  local good = backup:canSetProfileValue(context, profile_key, 'NEXT')
  local bad = backup:canSetProfileValue(context, profile_key, true)
  report.add('SandFly приймає правильний тип значення: ' .. (good and 'так' or 'ні') ..
    ', відхиляє неправильний: ' .. (bad and 'ні' or 'так') .. '.')
end

-- Служба SandFly з оформленням екрана налаштувань: без нього перелік може не побудуватися.
local function settings_context(service)
  local style = integer(service:getResources():getIdentifier('SandFlySettings', 'style', service:getPackageName()))
  if style == 0 then
    error('Не знайдено оформлення екрана налаштувань', 0)
  end
  return java.new(java.import('android.view.ContextThemeWrapper'), service, style)
end

local function run_checks(report)
  local info = sf.device.info()
  report.add('SandFly ' .. tostring(info.sandflyVersion) .. ', API ' .. tostring(sf.apiVersion) ..
    ', Android ' .. tostring(info.androidVersion) .. '.')

  local service = report.step('Доступ до SandFly', function()
    local found = java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
    return found or error('службу не знайдено', 0)
  end)
  if not service then
    return
  end

  local by_key
  local context = report.step('Оформлення екрана налаштувань', function()
    return settings_context(service)
  end)
  local entries = report.step('Перелік налаштувань', function()
    return request_index(context or service)
  end)
  local items = entries and report.step('Читання назв', function()
    return read_index(entries)
  end)
  if items then
    by_key = describe_index(report, items)
  end

  local current = report.step('Читання поточних налаштувань', function()
    return read_values(service)
  end)
  if current then
    describe_values(report, current, by_key)
  end

  report.step('Перевірка жесту', function()
    check_gesture(report, service, by_key)
  end)
end

local function show(text)
  local ok, err = pcall(sf.ui.window, {
    title = 'Звіт',
    items = {
      { type = 'button', id = 'copy', label = 'Копіювати звіт', onClick = function()
        local copied, problem = pcall(sf.clipboard.set, text)
        if not copied then
          sf.log.error(tostring(problem))
        end
        sf.speak(copied and 'Звіт скопійовано' or 'Не вдалося скопіювати', { interrupt = true })
      end },
      { type = 'label', id = 'report', label = text, selectable = true },
      { type = 'button', id = 'close', label = 'Закрити', close = true },
    },
  })
  if not ok then
    sf.log.error(tostring(err))
    sf.speak('Вікно не відкрилося. Звіт записано в журнал скрипту.')
  end
end

sf.onCommand('probe', function()
  if running then
    sf.speak('Перевірка ще триває', { interrupt = true })
    return
  end
  if not java then
    sf.speak('Увімкніть скрипту дозвіл java', { interrupt = true })
    return
  end
  running = true
  sf.speak('Перевіряю', { interrupt = true })
  local report = make_report()
  -- Якщо SandFly зупинить скрипт посеред роботи, користувач усе одно про це почує.
  local timer = sf.setTimeout(function()
    running = false
    sf.log.error('Перевірка не завершилася вчасно')
    show(report.text() .. '\nПеревірка зупинилася на цьому місці.')
  end, TOTAL_WAIT_MS)
  local ok, err = pcall(run_checks, report)
  sf.clearTimer(timer)
  running = false
  if not ok then
    report.add('Перевірка перервалася: ' .. tostring(err))
  end
  show(report.text())
end)
