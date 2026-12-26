-- Випробувальний стенд: справжній prelude.lua SandFly, а телефон, Java, мережа й ШІ підставні.
-- stand.lua повертає таблицю S. Кожен сценарій виконується в окремому процесі.
local S = { log = {}, errors = {}, spoken = {}, requests = {}, windows = {}, timeouts = 0, java_calls = {},
  writes = {}, storage = {}, storage_limit = 524288 }

local PHONE_IS_SLOWER = tonumber(os.getenv('SLOW') or 10)

---------------------------------------------------------------------------------------------------
-- Суворий JSON: null, порожній об'єкт і порожній список розрізняються.
local NULL = setmetatable({}, { __tostring = function() return 'null' end })
local ARRAY, OBJECT = { __name = 'array' }, { __name = 'object' }
S.NULL, S.ARRAY, S.OBJECT = NULL, ARRAY, OBJECT

local function jdecode(text)
  local i = 1
  local function bad(what) error('JSON: ' .. what .. ' at ' .. i .. ': ' .. text:sub(i, i + 30), 0) end
  local function skip() i = text:find('[^ \t\r\n]', i) or #text + 1 end
  local value
  local function str()
    local out = {}
    i = i + 1
    while true do
      local s = text:find('["\\\0-\31]', i)
      if not s then bad('unclosed string') end
      out[#out + 1] = text:sub(i, s - 1)
      local c = text:sub(s, s)
      if c == '"' then i = s + 1 return table.concat(out) end
      if c ~= '\\' then bad('raw control character') end
      local e = text:sub(s + 1, s + 1)
      if e == 'u' then
        local hex = text:match('^%x%x%x%x', s + 2) or bad('bad escape')
        local code = tonumber(hex, 16)
        i = s + 6
        if code >= 0xD800 and code <= 0xDBFF then
          local low = text:match('^\\u(%x%x%x%x)', i)
          if low then code = 0x10000 + (code - 0xD800) * 0x400 + (tonumber(low, 16) - 0xDC00) i = i + 6 end
        end
        out[#out + 1] = utf8.char(code)
      else
        out[#out + 1] = ({ b = '\b', f = '\f', n = '\n', r = '\r', t = '\t', ['"'] = '"', ['\\'] = '\\', ['/'] = '/' })[e] or bad('bad escape')
        i = s + 2
      end
    end
  end
  function value()
    skip()
    local c = text:sub(i, i)
    if c == '{' then
      local t = setmetatable({}, OBJECT)
      i = i + 1 skip()
      if text:sub(i, i) == '}' then i = i + 1 return t end
      while true do
        skip()
        if text:sub(i, i) ~= '"' then bad('name expected') end
        local k = str()
        if rawget(t, k) ~= nil then bad('duplicate name ' .. k) end
        skip()
        if text:sub(i, i) ~= ':' then bad(': expected') end
        i = i + 1
        t[k] = value()
        skip()
        c = text:sub(i, i) i = i + 1
        if c == '}' then return t elseif c ~= ',' then bad(', or } expected') end
      end
    elseif c == '[' then
      local t = setmetatable({}, ARRAY)
      i = i + 1 skip()
      if text:sub(i, i) == ']' then i = i + 1 return t end
      while true do
        t[#t + 1] = value()
        skip()
        c = text:sub(i, i) i = i + 1
        if c == ']' then return t elseif c ~= ',' then bad(', or ] expected') end
      end
    elseif c == '"' then return str()
    elseif text:find('^true', i) then i = i + 4 return true
    elseif text:find('^false', i) then i = i + 5 return false
    elseif text:find('^null', i) then i = i + 4 return NULL
    end
    local s, e = text:find('^-?%d+%.?%d*[eE]?[-+]?%d*', i)
    if not s then bad('value expected') end
    i = e + 1
    local n = tonumber(text:sub(s, e))
    return math.tointeger(n) or n
  end
  local result = value()
  skip()
  if i <= #text then bad('text after the value') end
  return result
end
S.decode = jdecode

local function jencode(v)
  local t = type(v)
  if v == nil or v == NULL then return 'null' end
  if t == 'string' then
    return '"' .. v:gsub('[%c"\\]', function(c)
      return ({ ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n' })[c] or string.format('\\u%04x', c:byte())
    end) .. '"'
  elseif t == 'table' then
    local out = {}
    if getmetatable(v) == ARRAY or (getmetatable(v) ~= OBJECT and #v > 0) then
      for i, x in ipairs(v) do out[i] = jencode(x) end
      return '[' .. table.concat(out, ',') .. ']'
    end
    for k, x in pairs(v) do out[#out + 1] = jencode(tostring(k)) .. ':' .. jencode(x) end
    return '{' .. table.concat(out, ',') .. '}'
  end
  return tostring(v)
end
S.encode = jencode

---------------------------------------------------------------------------------------------------
-- Час: віртуальний годинник і черга подій. Час роботи коду теж рахується, ніби телефон повільніший.
local now, seq, queue = 0, 0, {}
local entered -- коли почався безперервний відрізок роботи
local spent_in_lua = 0
S.longest = 0

local function cpu() return os.clock() * 1000 * PHONE_IS_SLOWER end
local function clock() return now + (entered and cpu() - entered or 0) end
S.clock = clock

function S.at(ms, fn, tag)
  seq = seq + 1
  local event = { time = clock() + ms, seq = seq, fn = fn, tag = tag }
  queue[#queue + 1] = event
  return event
end

local function next_event()
  local best
  for i, event in ipairs(queue) do
    if not best or event.time < queue[best].time or (event.time == queue[best].time and event.seq < queue[best].seq) then
      best = i
    end
  end
  return best and table.remove(queue, best)
end

local function enter(fn, ...)
  entered = cpu()
  local result = table.pack(pcall(fn, ...))
  local took = cpu() - entered
  S.longest = math.max(S.longest, took)
  now = now + took
  entered = nil
  if not result[1] then
    if tostring(result[2]):find('ran out of time', 1, true) then
      S.timeouts = S.timeouts + 1
    else
      S.errors[#S.errors + 1] = 'HOST: ' .. tostring(result[2])
    end
  end
  return table.unpack(result, 2, result.n)
end

-- Виконує події, доки вони є або доки не минув час.
function S.run(ms)
  local limit = ms and now + ms or math.huge
  local steps = 0
  while true do
    local event = next_event()
    if not event then break end
    if event.time > limit then queue[#queue + 1] = event break end
    now = math.max(now, event.time)
    event.fn()
    steps = steps + 1
    if steps > 200000 then error('Нескінченна робота') end
  end
  if ms then now = math.max(now, limit) end
end

---------------------------------------------------------------------------------------------------
-- Java

-- Метод Java, який повертає null, у Lua не повертає жодного значення: tostring(o:m()) тоді помилка.
local function java_method(method)
  if type(method) ~= 'function' then return method end
  return function(...)
    local result = method(...)
    if result ~= nil then return result end
  end
end

local function object(name, methods)
  return setmetatable({}, {
    __name = name,
    __index = function(_, key)
      local method = methods[key]
      if method == nil then error('java.lang.NoSuchMethodException: ' .. name .. '.' .. tostring(key), 2) end
      return java_method(method)
    end,
    __tostring = function() return name .. '@1a2b3c' end,
  })
end
S.object = object

local function java_list(t)
  return object('java.util.ArrayList', {
    size = function() return #t end,
    get = function(_, i)
      assert(math.type(i) == 'integer' or i == math.floor(i), 'index must be whole')
      if i < 0 or i >= #t then error('java.lang.IndexOutOfBoundsException: ' .. i) end
      return t[i + 1]
    end,
    values = t,
  })
end

local function java_set(t)
  local has = {}
  for _, v in ipairs(t) do has[v] = true end
  return object('java.util.HashSet', { contains = function(_, v) return has[v] == true end, items = t,
    size = function() return #t end,
    add = function(_, v)
      assert(type(v) == 'string', 'у наборі мають бути рядки')
      if has[v] then return false end
      has[v] = true
      t[#t + 1] = v
      return true
    end })
end
S.set = java_set

-- Ресурси SandFly. Номер, як у справжньому додатку: 0x7fTTNNNN, де TT — вид, NNNN — порядок.
-- S.phone.resources = { string = { назва = значення }, bool = …, integer = …, array = …, color = … },
-- S.phone.xml = описи екранів по черзі: { name = 'preferences', items = { { тег, { key = …, fragment = … } } } }.
-- Значення поля '@bool/x' — посилання на ресурс, решта — текст. false замість опису — такого номера немає.
local ANDROID = 'http://schemas.android.com/apk/res/android'
local KIND_NUMBERS = { style = 1, string = 2, bool = 3, integer = 4, array = 5, color = 6, xml = 0x15 }
local resource_ids, resource_names, resource_counts = {}, {}, {}

local function resource_value(kind, name)
  local list = S.phone.resources[kind]
  if list then return list[name] end
end

local function resource_id(kind, name)
  local full = kind .. '/' .. name
  if kind == 'xml' then
    for i, file in ipairs(S.phone.xml) do if file and file.name == name then return 0x7f150000 + i - 1 end end
    return 0
  end
  if kind ~= 'style' and resource_value(kind, name) == nil then return 0 end
  if not resource_ids[full] then
    resource_counts[kind] = (resource_counts[kind] or 0) + 1
    local id = 0x7f000000 + KIND_NUMBERS[kind] * 0x10000 + resource_counts[kind]
    resource_ids[full], resource_names[id] = id, { kind, name }
  end
  return resource_ids[full]
end
S.resource_id = resource_id

local function xml_parser(file)
  local events, at = {}, 0
  for _, item in ipairs(file.items) do
    events[#events + 1] = { 2, item }
    events[#events + 1] = { 3, item }
  end
  local function attribute(namespace, name)
    if namespace ~= ANDROID then return nil end
    return (events[at][2][2] or {})[name]
  end
  return object('XmlBlock$Parser', {
    next = function()
      S.xml_steps = (S.xml_steps or 0) + 1
      at = at + 1
      if file.broken and at > file.broken then error('org.xmlpull.v1.XmlPullParserException: ' .. file.name) end
      return events[at] and events[at][1] or 1
    end,
    getName = function() return events[at][2][1] end,
    getAttributeValue = function(_, namespace, name)
      local value = attribute(namespace, name)
      local kind, resource = tostring(value):match('^@(%w+)/(.+)$')
      return kind and '@' .. resource_id(kind, resource) or value
    end,
    getAttributeResourceValue = function(_, namespace, name, default)
      local kind, resource = tostring(attribute(namespace, name)):match('^@(%w+)/(.+)$')
      if not kind then return default end
      local id = resource_id(kind, resource)
      assert(id ~= 0, 'немає ресурсу ' .. kind .. '/' .. resource)
      return id
    end,
  })
end

local ROOT = 'io.github.aaron_gh.sandfly.'
S.ROOT = ROOT
local COMMAND_SCREEN = ROOT .. 'screenreader.commands.CommandFragment'

local function entry(e)
  local choices
  if e.choices then
    local pairs_ = {}
    for i, c in ipairs(e.choices) do
      pairs_[i] = object('kotlin.Pair', { getFirst = function() return c[1] end, getSecond = function() return c[2] end })
    end
    choices = java_list(pairs_)
  end
  return object('SettingsIndex$Entry', {
    getTitle = function() return e.title end,
    getSummary = function() return e.summary end,
    getPath = function() return java_list(e.path or {}) end,
    getScreen = function() return e.screen or (ROOT .. 'screenreader.preference.base.SomeFragment') end,
    getArgs = function() return object('Bundle', {}) end,
    getKey = function() return e.key end,
    getChoices = function() return choices end,
  })
end

local MATERIAL = ROOT .. 'material.preference.'
local BASE = ROOT .. 'screenreader.preference.base.'
local COMMANDS = ROOT .. 'screenreader.commands.'
S.MATERIAL, S.BASE, S.COMMANDS = MATERIAL, BASE, COMMANDS

-- Телефон: налаштування, жести, команди. Сценарій може змінити будь-що до запуску.
S.phone = {
  sandfly = 'dev',
  entries = {
    { title = 'Мовлення', key = 'pref_speech_screen', summary = 'Голос, темп, гучність' },
    { title = 'Жести', key = 'pref_gestures_screen' },
    { title = 'Команди', key = 'pref_commands_screen' },
    { title = 'Темп мовлення', key = 'pref_rate', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' }, summary = 'Від 10 до 600' },
    { title = 'Озвучувати пароль', key = 'pref_speak_passwords', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' }, summary = 'Каже символи пароля.' },
    { title = 'Озвучувати час', key = 'pref_speak_time', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' } },
    { title = 'Пунктуація', key = 'pref_punctuation', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' }, choices = { { '0', 'Уся' }, { '1', 'Більшість' }, { '2', 'Дещо' } } },
    { title = 'Емодзі', key = 'pref_emoji', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' }, choices = { { 'a', 'Так' }, { 'b', 'Ні' } } },
    { title = 'Пауза', key = 'pref_pause', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' } },
    { title = 'Коефіцієнт', key = 'pref_ratio', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' } },
    { title = 'Моє привітання', key = 'pref_greeting', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' } },
    { title = 'Мій код', key = 'pref_code', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' } },
    { title = 'Що озвучувати', key = 'pref_included', screen = BASE .. 'TextToSpeechSettingsFragment', path = { 'Мовлення' }, choices = { { 'time', 'Час' }, { 'battery', 'Заряд' } } },
    { title = 'Клавіша вимкнення мікрофона', key = 'pref_mute_key', path = { 'Клавіші' } },
    { title = 'Ключ API Gemini', key = 'pref_gemini_api_key', path = { 'Сервіси ШІ' } },
    { title = 'Недоступне', key = 'pref_unreadable', path = { 'Сервіси ШІ' } },
    { title = 'Зламане', key = 'pref_broken', path = { 'Сервіси ШІ' } },
    { title = 'Нове', key = 'pref_never_set', path = { 'Сервіси ШІ' } },
    { title = 'Довідка', path = { 'Сервіси ШІ' } },
    { title = 'Провести пальцем угору', key = 'pref_shortcut_up', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести одним пальцем' } },
    { title = 'Провести пальцем униз', key = 'pref_shortcut_down', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести одним пальцем' } },
    { title = 'Провести пальцем угору, потім праворуч', key = 'pref_shortcut_up_right', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести одним пальцем' } },
    { title = 'Провести пальцем униз, потім ліворуч', key = 'pref_shortcut_down_left', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести одним пальцем' } },
    { title = 'Провести двома пальцями вгору', key = 'pref_shortcut_2up', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести двома пальцями' } },
    { title = 'Торкнутися трьома пальцями', key = 'pref_shortcut_3tap', screen = BASE .. 'SandFlyGestureShortcutPreferenceFragment', path = { 'Жести', 'Жести трьома пальцями' } },
  },
  values = {
    pref_rate = 180, pref_speak_passwords = true, pref_speak_time = false, pref_punctuation = '1', pref_pause = '500',
    pref_ratio = 1.5, pref_greeting = 'ТАЄМНЕ ПРИВІТАННЯ', pref_code = '1234987',
    pref_included = java_set({ 'time', 'ТАЄМНИЙ ПУНКТ' }), pref_mute_key = 'READ_FROM_TOP', pref_gemini_api_key = 'AIzaSECRETKEY',
  },
  resources = {
    string = { pref_pause_default = '300', pref_code_default = '', none = '', emoji_default = 'a', unassigned = 'UNASSIGNED',
      pref_speech_screen_key = 'pref_speech_screen' },
    bool = { speak_passwords = false }, integer = {}, color = {},
    array = { pref_2finger_pass_through_shortcut_keys = { 'pref_shortcut_2up' }, included_default = { 'time', 'battery' } },
  },
  -- Як у SandFly: перший опис не 'preferences', є сторонні описи без налаштувань і пропущені номери.
  xml = {
    { name = 'accessibility_service', items = { { 'accessibility-service', { description = '@string/none' } } } },
    { name = 'gesture_preferences', items = {
      { 'PreferenceScreen', { key = 'pref_gestures_root' } },
      { MATERIAL .. 'GestureListPreference', { key = 'pref_shortcut_up', defaultValue = 'PREVIOUS' } },
      { MATERIAL .. 'AccessibilitySuitePreference', { key = 'pref_gesture_profiles_screen', fragment = COMMANDS .. 'GestureProfilesFragment' } },
    } },
    false,
    { name = 'preferences', items = {
      { 'PreferenceScreen' },
      { MATERIAL .. 'AccessibilitySuitePreference', { key = '@string/pref_speech_screen_key', fragment = BASE .. 'TextToSpeechSettingsFragment' } },
      { MATERIAL .. 'AccessibilitySuitePreference', { key = 'pref_gestures_screen', fragment = BASE .. 'SandFlyGestureShortcutPreferenceFragment' } },
      { MATERIAL .. 'AccessibilitySuitePreference', { key = 'pref_commands_screen', fragment = COMMANDS .. 'CommandsFragment' } },
    } },
    { name = 'text_to_speech_preferences', items = {
      { 'PreferenceScreen' },
      { MATERIAL .. 'AccessibilitySeekBarPreference', { key = 'pref_rate' } },
      { MATERIAL .. 'AccessibilitySuitePreferenceCategory', { key = 'pref_rate', title = 'Не пункт, а група' } },
      { MATERIAL .. 'AccessibilitySuiteSwitchPreference', { key = 'pref_speak_passwords', defaultValue = '@bool/speak_passwords' } },
      { MATERIAL .. 'AccessibilitySuiteCheckBoxPreference', { key = 'pref_speak_time', defaultValue = 'true' } },
      { MATERIAL .. 'AccessibilitySuiteListPreference', { key = 'pref_punctuation', defaultValue = '0' } },
      { 'ListPreference', { key = 'pref_emoji', defaultValue = '@string/emoji_default' } },
      { 'EditTextPreference', { key = 'pref_pause', defaultValue = '300' } },
      { 'EditTextPreference', { key = 'pref_greeting' } },
      { 'EditTextPreference', { key = 'pref_code' } },
      { 'MultiSelectListPreference', { key = 'pref_included', defaultValue = '@array/included_default' } },
    } },
    false, false,
    { name = 'volume_keys_preferences', items = {
      { MATERIAL .. 'GestureListPreference', { key = 'pref_mute_key', defaultValue = '@string/unassigned' } },
      { MATERIAL .. 'AccessibilitySuitePreference', { key = 'pref_gemini_api_key' } },
      { MATERIAL .. 'AccessibilitySuiteSwitchPreference', { key = 'pref_unreadable' } },
    } },
  },
  options = {}, -- { [клас] = { { titleId = '@string/…', назва_методу = число або '@color/…' } } }
  volume = {
    media = { level = 8, min = 0, max = 15, muted = false }, call = { level = 5, min = 1, max = 7, muted = false },
    ring = { level = 0, min = 0, max = 7, muted = true }, notification = { level = 3, min = 0, max = 7, muted = false },
    alarm = { level = 6, min = 1, max = 7, muted = false }, accessibility = { level = 11, min = 1, max = 15, muted = false },
    system = { level = 4, min = 0, max = 7, muted = false },
  },
  ringer = 'normal',
  unreadable = { pref_unreadable = true },
  gestures = {
    pref_shortcut_up = 'PREVIOUS', pref_shortcut_down = 'NEXT', pref_shortcut_up_right = 'MACRO:17',
    pref_shortcut_down_left = 'UNASSIGNED', pref_shortcut_2up = 'SCROLL_UP', pref_shortcut_3tap = 'DESCRIBE_SCREEN',
    pref_shortcut_hidden = 'READ_FROM_TOP',
  },
  layout = 'sandfly', gesture_set = 0, -- набір жестів SandFly або іншої програми й номер додаткового набору
  two_finger = { supported = true, handled = false },
  apps = { ['com.whatsapp'] = { 'WhatsApp', 'com.whatsapp.Main' }, ['com.google.android.gm'] = { 'Gmail', 'com.google.android.gm.Start' } },
  -- Пункти, які SandFly сама має для свого меню. show — запис перемикача.
  menu_rows = {
    { command = 'READ_FROM_TOP', show = 'pref_show_read_from_top_setting_key' },
    { command = 'DESCRIBE_SCREEN', show = 'pref_show_describe_screen_setting_key' },
    { command = 'SCRIPT_COMMANDS' },
    { command = 'CLIPBOARD', show = 'pref_show_clipboard_setting_key', default = false },
    { command = 'CMD_1', show = 'pref_show_cmd_1_setting_key' },
  },
  stubborn = {}, -- записи, які SandFly повертає назад: { [ключ] = true }
  commands = {
    { id = 'NEXT', title = 'Наступний елемент', category = 'Навігація' },
    { id = 'PREVIOUS', title = 'Попередній елемент', category = 'Навігація' },
    { id = 'SCROLL_UP', title = 'Прокрутити вгору', category = 'Прокручування' },
    { id = 'DESCRIBE_SCREEN', title = 'Описати, що на екрані', category = 'Описи зображень і екрана' },
    { id = 'DESCRIBE_IMAGE', title = 'Описати зображення', category = 'Описи зображень і екрана' },
    { id = 'READ_FROM_TOP', title = 'Читати від початку', category = 'Читання' },
    { id = 'CLIPBOARD', title = 'Історія буфера обміну', category = 'Редагування тексту' },
    { id = 'MACRO:17', title = 'ТАЄМНИЙ МАКРОС', category = 'Макроси', user = true },
    { id = 'MENU:3', title = 'ТАЄМНЕ МЕНЮ', category = 'Власні меню', user = true },
  },
  index_ms = 800,
}
for i = 1, tonumber(os.getenv('FILLER') or 40) do
  local screen = 'Екран ' .. (i // 12 + 1)
  table.insert(S.phone.entries, { title = 'Налаштування номер ' .. i, key = 'pref_filler_' .. i, path = { 'Різне', screen }, summary = 'Пояснення до налаштування номер ' .. i })
  S.phone.values['pref_filler_' .. i] = i % 2 == 0
end
for i = 1, tonumber(os.getenv('COMMANDS') or 40) do
  table.insert(S.phone.commands, { id = 'CMD_' .. i, title = 'Команда ' .. i, category = 'Інше' })
end

-- Записи macros і menus, якщо сценарій їх додав.
local function own_name(kind, id)
  local ok, list = pcall(jdecode, S.phone.values[kind == 'MACRO' and 'pref_macros' or 'pref_custom_menus'] or '[]')
  for _, item in ipairs(ok and list or {}) do if item.id == id then return item.name end end
end
local function app_label(package) return S.phone.apps[package] and S.phone.apps[package][1] or package end

local function label_of(id)
  for _, c in ipairs(S.phone.commands) do if c.id == id then return c.title end end
  if id == 'SCRIPT:1' then return 'ТАЄМНИЙ СКРИПТ: команда' end
  if id == 'SCRIPT_COMMANDS' then return 'Команди скриптів' end
  local kind, name = tostring(id):match('^(%u[%u_]*):(.+)$')
  if kind == 'MACRO' or kind == 'MENU' then return own_name(kind, name) end
  if kind == 'OPEN_APP' and name:find('/', 1, true) then return 'Відкрити ' .. app_label(name:match('^[^/]+')) end
end
S.label_of = label_of

-- Під якою назвою SandFly тримає команду жесту, як у GestureLayout.key і getPrefKeyWithGestureSet.
function S.gesture_record(key)
  if S.phone.layout ~= 'sandfly' then key = key .. '_' .. S.phone.layout end
  return S.phone.gesture_set == 0 and key or key .. '-' .. S.phone.gesture_set
end

-- Як SettingsBackup.fits: SandFly приймає лише значення того самого виду, що вже записане або типове.
local function kind_of(v)
  if type(v) == 'table' and rawget(getmetatable(v), '__name') == 'java.util.HashSet' then return 'Set' end
  if type(v) == 'table' and rawget(getmetatable(v), '__name') == 'java.lang.Integer' then return 'Integer' end
  return ({ boolean = 'Boolean', string = 'String', number = 'Double' })[type(v)] or type(v)
end
local function default_of(key)
  for _, kind in ipairs({ 'bool', 'integer', 'string' }) do
    local v = resource_value(kind, key .. '_default')
    if v ~= nil then return v end
  end
end
local function fits(key, value)
  local expected = S.phone.values[key]
  if expected == nil then expected = default_of(key) end
  if expected == nil then return true end
  local kind = math.type(expected) == 'integer' and 'Integer' or math.type(expected) == 'float' and 'Float' or kind_of(expected)
  if kind ~= kind_of(value) then return false end
  return not (kind == 'String' and tonumber(expected) and not tonumber(value))
end
local function is_open(key) return not S.phone.unreadable[key] and not key:find('api_key') end

local the_service, item_classes
local function classes(name)
  local p = S.phone
  item_classes = item_classes or dofile((arg[0]:match('^(.*[/\\])') or './') .. 'stand_items.lua')(S, object, java_list, resource_id, label_of, app_label)
  local function resource(id, ...)
    local found = resource_names[math.tointeger(id)]
    for _, kind in ipairs({ ... }) do
      if found and found[1] == kind then return resource_value(kind, found[2]) end
    end
    error('android.content.res.Resources$NotFoundException: Resource ID #' .. string.format('0x%x', math.tointeger(id)))
  end
  local resources = object('Resources', {
    getIdentifier = function(_, name, kind, package)
      assert(package == 'io.sandfly', 'wrong package ' .. tostring(package))
      if kind == 'style' and (name ~= 'SandFlySettings' or p.no_style) then return 0 end
      return resource_id(kind, name)
    end,
    getResourceTypeName = function(_, id) return assert(resource_names[math.tointeger(id)], 'NotFoundException')[1] end,
    getString = function(_, id) return resource(id, 'string') end,
    getBoolean = function(_, id) return resource(id, 'bool') end,
    getInteger = function(_, id) return resource(id, 'integer') end,
    getStringArray = function(_, id) return resource(id, 'array') end,
    getColor = function(_, id) return resource(id, 'color') end,
    getXml = function(_, id)
      if p.no_xml then error('java.lang.SecurityException: getXml') end
      local file = S.phone.xml[math.tointeger(id) - 0x7f150000 + 1]
      if not file then error('android.content.res.Resources$NotFoundException: Resource ID #' .. string.format('0x%x', math.tointeger(id))) end
      S.xml_opened = (S.xml_opened or 0) + 1
      return xml_parser(file)
    end,
  })
  local service = the_service or object('TalkBackService', {
    getResources = function() return resources end,
    getPackageName = function() return 'io.sandfly' end,
    getString = function(_, id) return resource(id, 'string') end,
    getAssets = function() return object('AssetManager', { open = function(_, file)
      local f = assert(io.open((arg[0]:match('^(.*[/\\])') or './') .. 'ref/' .. file, 'rb'), 'java.io.FileNotFoundException: ' .. file)
      local data = f:read('a')
      f:close()
      return object('InputStream', { data = data })
    end }) end,
    getPackageManager = function() return object('PackageManager', { getLaunchIntentForPackage = function(_, package)
      local app = p.apps[package]
      return app and object('Intent', { getComponent = function()
        return object('ComponentName', { flattenToString = function() return package .. '/' .. app[2] end })
      end }) or nil
    end }) end,
  })
  the_service = service
  local all = {
    ['com.google.android.marvin.talkback.TalkBackService'] = {
      getInstance = function() if p.no_service then return nil end return service end,
    },
    ['android.view.ContextThemeWrapper'] = { __new = function(context, style)
      assert(style == resource_id('style', 'SandFlySettings'), 'style')
      return object('ContextThemeWrapper', { base = context })
    end },
    ['java.util.ArrayList'] = { __new = function(set) return java_list(set.items) end },
    ['java.util.HashSet'] = { __new = function() return java_set({}) end },
    ['java.util.HashMap'] = { __new = function()
      local map = { keys = {}, values = {} }
      map.put = function(_, key, ...)
        assert(select('#', ...) == 1, 'no matching method found: put')
        map.keys[#map.keys + 1], map.values[key] = key, (...)
      end
      return object('java.util.HashMap', map)
    end },
    ['java.lang.Integer'] = { __new = function(n)
      assert(math.type(n) == 'integer' and n >= -2147483648 and n <= 2147483647, 'Integer')
      return object('java.lang.Integer', { int = n })
    end },
    ['java.util.Scanner'] = { __new = function(stream, charset)
      assert(charset == 'UTF-8')
      local scanner
      scanner = object('java.util.Scanner', { useDelimiter = function(_, d) assert(d == '\\A') return scanner end,
        next = function() return stream.data end })
      return scanner
    end },
    [ROOT .. 'screenreader.scripting.ScriptProxyGuard'] = {
      guarded = function(_, proxy) return proxy end, target = function(_, v) return v end,
    },
    [ROOT .. 'screenreader.preference.search.SettingsIndex'] = {
      buildInBackground = function(_, context, hidden, done)
        assert(hidden == false)
        assert(tostring(context):find(p.no_style and 'TalkBackService' or 'ContextThemeWrapper'), 'context')
        if p.index_never then return end
        S.at(p.index_ms, function()
          local list = {}
          if not p.index_empty then
            for i, e in ipairs(p.entries) do list[i] = entry(e) end
            for _, c in ipairs(p.commands) do
              list[#list + 1] = entry({ title = c.title, path = { 'Команди', c.category }, screen = COMMAND_SCREEN })
            end
          end
          enter(function() done.invoke(done, java_list(list)) end)
        end)
      end,
    },
    [ROOT .. 'screenreader.backup.SettingsBackup'] = { INSTANCE = object('SettingsBackup', {
      profileKeyOf = function(_, c, key) assert(c == service) return 'default/' .. key end,
      isProfileKey = function(_, c, key)
        assert(c == service)
        return is_open(key:sub(9))
      end,
      canSetProfileValue = function(_, c, key, value)
        assert(c == service and key:find('^default/'))
        return is_open(key:sub(9)) and (value == nil or fits(key:sub(9), value))
      end,
      -- Чужого виду SandFly мовчки не записує.
      writeProfileValues = function(_, c, map)
        assert(c == service)
        if p.write_fails then error('java.lang.IllegalStateException: ТАЄМНА ПОМИЛКА') end
        local written = {}
        S.writes[#S.writes + 1] = written
        for _, full in ipairs(map.keys) do
          assert(full:find('^default/'), full)
          local key, value = full:sub(9), map.values[full]
          local kind = kind_of(value)
          if is_open(key) and not p.stubborn[key] then
            if value == nil then p.values[key] = nil
            elseif kind == 'Boolean' or kind == 'String' then p.values[key] = value
            elseif kind == 'Integer' then p.values[key] = value.int
            elseif kind == 'Set' then p.values[key] = java_set({ table.unpack(value.items) })
            else S.errors[#S.errors + 1] = 'SandFly не записала б ' .. kind .. ' у ' .. key end
          end
          written[key] = value == nil and 'немає' or p.values[key]
        end
        if p.after_write then p.after_write(written) end
      end,
      readProfileValue = function(_, c, key)
        assert(c == service)
        key = key:sub(9)
        S.java_calls[#S.java_calls + 1] = key
        if key == 'pref_broken' then error('java.lang.ClassCastException: ТАЄМНА ПОМИЛКА') end
        if not is_open(key) then return nil end
        local value = p.values[key]
        return math.type(value) == 'integer' and value + 0.0 or value
      end,
      currentOrDefault = function(_, c, key)
        assert(c == service)
        key = key:sub(9)
        if not is_open(key) then return nil end
        if p.values[key] ~= nil then return p.values[key] end
        return default_of(key)
      end,
    }) },
    [ROOT .. 'screenreader.backup.ItemFiles'] = { INSTANCE = object('ItemFiles', {
      exportGestureLayout = function(_, c)
        assert(c == service)
        if p.bad_gestures then return p.bad_gestures end
        return jencode({ format = 'sandfly-items', version = 1,
          gestureProfiles = { { name = 'Жести SandFly', gestures = S.current_gestures() } },
          macros = { { id = '17', name = 'ТАЄМНИЙ МАКРОС', steps = { { say = 'ТАЄМНИЙ КРОК' } } } } })
      end,
    }) },
    [ROOT .. 'screenreader.commands.Commands'] = {
      offeredValues = function(_, c)
        assert(c == service)
        if p.old_build then
          error('no matching method found: io.github.aaron_gh.sandfly.screenreader.commands.Commands.offeredValues[null]', 0)
        end
        local own = {}
        for _, command in ipairs(p.commands) do if not command.user then own[#own + 1] = command.id end end
        return java_set(own)
      end,
      label = function(_, c, id) assert(c == service) return label_of(id) end,
    },
    [ROOT .. 'utils.FeatureSupport'] = { isMultiFingerGestureSupported = function() return p.two_finger.supported end },
    [ROOT .. 'utils.SharedPreferencesUtils'] = { getSharedPreferences = function() return object('Prefs', {
      getString = function(_, key, default)
        S.java_calls[#S.java_calls + 1] = key
        if p.no_keys then error('java.lang.ClassCastException: ' .. key) end
        local value = p.values[key]
        if value == nil then return default end
        assert(type(value) == 'string', 'java.lang.ClassCastException')
        return value
      end,
    }) end },
    [ROOT .. 'screenreader.gesture.GestureLayout'] = {
      handlesTwoFingerSwipes = function()
        if p.two_finger.broken then error('java.lang.NoSuchMethodError') end
        return p.two_finger.handled
      end,
      key = function(_, prefs, key)
        assert(tostring(prefs):find('Prefs'))
        return p.layout == 'sandfly' and key or key .. '_' .. p.layout
      end,
    },
    [ROOT .. 'screenreader.commands.CommandBindings'] = {
      gestureSet = function(_, c, prefs) assert(c == service and tostring(prefs):find('Prefs')) return p.gesture_set end,
    },
    [ROOT .. 'screenreader.gesture.GestureShortcutMapping'] = {
      getPrefKeyWithGestureSet = function(_, key, set)
        assert(math.type(set) == 'integer')
        return set == 0 and key or key .. '-' .. set
      end,
    },
  }
  local class = all[name] or item_classes[name:sub(#ROOT + 1)]
  if not class and p.options[name] then
    class = { values = function()
      local list = {}
      for i, option in ipairs(p.options[name]) do
        local methods = {}
        for method, value in pairs(option) do
          local kind, resource_name = tostring(value):match('^@(%w+)/(.+)$')
          methods[method] = function() return kind and resource_id(kind, resource_name) or value end
        end
        list[i] = object(name, methods)
      end
      return list
    end }
  end
  if not class or (p.sandfly == '0.8.0' and name:find('aaron_gh', 1, true) and not name:find('ScriptProxyGuard')) then
    error('java.lang.ClassNotFoundException: ' .. name, 3)
  end
  return class
end

-- Дії жестів: записані важливіші за типові.
function S.current_gestures()
  local gestures = {}
  for key, default in pairs(S.phone.gestures) do
    local saved = S.phone.values[S.gesture_record(key)]
    gestures[key] = saved == nil and default or saved
  end
  return gestures
end

if not os.getenv('NO_JAVA') then
  local cache = {}
  java = {
    import = function(name)
      if not cache[name] then
        cache[name] = {}
        for key, method in pairs(classes(name)) do cache[name][key] = java_method(method) end
      end
      return cache[name]
    end,
    new = function(class, ...) return class.__new(...) end,
    proxy = function(name, handler)
      assert(name == 'kotlin.jvm.functions.Function1')
      return handler
    end,
  }
end

---------------------------------------------------------------------------------------------------
-- Вікна, як у ScriptDialogs і ScriptForm

local TYPES = { label = 1, heading = 1, edit = 1, switch = 1, button = 1, list = 1, items = 1, slider = 1 }

local function text(v) return v ~= nil and v ~= NULL and tostring(v) or nil end

local function add_control(w, spec, after)
  assert(TYPES[spec.type], 'Unknown dialog item type ' .. tostring(spec.type))
  if w.by_id[spec.id] then S.errors[#S.errors + 1] = 'Повторний id ' .. spec.id return end
  if #w.items >= 50 then S.errors[#S.errors + 1] = 'Понад 50 частин у вікні' return end
  local control = { id = spec.id, type = spec.type, label = text(spec.label) or '', hint = text(spec.hint) or '', value = text(spec.value) or '',
    enabled = spec.enabled ~= false, visible = spec.visible ~= false, submit = spec.submit, close = spec.close,
    rows = spec.items or {}, actions = spec.actions or {}, empty = text(spec.empty) or '' }
  local index = #w.items + 1
  for i, c in ipairs(w.items) do if c.id == after then index = i + 1 end end
  table.insert(w.items, index, control)
  w.by_id[spec.id] = control
end

local dispatch

local function values_of(w)
  local values = setmetatable({}, OBJECT)
  for _, c in ipairs(w.items) do if c.type == 'edit' then values[c.id] = c.value end end
  return values
end

local Window = {}
Window.__index = Window
function Window:emit(item, event, value)
  local data = { dialog = self.id, item = item, event = event, value = value, values = values_of(self) }
  S.at(0, function() dispatch('dialogEvent', data) end)
end
function Window:type(id, value)
  local c = assert(self.by_id[id], 'немає ' .. id)
  assert(c.enabled and c.visible, id .. ' недоступне')
  c.value = value
end
function Window:submit(id)
  local c = self.by_id[id]
  assert(c.enabled and c.submit, id .. ' не надсилається')
  self:emit(id, 'submit', c.value)
end
function Window:press(label)
  for _, c in ipairs(self.items) do
    if c.type == 'button' and c.label == label then
      assert(c.enabled and c.visible)
      self.focused = c.id -- двічі торкаються того, на чому фокус
      self:emit(c.id, 'click', NULL)
      if c.close then self:back() end
      return
    end
  end
  error('немає кнопки ' .. label)
end
-- Рядок списку, у назві якого є ці слова: двічі торкнутися або виконати дію з меню «Дії».
local function row_of(w, id, words)
  local c = w.by_id[id]
  assert(c.enabled and c.visible)
  for _, row in ipairs(c.rows) do if row.label:find(words, 1, true) then return c, row.value end end
  error('немає рядка ' .. words)
end
function Window:select(id, words)
  local _, value = row_of(self, id, words)
  self.focused = id
  self:emit(id, 'select', value)
end
function Window:action(id, words, action)
  local c, value = row_of(self, id, words)
  local known = false
  for _, a in ipairs(c.actions) do known = known or a == action end
  assert(known, 'немає дії ' .. action)
  self.focused = id
  self:emit(id, 'action', { action = action, value = value })
end
function Window:back()
  self.closed = true
  local data = { dialog = self.id, event = 'close', values = values_of(self) }
  S.at(0, function() dispatch('dialogEvent', data) end)
end
-- Усе, що видно, згори вниз.
function Window:screen()
  local lines = {}
  for _, c in ipairs(self.items) do
    if c.visible then
      lines[#lines + 1] = ({ heading = '# ', button = '[кнопка' .. (c.enabled and '' or ' вимкнена') .. '] ', edit = '[поле' .. (c.enabled and '' or ' вимкнене') .. '] ' })[c.type] or ''
      lines[#lines] = lines[#lines] .. (c.label ~= '' and c.label or c.hint) .. (c.type == 'edit' and ': ' .. c.value or '')
        .. (self.focused == c.id and '   <- фокус' or '')
      for _, row in ipairs(c.rows) do lines[#lines + 1] = '* ' .. row.label:gsub('\n', ' | ') end
      if c.type == 'items' and #c.rows == 0 then lines[#lines + 1] = c.empty end
    end
  end
  return table.concat(lines, '\n')
end

local function window(args)
  for i = #S.windows, 1, -1 do
    local w = S.windows[i]
    if w.id == args.dialog then return not w.closed and w or nil end
  end
end

-- Про зміни у вікні Android повідомляє подіями, не частіше ніж раз на 100 мс. Перша йде відразу, а
-- решта чекає і стає однією. Якщо змінилося кілька елементів, подія не належить жодному з них.
-- SandFly читає новий напис, лише коли подія належить елементу під фокусом. Повтору щойно сказаного
-- він тут не впізнає: напис на кнопці він бачить великими літерами.
local function note_change(w, id, relabelled)
  local waiting = w.change
  if waiting then
    if waiting.id ~= id then waiting.id = nil end
    waiting.relabelled = waiting.relabelled or relabelled
    return
  end
  w.change = { id = id, relabelled = relabelled }
  local function send()
    local change = w.change
    w.change, w.changed_at = nil, clock()
    if change.relabelled and change.id and change.id == w.focused and not w.closed then
      S.spoken[#S.spoken + 1] = string.format('%.1f SandFly: %s', clock() / 1000, w.by_id[change.id].label)
    end
  end
  local left = 100 - (clock() - (w.changed_at or -1000))
  if left <= 0 then send() else S.at(left, send) end
end

---------------------------------------------------------------------------------------------------
-- Виклики sf

local promises, open_promises, timers, watches = 0, 0, {}, {}

local function promise(ms, ok, value)
  promises = promises + 1
  open_promises = open_promises + 1
  local id = promises
  S.at(ms, function()
    open_promises = open_promises - 1
    dispatch('settle', ok and { id = id, ok = true, value = value } or { id = id, ok = false, error = value })
  end)
  return { promise = id }
end

local function read(path)
  local f = assert(io.open(path, 'rb'))
  local data = f:read('a')
  f:close()
  return data
end

S.source = read(arg[1])
do
  local body = assert(S.source:match('\nlocal manifest = (%b{})'), 'немає маніфесту')
  S.manifest = assert(load('return ' .. body, 'manifest', 't', {}))()
end
S.settings = {}
S.refuse = {} -- дозволи, яких не дали

local function need(permission, sandfly_screen)
  local has = false
  for _, p in ipairs(S.manifest.permissions) do has = has or p == permission end
  if not has or S.refuse[permission] then
    error('This script needs the ' .. permission .. ' permission. Add it to the manifest\'s permissions, or allow it.', 0)
  end
  if S.in_sandfly and sandfly_screen then error("Scripts can't use " .. permission .. " on SandFly's own screens", 0) end
end

local calls = {
  apiVersion = function() return 10 end,
  hooks = function() end,
  manifest = function() return S.manifest end,
  clock = function() return math.floor(clock()) end,
  log = function(a) S.log[#S.log + 1] = a.level .. ': ' .. a.message end,
  error = function(a) S.errors[#S.errors + 1] = a.where .. ': ' .. a.message end,
  speak = function(a)
    need('speech')
    S.spoken[#S.spoken + 1] = string.format('%.1f %s', clock() / 1000, a.text)
  end,
  ['timer.set'] = function(a)
    timers[a.id] = S.at(a.ms, function() timers[a.id] = nil dispatch('timer', { id = a.id }) end)
  end,
  ['timer.clear'] = function(a)
    for i, e in ipairs(queue) do if e == timers[a.id] then table.remove(queue, i) break end end
    timers[a.id] = nil
  end,
  ['settings.get'] = function(a)
    for _, s in ipairs(S.manifest.settings) do
      if s.key == a.key then
        local v = S.settings[a.key]
        if v == nil then v = s.default end
        if v == nil then v = ({ switch = false, text = '', number = 0 })[s.type] end
        if v == nil then
          local first = s.options[1]
          v = type(first) == 'table' and first.value or first
        end
        return v
      end
    end
    error('The manifest has no setting ' .. a.key, 0)
  end,
  ['storage.get'] = function(a)
    assert(#a.key >= 1 and #a.key <= 200)
    return S.storage[a.key] and { value = jdecode(S.storage[a.key]) } or nil
  end,
  ['storage.set'] = function(a)
    if a.value == nil or a.value == NULL then S.storage[a.key] = nil return end
    local text = jencode(a.value)
    local size = #a.key + utf8.len(text)
    for k, v in pairs(S.storage) do if k ~= a.key then size = size + #k + utf8.len(v) end end
    if size > S.storage_limit then error('Storage is full', 0) end
    S.storage[a.key] = text
  end,
  ['storage.keys'] = function()
    local list = setmetatable({}, ARRAY)
    for k in pairs(S.storage) do list[#list + 1] = k end
    return list
  end,
  ['commands.list'] = function()
    local list = setmetatable({}, ARRAY)
    for i, c in ipairs(S.phone.commands) do list[i] = { id = c.id, title = c.title, category = c.category } end
    return list
  end,
  ['clipboard.set'] = function(a)
    need('clipboard')
    assert(a.text ~= '', 'порожній текст очистив би буфер')
    S.clipboard = a.text
  end,
  ['device.volume'] = function(a) return assert(S.phone.volume[a.stream], 'Unknown stream ' .. tostring(a.stream)) end,
  ['device.ringerMode'] = function() return S.phone.ringer end,
  ['proxy.watch'] = function() watches[#watches + 1] = true return #watches end,
  ['proxy.done'] = function(a) watches[a.id] = nil end,
  fetch = function(a)
    need('network')
    assert(a.url:find('^https://'), 'не https')
    local request = { url = a.url, method = a.method, headers = a.headers, raw = a.body, timeout = a.timeout, at = clock() }
    S.requests[#S.requests + 1] = request
    -- Помилку звідси скрипт перехопив би сам, і сценарій її не помітив би. Тому записуємо її окремо.
    local ok, reply = pcall(function()
      request.body = jdecode(a.body)
      if S.check then S.check(request) end
      return S.answer(#S.requests, request)
    end)
    if not ok then
      S.errors[#S.errors + 1] = 'ПЕРЕВІРКА ЗАПИТУ: ' .. tostring(reply)
      error(reply, 0)
    end
    if reply.error then return promise(reply.ms or 100, false, 'Network error: ' .. reply.error) end
    return promise(reply.ms or 2000, true, { status = reply.status or 200, statusText = '', url = a.url,
      headers = setmetatable(reply.headers or {}, OBJECT), body = reply.body })
  end,
  ['ui.dialog'] = function(a)
    need('dialogs', true)
    local w = setmetatable({ id = a.dialog, title = S.manifest.name .. ': ' .. a.title, items = {}, by_id = {} }, Window)
    assert(#a.items >= 1 and #a.items <= 50)
    for _, item in ipairs(a.items) do add_control(w, item) end
    S.windows[#S.windows + 1] = w
    -- SandFly за пів секунди ставить фокус на перше, що може прочитати, крім назви вікна.
    -- Напис поля (label) стоїть окремо, перед самим полем.
    if S.phone.focuses_windows == false then return end
    S.at(700, function()
      if w.closed or w.focused then return end
      for _, c in ipairs(w.items) do
        if c.visible and (c.type ~= 'label' or c.label ~= '') then
          w.focused = c.type == 'edit' and c.label ~= '' and 'напис перед ' .. c.id or c.id
          return
        end
      end
    end)
  end,
  ['ui.update'] = function(a)
    local w = window(a)
    local c = w and w.by_id[a.item]
    if not c then return end
    for k in pairs(a.props) do assert(({ value = 1, label = 1, enabled = 1, visible = 1, items = 1 })[k], 'дивна зміна ' .. k) end
    if a.props.label ~= nil then
      c.label = tostring(a.props.label)
      note_change(w, c.id, true)
    end
    if a.props.value ~= nil then c.value = tostring(a.props.value) end
    if a.props.items ~= nil then c.rows = a.props.items end
    if a.props.enabled ~= nil and a.props.enabled ~= c.enabled then
      c.enabled = a.props.enabled
      -- Поле складається з трьох частин: рамки, напису й самого поля.
      for _, part in ipairs(c.type == 'edit' and { ' рамка', ' напис', '' } or { '' }) do note_change(w, c.id .. part) end
    end
    if a.props.visible ~= nil and a.props.visible ~= c.visible then
      c.visible = a.props.visible
      note_change(w, c.id)
    end
  end,
  ['ui.add'] = function(a) local w = window(a) if w then add_control(w, a.item, a.after) end end,
  ['ui.remove'] = function(a)
    local w = window(a)
    if not w then return end
    w.by_id[a.item] = nil
    for i, c in ipairs(w.items) do if c.id == a.item then table.remove(w.items, i) break end end
  end,
  ['ui.focus'] = function(a)
    local w = window(a)
    if not w then return end
    if not w.by_id[a.item] or not w.by_id[a.item].visible then S.errors[#S.errors + 1] = 'Фокус на невидиме ' .. a.item end
    S.at(20, function()
      if w.closed or w.focused == a.item then return end
      w.moved = (w.moved or 0) + 1
      w.focused = a.item
    end)
  end,
  ['ui.close'] = function(a) local w = window(a) if w then w:back() end end,
}

local function host_call(method, args)
  local call = calls[method]
  if not call then return false, 'Стенд не знає ' .. method end
  local ok, result = pcall(call, args and jdecode(args) or {})
  if not ok then return false, (tostring(result):gsub('^[^:]+:%d+: ', '')) end
  if result == nil then return true, nil end
  return true, jencode(result)
end

local function overtime() return entered ~= nil and cpu() - entered > 2000 end

function dispatch(kind, data)
  if S.unloaded then return end
  local ok, message = pcall(jencode, { type = kind, data = data })
  assert(ok, message)
  enter(__sf_dispatch, message)
end

-- Чи може SandFly вивантажити скрипт: ні вікон, ні очікувань, ні таймерів, ні proxy.
function S.idle()
  for _, w in ipairs(S.windows) do if not w.closed then return false, 'відкрите вікно' end end
  if open_promises > 0 then return false, 'незавершений запит' end
  if next(timers) then return false, 'таймер' end
  if next(watches) then return false, 'proxy' end
  return true
end

function S.command(id) S.at(0, function() dispatch('command', { id = id or 'open', via = 'menu', user = true }) end) end
function S.window()
  for i = #S.windows, 1, -1 do if not S.windows[i].closed then return S.windows[i] end end
  return S.windows[#S.windows]
end

-- SandFly вивантажує скрипт і завантажує знову в новій, чистій Lua. Тут її роль грають глобальні імена.
local clean, libraries = {}, {}
for k, v in pairs(_G) do
  clean[k] = v
  if type(v) == 'table' and v ~= _G and v ~= java then
    libraries[v] = {}
    for name, f in pairs(v) do libraries[v][name] = f end
  end
end
local type_metatable = debug.getmetatable

function S.load()
  for k in pairs(_G) do if clean[k] == nil then rawset(_G, k, nil) end end
  for k, v in pairs(clean) do rawset(_G, k, v) end
  for library, functions in pairs(libraries) do for name, f in pairs(functions) do library[name] = f end end
  type_metatable('').__metatable = nil
  local prelude = assert(loadfile((arg[0]:match('^(.*[/\\])') or './') .. 'ref/prelude.lua'))
  prelude(host_call, function() return nil end, overtime, java ~= nil, S.memory or 32 * 1024,
    function() end, function() end)
  enter(__sf_main, S.source, 'main.lua')
end

return S
