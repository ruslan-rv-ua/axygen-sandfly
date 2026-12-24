-- Оновлювач: однією командою оновлює всі встановлені скрипти, кожен зі свого джерела.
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
  id = 'axygen.update-scripts',
  name = 'Оновлювач',
  version = '2026.12.24.1',
  author = 'Ruslan Iskov',
  description = 'Однією командою оновлює всі встановлені скрипти, кожен зі свого джерела.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/update-scripts.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- speech: sf.speak. dialogs: вікно з результатом.
  -- java: запустити оновлення скриптів. У sf цього немає.
  permissions = { 'speech', 'dialogs', 'java' },
  commands = {
    { id = 'update', title = 'Оновити всі скрипти' },
  },
}

-- Внутрішня частина SandFly, яка оновлює скрипти. У довіднику її немає, тож вона може змінитися.
local SCRIPTING = 'io.github.aaron_gh.sandfly.screenreader.scripting.'

local POLL_MS = 300
local REMIND_MS = 30 * 1000
local GIVE_UP_MS = 5 * 60 * 1000
-- Стільки оновлених скриптів можна назвати голосом. Довший список відкривається у вікні.
local MAX_SPOKEN = 3

local running = false
local window = nil -- останнє вікно з результатом

-- Вибирає форму слова: 1 скрипт, 2 скрипти, 5 скриптів.
local function count(number, one, few, many)
  local form = many
  if number % 10 == 1 and number % 100 ~= 11 then
    form = one
  elseif number % 10 >= 2 and number % 10 <= 4 and (number % 100 < 12 or number % 100 > 14) then
    form = few
  end
  return number .. ' ' .. form
end

-- Текст із Java без емодзі. Вони приходять звідти зіпсованими, і через один такий знак sf.speak
-- замінив би знаками питання всі українські літери.
local function text(value)
  return (tostring(value):gsub('\xED[\xA0-\xBF][\x80-\xBF]', ''))
end

-- Перебирає список Java. Рахунок у ньому починається з нуля.
local function each(list)
  local i = -1
  return function()
    i = i + 1
    if i < list:size() then
      return list:get(i)
    end
  end
end

-- Чекає, доки ready() дасть відповідь, і раз на пів хвилини нагадує, що робота триває.
-- Повертає false, якщо не дочекався.
local function wait_for(ready)
  local started = sf.clock()
  local reminded = started
  while not ready() do
    local now = sf.clock()
    if now - started > GIVE_UP_MS then
      return false
    end
    if now - reminded > REMIND_MS then
      reminded = now
      sf.speak('Ще перевіряю')
    end
    sf.sleep(POLL_MS)
  end
  return true
end

-- Складає відповідь із рядків: text і, якщо рядок стосується певних скриптів, їхні назви в names.
local function report(updated, waiting, failed)
  local lines = {}
  local function add(message, names)
    lines[#lines + 1] = { text = message, names = names }
  end
  -- Спершу те, що потребує дії користувача.
  if #waiting > 0 then
    add('Потрібна ваша згода, щоб оновити', waiting)
    add('Відкрийте екран Скрипти, розділ Оновлення')
  end
  if #updated > 0 then
    add('Оновлено ' .. count(#updated, 'скрипт', 'скрипти', 'скриптів'), updated)
  elseif failed then
    add('Нічого не оновлено')
  end
  if failed and not sf.device.network().connected then
    add('Немає інтернету')
  elseif failed then
    add('Деякі джерела не вдалося перевірити. Спробуйте пізніше')
  end
  if #lines == 0 then
    add('Нових версій немає')
  end
  return lines
end

local function say(lines)
  local parts = {}
  for i, line in ipairs(lines) do
    parts[i] = line.names and line.text .. ': ' .. table.concat(line.names, ', ') or line.text
  end
  sf.speak(table.concat(parts, '. '), { interrupt = true })
end

-- Відкриває вікно, де кожен скрипт в окремому рядку: між ними переходять свайпом.
local function show(lines)
  local items = {}
  for _, line in ipairs(lines) do
    items[#items + 1] = { type = line.names and 'heading' or 'label', label = line.text }
    for _, name in ipairs(line.names or {}) do
      items[#items + 1] = { type = 'label', label = name }
    end
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  window = sf.ui.dialog({ title = 'Результат оновлення', items = items })
end

-- Оновлює скрипти. Повертає рядки відповіді та true, якщо її краще показати у вікні.
-- before: версії скриптів до оновлення, за id. Без нього починає нове оновлення.
local function update_all(before)
  local service = java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
  local store = java.import(SCRIPTING .. 'ScriptStore'):get(service)
  local updater = java.import(SCRIPTING .. 'ScriptUpdater').INSTANCE

  if not before then
    before = {}
    for script in each(store:all()) do
      before[text(script:getId())] = text(script:getManifest():getVersion())
    end
    -- Цей запис може читати вже новіша версія скрипту, тому не змінюйте його будови.
    sf.storage.set('before', before)
  end

  local result
  local done = java.proxy('kotlin.jvm.functions.Function1', {
    invoke = function(_, found)
      result = found
    end,
  })
  -- true: встановлювати відразу все, що не потребує згоди користувача.
  -- check повертає false, якщо SandFly саме перевіряє оновлення. Тоді чекаємо й запускаємо свою
  -- перевірку, бо про кінець чужої скрипт не дізнається.
  local finished = wait_for(function()
    return updater:check(service, true, done)
  end) and wait_for(function()
    return result
  end)
  if not finished then
    return { { text = 'Перевірка триває надто довго. Спробуйте пізніше' } }
  end

  local updated = {}
  for script in each(store:all()) do
    local old = before[text(script:getId())]
    if old and old ~= text(script:getManifest():getVersion()) then
      updated[#updated + 1] = text(script:getManifest():getName())
    end
  end
  local waiting = {}
  for script in each(updater:available(service)) do
    waiting[#waiting + 1] = text(script:getName())
  end
  return report(updated, waiting, result:getFailed() > 0), #waiting > 0 or #updated > MAX_SPOKEN
end

local function run(before)
  running = true
  -- Вікно з попереднім результатом уже застаріло.
  if window and not window.closed then
    pcall(window.close, window)
  end
  local ok, lines, in_window = pcall(update_all, before)
  running = false
  sf.storage.remove('before')
  if not ok then
    sf.log.error(lines)
    lines = { {
      text = 'Не вдалося запустити оновлення. Причина в журналі скрипту Оновлювач. '
        .. 'Скрипти можна оновити на екрані Скрипти, пункт Перевірити оновлення',
    } }
  end
  if in_window then
    local shown, err = pcall(show, lines)
    if shown then
      return
    end
    -- Наприклад, користувач вимкнув дозвіл показувати вікна або саме відкрив налаштування SandFly.
    sf.log.warn('Вікно не відкрилося: ' .. tostring(err))
  end
  say(lines)
end

sf.onCommand('update', function()
  if not java then
    sf.speak('Увімкніть дозвіл java на сторінці скрипту Оновлювач', { interrupt = true })
    return
  end
  sf.speak('Перевіряю оновлення скриптів', { interrupt = true })
  if not running then
    run()
  end
end)

-- Коли серед оновлених є сам цей скрипт, SandFly посеред роботи замінює його новою версією. Вона
-- бачить, що результату ще не сказано, чекає на кінець оновлення й каже його.
local before = sf.storage.get('before')
if before then
  sf.run(run, before)
end
