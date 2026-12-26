-- Оновлювач Axygen: однією командою оновлює встановлені скрипти з репозиторію axygen-sandfly.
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
  id = 'axygen.update-axygen',
  name = 'Оновлювач Axygen',
  version = '2026.12.26',
  author = 'Ruslan Iskov',
  description = 'Однією командою оновлює встановлені скрипти з репозиторію axygen-sandfly. Інших скриптів не чіпає. Згоди не питає, навіть на нові дозволи.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/update-axygen.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- speech: sf.speak. dialogs: вікно з результатом. network: завантажити скрипти з GitHub.
  -- java: дізнатися, які скрипти встановлено, і замінити їх новими. У sf цього немає.
  permissions = { 'speech', 'dialogs', 'network', 'java' },
  commands = {
    { id = 'update', title = 'Оновити скрипти' },
  },
}

local SOURCE = 'https://raw.githubusercontent.com/ruslan-rv-ua/axygen-sandfly/main/scripts/'
-- Внутрішня частина SandFly, яка встановлює скрипти. У довіднику її немає, тож вона може змінитися.
local SCRIPTING = 'io.github.aaron_gh.sandfly.screenreader.scripting.'

local TIMEOUT_MS = 15 * 1000
local REMIND_MS = 30 * 1000
-- Стільки оновлених скриптів можна назвати голосом. Довший список відкривається у вікні.
local MAX_SPOKEN = 3

local running = false
local window -- останнє вікно з результатом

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

-- Внутрішні частини SandFly, потрібні для встановлення.
local function connect()
  local service = java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
  return {
    service = service,
    store = java.import(SCRIPTING .. 'ScriptStore'):get(service),
    package = java.import(SCRIPTING .. 'ScriptPackage').Companion,
    question = java.import(SCRIPTING .. 'ScriptInstallQuestion').Companion,
    engine = java.import(SCRIPTING .. 'LuaEngine').Companion,
    updater = java.import(SCRIPTING .. 'ScriptUpdater').INSTANCE,
  }
end

