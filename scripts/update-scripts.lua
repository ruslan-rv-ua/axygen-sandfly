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
  version = '2026.12.24',
  author = 'Ruslan Iskov',
  description = 'Однією командою оновлює всі встановлені скрипти, кожен зі свого джерела.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/update-scripts.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- speech: sf.speak.
  -- java: запустити оновлення скриптів. У sf цього немає.
  permissions = { 'speech', 'java' },
  commands = {
    { id = 'update', title = 'Оновити всі скрипти' },
  },
}

-- Внутрішня частина SandFly, яка оновлює скрипти. У довіднику її немає, тож вона може змінитися.
local SCRIPTING = 'io.github.aaron_gh.sandfly.screenreader.scripting.'

local POLL_MS = 300
local REMIND_MS = 30 * 1000
local GIVE_UP_MS = 5 * 60 * 1000

local running = false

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

local function report(updated, waiting, failed)
  local parts = {}
  if #updated > 0 then
    parts[1] = 'Оновлено ' .. count(#updated, 'скрипт', 'скрипти', 'скриптів') .. ': ' .. table.concat(updated, ', ')
  elseif failed then
    parts[1] = 'Нічого не оновлено'
  end
  if #waiting > 0 then
    parts[#parts + 1] = 'Потрібна ваша згода, щоб оновити: ' .. table.concat(waiting, ', ')
    parts[#parts + 1] = 'Відкрийте екран Скрипти, розділ Оновлення'
  end
  if failed and not sf.device.network().connected then
    parts[#parts + 1] = 'Немає інтернету'
  elseif failed then
    parts[#parts + 1] = 'Деякі джерела не вдалося перевірити. Спробуйте пізніше'
  end
  if #parts == 0 then
    parts[1] = 'Нових версій немає'
  end
  return table.concat(parts, '. ')
end

-- Оновлює скрипти й повертає відповідь для користувача.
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
    return 'Перевірка триває надто довго. Спробуйте пізніше'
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
  return report(updated, waiting, result:getFailed() > 0)
end

local function run(before)
  running = true
  local ok, answer = pcall(update_all, before)
  running = false
  sf.storage.remove('before')
  if not ok then
    sf.log.error(answer)
    answer = 'Не вдалося запустити оновлення. Причина в журналі скрипту Оновлювач. '
      .. 'Скрипти можна оновити на екрані Скрипти, пункт Перевірити оновлення'
  end
  sf.speak(answer, { interrupt = true })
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
