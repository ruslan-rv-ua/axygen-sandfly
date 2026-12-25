-- Помічник налаштувань: відповідає на питання про налаштування SandFly за допомогою ШІ.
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
  id = 'axygen.settings-assistant',
  name = 'Помічник налаштувань',
  version = '2026.12.24.3',
  author = 'Ruslan Iskov',
  description = 'Відповідає на питання про налаштування, жести й команди SandFly за допомогою ШІ. Нічого не змінює. Потрібні власний ключ Claude або Gemini і збірка SandFly 5164 або новіша.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/settings-assistant.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- Скрипт завантажений, лише доки відкрите його вікно.
  onDemand = true,
  -- speech: говорити. dialogs: вікно з питанням і відповіддю. network: запити до Claude або Gemini.
  -- clipboard: кнопка, яка копіює питання й відповідь.
  -- java: прочитати налаштування SandFly. У sf цього немає.
  permissions = { 'speech', 'dialogs', 'network', 'clipboard', 'java' },
  settings = {
    {
      key = 'provider',
      type = 'list',
      title = 'Який ШІ відповідає',
      options = {
        { value = 'auto', label = 'Той, чий ключ введено. Якщо введено обидва, то Claude' },
        { value = 'claude', label = 'Claude' },
        { value = 'gemini', label = 'Gemini' },
      },
    },
    {
      -- У назві має бути api_key: лише такі поля SandFly не записує у файл експорту налаштувань.
      key = 'claude_api_key',
      type = 'text',
      title = 'Ключ Claude',
      summary = 'Ключ доступу (API key) з облікового запису на platform.claude.com.',
    },
    {
      key = 'claude_model',
      type = 'list',
      title = 'Модель Claude',
      options = {
        { value = 'claude-haiku-5-5', label = 'Haiku 5.5, найдешевша' },
        { value = 'claude-sonnet-5-6', label = 'Sonnet 5.6, звичайна' },
        { value = 'claude-opus-5-6', label = 'Opus 5.6, найсильніша' },
      },
      default = 'claude-sonnet-5-6',
    },
    {
      key = 'gemini_api_key',
      type = 'text',
      title = 'Ключ Gemini',
      summary = 'Ключ доступу (API key) з облікового запису на aistudio.google.com.',
    },
    {
      key = 'gemini_model',
      type = 'list',
      title = 'Модель Gemini',
      options = {
        { value = 'gemini-3.5-flash-lite', label = '3.5 Flash-Lite, найдешевша' },
        { value = 'gemini-helium', label = 'Helium, звичайна' },
        { value = 'gemini-4-carbon', label = '4 Carbon, найсильніша' },
      },
      default = 'gemini-helium',
    },
    {
      key = 'hideTexts',
      type = 'switch',
      title = 'Не надсилати мої тексти',
      summary = 'ШІ бачить перемикачі, числа, жести й вибір із готових списків. Введених вами текстів і назв ваших макросів, меню, профілів та скриптів він не бачить.',
      default = true,
    },
  },
  commands = {
    { id = 'open', title = 'Відкрити' },
  },
}

local ROOT = 'io.github.aaron_gh.sandfly.'

local INDEX_WAIT_MS = 25000
local REQUEST_WAIT_MS = 60000 -- довше чекати на відповідь SandFly не дозволяє
local ANSWER_WAIT_MS = 240000 -- на одне питання разом з усіма запитами
local REMIND_MS = 15000

local MAX_ROUNDS = 10 -- скільки разів ШІ може звернутися до налаштувань, відповідаючи на одне питання
local MAX_TOKENS = 16000
local EFFORT = 'medium'
local MAX_BODY = 1000000

local MAX_SETTINGS = 400 -- скільки налаштувань показувати ШІ за раз
local MAX_DETAILED = 40 -- до скількох із них додавати пояснення й варіанти
local MAX_COMMANDS = 80
local MAX_TEXT = 1000
local MAX_LINES = 38 -- у вікні SandFly разом до 50 частин

---------------------------------------------------------------------------------------------------
-- Дрібниці

-- Помилка з поясненням для користувача. Подробиці решти помилок потрапляють лише в журнал.
local function fail(text)
  error({ user = text }, 0)
end

local function explain(err)
  if type(err) == 'table' and err.user then
    return err.user
  end
  local text = tostring(err)
  sf.log.error(text)
  local permission = text:match('needs the (%w+) permission')
  if permission then
    return 'Скрипту бракує дозволу ' .. permission .. '. Увімкніть його в SandFly: Скрипти, Помічник налаштувань.'
  end
  if text:find("SandFly's own screens", 1, true) then
    return 'На екранах самого SandFly помічник не відкривається. Вийдіть із них і спробуйте ще раз.'
  end
  return 'Сталася помилка. Її записано в журнал скрипту.'
end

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

local function trim(text)
  return (text or ''):match('^[ \t\r\n]*(.-)[ \t\r\n]*$')
end

local function integer(value)
  return math.tointeger(tonumber(tostring(value))) or 0
end

-- Рядок із Java або nil, якщо його немає.
local function text_of(value)
  if value == nil then
    return nil
  end
  local text = trim((tostring(value):gsub('[ \t\r\n]+', ' ')))
  return text ~= '' and text or nil
end

local function shorten(text, limit)
  local length = utf8.len(text)
  if not length or length <= limit then
    return text
  end
  return text:sub(1, utf8.offset(text, limit + 1) - 1) .. '… (обрізано)'
end