-- Встановлені скрипти з цього репозиторію: { id, name, file }. Сам Оновлювач Axygen останній, бо після
-- заміни його старий код уже не працює.
local function installed_scripts(sandfly)
  local scripts, own = {}, nil
  local all = sandfly.store:all()
  for i = 0, all:size() - 1 do
    local found = all:get(i):getManifest()
    local id = found:getId()
    local file = id:match('^axygen%.([%w-]+)$')
    if file then
      local script = { id = id, name = found:getName(), file = file .. '.lua' }
      if id == manifest.id then
        own = script
      else
        scripts[#scripts + 1] = script
      end
    end
  end
  scripts[#scripts + 1] = own
  return scripts
end

-- Назви дозволів, яких попередня версія не просила.
local function new_permissions(sandfly, old, permissions)
  local names = {}
  local added = sandfly.question:addedPermissions(old, permissions):iterator()
  while added:hasNext() do
    -- Ціле число з Java приходить дробовим, а getString приймає лише ціле.
    names[#names + 1] = sandfly.service:getString(math.tointeger(added:next():getText()))
  end
  return names
end

-- Готує нову версію скрипту з коду source. Повертає nil, якщо версія не новіша за встановлену, а якщо
-- її не можна встановлювати, то ще й причину та подробиці для журналу.
-- Паузи потрібні, бо без перерви SandFly дозволяє працювати 2 секунди.
local function prepare(sandfly, script, source)
  local package = sandfly.package:withMain(java.new(java.import('java.util.HashMap')), source)
  local new = package:getManifest()
  if new:getId() ~= script.id then
    error('у файлі інший скрипт: ' .. new:getId(), 0)
  end
  local old = sandfly.store:find(script.id)
  if not old or sandfly.updater:compareVersions(new:getVersion(), old:getManifest():getVersion()) <= 0 then
    return nil
  end
  if new:getCompatibility():name() ~= 'COMPATIBLE' then
    return nil, 'нова версія не підходить для цієї збірки SandFly'
  end
  sf.sleep(10)
  local problem = sandfly.engine:syntaxError(source)
  sf.sleep(10)
  if problem then
    return nil, 'у новій версії помилка, лишилася стара', problem
  end
  return {
    package = package,
    name = new:getName(),
    -- Вимкнені людиною дозволи лишаються вимкненими, нові надаються.
    granted = sandfly.question:grantedAfter(old, new:getPermissions()),
    added = new_permissions(sandfly, old, new:getPermissions()),
  }
end

-- Складає відповідь: рядки lines і чи краще показати їх у вікні. У рядку є text і, якщо він
-- стосується певних скриптів, items.
local function report(updated, permissions, failed)
  local lines = {}
  -- Спершу те, що потребує уваги.
  if failed[1] then
    lines[#lines + 1] = { text = 'Не оновлено', items = failed }
  end
  if updated[1] then
    lines[#lines + 1] = {
      text = 'Оновлено ' .. count(#updated, 'скрипт', 'скрипти', 'скриптів'),
      items = updated,
    }
  end
  if permissions[1] then
    lines[#lines + 1] = { text = 'Нові дозволи', items = permissions }
  end
  if not lines[1] then
    lines[1] = { text = 'Нових версій немає' }
  end
  return { lines = lines, in_window = failed[1] ~= nil or #updated > MAX_SPOKEN }
end

-- Оновлює скрипти. Повертає відповідь або nil, якщо відповідь дасть нова версія цього скрипту.
local function update_all()
  local sandfly = connect()
  local updated, permissions, failed = {}, {}, {}
  local function fail(script, reason, details)
    failed[#failed + 1] = script.name .. ' — ' .. reason
    sf.log.error(script.file .. ': ' .. reason .. (details and '. ' .. tostring(details) or ''))
  end

  local offline = false
  for i, script in ipairs(installed_scripts(sandfly)) do
    local ok, response
    if not offline then
      ok, response = pcall(sf.fetch, SOURCE .. script.file, { timeout = TIMEOUT_MS })
      if not ok then
        offline = true
        sf.log.error(tostring(response))
        if i == 1 then
          local denied = tostring(response):find('network permission', 1, true)
          return { lines = { {
            text = denied and 'Увімкніть дозвіл використовувати інтернет на сторінці скрипту Оновлювач Axygen'
              or 'Не вдалося з\'єднатися з GitHub. Перевірте інтернет',
          } } }
        end
      end
    end
    if offline then
      fail(script, 'не вдалося з\'єднатися з GitHub')
    elseif response.status == 404 and script.id ~= manifest.id then
      -- Наприклад, скрипт ще не викладено.
      sf.log.info(script.file .. ': у репозиторії немає')
    elseif not response.ok then
      fail(script, 'GitHub відповів помилкою ' .. response.status)
    else
      local prepared, new, reason, details = pcall(prepare, sandfly, script, response.body)
      if not prepared then
        fail(script, 'не вдалося прочитати файл із GitHub', new)
      elseif reason then
        fail(script, reason, details)
      elseif new then
        local before = { #updated, #permissions }
        updated[#updated + 1] = new.name
        for _, permission in ipairs(new.added) do
          permissions[#permissions + 1] = new.name .. ' — ' .. permission
        end
        local own = script.id == manifest.id
        if own then
          -- Цей запис прочитає вже нова версія, тому не змінюйте його будови.
          sf.storage.set('result', report(updated, permissions, failed))
        end
        -- nil: джерело, з якого SandFly сама оновлює скрипт, лишається тим самим.
        local done, err = pcall(function()
          sandfly.store:install(new.package, new.granted, true, nil)
        end)
        if done and own then
          return nil
        elseif done then
          sf.sleep(10)
        else
          sf.storage.remove('result')
          updated[before[1] + 1] = nil
          for n = #permissions, before[2] + 1, -1 do
            permissions[n] = nil
          end
          fail(script, 'не вдалося встановити, лишилася стара версія', err)
        end
      end
    end
  end
  return report(updated, permissions, failed)
end

local function say(lines)
  local parts = {}
  for i, line in ipairs(lines) do
    parts[i] = line.items and line.text .. ': ' .. table.concat(line.items, ', ') or line.text
  end
  sf.speak(table.concat(parts, '. '), { interrupt = true })
end

-- Відкриває вікно, де кожен скрипт в окремому рядку: між ними переходять свайпом.
local function show(lines)
  local items = {}
  for _, line in ipairs(lines) do
    items[#items + 1] = { type = line.items and 'heading' or 'label', label = line.text }
    for _, item in ipairs(line.items or {}) do
      items[#items + 1] = { type = 'label', label = item }
    end
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  window = sf.ui.dialog({ title = 'Результат оновлення', items = items })
end

local function tell(answer)
  if answer.in_window then
    local shown, err = pcall(show, answer.lines)
    if shown then
      return
    end
    -- Наприклад, користувач вимкнув дозвіл показувати вікна або саме відкрив налаштування SandFly.
    sf.log.warn('Вікно не відкрилося: ' .. tostring(err))
  end
  say(answer.lines)
end

local function run()
  running = true
  -- Вікно з попереднім результатом уже застаріло.
  if window and not window.closed then
    pcall(window.close, window)
  end
  local reminder = sf.setInterval(function() sf.speak('Ще перевіряю') end, REMIND_MS)
  local ok, answer = pcall(update_all)
  sf.clearTimer(reminder)
  running = false
  if not ok then
    sf.log.error(tostring(answer))
    answer = { lines = { {
      text = 'Не вдалося оновити скрипти. Причина в журналі скрипту Оновлювач Axygen. '
        .. 'Скрипти можна оновити на екрані Скрипти, пункт Перевірити оновлення',
    } } }
  end
  if answer then
    tell(answer)
  end
end

sf.onCommand('update', function()
  if not java then
    sf.speak('Увімкніть дозвіл запускати код Java на сторінці скрипту Оновлювач Axygen', { interrupt = true })
    return
  end
  sf.speak(running and 'Ще перевіряю' or 'Перевіряю скрипти Axygen', { interrupt = true })
  if not running then
    run()
  end
end)

-- Себе скрипт оновлює останнім. SandFly відразу завантажує нову версію, і вона каже результат.
local result = sf.storage.get('result')
if result then
  sf.storage.remove('result')
  sf.run(tell, result)
end
