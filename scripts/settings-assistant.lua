-- Помічник налаштувань: відповідає на питання про налаштування SandFly за допомогою ШІ і змінює їх.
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
  version = '2026.12.25.3',
  author = 'Ruslan Iskov',
  description = 'Відповідає на питання про налаштування, жести й команди SandFly за допомогою ШІ. Якщо дозволити, змінює їх, а також меню й макроси: щоразу спершу питає згоди. Потрібні власний ключ Gemini, Claude або OpenRouter і збірка SandFly 5164 або новіша.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/settings-assistant.md',
  minApiVersion = 6,
  testedApiVersion = 10,
  -- Скрипт завантажений, лише доки відкрите його вікно.
  onDemand = true,
  -- speech: говорити. dialogs: вікно з питанням і відповіддю. network: запити до Gemini, Claude або OpenRouter.
  -- clipboard: кнопка, яка копіює питання й відповідь.
  -- java: прочитати і змінити налаштування SandFly. У sf цього немає.
  permissions = { 'speech', 'dialogs', 'network', 'clipboard', 'java' },
  settings = {
    {
      key = 'provider',
      type = 'list',
      title = 'Який ШІ відповідає',
      options = {
        { value = 'auto', label = 'Автоматично: Gemini, потім Claude, потім OpenRouter' },
        { value = 'gemini', label = 'Gemini' },
        { value = 'claude', label = 'Claude' },
        { value = 'openrouter', label = 'OpenRouter' },
      },
    },
    {
      key = 'useSandflyKeys',
      type = 'switch',
      title = 'Брати ключі із SandFly',
      summary = 'Якщо тут ключа немає, помічник бере той, який ви ввели в SandFly, на екрані «Сервіси ШІ». Запити помічника витрачають гроші або ліміт цього ключа.',
      default = false,
    },
    {
      -- У назві має бути api_key: лише такі поля SandFly не записує у файл експорту налаштувань.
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
      key = 'openrouter_api_key',
      type = 'text',
      title = 'Ключ OpenRouter',
      summary = 'Ключ доступу (API key) з облікового запису на openrouter.ai.',
    },
    {
      key = 'openrouter_model',
      type = 'list',
      title = 'Модель OpenRouter',
      options = {
        { value = 'google/gemini-helium', label = 'Gemini Helium, звичайна' },
        { value = 'anthropic/claude-sonnet-5.6', label = 'Claude Sonnet 5.6, сильна' },
        { value = 'anthropic/claude-opus-5.6', label = 'Claude Opus 5.6, найсильніша й найдорожча' },
        { value = 'openai/gpt-6.1-terra', label = 'GPT-6.1 Terra, швидка' },
        { value = 'anthropic/claude-haiku-5.5', label = 'Claude Haiku 5.5, дешева' },
        { value = 'mistralai/mistral-5-flash', label = 'Mistral 5 Flash, дешева' },
        { value = 'deepseek/deepseek-v4.1-flash-1214', label = 'DeepSeek V4.1 Flash, найдешевша' },
      },
      default = 'google/gemini-helium',
    },
    {
      key = 'openrouter_other_model',
      type = 'text',
      title = 'Інша модель OpenRouter',
      summary = 'Назва моделі із сайту openrouter.ai, наприклад minimax/minimax-m4. Поки поле заповнене, вибір вище не діє.',
    },
    {
      key = 'hideTexts',
      type = 'switch',
      title = 'Не надсилати мої тексти',
      summary = 'ШІ бачить перемикачі, числа, жести й вибір із готових списків. Введених вами текстів і назв ваших макросів, меню, профілів та скриптів він не бачить, тому й змінити їх не може.',
      default = true,
    },
    {
      key = 'allowChanges',
      type = 'switch',
      title = 'Дозволити зміни',
      summary = 'На ваше прохання помічник змінює налаштування, жести, меню й макроси. Перед кожною зміною він показує її і питає згоди.',
      default = false,
    },
    {
      key = 'openLastTalk',
      type = 'switch',
      title = 'Відкривати останню розмову',
      summary = 'Якщо вимкнено, помічник щоразу починає нову розмову. Попередні відкриває кнопка «Розмови».',
      default = false,
    },
  },
  commands = {
    { id = 'open', title = 'Відкрити' },
    { id = 'undo', title = 'Скасувати останню зміну' },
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
local MAX_ITEMS = 50 -- стільки частин може мати вікно SandFly
local OWN_ITEMS = 7 -- скільки з них у вікні помічника є завжди
local MAX_LINES = 36 -- на скільки рядків ділити останню відповідь
local MAX_REQUEST_LINES = 48 -- те саме у вікні, яке питає згоди
local MAX_REQUEST = 20000 -- довшого тексту у вікні SandFly не показує до кінця
local MAX_HISTORY = 10 -- скільки змін можна скасувати
local MAX_TALKS = 20 -- скільки розмов зберігати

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

local CUT = '… (обрізано)'

local function append(list, more)
  table.move(more, 1, #more, #list + 1, list)
end

local function shorten(text, limit)
  local length = utf8.len(text)
  if not length or length <= limit then
    return text
  end
  return text:sub(1, utf8.offset(text, limit + 1) - 1) .. CUT
end

-- Чи однакові значення, зокрема списки й таблиці.
local function equal(a, b)
  if a == b or type(a) ~= 'table' or type(b) ~= 'table' then
    return a == b
  end
  for key, value in pairs(a) do
    if not equal(value, b[key]) then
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

-- Значення з Java, з яким зручно працювати в Lua: набір стає впорядкованим списком, 5.0 — числом 5.
local function from_java(value)
  if type(value) == 'number' then
    return math.tointeger(value) or value
  elseif value == nil or type(value) == 'string' or type(value) == 'boolean' then
    return value
  end
  local values = java.new(java.import('java.util.ArrayList'), value)
  local list = {}
  for i = 0, integer(values:size()) - 1 do
    list[#list + 1] = tostring(values:get(i))
  end
  table.sort(list)
  return list
end

-- Повна назва запису: разом із файлом, де він лежить.
local function full_key(world, key)
  return tostring(world.sandfly.backup:profileKeyOf(world.sandfly.service, key))
end

local function read_record(sandfly, key)
  return from_java(sandfly.backup:readProfileValue(sandfly.service, key))
end

-- Читає запис SandFly. Друге повернене значення каже, що це: saved — збережене, default — типове,
-- unknown — не змінювали, а типового скрипт не знає, closed — SandFly не дає цього прочитати.
-- world.planned — ще не зроблені зміни { [повна назва] = { new } }: так запит показує, що стане.
local function read_value(world, key, default)
  local service, backup = world.sandfly.service, world.sandfly.backup
  local name = full_key(world, key)
  local planned = world.planned and world.planned[name]
  local value
  if planned then
    value = planned.new
  else
    value = read_record(world.sandfly, name)
  end
  if value ~= nil then
    return value, 'saved'
  end
  if default == nil and not planned then
    default = from_java(backup:currentOrDefault(service, name))
  end
  if default ~= nil then
    return default, 'default'
  end
  return nil, backup:isProfileKey(service, name) and 'unknown' or 'closed'
end

-- Запис, у якому SandFly тримає список: макроси, власні меню, профілі жестів.
local function read_list(world, key)
  return json.decode((read_value(world, key, '[]')))
end

local function preferences(sandfly)
  return java.import(ROOT .. 'utils.SharedPreferencesUtils'):getSharedPreferences(sandfly.service)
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
  if java.import(ROOT .. 'screenreader.gesture.GestureLayout'):handlesTwoFingerSwipes(preferences(sandfly)) then
    return {}
  end
  local service = sandfly.service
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

-- Профіль жестів, який зараз діє: { id, name, gestures }, або false. Його команди важливіші за екран «Жести».
local function read_gesture_profile(world)
  local id = read_value(world, 'pref_gesture_profile', '')
  if id == '' then
    return false
  end
  for _, profile in ipairs(read_list(world, 'pref_gesture_profiles')) do
    if profile.id == id then
      return { id = id, name = profile.name or id, gestures = profile.gestures or {} }
    end
  end
  return false
end

-- Голосовий профіль, який зараз діє: { id, name, prefix }, або false. prefix — початок назв його записів.
local function read_voice_profile(world)
  local id = read_value(world, 'pref_voice_profile', '')
  local ids = ',' .. read_value(world, 'pref_voice_profile_ids', '') .. ','
  if id == '' or not ids:find(',' .. id .. ',', 1, true) then
    return false
  end
  local prefix = 'pref_voice_profile_' .. id .. '_'
  return { id = id, name = read_value(world, prefix .. 'name', ''), prefix = prefix }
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

-- Повзунки. key — запис, де лежить значення: у більшості він має іншу назву, ніж пункт. full — скільки
-- там записано, коли це 100%. min і max — межі у відсотках. number — записано числом, а не текстом.
local SLIDERS = {
  pref_speech_volume_seekbar_key_int = { key = 'pref_speech_volume', full = 100, default = '100', min = 1, max = 100 },
  pref_speech_rate_seekbar_key_int = { key = 'pref_rate_volume', full = 1, default = '1.0', min = 10, max = 600 },
  pref_speech_pitch_seekbar_key_int = { key = 'pref_pitch_volume', full = 1, default = '1.0', min = 20, max = 200 },
  pref_soundback_volume_seekbar_int = { key = 'pref_soundback_volume', full = 100, default = '50', min = 5, max = 100 },
  pref_vibration_strength = { key = 'pref_vibration_strength', full = 100, default = 100, min = 1, max = 200, number = true },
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

local function profile_name(world, profile)
  local name = profile.name
  if world.hide then
    name = SANDFLY_PROFILES[profile.id]
  end
  return name and '«' .. name .. '»' or 'з прихованою назвою'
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
  return describe_command(world, special) .. ', бо діє профіль жестів ' .. profile_name(world, world.gesture_profile)
    .. '. Без профілю: ' .. describe_command(world, usual)
end

-- Варіанти екрана з ONE_OF: { title, value }.
local function options_of(world, screen)
  local one_of = ONE_OF[screen]
  local resources = world.sandfly.service:getResources()
  local options = java.import(ROOT .. 'screenreader.preference.base.' .. screen .. '$' .. one_of.options):values()
  local list = {}
  for i = 1, #options do
    local value = integer(options[i][one_of.value](options[i]))
    if one_of.resource then
      value = from_java(resources[one_of.resource](resources, value))
    end
    list[i] = { title = text_of(resources:getString(integer(options[i]:getTitleId()))), value = value }
  end
  return list
end

-- Напис варіанта, який вибрано на екрані з ONE_OF, або nil, якщо записаного немає серед варіантів.
local function chosen_option(world, screen)
  local saved = read_value(world, ONE_OF[screen].key, ONE_OF[screen].default)
  for _, option in ipairs(options_of(world, screen)) do
    if saved == nil or tostring(option.value) == tostring(saved) then
      return option.title
    end
  end
end

local function describe_active(world, profile)
  if profile == nil then
    return 'Чи діє зараз якийсь профіль, дізнатися не вдалося'
  end
  return profile and 'Зараз діє профіль ' .. profile_name(world, profile) or 'Зараз жоден профіль не діє'
end

local function describe_link(world, class)
  local screen = class:match('[^.]*$')
  if ONE_OF[screen] then
    local chosen = chosen_option(world, screen)
    return 'це екран, на ньому вибрано ' .. (chosen and '«' .. chosen .. '»' or 'щось, чого помічник не впізнає')
  end
  local text = world.classes[class] and 'це екран' or 'це екран, його вмісту в переліку немає'
  if screen == 'GestureProfilesFragment' then
    return text .. '. ' .. describe_active(world, world.gesture_profile)
  elseif screen == 'VoiceProfilesFragment' then
    return text .. '. ' .. describe_active(world, world.voice_profile)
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
    is_default = is_default or equal(value, default)
    text = describe_set(world, item, value)
  end
  -- У запиті на згоду «типово» лише заважало б порівнювати старе й нове.
  return is_default and not profile_key and not world.planned and text .. ', типово' or text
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
      .. ', бо діє голосовий профіль ' .. profile_name(world, world.voice_profile) .. '. Без профілю: ' .. text
  end
  return text
end

---------------------------------------------------------------------------------------------------
-- Зміна налаштувань
--
-- Хоч би що мінялося, налаштування, жест, меню чи макрос, зміна — це перелік записів SandFly
-- { key, old, new }. nil означає, що запису немає. Тому записує і скасовує все той самий код.

local UNCHECKED = 'Це значення скрипт перевірити не може.'

-- Що людина має змінити сама: екран SandFly робить при цьому більше, ніж записує значення.
local BY_HAND = {
  pref_gesture_layout = 'разом із набором міняються дії відразу всіх жестів',
  pref_gesture_set_key = 'разом із набором міняються дії відразу всіх жестів',
  pref_volume_keys_screen_off = 'SandFly має спершу отримати дозвіл Shizuku',
  pref_detailed_image_description_key = 'SandFly має спершу спитати згоди на роботу з Gemini',
}
local SCREENS_BY_HAND = {
  DeveloperPrefFragment = 'це налаштування розробника',
  FocusDelayPrefFragment = 'разом із затримкою міняється й активація дотиком',
}

local function to_java(value)
  if type(value) == 'table' then
    local set = java.new(java.import('java.util.HashSet'))
    for _, text in ipairs(value) do
      set:add(text)
    end
    return set
  elseif math.type(value) == 'integer' then
    -- Звичайне число з Lua дійшло б до SandFly дробовим, і вона його не записала б.
    return java.new(java.import('java.lang.Integer'), value)
  end
  return value
end

-- План змін. before і after — це world для людини: у них нічого не приховано, а в after видно ще й
-- заплановане.
local function new_plan(world)
  local function view(fields)
    fields.hide, fields.planned = false, {}
    return setmetatable(fields, { __index = world })
  end
  local function extended(values)
    return setmetatable({}, { __index = values })
  end
  local after = view({ gestures = extended(world.gestures), titles = extended(world.titles) })
  local profile = world.gesture_profile
  if profile then
    after.gesture_profile = { id = profile.id, name = profile.name, gestures = extended(profile.gestures) }
  end
  return { world = world, before = view({}), after = after, records = {}, changes = {}, problems = {}, seen = {} }
end

-- offered — це варіант із готового списку SandFly. Його не звіряємо: слова на місці числа, наприклад
-- «Доки SandFly не зупиниться» замість «5 хвилин», ця перевірка SandFly не пропустила б.
local function put(plan, key, value, offered)
  local sandfly = plan.world.sandfly
  if value ~= nil and not offered and not sandfly.backup:canSetProfileValue(sandfly.service, key, to_java(value)) then
    sf.log.warn('SandFly не приймає значення для ' .. key)
    fail('SandFly не приймає такого значення.')
  end
  local record = plan.after.planned[key]
  if not record then
    record = { key = key, old = read_record(sandfly, key) }
    plan.after.planned[key] = record
    plan.records[#plan.records + 1] = record
  end
  record.new = value
end

-- Зміна для запиту: { title, place, old, new, key, note }. key — запис, за яким видно, чи вона вдалася.
-- place — кінець назви. Він окремо, бо в ньому назва профілю, меню чи макросу, а це текст людини.
-- Додавати її треба до кожного put: без згоди людини нічого не записуємо.
local function add_change(plan, change)
  plan.changes[#plan.changes + 1] = change
end

-- Виконує частину плану. Помилки збирає, щоб ШІ виправив усі відразу.
local function attempt(plan, name, action, ...)
  local ok, err = pcall(action, plan, ...)
  if not ok then
    if type(err) ~= 'table' or not err.user then
      error(err, 0)
    end
    plan.problems[#plan.problems + 1] = name .. ': ' .. err.user
  end
end

-- Внутрішнє ім'я команди. Макрос і меню можна назвати за назвою, додаток — за пакетом.
local function parse_command(world, text)
  local service = world.sandfly.service
  local kind, name = text:match('^([%u_]+):(.+)$')
  if kind == 'MACRO' or kind == 'MENU' then
    local found
    for _, entry in ipairs(read_list(world, kind == 'MACRO' and 'pref_macros' or 'pref_custom_menus')) do
      if entry.id == name then
        return text
      elseif simplify(entry.name) == simplify(name) then
        if found then
          fail('назву «' .. name .. '» мають кілька макросів або меню. Який із них потрібен, скрипт не знає.')
        end
        found = kind .. ':' .. entry.id
      end
    end
    if found then
      return found
    end
  elseif kind == 'OPEN_APP' and not name:find('/', 1, true) then
    local intent = service:getPackageManager():getLaunchIntentForPackage(name)
    if not intent then
      fail('додатка ' .. name .. ' на телефоні немає.')
    end
    return 'OPEN_APP:' .. tostring(intent:getComponent():flattenToString())
  elseif text == 'UNASSIGNED' or world.titles[text] or world.sandfly.commands:label(service, text) then
    return text
  end
  fail('команди «' .. text .. '» немає. Внутрішні імена команд показує find_commands.')
end

-- Пункти, які SandFly сама має для свого меню: { command, key }. key — перемикач пункту на екрані
-- «Меню SandFly».
local function menu_rows(world)
  local service, list = world.sandfly.service, {}
  local rows = java.import(ROOT .. 'screenreader.commands.MenuCommands'):rows(service)
  for i = 0, integer(rows:size()) - 1 do
    local row = rows:get(i)
    local id = integer(row:getShowKey())
    list[i + 1] = { command = tostring(row:getValue()), key = id ~= 0 and tostring(service:getString(id)) or nil }
  end
  return list
end

-- Записане значення варіанта з такою назвою.
local function value_of(labels, name)
  local found
  for value, label in pairs(labels) do
    if simplify(label) == simplify(name) then
      if found then
        fail('варіантів із назвою «' .. name .. '» кілька. Який із них потрібен, скрипт не знає.')
      end
      found = value
    end
  end
  return found or fail('варіанта «' .. name .. '» немає. Усі варіанти показує read_settings.')
end

-- Перетворює слова ШІ на значення, яке записує SandFly. nil — повернути типове. Друге повернене
-- значення — true, якщо перевірити його скрипт не може. current — нинішнє значення.
local function parse_value(world, item, about, text, current)
  local word, kind, slider = simplify(text), about.kind, SLIDERS[item.key]
  if utf8.len(text) and utf8.len(text) > MAX_TEXT then
    fail('значення задовге, можна до ' .. MAX_TEXT .. ' знаків.')
  elseif word == 'типово' then
    return nil
  elseif kind == 'switch' then
    if word ~= 'увімкнено' and word ~= 'вимкнено' then
      fail('value має бути «увімкнено» або «вимкнено».')
    end
    return word == 'увімкнено'
  elseif slider then
    local percent = math.tointeger(tonumber((word:gsub(' *%%$', ''))))
    if not percent or percent < slider.min or percent > slider.max then
      fail('value має бути цілим числом від ' .. slider.min .. ' до ' .. slider.max .. ', у відсотках.')
    end
    return slider.number and percent or slider.full == 1 and tostring(percent / 100) or tostring(percent)
  elseif TIMES[item.key] then
    local hours, minutes = word:match('^(%d%d?):(%d%d)$')
    if not hours or tonumber(hours) > 23 or tonumber(minutes) > 59 then
      fail('value має бути часом від 0:00 до 23:59.')
    end
    return math.tointeger(hours * 60 + minutes)
  elseif kind == 'command' then
    return parse_command(world, text)
  elseif kind == 'multi' then
    local values, kept, seen = {}, {}, {}
    for _, value in ipairs(current or {}) do
      kept[value] = true
    end
    for name in (text .. ';'):gmatch('%s*(.-)%s*;') do
      local value = name ~= '' and ((kept[name] or not item.labels) and name or value_of(item.labels, name))
      if value and not seen[value] then
        seen[value] = true
        values[#values + 1] = value
      end
    end
    table.sort(values)
    return values, not item.labels
  elseif kind == 'list' and item.labels then
    return value_of(item.labels, text)
  elseif kind == 'list' or kind == 'text' then
    return text, true
  end
  fail('скрипт не знає меж цього повзунка.')
end

-- Назва запису, де SandFly тримає команду жесту у вибраній розкладці й наборі.
local function gesture_record(world, key)
  local prefs = preferences(world.sandfly)
  local set = java.import(ROOT .. 'screenreader.commands.CommandBindings'):gestureSet(world.sandfly.service, prefs)
  key = java.import(ROOT .. 'screenreader.gesture.GestureLayout'):key(prefs, key)
  return tostring(java.import(ROOT .. 'screenreader.gesture.GestureShortcutMapping'):getPrefKeyWithGestureSet(key, set))
end

-- Поки діє профіль жестів, міняти треба його: команди з екрана «Жести» тоді не діють.
local function plan_gesture(plan, item, text)
  local world, after, key = plan.world, plan.after, item.key
  local profile = after.gesture_profile
  if profile == nil then
    fail('не вдалося дізнатися, чи діє профіль жестів, тому міняти жест не можна.')
  elseif simplify(text) == 'типово' then
    fail('типової дії жесту скрипт не знає. Назви команду, яка має там бути.')
  end
  local command = parse_command(after, text)
  local usual, special = gesture_commands(after, key)
  local change = {
    title = table.concat(item.path, ', ') .. ', ' .. item.title,
    old = describe_command(plan.before, special or usual),
    new = describe_command(after, command),
  }
  if profile then
    change.place = ', у профілі жестів ' .. profile_name(after, profile)
    change.key = full_key(world, 'pref_gesture_profiles')
  else
    change.key = full_key(world, gesture_record(world, key))
  end
  if command == (special or usual) then
    return
  end
  add_change(plan, change)
  if profile then
    profile.gestures[key] = command
    local list = read_list(after, 'pref_gesture_profiles')
    for _, entry in ipairs(list) do
      if entry.id == profile.id then
        entry.gestures = entry.gestures or {}
        entry.gestures[key] = command
      end
    end
    put(plan, change.key, json.encode(list))
  else
    after.gestures[key] = command
    put(plan, change.key, command)
  end
end

-- Вибір одного варіанта з кількох: у переліку кожен із них — окремий пункт.
local function plan_option(plan, item, text)
  if simplify(text) ~= 'вибрано' then
    fail('щоб вибрати цей варіант, value має бути «вибрано».')
  end
  local screen = item.class:match('[^.]*$')
  local change = { title = table.concat(item.path, ', '), key = full_key(plan.world, ONE_OF[screen].key) }
  change.old = chosen_option(plan.before, screen) or 'щось інше'
  if change.old == item.title then
    return
  end
  for _, option in ipairs(options_of(plan.world, screen)) do
    if option.title == item.title then
      put(plan, change.key, ONE_OF[screen].resource == 'getColor' and option.value or tostring(option.value))
      change.new = chosen_option(plan.after, screen)
      return add_change(plan, change)
    end
  end
  fail('скрипт не знає такого варіанта.')
end

-- Поки діє голосовий профіль, його налаштування мовлення важливіші, тому міняти треба їх.
local function plan_setting(plan, item, about, text)
  local world, key = plan.world, item.key
  local voice = VOICE_FIELDS[key] and world.voice_profile
  if voice == nil and VOICE_FIELDS[key] then
    fail('не вдалося дізнатися, чи діє голосовий профіль, тому міняти це не можна.')
  end
  local profile_key = voice and voice.prefix .. VOICE_FIELDS[key] or nil
  local function show(view)
    return TIMES[key] and describe_value(view, item) or describe_setting(view, item, about, profile_key)
  end
  -- Те, що ШІ бачить не повністю, він замінив би неповним, і решта пропала б.
  if about.kind == 'text' or about.kind == 'multi' then
    local seen = show(world)
    if seen:find(CUT, 1, true) then
      fail('значення задовге, ти бачиш не все. Людина може змінити його сама ' .. where(item) .. '.')
    elseif world.hide and seen:find(HIDDEN, 1, true) then
      fail('це текст людини, і його приховано. Щоб ти міг його змінити, треба вимкнути «Не надсилати мої тексти» в налаштуваннях скрипту.')
    end
  end

  local record = full_key(world, profile_key or SLIDERS[key] and SLIDERS[key].key or key)
  local value, unchecked = parse_value(plan.after, item, about, text, read_record(world.sandfly, record))
  local change = {
    title = (#item.path > 0 and table.concat(item.path, ', ') .. ', ' or '') .. item.title,
    place = voice and ', у голосовому профілі ' .. profile_name(plan.after, voice) or nil,
    old = show(plan.before),
    new = show(setmetatable({ planned = { [record] = { new = value } } }, { __index = plan.after })),
    key = record,
    note = unchecked and UNCHECKED or nil,
  }
  if change.old == change.new then
    return
  end
  put(plan, record, value, about.kind == 'list' and item.labels)
  if key == 'pref_tts_engine' then
    -- Мова й голос були для старого синтезатора. Екран SandFly скидає їх так само.
    change.note = (unchecked and UNCHECKED .. ' ' or '') .. 'Разом із синтезатором скидаються мова й голос.'
    for _, other in ipairs({ 'pref_tts_language', 'pref_tts_voice' }) do
      local name = full_key(world, voice and voice.prefix .. VOICE_FIELDS[other] or other)
      if not plan.after.planned[name] then
        put(plan, name, nil)
      end
    end
  end
  add_change(plan, change)
end

-- Чому скрипт не міняє цього пункту, або nil, якщо міняє.
local function refusal(world, item, screen, about)
  local key = item.key
  local is_plain = not about.kind or about.kind == 'button' or about.kind == 'screen'
  if SCREENS_BY_HAND[screen] then
    return SCREENS_BY_HAND[screen]
  elseif not key then
    return not ONE_OF[screen] and 'це екран або кнопка' or nil
  elseif BY_HAND[key] then
    return BY_HAND[key]
  elseif world.gestures[key] then
    return world.passed[key] and 'SandFly не обробляє цього жесту: ним прокручують вміст додатків' or nil
  elseif (is_plain or about.kind == 'text') and is_secret(key) then
    return 'це ключ доступу або пароль'
  elseif is_plain and not TIMES[key] then
    return 'це екран, кнопка або пункт, якого скрипт не знає'
  elseif about.unsaved and not SLIDERS[key]
      or not world.sandfly.backup:isProfileKey(world.sandfly.service, full_key(world, key)) then
    return 'SandFly не дає скриптам його змінити'
  end
end

local function plan_item(plan, item, text)
  local world, key = plan.world, item.key
  local screen = (item.class or ''):match('[^.]*$')
  local about = key and world.described and world.described[key] or {}
  if item.read then
    fail('гучності й режиму звуку самого телефону помічник не міняє.')
  end
  local reason = refusal(world, item, screen, about)
  if reason then
    fail('скрипт цього не міняє, бо ' .. reason .. '. Людина може зробити це сама ' .. where(item) .. '.')
  end
  if screen == 'CommandMenuFragment' and about.kind == 'switch' then
    -- Ці перемикачі лише показують, що є в меню SandFly.
    for _, row in ipairs(menu_rows(world)) do
      if row.key == key then
        fail('це пункт меню SandFly, тому міняй саме меню: прочитай його через read_menus і передай у menus.')
      end
    end
  end
  -- Варіанти з одного екрана не мають ключа, а запис у них спільний.
  if plan.seen[key or screen] then
    fail('його названо двічі.')
  end
  plan.seen[key or screen] = true
  if not key then
    plan_option(plan, item, text)
  elseif world.gestures[key] then
    plan_gesture(plan, item, text)
  else
    plan_setting(plan, item, about, text)
  end
end

-- Без жестів для наступного й попереднього елемента телефоном не можна користуватися.
local function check_navigation(plan)
  local function has(view, command)
    for _, item in ipairs(plan.world.items) do
      if item.key and plan.world.gestures[item.key] and not plan.world.passed[item.key] then
        local usual, special = gesture_commands(view, item.key)
        if (special or usual) == command then
          return true
        end
      end
    end
    return false
  end
  for command, name in pairs({ NEXT = 'наступного', PREVIOUS = 'попереднього' }) do
    if has(plan.before, command) and not has(plan.after, command) then
      fail('Нічого не змінено: зник би останній жест для ' .. name
        .. ' елемента, а без нього телефоном не можна користуватися. Спершу треба призначити цю дію на інший жест.')
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Меню й макроси

local READ_AGAIN = 'номери меню застаріли, або меню ще не прочитано. Виклич read_menus і візьми номери звідти.'

local function new_id()
  return tostring(java.import(ROOT .. 'screenreader.commands.CommandMenus'):newId())
end

local function describe_node(world, node)
  if node.items then
    return world.hide and 'підменю, назву ' .. HIDDEN or 'підменю «' .. node.name .. '»'
  end
  return describe_command(world, node.command)
end

local function describe_nodes(world, nodes)
  local lines = {}
  for i, node in ipairs(nodes) do
    lines[i] = describe_node(world, node)
  end
  return lines
end

-- Меню SandFly, власні меню й усі їхні підменю: { list, nodes, custom, text }.
--   list — меню { title, place, holder, is_sandfly }, пункти лежать у holder.items;
--   nodes — пункти всіх меню за номерами: команди { command } і підменю { id, name, items };
--   custom — власні меню так, як їх записано; text — опис для ШІ.
local function read_menus(world)
  local breathe = make_breather()
  local function convert(nodes)
    local items = {}
    for i = 0, integer(nodes:size()) - 1 do
      breathe()
      local node = nodes:get(i)
      -- Значення має лише команда. У підменю його немає.
      local is_command, command = pcall(function() return node:getValue() end)
      items[i + 1] = is_command and { command = tostring(command) }
        or { id = tostring(node:getId()), name = tostring(node:getName()), items = convert(node:getChildren()) }
    end
    return items
  end

  local top = java.import(ROOT .. 'screenreader.commands.CommandMenus')
    :items(world.sandfly.service, preferences(world.sandfly), 'sandfly')
  local list = { { title = 'Меню SandFly', holder = { items = convert(top) }, is_sandfly = true } }
  local nodes, lines, custom = {}, {}, read_list(world, 'pref_custom_menus')
  if not world.hide then
    for _, menu in ipairs(custom) do
      list[#list + 1] = { title = 'Меню', place = ' «' .. menu.name .. '»', holder = menu }
    end
  end
  -- Підменю дописуємо в кінець того самого списку, тому черга дійде й до них.
  for i = 1, math.huge do
    local menu = list[i]
    if not menu then
      break
    end
    lines[#lines + 1] = 'Меню ' .. i .. ': ' .. menu.title .. (world.hide and '' or menu.place or '')
    for _, node in ipairs(menu.holder.items) do
      breathe()
      nodes[#nodes + 1] = node
      local text
      if node.items then
        list[#list + 1] = { title = 'Підменю', place = ' «' .. node.name .. '»', holder = node, is_sandfly = menu.is_sandfly }
        text = describe_node(world, node) .. '. Його пункти: меню ' .. #list
      else
        text = describe_command(world, node.command)
        if not world.hide or world.own:contains(node.command) then
          text = text .. ' = ' .. node.command
        end
      end
      lines[#lines + 1] = #nodes .. ' ' .. text
    end
  end
  return { list = list, nodes = nodes, custom = custom, text = table.concat(lines, '\n') }
end

-- Новий вміст меню зі слів ШІ: номерів пунктів, проміжків «1-12» і внутрішніх імен команд.
local function parse_nodes(plan, words)
  local menus, result, seen = plan.menus, {}, {}
  local function add(node)
    if seen[node.command or node] then
      fail(describe_node(plan.world, node) .. ': названо двічі.')
    end
    seen[node.command or node] = true
    result[#result + 1] = node
  end
  for _, word in ipairs(words) do
    local text = trim(tostring(word))
    local first, last = text:match('^(%d+)%-(%d+)$')
    first = math.tointeger(tonumber(first or text:match('^%d+$')))
    if not first then
      add({ command = parse_command(plan.after, text) })
    elseif menus.text ~= plan.world.menus_text then
      fail(READ_AGAIN)
    else
      for number = first, math.tointeger(tonumber(last)) or first do
        add(menus.nodes[number] or fail('пункту ' .. number .. ' у меню немає.'))
      end
    end
  end
  return result
end

-- given — { menu, name, items } від ШІ: menu — номер наявного меню, name — назва нового.
local function plan_menu(plan, given)
  local world, after = plan.world, plan.after
  if type(given.items) ~= 'table' then
    fail('потрібен увесь вміст меню в items.')
  end
  plan.menus = plan.menus or read_menus(world)
  local menus, menu, old = plan.menus, nil, nil
  local nodes = parse_nodes(plan, given.items)
  if given.menu then
    menu = menus.text == world.menus_text and menus.list[math.tointeger(tonumber(given.menu))] or fail(READ_AGAIN)
    if equal(nodes, menu.holder.items) then
      return
    end
    old = describe_nodes(plan.before, menu.holder.items)
  else
    local name = trim(tostring(given.name or ''))
    if name == '' then
      fail('для нового меню потрібна назва в name, а для наявного — номер у menu.')
    end
    for _, own in ipairs(menus.custom) do
      if simplify(own.name) == simplify(name) then
        fail('меню «' .. name .. '» уже є.')
      end
    end
    menu = { title = 'Меню', place = ' «' .. name .. '»', holder = { id = new_id(), name = name } }
    menus.list[#menus.list + 1] = menu
    menus.custom[#menus.custom + 1] = menu.holder
    after.titles['MENU:' .. menu.holder.id] = name
  end
  menu.holder.items = nodes
  menu.key = full_key(world, menu.is_sandfly and 'pref_sandfly_menu_tree' or 'pref_custom_menus')
  add_change(plan, { title = menu.title, place = menu.place, old = old, new = describe_nodes(after, nodes), key = menu.key })
  if not given.menu then
    -- Щоб наступні зміни могли назвати це меню.
    put(plan, menu.key, json.encode(menus.custom))
  end
end

-- Коли всі меню вже змінено: перевіряє, що кожне підменю стоїть рівно в одному місці, і додає меню
-- до плану.
local function finish_menus(plan)
  local world, menus = plan.world, plan.menus
  local places, commands = { [menus.list[1].holder] = true }, {}
  local function walk(nodes, found)
    for _, node in ipairs(nodes) do
      if node.command then
        found[node.command] = true
      elseif places[node] then
        fail(describe_node(world, node) .. ' стоїть у двох місцях.')
      else
        places[node] = true
        walk(node.items, found)
      end
    end
  end
  walk(menus.list[1].holder.items, commands)
  for _, menu in ipairs(menus.custom) do
    places[menu] = true
    walk(menu.items, {})
  end

  local own_key, sandfly_key
  for _, menu in ipairs(menus.list) do
    if menu.key and not places[menu.holder] then
      fail('ти міняєш підменю, якого вже немає в жодному меню.')
    elseif menu.is_sandfly then
      sandfly_key = sandfly_key or menu.key
    else
      own_key = own_key or menu.key
    end
  end
  if own_key then
    put(plan, own_key, json.encode(menus.custom))
  end
  if sandfly_key then
    -- Разом із меню SandFly тримає перелік відомих їй пунктів і перемикач кожного.
    local seen = {}
    for i, row in ipairs(menu_rows(world)) do
      seen[i] = row.command
      if row.key then
        put(plan, full_key(world, row.key), commands[row.command] == true)
      end
    end
    put(plan, sandfly_key, json.encode({ seen = seen, items = menus.list[1].holder.items }))
  end
end

-- Опис формату макросів, який SandFly має саме для ШІ.
local function macro_format(world)
  local file = world.sandfly.service:getAssets():open('item-files.md')
  local text = tostring(java.new(java.import('java.util.Scanner'), file, 'UTF-8'):useDelimiter('\\A'):next())
  local first = text:find('\n## Macros', 1, true)
  if not first then
    error('В описі формату SandFly немає розділу про макроси', 0)
  end
  local last = text:find('\n## ', first + 1, true)
  return trim(text:sub(first, last))
end

-- Макрос так, як його зрозуміла SandFly: таблиця й об'єкт Java.
local function understood(macro)
  local macros = java.import(ROOT .. 'screenreader.macros.Macros').INSTANCE
  local parsed = macros:macroFromJson(json.encode({ macro }))
  if parsed == nil then
    fail('SandFly не змогла його прочитати.')
  end
  return json.decode(tostring(macros:macroToJson(parsed)))[1], parsed
end

-- Перше поле, якого в kept немає, хоча в given воно є. Чого SandFly не розуміє, те вона мовчки відкидає.
local function lost_field(given, kept, name)
  for key, value in pairs(given) do
    local path = (name and name .. '.' or '') .. key
    local is_empty = value == false or value == '' or value == 0 or type(value) == 'table' and next(value) == nil
    if kept[key] == nil and not is_empty then
      return path
    elseif type(value) == 'table' and type(kept[key]) == 'table' then
      local lost = lost_field(value, kept[key], path)
      if lost then
        return lost
      end
    end
  end
end

local AUDIO = { any = 'будь-який звуковий пристрій', bluetooth = 'пристрій Bluetooth', wired = 'дротовий пристрій' }

local function describe_macro(world, macro)
  local service, macros = world.sandfly.service, java.import(ROOT .. 'screenreader.macros.Macros')
  local kept, parsed = understood(macro)
  local lines = {}
  local function audio(devices)
    return AUDIO[devices.kind] or '«' .. tostring(devices.name) .. '»'
  end
  local function condition(value)
    return tostring(macros:describe(service, value))
  end
  if kept.app then
    lines[#lines + 1] = 'Працює лише в додатку ' .. tostring(macros:appName(service, kept.app)) .. '.'
  end
  if kept.condition then
    lines[#lines + 1] = 'Працює лише за умови: ' .. condition(parsed:getCondition()) .. '.'
  end
  if kept.onConnect then
    lines[#lines + 1] = 'Запускається сам, коли під\'єднується ' .. audio(kept.onConnect) .. '.'
  end
  if kept.onDisconnect then
    lines[#lines + 1] = 'Запускається сам, коли від\'єднується ' .. audio(kept.onDisconnect) .. '.'
  end
  if kept.actions then
    lines[#lines + 1] = 'Є в меню «Дії»'
      .. (kept.actionsCondition and ' за умови: ' .. condition(parsed:getActionsCondition()) or '') .. '.'
  end
  if kept.folder then
    lines[#lines + 1] = 'Лежить у папці «' .. kept.folder .. '».'
  end
  local steps = parsed:getSteps()
  for i, step in ipairs(kept.steps) do
    -- Назви макросу чи меню, яких ще не записано, SandFly не знає, а world знає.
    lines[#lines + 1] = i .. '. ' .. (step.type == 'command' and describe_command(world, step.command)
      or tostring(macros:describe(service, steps:get(i - 1))))
  end
  return lines
end

-- macro — макрос від ШІ у форматі SandFly.
local function plan_macro(plan, macro)
  local world, after, key = plan.world, plan.after, full_key(plan.world, 'pref_macros')
  macro.name = trim(tostring(macro.name or ''))
  if macro.name == '' or type(macro.steps) ~= 'table' or #macro.steps == 0 then
    fail('потрібні назва в name і кроки в steps.')
  end
  local list, old = read_list(after, 'pref_macros'), nil
  local place = #list + 1
  for i, saved in ipairs(list) do
    if simplify(saved.name) == simplify(macro.name) then
      if old or not equal(saved, world.macros_read and world.macros_read[saved.id]) then
        fail('макрос із такою назвою вже є. ' .. (world.hide and 'Дай іншу назву.'
          or 'Щоб замінити його, спершу прочитай його через read_macros, інакше дай іншу назву.'))
      end
      place, old = i, saved
    end
  end

  macro.id = old and old.id or new_id()
  for _, step in ipairs(macro.steps) do
    if step.type == 'command' then
      step.command = parse_command(after, tostring(step.command))
    elseif step.type == 'open_app' then
      step.app = parse_command(after, 'OPEN_APP:' .. tostring(step.app):gsub('^OPEN_APP:', ''))
    end
  end
  local kept, parsed = understood(macro)
  for i, step in ipairs(macro.steps) do
    if not kept.steps[i] or kept.steps[i].type ~= step.type then
      fail('SandFly не прийняла кроку ' .. i .. ' або одного з кроків перед ним: не знає такого type, або бракує обов\'язкового поля.')
    end
  end
  local lost = lost_field(macro, kept)
  if lost then
    fail('SandFly не прийняла поля ' .. lost .. '.')
  end
  local problem = java.import(ROOT .. 'screenreader.macros.Macros'):analyze(parsed:getSteps()):getProblem()
  if problem ~= nil then
    fail('крок ' .. integer(problem:getIndex()) + 1 .. ': '
      .. tostring(world.sandfly.service:getString(integer(problem:getMessage()))) .. '.')
  end

  if old then
    kept.shortcut = old.shortcut
    kept.folder = kept.folder or kept.app == old.app and old.folder or nil
  end
  list[place] = kept
  add_change(plan, {
    title = 'Макрос',
    place = ' «' .. kept.name .. '»',
    old = old and describe_macro(plan.before, old) or nil,
    new = describe_macro(after, kept),
    key = key,
    steps = true,
  })
  put(plan, key, json.encode(list))
  after.titles['MACRO:' .. kept.id] = kept.name
end

---------------------------------------------------------------------------------------------------
-- Збережені розмови
--
-- Розмова — { id, time, turns }, а в turns по черзі { question, answer, cut }. Лише слова людини й
-- відповіді ШІ: прочитаних значень немає, тому в продовженій розмові ШІ читає їх знову, а
-- продовжити її може будь-яка служба. Найновіша розмова в списку перша.

-- У назві має бути api_key: такі записи SandFly не додає у файл експорту налаштувань.
local TALKS = 'talks_not_api_key'

local MONTHS = { 'січня', 'лютого', 'березня', 'квітня', 'травня', 'червня', 'липня', 'серпня', 'вересня',
  'жовтня', 'листопада', 'грудня' }

local function new_talk()
  return { id = os.time() .. '-' .. sf.clock(), turns = {} }
end

local function read_talks()
  local talks = sf.storage.get(TALKS)
  return type(talks) == 'table' and talks or {}
end

-- Чи є збережені розмови. Самих розмов не читає: коли їх багато, це довго.
local function has_talks()
  for _, key in ipairs(sf.storage.keys()) do
    if key == TALKS then
      return true
    end
  end
  return false
end

-- Повертає false і причину, якщо розмови не вмістилися. Тоді лишаються ті, що були.
local function write_talks(talks)
  return pcall(sf.storage.set, TALKS, #talks > 0 and talks or nil)
end

local function without_talk(talks, id)
  local rest = {}
  for _, talk in ipairs(talks) do
    if talk.id ~= id then
      rest[#rest + 1] = talk
    end
  end
  return rest
end

-- Ставить розмову першою. Найдавніші зникають, коли їх забагато або коли сховище скрипту повне.
-- Повертає false, якщо не вмістилася й вона сама.
local function save_talk(talk)
  talk.time = os.time()
  local talks = without_talk(read_talks(), talk.id)
  sf.sleep(5) -- відлік двох секунд починається знову
  table.insert(talks, 1, talk)
  for i = #talks, MAX_TALKS + 1, -1 do
    talks[i] = nil
  end
  while true do
    local ok, err = write_talks(talks)
    if ok then
      return true
    elseif #talks == 1 then
      sf.log.error('Не вдалося зберегти розмову: ' .. tostring(err))
      return false
    end
    talks[#talks] = nil
  end
end

local function talk_title(talk)
  local at = os.date('*t', talk.time)
  local year = at.year ~= os.date('*t').year and ' ' .. at.year or ''
  return string.format('%s\n%d %s%s, %d:%02d', shorten(talk.turns[1].question, 200), at.day, MONTHS[at.month], year,
    at.hour, at.min)
end

---------------------------------------------------------------------------------------------------
-- Згода, запис і скасування

local HISTORY = 'history'

local asking -- вікно, яке зараз питає згоди
local opened -- вікно з питанням, відкрите останнім
local notes = {} -- що сказати ШІ разом із наступним питанням

-- Показує, що буде зроблено, і чекає. Повертає true, лише якщо натиснуто кнопку згоди.
local function confirm(title, lines, yes, no)
  if asking then
    fail('Спершу дайте відповідь у вікні, яке вже відкрито.')
  end
  local items, agreed = {}, false
  for i = 1, math.min(#lines, MAX_REQUEST_LINES) do
    -- Що не вміщується окремими рядками, стоїть разом в останньому.
    local text = i < MAX_REQUEST_LINES and lines[i] or table.concat(lines, '\n', i)
    items[i] = { type = 'label', id = 'line' .. i, label = text }
  end
  items[#items + 1] = { type = 'button', label = yes, close = true, onClick = function() agreed = true end }
  items[#items + 1] = { type = 'button', label = no, close = true }
  local ok, err = pcall(function()
    asking = sf.ui.window({ title = title, items = items })
    -- SandFly сама ставить тут фокус, але це можна вимкнути.
    sf.sleep(1000)
    if not asking.closed then
      asking:focus('line1')
    end
    asking:wait()
  end)
  asking = nil
  if not ok then
    fail(explain(err))
  end
  return agreed
end

-- Рядки запиту про одну зміну. back — її скасовують, later — після неї там змінили щось іще.
local function change_lines(change, back, later)
  local old, new = change.old, change.new
  if back then
    old, new = new, old
  end
  local title = change.title .. (change.place or '')
  local warning = later and ' Відтоді тут змінили щось іще, і це теж зникне.' or ''
  if type(new) == 'string' then
    local now = later and '' or (back and 'зараз' or 'було') .. ' «' .. old .. '», '
    return { title .. ': ' .. now .. 'стане «' .. new .. '».' .. warning
      .. (change.note and not back and ' ' .. change.note or '') }
  end
  if not new then
    return { title .. ': видалити.' .. warning }
  end

  -- Меню або макрос: old і new — їхні пункти або кроки словами.
  local lines = {}
  if change.steps then
    lines[1] = title .. ': ' .. (not old and 'створити.' or back and 'повернути попередній.' or 'замінити той, що є.')
      .. warning .. ' Кроки:'
  elseif not old then
    lines[1] = title .. ': створити.' .. warning .. ' Пункти:'
  else
    lines[1] = title .. ': змінити.' .. warning
    for _, difference in ipairs({ { 'Додати: ', new, old }, { 'Прибрати: ', old, new } }) do
      local rest = {}
      for _, text in ipairs(difference[3]) do
        rest[text] = (rest[text] or 0) + 1
      end
      local found = {}
      for _, text in ipairs(difference[2]) do
        if (rest[text] or 0) > 0 then
          rest[text] = rest[text] - 1
        else
          found[#found + 1] = text
        end
      end
      if #found > 0 then
        lines[#lines + 1] = difference[1] .. table.concat(found, '; ') .. '.'
      end
    end
    lines[#lines + 1] = 'Новий порядок:'
  end
  append(lines, new)
  return lines
end

local function read_history()
  local history = sf.storage.get(HISTORY)
  return type(history) == 'table' and history or {}
end

-- Коли сховище скрипту повне, забуває найдавніші розмови, а коли їх немає — найдавніші зміни.
-- Повертає false, якщо не вмістилася й остання зміна.
local function save_history(history)
  while #history > MAX_HISTORY do
    table.remove(history, 1)
  end
  while true do
    local ok, err = pcall(sf.storage.set, HISTORY, history)
    if ok then
      return true
    end
    local talks = read_talks()
    if #talks > 0 then
      talks[#talks] = nil
      write_talks(talks)
    elseif #history <= 1 then
      sf.log.error('Не вдалося запам\'ятати зміну: ' .. tostring(err))
      return false
    else
      table.remove(history, 1)
    end
  end
end

local function show_undo_button()
  if opened and not opened.closed then
    local visible = #read_history() > 0
    opened:set('undo', { visible = visible })
    if not visible then
      -- Фокус був на кнопці, а вона зникла.
      opened:focus('question')
    end
  end
end

-- Записує поле field кожного запису: old або new. Повертає { [key] = true } для тих, які не змінилися.
local function write_records(sandfly, records, field)
  local values = java.new(java.import('java.util.HashMap'))
  local keys, wrong = {}, {}
  for i, record in ipairs(records) do
    values:put(record.key, to_java(record[field]))
    keys[i] = record.key
  end
  sf.log.info('Записую: ' .. table.concat(keys, ', '))
  sandfly.backup:writeProfileValues(sandfly.service, values)
  for _, record in ipairs(records) do
    wrong[record.key] = not equal(read_record(sandfly, record.key), record[field]) or nil
  end
  if next(wrong) then
    sf.log.error('SandFly не записала змін')
  end
  return wrong
end

-- Робить те, на що дано згоду. Спершу запам'ятовує старі значення: без них скасувати не вийде.
-- Повертає зміни, яких SandFly не зробила.
local function apply(sandfly, plan)
  for _, record in ipairs(plan.records) do
    if not equal(read_record(sandfly, record.key), record.old) then
      fail('Нічого не змінено: доки людина відповідала, у SandFly щось змінилося. Прочитай значення знову.')
    end
  end
  local history = read_history()
  local entry = { changes = plan.changes, records = plan.records }
  history[#history + 1] = entry
  if not save_history(history) then
    fail('Нічого не змінено: не вдалося запам\'ятати старих значень, щоб потім їх повернути.')
  end

  local wrong = write_records(sandfly, plan.records, 'new')
  local done, failed = {}, {}
  for _, change in ipairs(plan.changes) do
    local list = wrong[change.key] and failed or done
    list[#list + 1] = change
  end
  if #failed > 0 then
    -- Скасовувати треба лише те, що зроблено.
    entry.changes = done
    if #done == 0 then
      table.remove(history)
    end
    save_history(history)
  end
  return failed
end

local function undo()
  local history = read_history()
  local entry = history[#history]
  if not entry then
    sf.speak('Скасовувати нічого', { interrupt = true })
    return
  end
  local sandfly = open_sandfly()
  local touched, lines = {}, {}
  for _, record in ipairs(entry.records) do
    touched[record.key] = not equal(read_record(sandfly, record.key), record.new)
  end
  for _, change in ipairs(entry.changes) do
    append(lines, change_lines(change, true, touched[change.key]))
  end
  if not confirm('Скасувати останню зміну?', lines, 'Скасувати зміну', 'Лишити як є') then
    return
  end

  if next(write_records(sandfly, entry.records, 'old')) then
    fail('Повернути старі значення не вдалося. Подробиці в журналі скрипту.')
  end
  table.remove(history)
  save_history(history)
  notes[#notes + 1] = 'Людина скасувала останню зміну, яку ти зробив. Нинішні значення прочитай знову.'
  show_undo_button()
  sf.speak('Скасовано', { interrupt = true })
end

---------------------------------------------------------------------------------------------------
-- Що ШІ може зробити через скрипт

-- %s — NO_CHANGES або WITH_CHANGES.
local INSTRUCTIONS = [[
Ти помічник із налаштувань SandFly, програми зчитування з екрана для Android. Твої відповіді слухає незряча людина: їх читає вголос SandFly.

Як працювати
- Нижче є перелік екранів і пунктів налаштувань SandFly на телефоні цієї людини. У ньому лише назви з номерами, без значень.
- Поточні значення, пояснення й варіанти показує read_settings. Викликай його щоразу, коли відповідь залежить від того, як щось налаштовано. Не вгадуй.
- Команди SandFly, а також жести й клавіші гучності, на які їх призначено, шукає find_commands.
- Спирайся лише на перелік і на те, що показали read_settings і find_commands. SandFly відрізняється від TalkBack та інших програм, тому не переноси сюди знань про них. Якщо чогось немає, прямо скажи, що не знаєш.
- Останній екран переліку, «Гучність телефону», — це гучність і режим звуку самого телефону, а не налаштування SandFly. Його теж показує read_settings.
- «Типово» біля значення означає, що діє те, що встановила сама SandFly. «Так записано в SandFly» означає внутрішній запис, наприклад назву синтезатора com.google.android.tts. Якщо точно знаєш, що це, скажи звичайними словами, інакше наведи запис як є.
- Коли read_settings каже, що значення не видно або його не вдалося прочитати, так і скажи й назви екран, де його подивитися. Не кажи, що людина чогось не міняла, якщо цього не сказав read_settings.
%s
- Слово «приховано» означає, що людина не дозволила надсилати свої тексти. Не проси їх назвати. Якщо без них відповісти не можна, скажи, що для цього треба вимкнути «Не надсилати мої тексти» в налаштуваннях скрипту.

Як відповідати
- Мовою питання, найчастіше українською, простими словами.
- Коротко. Спершу сама відповідь, потім подробиці, якщо вони справді потрібні.
- Звичайним текстом, без розмітки: без зірочок, решіток, таблиць, емодзі.
- Перелік пиши так, щоб кожен пункт був в окремому рядку.
- Назви екранів, налаштувань, жестів і команд бери точно з переліку, у лапках «». Шлях пиши через кому: «Жести», «Жести одним пальцем».
- Не згадуй номерів, назв своїх дій на зразок read_settings та внутрішніх імен.]]

local NO_CHANGES = [[
- Комбінацій клавіш, власних меню, макросів, словників, жестів для окремих додатків та елементів, а також екранів, вмісту яких немає в переліку, ти не бачиш. Коли питають про них, скажи про це й назви екран, де їх шукати, якщо він є в переліку.
- Змінювати налаштування ти зараз не можеш. Якщо просять щось змінити, поясни, як зробити це самому: які екрани відкрити по черзі й що там вибрати. Додай, що ти зробиш це сам, якщо ввімкнути «Дозволити зміни» в налаштуваннях скрипту.]]

local WITH_CHANGES = [[
- Комбінацій клавіш, словників, жестів для окремих додатків та елементів, а також екранів, вмісту яких немає в переліку, ти не бачиш і не міняєш. Коли питають про них, скажи про це й назви екран, де їх шукати, якщо він є в переліку.
- Меню SandFly і власні меню показує read_menus, макроси і їхній формат — read_macros.
- Коли людина просить щось змінити, зроби це через change. Без прохання нічого не міняй, лише порадь.
- Перед зміною прочитай, що є зараз. Назви варіантів бери з read_settings, внутрішні імена команд — із find_commands або read_menus.
- Усе, що стосується одного прохання, передай одним викликом change. Самої згоди не питай: скрипт сам покаже людині всі зміни, спитає її і скаже тобі, що вийшло. Якщо людина відмовилася, не повторюй, а спитай, що зробити інакше.
- Після зміни коротко скажи, що тепер інакше. Якщо скрипт чогось не міняє, назви причину й поясни, як зробити це самому.
- Про новий макрос скажи, що його треба запустити й перевірити: чи знаходить він потрібні кнопки, видно лише тоді. Якщо людина не сказала, звідки його запускати, запропонуй жест або меню.
- Видаляти й перейменовувати меню та макроси ти не вмієш. Поясни, що це роблять на екранах SandFly.]]

-- schema — готовий JSON: порядок полів у ньому не змінюється, тому ШІ бере повторну частину
-- запиту зі свого кешу, і вона коштує менше. changes — лише коли зміни дозволено.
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
  {
    name = 'read_menus',
    changes = true,
    description = 'Показує, що є в меню SandFly, у власних меню людини та їхніх підменю, з номерами меню й пунктів. Викликай перед тим, як міняти меню.',
    schema = '{"type":"object","properties":{}}',
  },
  {
    name = 'read_macros',
    changes = true,
    description = 'Без names показує назви макросів людини й опис формату, яким пишуть макроси. З names показує ці макроси повністю. Викликай перед тим, як створити або змінити макрос.',
    schema = '{"type":"object","properties":{"names":{"type":"array","items":{"type":"string"},"description":"Назви макросів, які треба показати повністю"}}}',
  },
  {
    name = 'change',
    changes = true,
    description = 'Змінює налаштування, жести, меню й макроси SandFly. Скрипт показує людині всі зміни й сам питає згоди. Спершу робить макроси, потім меню, потім settings, тому меню й жест можуть називати щойно створений макрос. Команду всюди називай внутрішнім ім\'ям, наприклад «READ_FROM_TOP». Макрос — «MACRO:назва», власне меню — «MENU:назва», додаток — «OPEN_APP:пакет», нічого не робити — «UNASSIGNED».',
    schema = '{"type":"object","properties":{"settings":{"type":"array","description":"Пункти з переліку, які треба змінити","items":{"type":"object","properties":{"number":{"type":"integer","description":"Номер пункту"},"value":{"type":"string","description":"Нове значення. Перемикач: «увімкнено» або «вимкнено». Список: назва варіанта. Список, де вибирають кілька: усі потрібні назви через крапку з комою. Повзунок: відсотки, наприклад «80». Час: «22:30». Пункт, який показано як «вибрано» чи «не вибрано»: «вибрано». Жест або клавіша гучності: команда. Повернути типове, крім жестів: «типово»"}},"required":["number","value"]}},"menus":{"type":"array","description":"Меню, які треба створити або змінити. Меню, на яке посилається інше, пиши раніше за нього","items":{"type":"object","properties":{"menu":{"type":"integer","description":"Номер наявного меню з read_menus"},"name":{"type":"string","description":"Назва нового меню, якщо menu не вказано"},"items":{"type":"array","items":{"type":"string"},"description":"Увесь новий вміст по порядку: номери пунктів із read_menus, проміжки на зразок «1-12» і команди. Чого тут немає, те з меню зникне"}},"required":["items"]}},"macros":{"type":"string","description":"JSON: список макросів у форматі з read_macros, без id. Макрос із назвою, яка вже є, замінить наявний, але спершу його треба прочитати. Макрос, який запускає інший, пиши після нього"}}}',
  },
}

local function allowed_tools(changes)
  local list = {}
  for _, tool in ipairs(TOOLS) do
    if changes or not tool.changes then
      list[#list + 1] = tool
    end
  end
  return list
end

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
    lines[i] = command.title .. (world.changes and ' = ' .. command.id or '') .. ' (' .. command.category .. '): '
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

function HANDLERS.read_menus(world)
  world.menus_text = read_menus(world).text
  return world.menus_text .. (world.hide and '\nВласних меню людини тут не видно, і змінити їх не можна.' or '')
end

function HANDLERS.read_macros(world, input)
  local list = world.hide and {} or read_list(world, 'pref_macros')
  local lines = {}
  if type(input.names) == 'table' and #input.names > 0 then
    world.macros_read = world.macros_read or {}
    for _, name in ipairs(input.names) do
      local before = #lines
      for _, macro in ipairs(list) do
        if simplify(macro.name) == simplify(tostring(name)) then
          world.macros_read[macro.id] = macro
          -- id і shortcut скрипт поверне на місце сам.
          local shown = {}
          for key, value in pairs(macro) do
            shown[key] = key ~= 'id' and key ~= 'shortcut' and value or nil
          end
          lines[#lines + 1] = json.encode(shown)
        end
      end
      if #lines == before then
        lines[#lines + 1] = 'Макросу «' .. tostring(name) .. '» не видно.'
      end
    end
    return table.concat(lines, '\n')
  end
  for i, macro in ipairs(list) do
    lines[i] = macro.name
  end
  return (world.hide and 'Наявних макросів людини не видно, і змінити їх не можна.'
    or 'Макроси: ' .. (#lines > 0 and table.concat(lines, '; ') or 'немає жодного') .. '.')
    .. '\n\n' .. macro_format(world)
end

-- Список, який передав ШІ. Макроси він передає текстом JSON.
local function given_list(input, name)
  local list = input[name]
  if type(list) == 'string' then
    local ok, decoded = pcall(json.decode, list)
    list = ok and decoded
  elseif list == nil then
    list = {}
  end
  local is_list = type(list) == 'table' and (#list > 0 or next(list) == nil)
  for _, item in ipairs(is_list and list or {}) do
    is_list = is_list and type(item) == 'table'
  end
  return is_list and list or fail('Нічого не змінено: ' .. name .. ' має бути списком об\'єктів.')
end

function HANDLERS.change(world, input)
  local macros, menus, settings = given_list(input, 'macros'), given_list(input, 'menus'), given_list(input, 'settings')
  if #macros + #menus + #settings == 0 then
    fail('Нічого не змінено: передай, що змінити, у settings, menus або macros.')
  end
  refresh(world)
  local plan, breathe = new_plan(world), make_breather()
  for i, macro in ipairs(macros) do
    breathe()
    attempt(plan, 'Макрос ' .. i, plan_macro, macro)
  end
  for i, menu in ipairs(menus) do
    breathe()
    attempt(plan, 'Меню ' .. i .. ' із menus', plan_menu, menu)
  end
  if plan.menus and #plan.problems == 0 then
    attempt(plan, 'menus', finish_menus)
  end
  for _, setting in ipairs(settings) do
    breathe()
    local item = world.items[math.tointeger(tonumber(setting.number))]
    if item then
      attempt(plan, 'Пункт ' .. item.id .. ', ' .. item.title, plan_item, item, trim(tostring(setting.value)))
    else
      plan.problems[#plan.problems + 1] = 'Пункту ' .. tostring(setting.number) .. ' у переліку немає.'
    end
  end
  if #plan.problems > 0 then
    fail('Нічого не змінено. Виправ і передай усе ще раз:\n' .. table.concat(plan.problems, '\n'))
  end
  check_navigation(plan)
  if #plan.changes == 0 then
    return 'Нічого не змінено: усе вже саме так.'
  end

  local lines = {}
  for _, change in ipairs(plan.changes) do
    append(lines, change_lines(change))
  end
  if #table.concat(lines, '\n') > MAX_REQUEST then
    fail('Нічого не змінено: змін забагато для одного запиту, людина не побачила б їх усіх. Передай їх частинами.')
  end
  if not world.confirm('Зробити ці зміни?', lines, 'Змінити', 'Не змінювати') then
    return 'Людина не погодилася. Нічого не змінено.'
  end
  local failed = apply(world.sandfly, plan)
  world.changed = world.changed or #failed < #plan.changes
  -- Зміну вже зроблено, тому помилка тут не має виглядати як невдала зміна.
  local ok, err = pcall(refresh, world)
  if not ok then
    sf.log.error('Не вдалося прочитати налаштування після зміни: ' .. tostring(err))
  end
  show_undo_button()
  if #failed == 0 then
    sf.speak('Змінено')
    return 'Людина погодилася, усе змінено.'
  end
  sf.speak('Не все вдалося змінити')
  local titles = {}
  for i, change in ipairs(failed) do
    titles[i] = change.title .. (world.hide and '' or change.place or '')
  end
  return 'Людина погодилася, але SandFly не змінила цього: ' .. table.concat(titles, '; ') .. '.'
    .. (#failed < #plan.changes and ' Решту змінено.' or '')
end

-- Виконує прохання ШІ. Помилку повертає йому словами, щоб він міг виправитися.
local function run_calls(world, calls)
  local results = {}
  for i, call in ipairs(calls) do
    local result = { id = call.id, name = call.name }
    local ok, answer = false, { user = 'Такої дії немає.' }
    for _, tool in ipairs(allowed_tools(world.changes)) do
      if tool.name == call.name then
        ok, answer = pcall(HANDLERS[tool.name], world, type(call.input) == 'table' and call.input or {})
      end
    end
    if ok then
      result.text = table.concat({ answer, table.unpack(world.troubles) }, '\n')
    else
      result.failed = true
      if type(answer) == 'table' and answer.user then
        result.text = answer.user
      else
        sf.log.error(tostring(call.name) .. ': ' .. tostring(answer))
        result.text = 'Не вийшло: у скрипті або в SandFly сталася помилка.'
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
--   answer(text): такий шматок із відповіді ШІ, взятої зі збереженої розмови.
--   read(text, data): відповідь { item, text, calls, state }. item — шматок для chat.history.
--     state: done — готово, calls — ШІ просить дані, cut — обірвано, refused — відмова.
--   problem(data): помилка, яку служба надіслала замість відповіді з кодом 200. Не обов'язково.
--   sandfly_key: запис, у якому SandFly тримає ключ цієї служби. get_key: де ключ створюють.

local MODELS = {
  ['claude-haiku-5-5'] = 'Haiku 5.5',
  ['claude-sonnet-5-6'] = 'Sonnet 5.6',
  ['claude-opus-5-6'] = 'Opus 5.6',
  ['gemini-3.5-flash-lite'] = '3.5 Flash-Lite',
  ['gemini-helium'] = 'Helium',
  ['gemini-4-carbon'] = '4 Carbon',
  ['google/gemini-helium'] = 'Gemini Helium',
  ['anthropic/claude-sonnet-5.6'] = 'Claude Sonnet 5.6',
  ['anthropic/claude-opus-5.6'] = 'Claude Opus 5.6',
  ['openai/gpt-6.1-terra'] = 'GPT-6.1 Terra',
  ['anthropic/claude-haiku-5.5'] = 'Claude Haiku 5.5',
  ['mistralai/mistral-5-flash'] = 'Mistral 5 Flash',
  ['deepseek/deepseek-v4.1-flash-1214'] = 'DeepSeek V4.1 Flash',
}

-- Опис дій для ШІ. Служби різняться назвою поля зі схемою і тим, що стоїть навколо опису.
local function tools_json(chat, schema_field, before, after)
  local list = {}
  for i, tool in ipairs(allowed_tools(chat.changes)) do
    list[i] = (before or '{') .. '"name":' .. json.encode(tool.name)
      .. ',"description":' .. json.encode(tool.description)
      .. ',"' .. schema_field .. '":' .. tool.schema .. (after or '}')
  end
  return '[' .. table.concat(list, ',') .. ']'
end

local SERVICES = {}

SERVICES.claude = {
  name = 'Claude',
  key_setting = 'claude_api_key',
  sandfly_key = 'pref_ai_claude_api_key',
  get_key = 'Ключ Claude створюють на сайті platform.claude.com. Спершу там треба поповнити рахунок.',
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
      '"tools":' .. tools_json(chat, 'input_schema'),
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

  answer = function(text)
    return '{"role":"assistant","content":[{"type":"text","text":' .. json.encode(text) .. '}]}'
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
  sandfly_key = 'pref_gemini_api_key',
  get_key = 'Ключ Gemini створюють на сайті aistudio.google.com. Є безплатний рівень.',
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
      '"tools":' .. tools_json(chat, 'parameters', '{"type":"function",'),
      '"generation_config":{"thinking_level":"' .. EFFORT .. '","max_output_tokens":' .. MAX_TOKENS .. '}',
      '"input":[' .. table.concat(chat.history, ',') .. ']',
    }, ',') .. '}'
  end,

  question = function(text)
    return '{"type":"user_input","content":[{"type":"text","text":' .. json.encode(text) .. '}]}'
  end,

  answer = function(text)
    return '{"type":"model_output","content":[{"type":"text","text":' .. json.encode(text) .. '}]}'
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

-- OpenRouter передає запити моделям різних компаній. Наскільки довго думати, вирішує сама модель:
-- рівні, які вони приймають, різні.
SERVICES.openrouter = {
  name = 'OpenRouter',
  key_setting = 'openrouter_api_key',
  sandfly_key = 'pref_ai_openrouter_api_key',
  get_key = 'Ключ OpenRouter створюють на сайті openrouter.ai. Спершу там треба поповнити рахунок.',
  model_setting = 'openrouter_model',
  other_model_setting = 'openrouter_other_model',
  url = 'https://openrouter.ai/api/v1/chat/completions',

  headers = function(chat)
    return { Authorization = 'Bearer ' .. chat.key }
  end,

  body = function(chat)
    -- Claude запам'ятовує початок розмови, лише коли про це просять. Решта моделей робить це сама.
    local cache = chat.model:find('^anthropic/') and '"cache_control":{"type":"ephemeral"}' or nil
    local system = '{"role":"system","content":[{"type":"text","text":' .. json.encode(chat.system)
      .. (cache and ',' .. cache or '') .. '}]}'
    return '{' .. table.concat({
      '"model":' .. json.encode(chat.model),
      '"max_tokens":' .. MAX_TOKENS,
      '"tools":' .. tools_json(chat, 'parameters', '{"type":"function","function":{', '}}'),
      '"messages":[' .. system .. ',' .. table.concat(chat.history, ',') .. ']',
      cache,
    }, ',') .. '}'
  end,

  question = function(text)
    return '{"role":"user","content":' .. json.encode(text) .. '}'
  end,

  answer = function(text)
    return '{"role":"assistant","content":' .. json.encode(text) .. '}'
  end,

  results = function(list)
    local messages = {}
    for i, result in ipairs(list) do
      messages[i] = '{"role":"tool","tool_call_id":' .. json.encode(result.id)
        .. ',"content":' .. json.encode((result.failed and 'Помилка. ' or '') .. result.text) .. '}'
    end
    return table.concat(messages, ',')
  end,

  problem = function(data)
    local choice = type(data.choices) == 'table' and data.choices[1] or {}
    local err = data.error or choice.error
    return type(err) == 'table' and err or nil
  end,

  read = function(text, data)
    local choice = type(data.choices) == 'table' and data.choices[1] or {}
    local message = type(choice.message) == 'table' and choice.message or {}
    local calls = {}
    for i, call in ipairs(type(message.tool_calls) == 'table' and message.tool_calls or {}) do
      local action = type(call['function']) == 'table' and call['function'] or {}
      -- Аргументи тут — текст із JSON. Незрозумілі стають порожніми, і ШІ дізнається, чого бракує.
      local ok, input = pcall(json.decode, action.arguments)
      calls[i] = { id = call.id, name = action.name, input = ok and input or nil }
    end
    local states = { stop = 'done', tool_calls = 'calls', length = 'cut', content_filter = 'refused' }
    local state = states[choice.finish_reason]
    if state == 'done' and #calls > 0 then
      state = 'calls'
    end
    return {
      item = raw_field(raw_field(text, 'choices') or '', 'message'),
      text = type(message.content) == 'string' and message.content or '',
      calls = calls,
      state = state,
      stop = choice.finish_reason,
    }
  end,

  usage = function(data)
    local usage = type(data.usage) == 'table' and data.usage or {}
    local details = type(usage.prompt_tokens_details) == 'table' and usage.prompt_tokens_details or {}
    local cached = details.cached_tokens or 0
    return {
      new = (usage.prompt_tokens or 0) - cached,
      cached = cached,
      answer = usage.completion_tokens or 0,
    }
  end,
}

local ORDER = { 'gemini', 'claude', 'openrouter' } -- кого брати, коли ключів кілька

local function own_key(service)
  local key = trim(sf.settings.get(service.key_setting))
  if key:find('[^!-~]') then
    fail('Ключ ' .. service.name .. ' введено неправильно: у ньому є зайві символи. Скопіюйте його й вставте ще раз.')
  end
  return key
end

-- Повертає функцію, яка дає ключ служби з екрана SandFly «Сервіси ШІ».
local function sandfly_keys()
  local prefs = preferences(open_sandfly())
  return function(service)
    local ok, key = pcall(function() return prefs:getString(service.sandfly_key, '') end)
    if not ok then
      sf.log.error(tostring(key))
      fail('Не вдалося прочитати ключ із SandFly. Введіть його в налаштуваннях помічника.')
    end
    -- SandFly теж відкидає пробіли й невидимі знаки, які потрапляють у ключ під час копіювання.
    return (tostring(key or ''):gsub('[^!-~]', ''))
  end
end

local function chosen_model(service)
  local other = service.other_model_setting and trim(sf.settings.get(service.other_model_setting)) or ''
  -- Замість назви могли вставити адресу сторінки моделі.
  other = other:gsub('^https?://openrouter%.ai/', '')
  return other ~= '' and other or sf.settings.get(service.model_setting)
end

-- Повертає { service, key, model, from_sandfly } або nil, якщо ключа немає. Друге значення —
-- служба, яку вибрала людина. Ключі, введені в самому скрипті, головніші за ключі із SandFly.
local function choose_service()
  local wanted = sf.settings.get('provider')
  local order = SERVICES[wanted] and { wanted } or ORDER
  local function first(get_key, from_sandfly)
    for _, id in ipairs(order) do
      local service = SERVICES[id]
      local key = get_key(service)
      if key ~= '' then
        return { service = service, key = key, model = chosen_model(service), from_sandfly = from_sandfly }
      end
    end
  end
  local found = first(own_key, false)
  if not found and sf.settings.get('useSandflyKeys') == true then
    found = first(sandfly_keys(), true)
  end
  return found, SERVICES[wanted]
end

---------------------------------------------------------------------------------------------------
-- Розмова

-- Причини, з яких Gemini відмовляється відповідати.
local REFUSALS = { safety = true, recitation = true, language = true, prohibited_content = true, spii = true,
  blocklist = true, content_blocked = true }

local function read_error(err)
  -- Claude уточнює причину в details, але не завжди.
  local details = type(err.details) == 'table' and err.details or {}
  return tostring(details.error_code or err.type or err.code or ''), tostring(err.message or '')
end

local function error_in(body)
  local ok, data = pcall(json.decode, body)
  return ok and type(data) == 'table' and type(data.error) == 'table' and data.error or {}
end

local function describe_error(chat, status, code, message)
  local name = chat.service.name
  if status == 404 and message:find('tool use', 1, true) then
    return 'Модель ' .. chat.title .. ' не вміє користуватися діями помічника. Виберіть іншу в налаштуваннях скрипту.'
  elseif status == 400 and message:find('valid model ID', 1, true) then
    status = 404
  end
  if REFUSALS[code] then
    return name .. ' відмовився відповідати. Спробуйте поставити питання інакше.'
  elseif status == 401 then
    return name .. ' не прийняв ключ. ' .. (chat.from_sandfly
      and 'Перевірте його в SandFly, на екрані «Сервіси ШІ», і відкрийте помічника знову.'
      or 'Перевірте його в налаштуваннях скрипту.')
  elseif status == 402 then
    return 'На рахунку ' .. name .. ' закінчилися гроші. Поповніть його й спробуйте ще раз.'
  elseif status == 403 then
    return 'Із цим ключем ' .. name .. ' не дає доступу до моделі ' .. chat.title .. '. Виберіть іншу модель або перевірте свій обліковий запис.'
  elseif status == 404 then
    return name .. ' не має моделі ' .. chat.title .. '. Виберіть іншу в налаштуваннях скрипту.'
  elseif status == 408 then
    return name .. ' не дочекався відповіді моделі ' .. chat.title .. '. Спробуйте ще раз або виберіть швидшу модель.'
  elseif status == 413 then
    return 'Розмова завелика. Виберіть «Нова розмова» і поставте питання ще раз.'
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
    fail('Розмова завелика. Виберіть «Нова розмова» і поставте питання ще раз.')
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

  local function refuse(status, err)
    local code, message = read_error(err)
    sf.log.warn(string.format('%s: код %d, %s. %s', chat.model, status, code, shorten(message, 500)))
    fail(describe_error(chat, status, code, message))
  end
  if not response.ok then
    refuse(response.status, error_in(response.body))
  end
  local decoded, data = pcall(json.decode, response.body)
  if not decoded or type(data) ~= 'table' then
    sf.log.error('Незрозуміла відповідь: ' .. tostring(data))
    fail(service.name .. ' надіслав незрозумілу відповідь. Спробуйте ще раз.')
  end
  local err = service.problem and service.problem(data)
  if err then
    refuse(integer(err.code), err)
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

-- Що сказати ШІ, коли людина продовжує збережену розмову.
local RESUMED = 'Це продовження збереженої розмови. Від неї лишилися тільки питання людини й твої відповіді. Відтоді налаштування могли змінитися, а твої зміни могли скасувати, тому не спирайся на значення з попередніх відповідей, а прочитай їх знову.'

-- Шматки для chat.history зі збереженої розмови. Обірваної відповіді ШІ не пам'ятає і в незакритій.
local function remembered(service, turns)
  local history = {}
  for _, turn in ipairs(turns) do
    if not turn.cut then
      history[#history + 1] = service.question(turn.question)
      history[#history + 1] = service.answer(turn.answer)
    end
  end
  return history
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

local function show_missing_key(wanted)
  local with_sandfly = sf.settings.get('useSandflyKeys') == true
  local lines = { (wanted and 'Немає ключа до ' .. wanted.name or 'Немає ключа до ШІ')
    .. (with_sandfly and ': ні в помічнику, ні в SandFly.' or '.') }
  for _, id in ipairs(ORDER) do
    if not wanted or wanted == SERVICES[id] then
      lines[#lines + 1] = SERVICES[id].get_key
    end
  end
  lines[#lines + 1] = 'Введіть ключ у налаштуваннях SandFly: Скрипти, Помічник налаштувань, Налаштування.'
  lines[#lines + 1] = with_sandfly and 'Або введіть його в SandFly, на екрані «Сервіси ШІ».'
    or 'Якщо ключ уже введено в SandFly, на екрані «Сервіси ШІ», увімкніть у налаштуваннях помічника «Брати ключі із SandFly».'
  local items = {}
  for i, line in ipairs(lines) do
    items[i] = { type = 'label', label = line }
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  sf.ui.window({ title = 'Потрібен ключ', items = items })
end

local function copy(text)
  local ok, err = pcall(sf.clipboard.set, text)
  sf.speak(ok and 'Скопійовано' or explain(err), { interrupt = true })
end

local function run_undo()
  local ok, err = pcall(undo)
  if not ok then
    sf.speak(explain(err), { interrupt = true })
  end
end

-- Вікна, які відкриваються поверх вікна помічника

local over, over_first -- останнє з них і те, на що в ньому стає фокус

local function open_over(form, first)
  over, over_first = sf.ui.window(form), first
  local opened_now = over
  -- SandFly сама ставить тут фокус, але це можна вимкнути.
  sf.sleep(1000)
  if not opened_now.closed then
    opened_now:focus(first)
  end
end

local CUT_ANSWER = 'Відповідь обірвано: вона задовга.'
local EARLIER = 'Раніші повідомлення'

-- Питання й відповіді від from до найдавнішої, скільки вміщується в room частин вікна. Якщо
-- вміщуються не всі, одна частина лишається для кнопки. Друге значення — скільки не вмістилося.
local function earlier_items(turns, from, room)
  local count = from * 2 <= room and from or math.max((room - 1) // 2, 0)
  local items = {}
  for i = from, from - count + 1, -1 do
    local lines = to_lines(turns[i].answer)
    if turns[i].cut then
      lines[#lines + 1] = CUT_ANSWER
    end
    items[#items + 1] = { type = 'heading', label = turns[i].question }
    items[#items + 1] = { type = 'label', label = shorten(table.concat(lines, '\n'), MAX_REQUEST - 100) }
  end
  return items, from - count
end

local function show_earlier(turns, from)
  local items, rest = earlier_items(turns, from, MAX_ITEMS - 1)
  items[1].id = 'first'
  if rest > 0 then
    items[#items + 1] = { type = 'button', label = EARLIER, close = true, onClick = function() show_earlier(turns, rest) end }
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  open_over({ title = EARLIER, items = items }, 'first')
end

-- Список збережених розмов. is_open(id) — чи відкрито цю розмову, choose(id) — її вибрали,
-- deleted(id, none_left) — її видалили, а без id — видалили всі.
local function show_talks(is_open, choose, deleted)
  local function rows()
    local result = {}
    for i, talk in ipairs(read_talks()) do
      result[i] = { value = talk.id, label = talk_title(talk) .. (is_open(talk.id) and '\nВідкрита зараз' or '') }
    end
    return result
  end

  local function delete(list, id)
    local ok, err = pcall(function()
      local agreed
      if id then
        local title
        for _, talk in ipairs(read_talks()) do
          title = talk.id == id and talk_title(talk) or title
        end
        agreed = title and confirm('Видалити розмову?', { title }, 'Видалити', 'Не видаляти')
      else
        agreed = confirm('Видалити всі розмови?', { 'Буде видалено всі збережені розмови: ' .. #read_talks() .. '.' },
          'Видалити всі', 'Не видаляти')
      end
      if not agreed then
        return
      end
      local rest = id and without_talk(read_talks(), id) or {}
      local written, problem = write_talks(rest)
      if not written then
        error(problem, 0)
      end
      if #rest == 0 then
        list:close()
      end
      deleted(id, #rest == 0)
      if #rest > 0 then
        list:set('talks', { items = rows() })
        list:focus('talks')
      end
      sf.speak('Видалено', { interrupt = true })
    end)
    if not ok then
      sf.speak(explain(err), { interrupt = true })
    end
  end

  local found = rows()
  open_over({
    title = 'Розмови',
    items = {
      { type = 'items', id = 'talks', items = found, empty = 'Збережених розмов немає', actions = { 'Видалити' },
        onSelect = function(id, form)
          form:close()
          choose(id)
        end,
        onAction = function(_, id, form) delete(form, id) end },
      { type = 'label', label = 'Щоб видалити одну розмову, відкрийте на ній меню «Дії» й виберіть «Видалити».', visible = #found > 0 },
      { type = 'button', label = 'Видалити всі розмови', visible = #found > 0, onClick = function(form) delete(form) end },
      { type = 'button', label = 'Закрити', close = true },
    },
  }, 'talks')
end

---------------------------------------------------------------------------------------------------
-- Вікно помічника

local function open_window(choice)
  local form
  local service = choice.service
  local title = MODELS[choice.model] or choice.model
  local hide, changes = sf.settings.get('hideTexts') ~= false, sf.settings.get('allowChanges') == true
  local world, chat
  local talk = sf.settings.get('openLastTalk') == true and read_talks()[1] or new_talk()
  local unsaved = false -- чи не вдалося зберегти останню відповідь
  local turn = 0 -- номер питання: за ним видно, що відповідь уже не потрібна
  local busy = false
  local timer, deadline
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
    for _, id in ipairs({ 'earlier', 'talks', 'new', 'undo' }) do
      form:set(id, { enabled = not waiting })
    end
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

  -- Показує розмову: останню відповідь рядок за рядком, а нижче попередні, від новіших до давніших.
  -- Повертає id першого рядка відповіді та id питання.
  local function show_talk()
    for _, id in ipairs(shown) do
      form:remove(id)
    end
    shown = {}
    local after = 'status'
    local function add(item)
      item.id = item.id or 'answer' .. #shown + 1
      after = form:add(item, { after = after })
      shown[#shown + 1] = after
      return after
    end

    local turns = talk.turns
    local last = turns[#turns]
    local first, asked
    if last then
      local lines = to_lines(last.answer)
      if last.cut then
        lines[#lines + 1] = CUT_ANSWER
      end
      asked = add({ type = 'label', label = 'Ви запитали: ' .. last.question })
      add({ type = 'heading', label = 'Відповідь' })
      for _, line in ipairs(lines) do
        local id = add({ type = 'label', label = line })
        first = first or id
      end
      if unsaved then
        add({ type = 'label', label = 'Цієї відповіді не збережено: у сховищі скрипту бракує місця.' })
      end
      add({ type = 'button', label = 'Копіювати питання й відповідь', onClick = function()
        copy('Питання: ' .. last.question .. '\n\nВідповідь: ' .. table.concat(lines, '\n'))
      end })
    end
    if #turns > 1 then
      add({ type = 'heading', label = 'Раніше в цій розмові' })
      local items, rest = earlier_items(turns, #turns - 1, MAX_ITEMS - OWN_ITEMS - #shown)
      for _, item in ipairs(items) do
        add(item)
      end
      if rest > 0 then
        add({ type = 'button', id = 'earlier', label = EARLIER, onClick = function() show_earlier(turns, rest) end })
      end
    end
    form:set('talks', { visible = has_talks() })
    form:set('new', { visible = last ~= nil })
    return first, asked
  end

  -- Попередня відповідь лишається першою, доки не надійде ця: якщо запит не вдасться, вона не зникне.
  local function show_answer(question, text, cut)
    talk.turns[#talk.turns + 1] = { question = question, answer = trim(text), cut = cut or nil }
    -- Відразу, а не під час закриття: тоді скрипт можуть вивантажити раніше.
    unsaved = not save_talk(talk)
    local first = show_talk()
    form:set('question', { value = '' })
    return first
  end

  -- Набраного в полі не чіпає: питання могли написати раніше, ніж вибрали розмову.
  local function switch_to(other)
    talk, chat, notes, unsaved = other, nil, {}, false
    form:set('status', { visible = false })
    local _, asked = show_talk()
    return asked
  end

  local function focus_after(ms, id)
    sf.sleep(ms)
    if not form.closed and not busy then
      form:focus(id)
    end
  end

  local function start_new()
    if not busy then
      switch_to(new_talk())
      focus_after(100, 'question')
    end
  end

  local function choose_talk(id)
    local asked = shown[1]
    if id ~= talk.id then
      for _, saved in ipairs(read_talks()) do
        if saved.id == id then
          asked = switch_to(saved)
        end
      end
    end
    -- Коли список закривається, SandFly сама повертає кудись фокус.
    focus_after(1000, asked or 'question')
  end

  local function talk_deleted(id, none_left)
    if not id or id == talk.id then
      switch_to(new_talk())
    end
    if none_left then
      form:set('talks', { visible = false })
      form:focus('question')
    end
  end

  local function open_talks()
    if not busy then
      show_talks(function(id) return id == talk.id end, choose_talk, talk_deleted)
    end
  end

  local function show_problem(text)
    if world and world.changed then
      -- Невдале питання зникає з розмови, тому про зміну ШІ дізнається лише звідси.
      text = 'Зміну зроблено, але відповіді немає. ' .. text
      notes[#notes + 1] = 'Те, що людина просила змінити минулого разу, уже змінено, хоча твоєї відповіді вона не отримала.'
    end
    form:set('status', { label = text, visible = true })
    return 'status'
  end

  local function remind()
    if asking then
      return -- скрипт чекає не на ШІ, а на людину
    elseif sf.clock() > deadline then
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
    deadline = sf.clock() + ANSWER_WAIT_MS
    timer = sf.setInterval(remind, REMIND_MS)

    local ok, err = pcall(function()
      world = world or load_world(hide)
      world.changes, world.changed = changes, false
      -- Поки людина думає над запитом, час на відповідь не спливає.
      world.confirm = function(...)
        local started = sf.clock()
        local agreed = is_needed() and confirm(...)
        deadline = deadline + sf.clock() - started
        return agreed and is_needed()
      end
      refresh(world)
      if not is_needed() then
        return
      end
      if not chat then
        chat = {
          service = service,
          key = choice.key,
          from_sandfly = choice.from_sandfly,
          model = choice.model,
          title = title,
          changes = changes,
          system = INSTRUCTIONS:format(changes and WITH_CHANGES or NO_CHANGES)
            .. '\n\nПерелік екранів і пунктів\n\n' .. describe_screens(world.screens),
          history = remembered(service, talk.turns),
        }
        chat.resumed = #chat.history > 0
        -- Меню й макросів, прочитаних в іншій розмові, ШІ в цій не бачив.
        world.menus_text, world.macros_read = nil, nil
      end
      local told = #notes
      local words = { chat.resumed and RESUMED or nil }
      append(words, notes)
      local text = #words > 0 and 'Від скрипту: ' .. table.concat(words, ' ') .. '\n\nПитання: ' .. question or question
      local answer, cut = ask(chat, world, text, is_needed)
      if answer then
        if not cut then
          -- Обірваної відповіді разом із питанням у розмові не лишається, тож сказати треба ще раз.
          table.move(notes, told + 1, #notes + told, 1)
          chat.resumed = false
        end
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
      { type = 'button', id = 'talks', label = 'Розмови', visible = has_talks(), onClick = open_talks },
      { type = 'button', id = 'new', label = 'Нова розмова', visible = #talk.turns > 0, onClick = start_new },
      { type = 'button', id = 'undo', label = 'Скасувати останню зміну', visible = #read_history() > 0, onClick = run_undo },
      { type = 'button', id = 'close', label = 'Закрити', close = true },
    },
    onClose = stop_timer,
  })
  opened, notes = form, {}
  show_talk()

  -- У новому вікні SandFly сам ставить фокус, десь за пів секунди, і це буде поле. Але в його
  -- налаштуваннях це можна вимкнути. Якщо фокус уже на полі, цей виклик нічого не змінює.
  sf.sleep(1000)
  if not form.closed and not busy then
    form:focus('question')
  end
end

sf.onCommand('open', function()
  local ok, err = pcall(function()
    if asking then
      asking:focus('line1')
      return
    elseif over and not over.closed then
      over:focus(over_first)
      return
    elseif opened and not opened.closed then
      opened:focus('question')
      return
    end
    local choice, wanted = choose_service()
    if not choice then
      show_missing_key(wanted)
      return
    end
    -- Відразу каже про невідповідну збірку SandFly, а не після того, як питання вже написано.
    open_sandfly()
    open_window(choice)
  end)
  if not ok then
    sf.speak(explain(err), { interrupt = true })
  end
end)

sf.onCommand('undo', run_undo)