-- string.lower не змінює кирилиці.
local SMALL = {}
do
  local small = {}
  for _, code in utf8.codes('абвгґдеєжзиіїйклмнопрстуфхцчшщьюяёъыэ') do
    small[#small + 1] = utf8.char(code)
  end
  local i = 0
  for _, code in utf8.codes('АБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЬЮЯЁЪЫЭ') do
    i = i + 1
    SMALL[utf8.char(code)] = small[i]
  end
end

-- Готує текст до пошуку: малі літери, однакові апострофи, без лапок.
local function simplify(text)
  text = text:gsub('[A-Z]', string.lower):gsub('[\208\210][\128-\191]', SMALL)
  text = text:gsub('’', "'"):gsub('ʼ', "'")
  for _, quote in ipairs({ '«', '»', '„', '“', '”' }) do
    text = text:gsub(quote, ' ')
  end
  return trim(text)
end

-- Початки слів: у назвах команд і в запиті закінчення різні, як у «копіювання» й «Копіювати».
local function stems(text)
  local result = {}
  for word in simplify(text):gmatch("[%w\128-\255']+") do
    local length = utf8.len(word) or 0
    if length >= 3 then
      local keep = length <= 4 and length or math.max(4, math.ceil(length * 0.6))
      result[#result + 1] = word:sub(1, utf8.offset(word, keep + 1) - 1)
    end
  end
  return result
end

---------------------------------------------------------------------------------------------------
-- Налаштування SandFly

local HIDDEN = 'приховано'
local ANDROID = 'http://schemas.android.com/apk/res/android'

-- Види налаштувань за назвами, які вони мають в описах екранів. Решта пунктів — екрани й кнопки.
local KINDS = {
  { 'GestureList', 'command' }, { 'Switch', 'switch' }, { 'CheckBox', 'switch' }, { 'MultiSelect', 'multi' },
  { 'List', 'list' }, { 'SeekBar', 'slider' }, { 'SpeechRate', 'slider' }, { 'EditText', 'text' },
}

-- Гучність телефону. ШІ бачить її як останній екран переліку. Скрипт її лише читає.
local STREAMS = {
  { 'media', 'Гучність медіа' }, { 'call', 'Гучність розмови' }, { 'ring', 'Гучність дзвінка' },
  { 'notification', 'Гучність сповіщень' }, { 'alarm', 'Гучність будильника' },
  { 'accessibility', 'Спеціальні можливості: гучність' }, { 'system', 'Гучність звуку системи' },
}
local RINGER_MODES = { normal = 'звичайний, зі звуком', vibrate = 'режим вібрації', silent = 'беззвучний режим' }

-- Ці два профілі жестів SandFly додає всім. Назви решти — тексти користувача.
local SANDFLY_PROFILES = { default_text = 'Навігація за текстом', default_objects = 'Об’єктна навігація' }

-- Частини SandFly, які читають його налаштування. Вони не для скриптів, тому в іншій версії
-- SandFly їх може не бути.
local function open_sandfly()
  if not java then
    fail('Скрипту бракує дозволу java. Увімкніть його в SandFly: Скрипти, Помічник налаштувань.')
  end
  local function wrong_build(err)
    sf.log.error(tostring(err))
    fail('Помічник не працює з цією збіркою SandFly. Йому потрібна збірка 5164 або новіша. Якщо у вас саме така, оновіть скрипт.')
  end
  local ok, sandfly = pcall(function()
    return {
      service = java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance(),
      index = java.import(ROOT .. 'screenreader.preference.search.SettingsIndex'),
      backup = java.import(ROOT .. 'screenreader.backup.SettingsBackup').INSTANCE,
      files = java.import(ROOT .. 'screenreader.backup.ItemFiles').INSTANCE,
      commands = java.import(ROOT .. 'screenreader.commands.Commands'),
    }
  end)
  if not ok then
    wrong_build(sandfly)
  end
  if not sandfly.service then
    fail('SandFly ще не готовий. Спробуйте ще раз за кілька секунд.')
  end
  -- З усього потрібного ця функція з'явилася в SandFly останньою: 23 грудня 2026 року.
  local found, err = pcall(function() return sandfly.commands:offeredValues(sandfly.service) end)
  if not found then
    wrong_build(err)
  end
  return sandfly
end

-- Просить у SandFly перелік, яким користується пошук у налаштуваннях. SandFly будує його у фоні.
local function request_index(sandfly)
  local service = sandfly.service
  local style = integer(service:getResources():getIdentifier('SandFlySettings', 'style', service:getPackageName()))
  -- Без оформлення екрана налаштувань перелік може не побудуватися.
  local context = style ~= 0 and java.new(java.import('android.view.ContextThemeWrapper'), service, style) or service
  local state = {}
  sandfly.index:buildInBackground(context, false, java.proxy('kotlin.jvm.functions.Function1', {
    -- Викликається в головному потоці, тому лише запам'ятовує результат.
    invoke = function(_, entries)
      state.entries = entries
      state.done = true
    end,
  }))
  local deadline = sf.clock() + INDEX_WAIT_MS
  while not state.done do
    if sf.clock() > deadline then
      fail('SandFly не віддав переліку налаштувань. Спробуйте ще раз.')
    end
    sf.sleep(50)
  end
  if state.entries == nil or integer(state.entries:size()) == 0 then
    fail('SandFly віддав порожній перелік налаштувань. Спробуйте ще раз.')
  end
  return state.entries
end

local function read_items(entries)
  local breathe = make_breather()
  local items = {}
  for i = 0, integer(entries:size()) - 1 do
    breathe()
    local entry = entries:get(i)
    local title = text_of(entry:getTitle())
    local class = tostring(entry:getScreen())
    -- Команди в переліку теж є, але їх дає sf.commands.list().
    if title and not class:find('%.CommandFragment$') then
      local item = {
        id = #items + 1,
        title = title,
        key = text_of(entry:getKey()),
        summary = text_of(entry:getSummary()),
        class = class,
        path = {},
      }
      local path = entry:getPath()
      for j = 0, integer(path:size()) - 1 do
        item.path[#item.path + 1] = text_of(path:get(j))
      end
      local choices = entry:getChoices()
      if choices ~= nil then
        item.labels = {}
        item.choices = {}
        for j = 0, integer(choices:size()) - 1 do
          breathe()
          local pair = choices:get(j)
          local label = text_of(pair:getSecond()) or 'без назви'
          item.labels[tostring(pair:getFirst())] = label
          item.choices[#item.choices + 1] = label
        end
      end
      items[#items + 1] = item
    end
  end
  return items
end

local function add_phone_volume(items)
  local function add(title, read)
    items[#items + 1] = { id = #items + 1, title = title, path = { 'Гучність телефону' }, read = read }
  end
  for _, stream in ipairs(STREAMS) do
    add(stream[2], function()
      local volume = sf.device.volume(stream[1])
      return volume.level .. ' із ' .. volume.max .. (volume.muted and ', звук вимкнено' or '')
    end)
  end
  add('Режим звуку', function()
    local mode = sf.device.ringerMode()
    return RINGER_MODES[mode] or mode
  end)
end

local function group_by_screen(items)
  local screens, by_path = {}, {}
  for _, item in ipairs(items) do
    local path = table.concat(item.path, ' > ')
    local screen = by_path[path]
    if not screen then
      screen = { id = #screens + 1, path = path ~= '' and path or 'головний екран налаштувань', items = {} }
      by_path[path] = screen
      screens[#screens + 1] = screen
    end
    screen.items[#screen.items + 1] = item
    item.screen = screen
  end
  return screens
end

-- Описи, з яких SandFly будує свої екрани. Лише в них видно вид пункту й типове значення.
-- Повертає { [ключ] = { kind, default, opens, unsaved } }:
--   kind — switch, list, multi, slider, text, command, screen або button;
--   opens — екран, який відкриває пункт; unsaved — SandFly не записує цього значення.
local function read_descriptions(sandfly)
  local started = sf.clock()
  local resources, package = sandfly.service:getResources(), sandfly.service:getPackageName()
  local breathe = make_breather()
  local described = {}

  -- Поле пункту. Записане прямо — завжди текст, а посилання замінюємо тим, що за ним стоїть.
  local function attribute(parser, name)
    local id = integer(parser:getAttributeResourceValue(ANDROID, name, 0))
    if id == 0 then
      return (parser:getAttributeValue(ANDROID, name))
    end
    local kind = tostring(resources:getResourceTypeName(id))
    if kind == 'bool' then
      return resources:getBoolean(id)
    elseif kind == 'integer' then
      return integer(resources:getInteger(id))
    elseif kind == 'array' then
      local list, values = {}, resources:getStringArray(id)
      for i = 1, #values do
        list[i] = tostring(values[i])
      end
      table.sort(list)
      return list
    end
    return tostring(resources:getString(id))
  end

  local function read_item(parser, skip_gestures)
    local tag = tostring(parser:getName()):match('[^.]*$')
    if skip_gestures and tag:find('^GestureList') then
      return
    end
    local key = text_of(attribute(parser, 'key'))
    -- Сам екран чи група пунктів можуть мати ту саму назву, що й пункт. Важить пункт.
    if not key or (described[key] and (tag:find('Screen$') or tag:find('Category$'))) then
      return
    end
    local about = {}
    for _, kind in ipairs(KINDS) do
      if tag:find(kind[1], 1, true) then
        about.kind = kind[2]
        break
      end
    end
    if about.kind then
      local default = attribute(parser, 'defaultValue')
      if about.kind == 'switch' and type(default) == 'string' then
        default = default == 'true'
      elseif about.kind == 'slider' then
        default = math.tointeger(tonumber(default))
      elseif type(default) == 'number' then
        default = tostring(default)
      end
      about.default = default
      about.unsaved = attribute(parser, 'persistent') == 'false'
    else
      about.opens = attribute(parser, 'fragment')
      about.kind = about.opens and 'screen' or 'button'
    end
    described[key] = about
  end

  -- Номери описів ідуть підряд. Понад тисячу жестів пропускаємо: їх дає read_gestures.
  local gestures = integer(resources:getIdentifier('gesture_preferences', 'xml', package))
  local id = integer(resources:getIdentifier('preferences', 'xml', package)) & ~0xFFFF
  local missing, broken, reason = 0, 0, nil
  while missing < 5 do
    local found, parser = pcall(function() return resources:getXml(id) end)
    missing = found and 0 or missing + 1
    local ok, err = pcall(function()
      local event = found and 0 or 1
      while event ~= 1 do -- 1 — кінець опису, 2 — початок пункту
        event = integer(parser:next())
        if event == 2 then
          breathe()
          read_item(parser, id == gestures)
        end
      end
    end)
    if not ok then
      broken, reason = broken + 1, reason or err
    end
    id = id + 1
  end
  if broken > 0 then
    sf.log.warn('Не прочитано описів екранів: ' .. broken .. '. Перша помилка: ' .. tostring(reason))
  end
  if next(described) == nil then
    error('описів екранів не знайдено', 0)
  end
  sf.log.info(string.format('Описи екранів прочитано за %d мс', math.floor(sf.clock() - started)))
  return described
end

-- Читає запис SandFly. Друге повернене значення каже, що це: saved — збережене, default — типове,
-- unknown — не змінювали, а типового скрипт не знає, closed — SandFly не дає цього прочитати.
local function read_value(world, key, default)
  local service, backup = world.sandfly.service, world.sandfly.backup
  local full_key = tostring(backup:profileKeyOf(service, key))
  local value = backup:readProfileValue(service, full_key)
  if value ~= nil then
    return value, 'saved'
  end
  if default == nil then
    default = backup:currentOrDefault(service, full_key)
  end
  if default ~= nil then
    return default, 'default'
  end
  return nil, backup:isProfileKey(service, full_key) and 'unknown' or 'closed'
end

-- Дії всіх жестів у вибраній розкладці й наборі: { [ключ жесту] = команда }.
local function read_gestures(sandfly)
  local file = json.decode(tostring(sandfly.files:exportGestureLayout(sandfly.service)))
  local layout = type(file) == 'table' and type(file.gestureProfiles) == 'table' and file.gestureProfiles[1]
  if type(layout) ~= 'table' or type(layout.gestures) ~= 'table' then
    error('У відповіді SandFly немає жестів', 0)
  end
  return layout.gestures
end

-- Свайпи двома пальцями, які SandFly віддає додаткам для прокручування: { [ключ жесту] = true }.
local function read_passed_gestures(sandfly)
  if not java.import(ROOT .. 'utils.FeatureSupport'):isMultiFingerGestureSupported() then
    return {}
  end
  local service = sandfly.service
  local prefs = java.import(ROOT .. 'utils.SharedPreferencesUtils'):getSharedPreferences(service)
  if java.import(ROOT .. 'screenreader.gesture.GestureLayout'):handlesTwoFingerSwipes(prefs) then
    return {}
  end
  local resources = service:getResources()
  local id = integer(resources:getIdentifier('pref_2finger_pass_through_shortcut_keys', 'array', service:getPackageName()))
  local passed = {}
  if id ~= 0 then
    local keys = resources:getStringArray(id)
    for i = 1, #keys do
      passed[tostring(keys[i])] = true
    end
  end
  return passed
end

-- Команди на клавішах гучності: { [ключ] = команда }. У SandFly вони записані так само, як жести.
local function read_volume_keys(world)
  local commands = {}
  for key, about in pairs(world.described) do
    if about.kind == 'command' then
      commands[key] = read_value(world, key, about.default)
    end
  end
  return commands
end

local function profile_name(world, name)
  return world.hide and 'з прихованою назвою' or '«' .. name .. '»'
end

-- Профіль жестів, який зараз діє: { name, gestures }, або false. Його команди важливіші за екран «Жести».
local function read_gesture_profile(world)
  local id = read_value(world, 'pref_gesture_profile', '')
  if id == '' then
    return false
  end
  for _, profile in ipairs(json.decode((read_value(world, 'pref_gesture_profiles', '[]')))) do
    if profile.id == id then
      local known = world.hide and SANDFLY_PROFILES[id]
      return {
        name = known and '«' .. known .. '»' or profile_name(world, profile.name or id),
        gestures = profile.gestures or {},
      }
    end
  end
  return false
end

-- Голосовий профіль, який зараз діє: { name, prefix }, або false. prefix — початок назв його записів.
local function read_voice_profile(world)
  local id = read_value(world, 'pref_voice_profile', '')
  local ids = ',' .. read_value(world, 'pref_voice_profile_ids', '') .. ','
  if id == '' or not ids:find(',' .. id .. ',', 1, true) then
    return false
  end
  local prefix = 'pref_voice_profile_' .. id .. '_'
  return { name = profile_name(world, (read_value(world, prefix .. 'name', ''))), prefix = prefix }
end

-- Команди SandFly та їхні назви. Із hide пропускає ті, які створив користувач: макроси, меню,
-- профілі. Їхні назви — це теж його тексти.
local function read_commands(sandfly, hide)
  local breathe = make_breather()
  local own = sandfly.commands:offeredValues(sandfly.service)
  local commands, titles = {}, {}
  for _, command in ipairs(sf.commands.list()) do
    breathe()
    if not hide or own:contains(command.id) then
      commands[#commands + 1] = command
      titles[command.id] = command.title
    end
  end
  return commands, titles, own
end

local function load_world(hide)
  local started = sf.clock()
  local sandfly = open_sandfly()
  local items = read_items(request_index(sandfly))
  add_phone_volume(items)
  local world = { sandfly = sandfly, hide = hide, items = items, screens = group_by_screen(items), classes = {} }
  for _, item in ipairs(items) do
    world.classes[item.class or ''] = true
  end
  sf.log.info(string.format('Прочитано екранів: %d, пунктів: %d, за %d мс', #world.screens, #items,
    math.floor(sf.clock() - started)))
  return world
end

-- Що робить жест: команда з екрана «Жести» й команда профілю жестів, якщо в ньому вона інша.
local function gesture_commands(world, key)
  local usual = world.gestures[key]
  local special = world.gesture_profile and world.gesture_profile.gestures[key]
  return usual, special ~= usual and special or nil
end

-- Жести, команди й профілі читаємо перед кожним питанням: доки вікно відкрите, їх могли змінити.
local function refresh(world)
  world.gestures = read_gestures(world.sandfly)
  world.commands, world.titles, world.own = read_commands(world.sandfly, world.hide)

  -- Без цього помічник працює, але знає менше. Про це він має сказати.
  world.troubles = {}
  local function try(trouble, read, ...)
    local ok, result = pcall(read, ...)
    if ok then
      return result
    end
    sf.log.warn(trouble .. ': ' .. tostring(result))
    world.troubles[#world.troubles + 1] = trouble .. '. Скажи про це, якщо це стосується питання.'
  end
  -- Описи екранів, на відміну від решти, не міняються.
  world.described = world.described
    or try('Не вдалося прочитати, які значення типові', read_descriptions, world.sandfly)
  local volume_keys = try('Не вдалося прочитати команд на клавішах гучності', read_volume_keys, world) or {}
  world.passed = try('Не вдалося дізнатися, чи діють свайпи двома пальцями', read_passed_gestures, world.sandfly) or {}
  world.gesture_profile = try('Не вдалося дізнатися, чи діє профіль жестів', read_gesture_profile, world)
  world.voice_profile = try('Не вдалося дізнатися, чи діє голосовий профіль', read_voice_profile, world)

  -- На які жести й клавіші гучності призначено кожну команду. Жестів, яких немає в переліку,
  -- телефон не підтримує.
  world.assigned = {}
  local function assign(command, item, note)
    if command then
      local list = world.assigned[command] or {}
      world.assigned[command] = list
      list[#list + 1] = item.screen.path .. ' > ' .. item.title .. (note or '')
    end
  end
  for _, item in ipairs(world.items) do
    local key = item.key
    if key and world.gestures[key] and not world.passed[key] then
      local usual, special = gesture_commands(world, key)
      assign(special, item, ', бо діє профіль жестів')
      assign(usual, item, special and ', але зараз не діє через профіль жестів')
    elseif key then
      assign(volume_keys[key], item)
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Значення налаштувань словами

-- Такі записи не потрапляють до ШІ ніколи.
local SECRETS = { 'api_key', 'channel_key', 'password', 'passwd', 'passphrase', 'token', 'secret', 'licen' }

local NOT_CHANGED = 'не змінювали, типове визначає сама SandFly'

-- Повзунки, які тримають своє значення під іншою назвою. full — скільки там записано, коли це 100%.
local SLIDERS = {
  pref_speech_volume_seekbar_key_int = { key = 'pref_speech_volume', full = 100, default = '100' },
  pref_speech_rate_seekbar_key_int = { key = 'pref_rate_volume', full = 1, default = '1.0' },
  pref_speech_pitch_seekbar_key_int = { key = 'pref_pitch_volume', full = 1, default = '1.0' },
  pref_soundback_volume_seekbar_int = { key = 'pref_soundback_volume', full = 100, default = '50' },
}

-- Перемикач, який лише показує стан. Записано його під іншою назвою.
local RECORDS = { pref_explore_by_touch_reflect = 'pref_explore_by_touch' }

-- Що голосовий профіль має своє. Поки він діє, ці налаштування з екрана «Мовлення» не діють.
local VOICE_FIELDS = {
  pref_tts_engine = 'engine',
  pref_tts_language = 'language',
  pref_tts_voice = 'voice',
  pref_speech_volume_seekbar_key_int = 'volume',
  pref_speech_rate_seekbar_key_int = 'rate',
  pref_speech_pitch_seekbar_key_int = 'pitch',
  pref_speech_rate_boost = 'rateboost',
  pref_speak_in_phrases = 'phrases',
  pref_google_newer_voice_model = 'googlenewermodel',
}

-- Екрани, де вибирають один варіант із кількох. Вибране SandFly записує під назвою key, а значення
-- й напис кожного варіанта дає перелік options.
local ONE_OF = {
  TypingMethodPrefFragment = {
    key = 'pref_typing_confirmation', default = '1', options = 'TypingMethodPref', value = 'getMethod',
  },
  FocusDelayPrefFragment = {
    key = 'pref_touch_focus_time_out_key', default = '150', options = 'FocusDelayPref', value = 'getDelay',
  },
  TypingFocusDelayPrefFragment = {
    key = 'pref_typing_focus_time_out_key', default = '300', options = 'TypingFocusDelayPref', value = 'getDelay',
  },
  TextFormattingAnnouncementModeFragment = {
    key = 'pref_text_formatting_announcement_mode_key', default = 'SPEECH_SOUND',
    options = 'AnouncementModePref', value = 'getModeId', resource = 'getString',
  },
  -- Типовий колір — перший у переліку.
  FocusIndicatorPrefFragment = {
    key = 'pref_border_color_key', options = 'FocusIndicatorPref', value = 'getColorId', resource = 'getColor',
  },
}

-- Час, який SandFly записує у хвилинах від півночі.
local TIMES = {
  pref_notification_quiet_start = true,
  pref_notification_quiet_end = true,
  pref_notification_summary_time = true,
  pref_notification_clock_quiet_start = true,
  pref_notification_clock_quiet_end = true,
}

local function is_secret(key)
  key = key:lower()
  for _, part in ipairs(SECRETS) do
    if key:find(part, 1, true) then
      return true
    end
  end
  return false
end

-- Де людині подивитися самій те, чого помічник не бачить.
local function where(item)
  return #item.path > 0 and 'на екрані «' .. table.concat(item.path, '», «') .. '»' or 'на головному екрані налаштувань'
end

local function number_text(value)
  return math.tointeger(value) and tostring(math.tointeger(value)) or string.format('%.6g', value)
end

local function describe_command(world, id)
  if id == 'UNASSIGNED' then
    return 'не призначено'
  end
  if world.titles[id] then
    return world.titles[id]
  end
  if world.hide and not world.own:contains(id) then
    return HIDDEN .. ', це дія, яку додав користувач: скрипт, макрос, додаток, меню чи профіль'
  end
  return text_of(world.sandfly.commands:label(world.sandfly.service, id)) or 'невідома дія'
end

local function describe_gesture(world, key)
  if world.passed[key] then
    return 'SandFly не обробляє цього жесту: ним прокручують вміст додатків'
  end
  local usual, special = gesture_commands(world, key)
  if not special then
    return describe_command(world, usual)
  end
  return describe_command(world, special) .. ', бо діє профіль жестів ' .. world.gesture_profile.name
    .. '. Без профілю: ' .. describe_command(world, usual)
end

-- Напис варіанта, який вибрано на екрані з ONE_OF, або nil, якщо записаного немає серед варіантів.
local function chosen_option(world, screen)
  local one_of = ONE_OF[screen]
  local resources = world.sandfly.service:getResources()
  local saved = read_value(world, one_of.key, one_of.default)
  local options = java.import(ROOT .. 'screenreader.preference.base.' .. screen .. '$' .. one_of.options):values()
  for i = 1, #options do
    local value = integer(options[i][one_of.value](options[i]))
    if one_of.resource then
      value = resources[one_of.resource](resources, value)
    end
    if saved == nil or tostring(value) == tostring(saved) then
      return text_of(resources:getString(integer(options[i]:getTitleId())))
    end
  end
end

local function describe_active(profile)
  if profile == nil then
    return 'Чи діє зараз якийсь профіль, дізнатися не вдалося'
  end
  return profile and 'Зараз діє профіль ' .. profile.name or 'Зараз жоден профіль не діє'
end

local function describe_link(world, class)
  local screen = class:match('[^.]*$')
  if ONE_OF[screen] then
    local chosen = chosen_option(world, screen)
    return 'це екран, на ньому вибрано ' .. (chosen and '«' .. chosen .. '»' or 'щось, чого помічник не впізнає')
  end
  local text = world.classes[class] and 'це екран' or 'це екран, його вмісту в переліку немає'
  if screen == 'GestureProfilesFragment' then
    return text .. '. ' .. describe_active(world.gesture_profile)
  elseif screen == 'VoiceProfilesFragment' then
    return text .. '. ' .. describe_active(world.voice_profile)
  end
  return text
end

local function describe_text(world, item, about, value, is_default)
  if item.labels and item.labels[value] then
    return item.labels[value]
  elseif about.kind == 'command' or world.titles[value] then
    return describe_command(world, value)
  elseif value == '' then
    return about.kind == 'list' and 'нічого окремого не вибрано' or 'порожньо'
  elseif about.kind == 'list' then
    return shorten(value, MAX_TEXT) .. ' (так записано в SandFly)'
  elseif world.hide and not is_default and not (tonumber(value) and tonumber(about.default)) then
    -- Число, на місці якого типово теж число, — не текст користувача.
    return HIDDEN
  end
  return shorten(value, MAX_TEXT)
end

local function describe_set(world, item, values)
  local shown, hidden = {}, 0
  for _, value in ipairs(values) do
    local label = item.labels and item.labels[value] or (tonumber(value) or not world.hide) and value
    if label then
      shown[#shown + 1] = label
    else
      hidden = hidden + 1
    end
  end
  table.sort(shown)
  if hidden > 0 then
    shown[#shown + 1] = #shown > 0 and 'ще ' .. hidden .. ' ' .. HIDDEN or 'вибрано ' .. hidden .. ', назви ' .. HIDDEN
  end
  return #shown > 0 and shorten(table.concat(shown, '; '), MAX_TEXT) or 'нічого не вибрано'
end

local function list_of(set)
  local values = java.new(java.import('java.util.ArrayList'), set)
  local list = {}
  for i = 0, integer(values:size()) - 1 do
    list[#list + 1] = tostring(values:get(i))
  end
  table.sort(list)
  return list
end

-- profile_key — запис голосового профілю, який треба прочитати замість запису самого пункту.
local function describe_setting(world, item, about, profile_key)
  local slider = SLIDERS[item.key]
  local default = slider and slider.default or about.default
  local key = profile_key or slider and slider.key or RECORDS[item.key] or item.key
  local value, state = read_value(world, key, default)
  if state == 'closed' or (about.unsaved and state ~= 'saved' and not slider) then
    return 'помічник цього не бачить, подивитися можна ' .. where(item)
  elseif state == 'unknown' then
    return about.kind and NOT_CHANGED or 'невідомо: це екран, кнопка або налаштування, якого ще не змінювали'
  end

  local kind, is_default, text = type(value), state == 'default' or value == default, nil
  if slider then
    is_default = is_default or tonumber(value) == tonumber(default)
    text = math.floor(tonumber(value) * 100 / slider.full + 0.5) .. '%'
  elseif kind == 'boolean' then
    text = value and 'увімкнено' or 'вимкнено'
  elseif kind == 'number' then
    text = number_text(value) .. (about.kind == 'slider' and '%' or '')
  elseif kind == 'string' then
    text = describe_text(world, item, about, value, is_default)
  else
    local list = state == 'saved' and list_of(value) or value
    is_default = is_default or default and table.concat(list, '\n') == table.concat(default, '\n')
    text = describe_set(world, item, list)
  end
  return is_default and not profile_key and text .. ', типово' or text
end

local function describe_value(world, item)
  local key = item.key
  if item.read then
    return item.read()
  elseif not key then
    local screen = item.class:match('[^.]*$')
    if not ONE_OF[screen] then
      return 'значення не має: відкриває екран або виконує дію'
    end
    return chosen_option(world, screen) == item.title and 'вибрано' or 'не вибрано'
  end

  local about = world.described and world.described[key] or {}
  -- Перемикач чи вибір зі списку секретом бути не може, хоч би що було в назві.
  if (not about.kind or about.kind == 'text' or about.kind == 'button') and is_secret(key) then
    return 'ключ доступу або пароль, помічник його не читає'
  elseif world.gestures[key] then
    return describe_gesture(world, key)
  elseif about.kind == 'screen' then
    return describe_link(world, about.opens)
  elseif TIMES[key] then
    local minutes = tonumber((read_value(world, key)))
    return minutes and string.format('%d:%02d', minutes // 60, minutes % 60) or NOT_CHANGED
  elseif about.kind == 'button' then
    return 'це кнопка. Якщо за нею щось вибирають, помічник цього не бачить'
  end

  local text = describe_setting(world, item, about)
  if world.voice_profile and VOICE_FIELDS[key] then
    return describe_setting(world, item, about, world.voice_profile.prefix .. VOICE_FIELDS[key])
      .. ', бо діє голосовий профіль ' .. world.voice_profile.name .. '. Без профілю: ' .. text
  end
  return text
end

---------------------------------------------------------------------------------------------------
-- Що ШІ може запитати в скрипту

local INSTRUCTIONS = [[
Ти помічник із налаштувань SandFly, програми зчитування з екрана для Android. Твої відповіді слухає незряча людина: їх читає вголос SandFly.

Як працювати
- Нижче є перелік екранів і пунктів налаштувань SandFly на телефоні цієї людини. У ньому лише назви з номерами, без значень.
- Поточні значення, пояснення й варіанти показує read_settings. Викликай його щоразу, коли відповідь залежить від того, як щось налаштовано. Не вгадуй.
- Команди SandFly, а також жести й клавіші гучності, на які їх призначено, шукає find_commands.
- Спирайся лише на перелік і на те, що показали read_settings і find_commands. SandFly відрізняється від TalkBack та інших програм, тому не переноси сюди знань про них. Якщо чогось немає, прямо скажи, що не знаєш.
- Останній екран переліку, «Гучність телефону», — це гучність і режим звуку самого телефону, а не налаштування SandFly. Його теж показує read_settings.
- «Типово» біля значення означає, що діє те, що встановила сама SandFly. «Так записано в SandFly» означає внутрішній запис, наприклад назву синтезатора com.google.android.tts. Якщо точно знаєш, що це, скажи звичайними словами, інакше наведи запис як є.
- Комбінацій клавіш, власних меню, макросів, словників, жестів для окремих додатків та елементів, а також екранів, вмісту яких немає в переліку, ти не бачиш. Коли питають про них, скажи про це й назви екран, де їх шукати, якщо він є в переліку.
- Коли read_settings каже, що значення не видно або його не вдалося прочитати, так і скажи й назви екран, де його подивитися. Не кажи, що людина чогось не міняла, якщо цього не сказав read_settings.
- Змінювати налаштування ти не можеш. Якщо просять щось змінити, поясни, як зробити це самому: які екрани відкрити по черзі й що там вибрати.
- Слово «приховано» означає, що людина не дозволила надсилати свої тексти. Не проси їх назвати. Якщо без них відповісти не можна, скажи, що для цього треба вимкнути «Не надсилати мої тексти» в налаштуваннях скрипту.

Як відповідати
- Мовою питання, найчастіше українською, простими словами.
- Коротко. Спершу сама відповідь, потім подробиці, якщо вони справді потрібні.
- Звичайним текстом, без розмітки: без зірочок, решіток, таблиць, емодзі.
- Перелік пиши так, щоб кожен пункт був в окремому рядку.
- Назви екранів, налаштувань, жестів і команд бери точно з переліку, у лапках «». Шлях пиши через кому: «Жести», «Жести одним пальцем».
- Не згадуй номерів, назв read_settings і find_commands та внутрішніх імен.]]

-- schema — готовий JSON: порядок полів у ньому не змінюється, тому ШІ бере повторну частину
-- запиту зі свого кешу, і вона коштує менше.
local TOOLS = {
  {
    name = 'read_settings',
    description = 'Показує поточні значення налаштувань SandFly, пояснення до них і можливі варіанти, а також гучність телефону. Викликай, коли питають, як щось налаштовано, що означає налаштування, які в нього варіанти, що робить жест або яка де гучність. За один раз запитуй усе потрібне: окремі пункти за номерами й цілі екрани за номерами екранів. Щоб побачити дії всіх жестів або знайти вільні, запитай усі екрани з жестами.',
    schema = '{"type":"object","properties":{"settings":{"type":"array","items":{"type":"integer"},"description":"Номери пунктів із переліку"},"screens":{"type":"array","items":{"type":"integer"},"description":"Номери екранів із переліку. Покаже всі пункти цих екранів"}}}',
  },
  {
    name = 'find_commands',
    description = 'Шукає команди SandFly за словами з їхніх назв і показує, на які жести й клавіші гучності призначено кожну. Викликай, коли питають, яким жестом щось зробити або чи вміє SandFly якусь дію. Якщо нічого не знайшлося, спробуй інші слова: у відповіді будуть назви категорій, і категорію можна запитати цілком.',
    schema = '{"type":"object","properties":{"query":{"type":"string","description":"Слова з назви команди тією мовою, якою написано перелік, або точна назва категорії"}},"required":["query"]}',
  },
}

local function describe_screens(screens)
  local lines = {}
  for _, screen in ipairs(screens) do
    lines[#lines + 1] = 'Екран ' .. screen.id .. ': ' .. screen.path
    for _, item in ipairs(screen.items) do
      lines[#lines + 1] = item.id .. ' ' .. item.title
    end
  end
  return table.concat(lines, '\n')
end

local function whole_numbers(list)
  local result = {}
  for _, value in ipairs(type(list) == 'table' and list or { list }) do
    result[#result + 1] = math.tointeger(tonumber(value))
  end
  return result
end

local function describe_item(world, item, detailed)
  -- Помилка в одному налаштуванні не має зіпсувати відповіді про решту.
  local ok, value = pcall(describe_value, world, item)
  if not ok then
    sf.log.error((item.key or item.title) .. ': ' .. tostring(value))
    value = 'не вдалося прочитати'
  end
  local line = item.id .. ' ' .. item.title .. ': ' .. value .. '.'
  if detailed and item.summary then
    line = line .. ' Пояснення: ' .. item.summary
  end
  if detailed and item.choices then
    line = line .. ' Варіанти: ' .. shorten(table.concat(item.choices, '; '), MAX_TEXT) .. '.'
  end
  return line
end

local HANDLERS = {}

function HANDLERS.read_settings(world, input)
  local picked, missing, count = {}, {}, 0
  local function pick(item)
    if not picked[item] then
      picked[item] = true
      count = count + 1
    end
  end
  for _, id in ipairs(whole_numbers(input.settings)) do
    if world.items[id] then
      pick(world.items[id])
    else
      missing[#missing + 1] = 'пункту ' .. id
    end
  end
  for _, id in ipairs(whole_numbers(input.screens)) do
    local screen = world.screens[id]
    if screen then
      for _, item in ipairs(screen.items) do
        pick(item)
      end
    else
      missing[#missing + 1] = 'екрана ' .. id
    end
  end
  if count == 0 and #missing == 0 then
    error({ user = 'Укажи номери пунктів у settings або номери екранів у screens.' }, 0)
  end

  local breathe = make_breather()
  local lines, shown = {}, 0
  for _, screen in ipairs(world.screens) do
    local named = false
    for _, item in ipairs(screen.items) do
      if picked[item] and shown < MAX_SETTINGS then
        breathe()
        if not named then
          named = true
          lines[#lines + 1] = 'Екран ' .. screen.id .. ': ' .. screen.path
        end
        shown = shown + 1
        lines[#lines + 1] = describe_item(world, item, count <= MAX_DETAILED)
      end
    end
  end
  if count > MAX_DETAILED then
    lines[#lines + 1] = 'Пояснення й варіанти є, лише коли запитано не більше ' .. MAX_DETAILED .. ' пунктів.'
  end
  if shown < count then
    lines[#lines + 1] = 'Показано ' .. shown .. ' із ' .. count .. '. Решту запитай окремо.'
  end
  if #missing > 0 then
    lines[#lines + 1] = 'У переліку немає: ' .. table.concat(missing, ', ') .. '.'
  end
  return table.concat(lines, '\n')
end

function HANDLERS.find_commands(world, input)
  local query = simplify(tostring(input.query or ''))
  local wanted = stems(query)
  local breathe = make_breather()
  local categories, seen, whole, found = {}, {}, {}, {}
  for order, command in ipairs(world.commands) do
    breathe()
    if not seen[command.category] then
      seen[command.category] = true
      categories[#categories + 1] = command.category
    end
    if simplify(command.category) == query then
      whole[#whole + 1] = { command = command, score = 0, order = order }
    end
    local text = simplify(command.title .. ' ' .. command.category)
    local score = 0
    for _, stem in ipairs(wanted) do
      if text:find(stem, 1, true) then
        score = score + 1
      end
    end
    if score > 0 then
      found[#found + 1] = { command = command, score = score, order = order }
    end
  end
  if #whole > 0 then
    found = whole
  end

  if #found == 0 then
    return 'Нічого не знайдено. Категорії команд: ' .. table.concat(categories, '; ') .. '.'
  end
  table.sort(found, function(a, b)
    if a.score ~= b.score then
      return a.score > b.score
    end
    return a.order < b.order
  end)
  local lines = {}
  for i = 1, math.min(#found, MAX_COMMANDS) do
    local command = found[i].command
    local places = world.assigned[command.id]
    lines[i] = command.title .. ' (' .. command.category .. '): '
      .. (places and table.concat(places, '; ') or 'ні жесту, ні клавіші гучності немає') .. '.'
  end
  if #found > MAX_COMMANDS then
    lines[#lines + 1] = 'Показано ' .. MAX_COMMANDS .. ' із ' .. #found .. '. Уточни запит.'
  end
  if world.hide then
    lines[#lines + 1] = 'Команд, які додав користувач (скрипти, макроси, власні меню, профілі), тут не видно.'
  end
  return table.concat(lines, '\n')
end

-- Виконує прохання ШІ. Помилку повертає йому словами, щоб він міг виправитися.
local function run_calls(world, calls)
  local results = {}
  for i, call in ipairs(calls) do
    local result = { id = call.id, name = call.name }
    local handler = HANDLERS[call.name]
    local ok, answer = false, { user = 'Такої дії немає.' }
    if handler then
      ok, answer = pcall(handler, world, type(call.input) == 'table' and call.input or {})
    end
    if ok then
      result.text = table.concat({ answer, table.unpack(world.troubles) }, '\n')
    else
      result.failed = true
      if type(answer) == 'table' and answer.user then
        result.text = answer.user
      else
        sf.log.error(tostring(call.name) .. ': ' .. tostring(answer))
        result.text = 'Не вдалося прочитати дані SandFly.'
      end
    end
    sf.log.info(tostring(call.name) .. ': ' .. #result.text .. ' байтів у відповідь')
    results[i] = result
  end
  return results
end

---------------------------------------------------------------------------------------------------
-- Дослівний JSON
--
-- Попередні відповіді треба повертати ШІ точно такими, якими він їх надіслав. Через json.decode
-- і json.encode їх пропускати не можна: порожній об'єкт {} стане списком [], а null зникне.
-- Тому потрібне поле вирізаємо з тексту відповіді.

local function skip_string(text, i)
  i = i + 1
  while true do
    local at = text:find('["\\]', i)
    if not at then
      error('Обірваний JSON', 0)
    end
    if text:sub(at, at) == '"' then
      return at + 1
    end
    i = at + 2
  end
end

-- Повертає місце відразу після значення, яке починається в i.
local function skip_value(text, i)
  local first = text:sub(i, i)
  if first == '"' then
    return skip_string(text, i)
  end
  if first ~= '{' and first ~= '[' then
    return text:find('[,%]} \t\r\n]', i) or #text + 1
  end
  local depth = 0
  while true do
    local at = text:find('["{}%[%]]', i)
    if not at then
      error('Обірваний JSON', 0)
    end
    local char = text:sub(at, at)
    if char == '"' then
      i = skip_string(text, at)
    else
      depth = depth + ((char == '{' or char == '[') and 1 or -1)
      i = at + 1
      if depth == 0 then
        return i
      end
    end
  end
end

-- Дослівний текст поля name найвищого рівня або nil, якщо його немає.
local function raw_field(text, name)
  local i = text:find('{', 1, true)
  if not i then
    return nil
  end
  i = i + 1
  while true do
    i = text:find('[^, \t\r\n]', i)
    if not i or text:sub(i, i) ~= '"' then
      return nil
    end
    local after = skip_string(text, i)
    local key = text:sub(i + 1, after - 2)
    local colon = text:find(':', after, true)
    local start = colon and text:find('[^ \t\r\n]', colon + 1)
    if not start then
      return nil
    end
    local finish = skip_value(text, start)
    if key == name then
      return text:sub(start, finish - 1)
    end
    i = finish
  end
end

---------------------------------------------------------------------------------------------------
-- Служби ШІ
--
-- Щоб додати ще одну, досить описати її тут і додати її ключ та моделі в settings.
--   headers(chat), body(chat): запит. chat.history — список готових шматків JSON.
--   question(text), results(list): такі шматки з питання і з відповідей скрипту на прохання ШІ.
--   read(text, data): відповідь { item, text, calls, state }. item — шматок для chat.history.
--     state: done — готово, calls — ШІ просить дані, cut — обірвано, refused — відмова.

local MODELS = {
  ['claude-haiku-5-5'] = 'Haiku 5.5',
  ['claude-sonnet-5-6'] = 'Sonnet 5.6',
  ['claude-opus-5-6'] = 'Opus 5.6',
  ['gemini-3.5-flash-lite'] = '3.5 Flash-Lite',
  ['gemini-helium'] = 'Helium',
  ['gemini-4-carbon'] = '4 Carbon',
}

-- Опис дій для ШІ. Служби різняться назвою поля зі схемою.
local function tools_json(schema_field, extra)
  local list = {}
  for i, tool in ipairs(TOOLS) do
    list[i] = '{' .. (extra or '') .. '"name":' .. json.encode(tool.name)
      .. ',"description":' .. json.encode(tool.description)
      .. ',"' .. schema_field .. '":' .. tool.schema .. '}'
  end
  return '[' .. table.concat(list, ',') .. ']'
end

local SERVICES = {}

SERVICES.claude = {
  name = 'Claude',
  key_setting = 'claude_api_key',
  model_setting = 'claude_model',
  url = 'https://api.anthropic.com/v1/messages',

  headers = function(chat)
    local headers = { ['x-api-key'] = chat.key, ['anthropic-version'] = '2026-10-21' }
    if not chat.model:find('haiku', 1, true) then
      headers['anthropic-beta'] = 'server-side-fallback-2026-07-01'
    end
    return headers
  end,

  body = function(chat)
    local fields = {
      '"model":' .. json.encode(chat.model),
      '"max_tokens":' .. MAX_TOKENS,
      '"output_config":{"effort":"' .. EFFORT .. '"}',
      -- Кеш: перелік налаштувань і попередня розмова в наступних запитах коштують значно менше.
      '"cache_control":{"type":"ephemeral"}',
      '"tools":' .. tools_json('input_schema'),
      '"system":[{"type":"text","text":' .. json.encode(chat.system) .. ',"cache_control":{"type":"ephemeral"}}]',
      '"messages":[' .. table.concat(chat.history, ',') .. ']',
    }
    if not chat.model:find('haiku', 1, true) then
      -- Якщо модель помилково відмовиться відповідати, відповість запасна. Haiku цього не вміє.
      fields[#fields + 1] = '"fallbacks":"default"'
    end
    return '{' .. table.concat(fields, ',') .. '}'
  end,

  question = function(text)
    return '{"role":"user","content":' .. json.encode(text) .. '}'
  end,

  results = function(list)
    local blocks = {}
    for i, result in ipairs(list) do
      blocks[i] = '{"type":"tool_result","tool_use_id":' .. json.encode(result.id)
        .. ',"content":' .. json.encode(result.text)
        .. (result.failed and ',"is_error":true' or '') .. '}'
    end
    return '{"role":"user","content":[' .. table.concat(blocks, ',') .. ']}'
  end,

  read = function(text, data)
    local texts, calls = {}, {}
    for _, block in ipairs(type(data.content) == 'table' and data.content or {}) do
      if block.type == 'text' then
        texts[#texts + 1] = block.text
      elseif block.type == 'tool_use' then
        calls[#calls + 1] = { id = block.id, name = block.name, input = block.input }
      end
    end
    local states = { end_turn = 'done', stop_sequence = 'done', tool_use = 'calls', refusal = 'refused',
      max_tokens = 'cut', model_context_window_exceeded = 'cut' }
    return {
      item = '{"role":"assistant","content":' .. (raw_field(text, 'content') or '[]') .. '}',
      text = table.concat(texts, '\n'),
      calls = calls,
      state = states[data.stop_reason],
      stop = data.stop_reason,
    }
  end,

  usage = function(data)
    local usage = type(data.usage) == 'table' and data.usage or {}
    return {
      new = (usage.input_tokens or 0) + (usage.cache_creation_input_tokens or 0),
      cached = usage.cache_read_input_tokens or 0,
      answer = usage.output_tokens or 0,
    }
  end,
}

SERVICES.gemini = {
  name = 'Gemini',
  key_setting = 'gemini_api_key',
  model_setting = 'gemini_model',
  url = 'https://generativelanguage.googleapis.com/v1beta/interactions',

  headers = function(chat)
    return { ['x-goog-api-key'] = chat.key }
  end,

  body = function(chat)
    return '{' .. table.concat({
      '"model":' .. json.encode(chat.model),
      -- Не зберігати розмову на серверах Google.
      '"store":false',
      '"system_instruction":' .. json.encode(chat.system),
      '"tools":' .. tools_json('parameters', '"type":"function",'),
      '"generation_config":{"thinking_level":"' .. EFFORT .. '","max_output_tokens":' .. MAX_TOKENS .. '}',
      '"input":[' .. table.concat(chat.history, ',') .. ']',
    }, ',') .. '}'
  end,

  question = function(text)
    return '{"type":"user_input","content":[{"type":"text","text":' .. json.encode(text) .. '}]}'
  end,

  results = function(list)
    local steps = {}
    for i, result in ipairs(list) do
      steps[i] = '{"type":"function_result","name":' .. json.encode(result.name)
        .. ',"call_id":' .. json.encode(result.id)
        .. ',"result":[{"type":"text","text":' .. json.encode(result.text) .. '}]'
        .. (result.failed and ',"is_error":true' or '') .. '}'
    end
    return table.concat(steps, ',')
  end,

  read = function(text, data)
    local texts, calls = {}, {}
    for _, step in ipairs(type(data.steps) == 'table' and data.steps or {}) do
      if step.type == 'model_output' then
        for _, part in ipairs(type(step.content) == 'table' and step.content or {}) do
          if part.type == 'text' then
            texts[#texts + 1] = part.text
          end
        end
      elseif step.type == 'function_call' then
        calls[#calls + 1] = { id = step.id, name = step.name, input = step.arguments }
      end
    end
    local states = { completed = 'done', requires_action = 'calls', incomplete = 'cut' }
    local state = states[data.status]
    if state == 'done' and #calls > 0 then
      state = 'calls'
    end
    -- Список кроків без зовнішніх дужок: у запиті він стає частиною спільного списку.
    local steps = trim((raw_field(text, 'steps') or '[]'):sub(2, -2))
    return {
      item = steps ~= '' and steps or nil,
      text = table.concat(texts, '\n'),
      calls = calls,
      state = state,
      stop = data.status,
    }
  end,

  usage = function(data)
    local usage = type(data.usage) == 'table' and data.usage or {}
    local cached = usage.total_cached_tokens or 0
    return {
      new = (usage.total_input_tokens or 0) - cached,
      cached = cached,
      answer = (usage.total_output_tokens or 0) + (usage.total_thought_tokens or 0),
    }
  end,
}

-- Повертає службу, ключ і модель. Якщо ключа немає, повертає nil і назву вибраної служби.
local function choose_service()
  local wanted = sf.settings.get('provider')
  local order = SERVICES[wanted] and { wanted } or { 'claude', 'gemini' }
  for _, id in ipairs(order) do
    local service = SERVICES[id]
    local key = trim(sf.settings.get(service.key_setting))
    if key:find('[^!-~]') then
      fail('Ключ ' .. service.name .. ' введено неправильно: у ньому є зайві символи. Скопіюйте його й вставте ще раз.')
    end
    if key ~= '' then
      return service, key, sf.settings.get(service.model_setting)
    end
  end
  return nil, SERVICES[wanted] and SERVICES[wanted].name
end

---------------------------------------------------------------------------------------------------
-- Розмова

-- Причини, з яких Gemini відмовляється відповідати.
local REFUSALS = { safety = true, recitation = true, language = true, prohibited_content = true, spii = true,
  blocklist = true, content_blocked = true }

local function read_error(response)
  local ok, data = pcall(json.decode, response.body)
  local err = ok and type(data) == 'table' and type(data.error) == 'table' and data.error or {}
  -- Claude уточнює причину в details, але не завжди.
  local details = type(err.details) == 'table' and err.details or {}
  return tostring(details.error_code or err.type or err.code or ''), tostring(err.message or '')
end

local function describe_error(chat, status, code, message)
  local name = chat.service.name
  if REFUSALS[code] then
    return name .. ' відмовився відповідати. Спробуйте поставити питання інакше.'
  elseif status == 401 then
    return name .. ' не прийняв ключ. Перевірте його в налаштуваннях скрипту.'
  elseif status == 402 then
    return 'На рахунку ' .. name .. ' закінчилися гроші. Поповніть його й спробуйте ще раз.'
  elseif status == 403 then
    return 'Із цим ключем ' .. name .. ' не дає доступу до моделі ' .. chat.title .. '. Виберіть іншу модель або перевірте свій обліковий запис.'
  elseif status == 404 then
    return name .. ' не має моделі ' .. chat.title .. '. Виберіть іншу в налаштуваннях скрипту.'
  elseif status == 413 then
    return 'Розмова завелика. Закрийте вікно й відкрийте помічника знову.'
  elseif code == 'quota_exceeded' then
    return 'Денний ліміт ' .. name .. ' вичерпано. Спробуйте завтра або виберіть іншу модель.'
  elseif code == 'enforced_spend_limit_reached' then
    return 'Вичерпано місячний ліміт витрат ' .. name .. '. Перевірте його на сайті platform.claude.com.'
  elseif status == 429 then
    return 'Забагато запитів до ' .. name .. ' за короткий час. Спробуйте за кілька хвилин.'
  elseif status == 503 or status == 529 then
    return name .. ' зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.'
  elseif status >= 500 then
    return 'На сервері ' .. name .. ' сталася помилка. Натисніть «Запитати» ще раз.'
  end
  return name .. ' не прийняв запиту.' .. (message ~= '' and ' Його пояснення: ' .. shorten(message, 300) or '')
end

-- Надсилає розмову. Повертає прочитану відповідь або nil, якщо вона вже не потрібна.
-- Невдалого запиту сам не повторює: каже причину, а повторювати чи ні, вирішує користувач.
local function send(chat, is_needed)
  local service = chat.service
  local headers = service.headers(chat)
  headers['Content-Type'] = 'application/json'
  headers['User-Agent'] = 'SandFly-script/1.0'
  local body = service.body(chat)
  if #body > MAX_BODY then
    fail('Розмова завелика. Закрийте вікно й відкрийте помічника знову.')
  end

  local started = sf.clock()
  local ok, response = pcall(sf.fetch, service.url,
    { method = 'POST', headers = headers, body = body, timeout = REQUEST_WAIT_MS })
  local spent = sf.clock() - started
  if not is_needed() then
    return nil
  end
  if not ok then
    if not tostring(response):find('Network error', 1, true) then
      error(response, 0)
    end
    sf.log.error(tostring(response))
    if spent >= REQUEST_WAIT_MS * 0.9 then
      fail(service.name .. ' не відповів за хвилину. Спробуйте ще раз або виберіть швидшу модель.')
    end
    fail('Немає зв\'язку з ' .. service.name .. '. Перевірте інтернет і спробуйте ще раз.')
  end

  if not response.ok then
    local code, message = read_error(response)
    sf.log.warn(string.format('%s: код %d, %s. %s', chat.model, response.status, code, shorten(message, 500)))
    fail(describe_error(chat, response.status, code, message))
  end
  local decoded, data = pcall(json.decode, response.body)
  if not decoded or type(data) ~= 'table' then
    sf.log.error('Незрозуміла відповідь: ' .. tostring(data))
    fail(service.name .. ' надіслав незрозумілу відповідь. Спробуйте ще раз.')
  end
  local usage = service.usage(data)
  sf.log.info(string.format('%s: відповідь за %.1f с. Токени: нові %d, з кешу %d, відповідь %d',
    chat.model, spent / 1000, usage.new, usage.cached, usage.answer))
  return service.read(response.body, data)
end

-- Ставить питання і повертає відповідь, або nil, якщо вона вже не потрібна.
local function converse(chat, world, question, is_needed)
  local history, name = chat.history, chat.service.name
  history[#history + 1] = chat.service.question(question)
  for _ = 1, MAX_ROUNDS do
    local reply = send(chat, is_needed)
    if not reply then
      return nil
    end
    if reply.state == 'calls' and #reply.calls > 0 then
      history[#history + 1] = reply.item
      history[#history + 1] = chat.service.results(run_calls(world, reply.calls))
    elseif reply.state == 'refused' then
      fail(name .. ' відмовився відповідати. Спробуйте поставити питання інакше.')
    elseif reply.state == 'cut' and trim(reply.text) == '' then
      fail('Відповідь виявилася задовгою. Спробуйте поставити питання простіше.')
    elseif reply.state == 'done' or reply.state == 'cut' then
      if trim(reply.text) == '' then
        fail(name .. ' нічого не відповів. Спробуйте поставити питання інакше.')
      end
      history[#history + 1] = reply.item
      return reply.text, reply.state == 'cut'
    else
      sf.log.error('Несподіваний кінець відповіді: ' .. tostring(reply.stop))
      fail(name .. ' не зміг відповісти. Спробуйте ще раз.')
    end
  end
  fail(name .. ' не знайшов відповіді. Спробуйте поставити питання простіше.')
end

-- Те саме, але невдале питання не лишається в розмові.
local function ask(chat, world, question, is_needed)
  local before = #chat.history
  local result = table.pack(pcall(converse, chat, world, question, is_needed))
  if not result[1] or not result[2] or result[3] then
    for i = #chat.history, before + 1, -1 do
      chat.history[i] = nil
    end
  end
  if not result[1] then
    error(result[2], 0)
  end
  return result[2], result[3]
end

---------------------------------------------------------------------------------------------------
-- Вікно

-- Рядки відповіді без розмітки, якщо ШІ все ж її додав.
local function to_lines(text)
  local lines = {}
  for raw in text:gmatch('[^\r\n]+') do
    local line = trim((raw:gsub('%*%*', ''):gsub('`', '')))
    line = line:gsub('^#+ +', ''):gsub('^[%*%-] +', ''):gsub('^• *', '')
    if line:find('[^%-%*_=|: ]') then
      lines[#lines + 1] = line
    end
  end
  -- Решта, якщо рядків забагато для вікна, стає одним останнім рядком.
  if #lines > MAX_LINES then
    lines[MAX_LINES] = table.concat(lines, '\n', MAX_LINES)
    for i = #lines, MAX_LINES + 1, -1 do
      lines[i] = nil
    end
  end
  return lines
end

local function show_missing_key(name)
  local items = {}
  for _, line in ipairs({
    name and 'Вибрано ' .. name .. ', але його ключ не введено.' or 'Помічникові потрібен ключ Claude або Gemini.',
    'Ключ Claude створюють на сайті platform.claude.com. Спершу там треба поповнити рахунок.',
    'Ключ Gemini створюють на сайті aistudio.google.com. Є безплатний рівень.',
    'Введіть ключ у налаштуваннях SandFly: Скрипти, Помічник налаштувань, Налаштування.',
  }) do
    items[#items + 1] = { type = 'label', label = line }
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  sf.ui.window({ title = 'Потрібен ключ', items = items })
end

local function copy(text)
  local ok, err = pcall(sf.clipboard.set, text)
  sf.speak(ok and 'Скопійовано' or explain(err), { interrupt = true })
end

local opened -- вікно, відкрите останнім

local function open_window(service, key, model)
  local form
  local title = MODELS[model] or model
  local hide = sf.settings.get('hideTexts') ~= false
  local world, chat
  local turn = 0 -- номер питання: за ним видно, що відповідь уже не потрібна
  local busy = false
  local timer
  local shown = {}

  local function stop_timer()
    if timer then
      sf.clearTimer(timer)
      timer = nil
    end
  end

  -- Поки скрипт чекає, поле й кнопка недоступні, а напис на кнопці каже чому. Вимкнене поле ще й
  -- ховає клавіатуру. Спершу поле, потім кнопка: у зворотному порядку SandFly сам читав би новий
  -- напис, і «Чекаю на відповідь» звучало б двічі.
  local function set_waiting(waiting)
    local label = waiting and 'Чекаю на відповідь від ' .. service.name .. ' ' .. title or 'Запитати'
    form:set('question', { enabled = not waiting })
    form:set('ask', { enabled = not waiting, label = label })
  end

  -- Показує відповідь або причину невдачі, ставить туди фокус і знову дає запитати.
  local function finish(show, ...)
    busy = false
    local id = show(...)
    -- Щойно показане ще не розташоване на екрані, і фокус міг би на нього не стати.
    sf.sleep(100)
    form:focus(id)
    -- Доки фокус не перейшов із кнопки, SandFly міг би прочитати її новий напис.
    sf.sleep(300)
    stop_timer()
    set_waiting(false)
  end

  local function clear_answer()
    for _, id in ipairs(shown) do
      form:remove(id)
    end
    shown = {}
  end

  -- Попередня відповідь лишається у вікні, доки не надійде ця: якщо запит не вдасться, вона не зникне.
  local function show_answer(question, text, cut)
    local lines = to_lines(text)
    if cut then
      lines[#lines + 1] = 'Відповідь обірвано: вона задовга.'
    end
    clear_answer()
    local last = 'status'
    local function add(item)
      item.id = 'answer' .. #shown + 1
      last = form:add(item, { after = last })
      shown[#shown + 1] = last
      return last
    end
    add({ type = 'label', label = 'Ви запитали: ' .. question })
    add({ type = 'heading', label = 'Відповідь' })
    local first
    for _, line in ipairs(lines) do
      local id = add({ type = 'label', label = line })
      first = first or id
    end
    add({ type = 'button', label = 'Копіювати питання й відповідь', onClick = function()
      copy('Питання: ' .. question .. '\n\nВідповідь: ' .. table.concat(lines, '\n'))
    end })
    form:set('question', { value = '' })
    return first
  end

  local function show_problem(text)
    form:set('status', { label = text, visible = true })
    return 'status'
  end

  local function remind(deadline)
    if sf.clock() > deadline then
      -- Так буває, коли SandFly зупиняє скрипт посеред роботи.
      turn = turn + 1
      chat = nil
      finish(show_problem, 'Відповідь не надійшла вчасно. Спробуйте ще раз.')
    elseif busy then
      sf.speak('Ще чекаю')
    end
  end

  local function submit()
    -- Кнопку натиснули двічі, перш ніж вона стала недоступною.
    if busy then
      sf.speak('Ще чекаю на відповідь', { interrupt = true })
      return
    end
    local question = trim(form:get('question'))
    if question == '' then
      sf.speak('Спершу напишіть питання', { interrupt = true })
      return
    end

    turn = turn + 1
    local current = turn
    local function is_needed()
      return current == turn and not form.closed
    end
    busy = true
    sf.speak('Чекаю на відповідь', { interrupt = true })
    form:set('status', { visible = false })
    set_waiting(true)
    local deadline = sf.clock() + ANSWER_WAIT_MS
    timer = sf.setInterval(remind, REMIND_MS, deadline)

    local ok, err = pcall(function()
      world = world or load_world(hide)
      refresh(world)
      if not is_needed() then
        return
      end
      chat = chat or {
        service = service,
        key = key,
        model = model,
        title = title,
        system = INSTRUCTIONS .. '\n\nПерелік екранів і пунктів\n\n' .. describe_screens(world.screens),
        history = {},
      }
      local answer, cut = ask(chat, world, question, is_needed)
      if answer then
        finish(show_answer, question, answer, cut)
      end
    end)
    if not ok and is_needed() then
      finish(show_problem, explain(err))
    end
  end

  form = sf.ui.window({
    title = 'Питання',
    items = {
      -- Назва поля в hint, а не в label: label стоїть у вікні окремим написом перед полем, і
      -- SandFly ставив би фокус на нього.
      { type = 'edit', id = 'question', hint = 'Ваше питання про SandFly', onSubmit = submit },
      { type = 'button', id = 'ask', label = 'Запитати', onClick = submit },
      { type = 'label', id = 'status', label = '', visible = false },
      { type = 'button', id = 'close', label = 'Закрити', close = true },
    },
    onClose = stop_timer,
  })
  opened = form

  -- У новому вікні SandFly сам ставить фокус, десь за пів секунди, і це буде поле. Але в його
  -- налаштуваннях це можна вимкнути. Якщо фокус уже на полі, цей виклик нічого не змінює.
  sf.sleep(1000)
  if not form.closed and not busy then
    form:focus('question')
  end
end

sf.onCommand('open', function()
  local ok, err = pcall(function()
    if opened and not opened.closed then
      opened:focus('question')
      return
    end
    local service, key, model = choose_service()
    if not service then
      show_missing_key(key)
      return
    end
    -- Відразу каже про невідповідну збірку SandFly, а не після того, як питання вже написано.
    open_sandfly()
    open_window(service, key, model)
  end)
  if not ok then
    sf.speak(explain(err), { interrupt = true })
  end
end)
