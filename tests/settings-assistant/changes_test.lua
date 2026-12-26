-- Сценарії зміни: assistant_test.lua завантажує цей файл і передає свої помічні функції.
local T, H = ...
local S, SHOW, has, check, same = H.S, H.SHOW, H.has, H.check, H.same
local claude, text, use, results, item_id = H.claude, H.text, H.use, H.results, H.item_id
local start, ask, show, finish, no_errors, add_item = H.start, H.ask, H.show, H.finish, H.no_errors, H.add_item
local SPEECH, M, B, C = H.SPEECH, H.M, H.B, H.C

local OPEN = { claude_api_key = 'CLAUDE-KEY', allowChanges = true, hideTexts = false }
local HIDE = { claude_api_key = 'CLAUDE-KEY', allowChanges = true }

---------------------------------------------------------------------------------------------------
-- Помічні функції

-- ШІ по черзі викликає дії { назва, що передає або функція від запиту }, а тоді відповідає «Готово».
-- Рядок замість дії — готова відповідь. Повертає список того, що сказав йому скрипт.
local function ai(...)
  local steps, told = { ... }, {}
  S.answer = function(n, r)
    local last = r.body.messages[#r.body.messages].content
    if type(last) == 'table' then for _, x in ipairs(results(r)) do told[#told + 1] = x end end
    local step = steps[n]
    if not step then return text('Готово') end
    if type(step) == 'string' then return text(step) end
    if type(step) == 'function' then return step(r) end
    local input = step[2]
    if type(input) == 'function' then input = input(r) end
    return claude('[' .. use('toolu_' .. n, step[1], S.encode(setmetatable(input or {}, S.OBJECT))) .. ']', 'tool_use')
  end
  return told
end

-- { назва пункту, значення, … } → settings для change.
local function settings(...)
  local pairs_ = { ... }
  return function(r)
    local list = {}
    for i = 1, #pairs_, 2 do
      local number = type(pairs_[i]) == 'number' and pairs_[i] or item_id(r, pairs_[i])
      list[#list + 1] = { number = number, value = pairs_[i + 1] }
    end
    return { settings = list }
  end
end

local function lines_of(w)
  local lines = {}
  for _, c in ipairs(w.items) do if c.type == 'label' then lines[#lines + 1] = c.label end end
  return lines
end

-- Чекає на вікно згоди й перевіряє його рядки.
local function request(lines, title, buttons)
  S.run(8000)
  local w = S.window()
  show('запит')
  same(w.title, 'Помічник налаштувань: ' .. (title or 'Зробити ці зміни?'), 'заголовок запиту')
  if lines then same(table.concat(lines_of(w), '\n'), table.concat(lines, '\n'), 'рядки запиту') end
  same(w.focused, 'line1', 'фокус на першому рядку')
  local last = #w.items
  buttons = buttons or { 'Змінити', 'Не змінювати' }
  same(w.items[last - 1].label .. '|' .. w.items[last].label, table.concat(buttons, '|'), 'кнопки внизу')
  return w
end
local function undo_request(lines) return request(lines, 'Скасувати останню зміну?', { 'Скасувати зміну', 'Лишити як є' }) end

local function button() return S.windows[1].by_id.undo end

-- Усе, що записано на телефоні, одним текстом.
local function state()
  local list = {}
  for k, v in pairs(S.phone.values) do
    if type(v) == 'table' then
      local items = { table.unpack(v.items) }
      table.sort(items)
      v = '{' .. table.concat(items, '|') .. '}'
    end
    list[#list + 1] = k .. ' = ' .. (math.type(v) or type(v)) .. ' ' .. tostring(v)
  end
  table.sort(list)
  return table.concat(list, '\n')
end

local function values_are(written)
  for key, value in pairs(written) do
    local now = S.phone.values[key]
    if value == 'немає' then
      same(now, nil, key .. ' прибрано')
    elseif type(value) == 'table' then
      local items = { table.unpack(now.items) }
      table.sort(items)
      same(table.concat(items, '|'), table.concat(value, '|'), key)
    else
      same(now, value, key)
      same(math.type(now), math.type(value), 'вид числа ' .. key)
    end
  end
end

-- Однаковий текст для однакових таблиць, хоч би в якому порядку стояли поля.
local function canon(v)
  if type(v) ~= 'table' then return S.encode(v) end
  local list = {}
  if getmetatable(v) == S.ARRAY or #v > 0 then
    for i, x in ipairs(v) do list[i] = canon(x) end
    return '[' .. table.concat(list, ',') .. ']'
  end
  for k, x in pairs(v) do list[#list + 1] = k .. ':' .. canon(x) end
  table.sort(list)
  return '{' .. table.concat(list, ',') .. '}'
end
-- Запис JSON має саме такий вміст.
local function json_is(key, expected)
  same(canon(S.decode(S.phone.values[key])), canon(expected), key)
end

-- Уся дорога: прохання, запит, згода, перевірка записаного, скасування. Повертає, що почув ШІ.
-- first — що ШІ робить перед зміною; written може бути функцією, яка сама все перевіряє.
local function full(input, lines, written, back, options, first)
  local steps = first or {}
  steps[#steps + 1] = { 'change', input }
  local told = ai(table.unpack(steps))
  start(options or OPEN)
  local before = state()
  ask('Зміни')
  request(lines)
  same(state(), before, 'до згоди нічого не записано')
  same(#S.writes, 0, 'до згоди нічого не записано')
  S.window():press('Змінити')
  S.run(20000)
  show('після зміни')
  same(told[#told].content, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  check(has(table.concat(S.spoken, '|'), ' Змінено'), 'сказано голосом')
  if type(written) == 'function' then written() else values_are(written) end
  check(has(S.window():screen(), 'Готово   <- фокус'), 'відповідь')
  check(button().visible and button().enabled, 'кнопка скасування є')
  S.window():press('Скасувати останню зміну')
  undo_request(back)
  S.window():press('Скасувати зміну')
  S.run(3000)
  same(state(), before, 'усе як було')
  check(has(S.spoken[#S.spoken], 'Скасовано'), S.spoken[#S.spoken])
  check(not button().visible, 'скасовувати більше нічого')
  same(S.window().focused, 'question', 'фокус не лишився на зниклій кнопці')
  finish()
  no_errors()
  return told
end

-- Прохання, яке скрипт відхиляє, нічого не питаючи в людини. parts — що має почути ШІ.
local function refused(input, parts, options, first)
  local steps, before = first or {}, nil
  steps[#steps + 1] = { 'change', function(r)
    local given = type(input) == 'function' and input(r) or input
    before = state()
    return given
  end }
  local told = ai(table.unpack(steps))
  start(options or OPEN)
  ask('Зміни')
  S.run(20000)
  local last = told[#told]
  if SHOW then print(last.content) end
  same(#S.windows, 1, 'запиту не було')
  for _, part in ipairs(parts) do check(has(last.content, part), last.content .. '\n  треба: ' .. part) end
  same(last.is_error, true, 'це відмова')
  same(state(), before, 'нічого не змінено')
  same(#S.writes, 0, 'нічого не записано')
  check(not button().visible, 'скасовувати нічого')
  finish()
  no_errors()
end

---------------------------------------------------------------------------------------------------
-- Налаштування

function T.change_switch()
  full(settings('Озвучувати час', 'увімкнено'), { 'Мовлення, Озвучувати час: було «вимкнено», стане «увімкнено».' },
    { pref_speak_time = true }, { 'Мовлення, Озвучувати час: зараз «увімкнено», стане «вимкнено».' }, HIDE)
end

function T.change_list()
  full(settings('Пунктуація', ' уся '), { 'Мовлення, Пунктуація: було «Більшість», стане «Уся».' },
    { pref_punctuation = '0' }, { 'Мовлення, Пунктуація: зараз «Уся», стане «Більшість».' }, HIDE)
end

-- Записано число, а варіант із того самого списку — слово. Перевірка SandFly такого не пропускає.
function T.change_number_to_word()
  S.phone.entries[7].choices = { { '0', 'Одразу' }, { '1', 'За хвилину' }, { 'until_stopped', 'Ніколи' } }
  full(settings('Пунктуація', 'Ніколи'), { 'Мовлення, Пунктуація: було «За хвилину», стане «Ніколи».' },
    { pref_punctuation = 'until_stopped' }, { 'Мовлення, Пунктуація: зараз «Ніколи», стане «За хвилину».' }, HIDE)
end

-- Запису ще немає: після скасування його знову не має бути.
function T.change_never_set()
  full(settings('Емодзі', 'Ні'), { 'Мовлення, Емодзі: було «Так», стане «Ні».' }, { pref_emoji = 'b' },
    { 'Мовлення, Емодзі: зараз «Ні», стане «Так».' }, HIDE)
end

function T.change_to_default()
  full(settings('Пунктуація', 'Типово'), { 'Мовлення, Пунктуація: було «Більшість», стане «Уся».' }, { pref_punctuation = 'немає' },
    { 'Мовлення, Пунктуація: зараз «Уся», стане «Більшість».' }, HIDE)
end

function T.change_several_options()
  S.phone.values.pref_included = S.set({ 'time' })
  full(settings('Що озвучувати', 'Заряд; Час;Заряд'), { 'Мовлення, Що озвучувати: було «Час», стане «Заряд; Час».' },
    { pref_included = { 'battery', 'time' } }, { 'Мовлення, Що озвучувати: зараз «Заряд; Час», стане «Час».' }, HIDE)
end

function T.change_to_no_options()
  S.phone.values.pref_included = S.set({ 'time' })
  full(settings('Що озвучувати', ''), { 'Мовлення, Що озвучувати: було «Час», стане «нічого не вибрано».' },
    { pref_included = {} }, { 'Мовлення, Що озвучувати: зараз «нічого не вибрано», стане «Час».' }, HIDE)
end

-- Записаного пункту немає серед варіантів, але видно його повністю: він лишається.
function T.change_keeps_unknown_option()
  full(settings('Що озвучувати', 'ТАЄМНИЙ ПУНКТ; Заряд'), { 'Мовлення, Що озвучувати: було «ТАЄМНИЙ ПУНКТ; Час», стане «Заряд; ТАЄМНИЙ ПУНКТ».' },
    { pref_included = { 'battery', 'ТАЄМНИЙ ПУНКТ' } }, { 'Мовлення, Що озвучувати: зараз «Заряд; ТАЄМНИЙ ПУНКТ», стане «ТАЄМНИЙ ПУНКТ; Час».' })
end

function T.change_text()
  full(settings('Моє привітання', 'Вітаю «всіх»', 'Мій код', '555'),
    { 'Мовлення, Моє привітання: було «ТАЄМНЕ ПРИВІТАННЯ», стане «Вітаю «всіх»». Це значення скрипт перевірити не може.',
      'Мовлення, Мій код: було «1234987», стане «555». Це значення скрипт перевірити не може.' },
    { pref_greeting = 'Вітаю «всіх»', pref_code = '555' },
    { 'Мовлення, Моє привітання: зараз «Вітаю «всіх»», стане «ТАЄМНЕ ПРИВІТАННЯ».', 'Мовлення, Мій код: зараз «555», стане «1234987».' })
end

function T.change_sliders()
  H.add_sliders()
  S.phone.values.pref_speech_volume = '65'
  full(settings('Гучність мовлення', '80%', 'Темп мовлення', '115', 'Висота тону мовлення', '100', 'Гучність відгуку', '5 %', 'Сила вібрації', '40'),
    { 'Мовлення, Гучність мовлення: було «65%», стане «80%».', 'Мовлення, Темп мовлення: було «100%», стане «115%».',
      'Мовлення, Гучність відгуку: було «50%», стане «5%».', 'Мовлення, Сила вібрації: було «100%», стане «40%».' },
    { pref_speech_volume = '80', pref_rate_volume = '1.15', pref_soundback_volume = '5', pref_vibration_strength = 40, pref_pitch_volume = 'немає' },
    { 'Мовлення, Гучність мовлення: зараз «80%», стане «65%».', 'Мовлення, Темп мовлення: зараз «115%», стане «100%».',
      'Мовлення, Гучність відгуку: зараз «5%», стане «50%».', 'Мовлення, Сила вібрації: зараз «40%», стане «100%».' }, HIDE)
end

function T.change_times()
  local n = { 'Сповіщення', 'Тихі години' }
  add_item('Початок', n, 'pref_notification_quiet_start', M .. 'AccessibilitySuitePreference')
  add_item('Кінець', n, 'pref_notification_quiet_end', M .. 'AccessibilitySuitePreference')
  S.phone.values.pref_notification_quiet_start = 1320
  full(settings('Початок', '23:05', 'Кінець', '7:30'),
    { 'Сповіщення, Тихі години, Початок: було «22:00», стане «23:05».',
      'Сповіщення, Тихі години, Кінець: було «не змінювали, типове визначає сама SandFly», стане «7:30».' },
    { pref_notification_quiet_start = 1385, pref_notification_quiet_end = 450 },
    { 'Сповіщення, Тихі години, Початок: зараз «23:05», стане «22:00».',
      'Сповіщення, Тихі години, Кінець: зараз «7:30», стане «не змінювали, типове визначає сама SandFly».' }, HIDE)
end

function T.change_one_of()
  H.add_one_of()
  full(settings('Торкнутися', 'вибрано', 'Синій', 'Вибрано', 'Лише мовлення', 'вибрано', '0,25 секунди', 'вибрано'),
    { 'Метод набору тексту: було «Підняти палець», стане «Торкнутися».', 'Колір: було «Типовий», стане «Синій».',
      'Стиль оголошень: було «Мовлення й звук», стане «Лише мовлення».', 'Затримка під час введення: було «0,3 секунди (типово)», стане «0,25 секунди».' },
    { pref_typing_confirmation = '4', pref_border_color_key = -16776961, pref_text_formatting_announcement_mode_key = 'SPEECH', pref_typing_focus_time_out_key = '250' },
    { 'Метод набору тексту: зараз «Торкнутися», стане «Підняти палець».', 'Колір: зараз «Синій», стане «Типовий».',
      'Стиль оголошень: зараз «Лише мовлення», стане «Мовлення й звук».', 'Затримка під час введення: зараз «0,25 секунди», стане «0,3 секунди (типово)».' }, HIDE)
end

-- Разом із синтезатором скидаються мова й голос; скасування повертає все.
local function add_engine()
  H.add_lists()
  add_item('Мова', SPEECH, 'pref_tts_language', 'ListPreference', { defaultValue = '' })
  S.phone.values.pref_tts_language, S.phone.values.pref_tts_voice = 'uk_UA', 'uk-ua-x-hfd'
end
function T.change_engine()
  add_engine()
  full(settings('Синтезатор', 'com.rhvoice'),
    { 'Мовлення, Синтезатор: було «com.google.android.tts (так записано в SandFly)», стане «com.rhvoice (так записано в SandFly)». '
      .. 'Це значення скрипт перевірити не може. Разом із синтезатором скидаються мова й голос.' },
    { pref_tts_engine = 'com.rhvoice', pref_tts_language = 'немає', pref_tts_voice = 'немає' },
    { 'Мовлення, Синтезатор: зараз «com.rhvoice (так записано в SandFly)», стане «com.google.android.tts (так записано в SandFly)».' }, HIDE)
end
for i, order in ipairs({ { 'Голос', 'anna', 'Синтезатор', 'com.rhvoice' }, { 'Синтезатор', 'com.rhvoice', 'Голос', 'anna' } }) do
  T['change_engine_and_voice_' .. i] = function()
    add_engine()
    full(settings(table.unpack(order)), nil, { pref_tts_engine = 'com.rhvoice', pref_tts_language = 'немає', pref_tts_voice = 'anna' }, nil, HIDE)
  end
end
function T.change_engine_to_default()
  add_engine()
  full(settings('Синтезатор', 'типово'),
    { 'Мовлення, Синтезатор: було «com.google.android.tts (так записано в SandFly)», стане «не змінювали, типове визначає сама SandFly». '
      .. 'Разом із синтезатором скидаються мова й голос.' },
    { pref_tts_engine = 'немає', pref_tts_language = 'немає', pref_tts_voice = 'немає' }, nil, HIDE)
end

---------------------------------------------------------------------------------------------------
-- Чого скрипт не робить

function T.change_nothing_new()
  H.add_one_of()
  local told = ai({ 'change', settings('Озвучувати час', 'вимкнено', 'Пунктуація', 'Більшість', 'Емодзі', 'так', 'Підняти палець', 'вибрано', 'Провести пальцем угору', 'PREVIOUS') })
  start(HIDE)
  ask('Зміни')
  S.run(20000)
  same(told[1].content, 'Нічого не змінено: усе вже саме так.', 'що сказано ШІ')
  same(told[1].is_error, nil, 'не помилка')
  same(#S.writes, 0, 'нічого не записано')
  same(#S.windows, 1, 'запиту не було')
  finish()
  no_errors()
end

-- Одна помилка скасовує все, і ШІ чує про всі помилки відразу.
function T.change_wrong_values()
  H.add_sliders()
  H.add_one_of()
  add_item('Початок', { 'Тихі години' }, 'pref_notification_quiet_start', M .. 'AccessibilitySuitePreference')
  refused(settings('Озвучувати час', 'так', 'Пунктуація', 'Жодна', 'Що озвучувати', 'Час; Погода', 'Гучність мовлення', '101', 'Темп мовлення', 'швидше',
    'Висота тону мовлення', '19.5', 'Початок', '24:00', 'Торкнутися', 'увімкнено', 'Озвучувати пароль', 'вимкнено', 99999, 'увімкнено',
    'Провести пальцем угору', 'ЛЕТІТИ', 'Озвучувати час', 'увімкнено'), {
    'Нічого не змінено. Виправ і передай усе ще раз:\n',
    'Озвучувати час: value має бути «увімкнено» або «вимкнено».', 'Пунктуація: варіанта «Жодна» немає. Усі варіанти показує read_settings.',
    'Що озвучувати: варіанта «Погода» немає.', 'Гучність мовлення: value має бути цілим числом від 1 до 100, у відсотках.',
    'Темп мовлення: value має бути цілим числом від 10 до 600', 'Висота тону мовлення: value має бути цілим числом від 20 до 200',
    'Початок: value має бути часом від 0:00 до 23:59.', 'Торкнутися: щоб вибрати цей варіант, value має бути «вибрано».',
    'Пункту 99999 у переліку немає.', 'Провести пальцем угору: команди «ЛЕТІТИ» немає. Внутрішні імена команд показує find_commands.',
    'Озвучувати час: його названо двічі.' })
end

function T.change_two_of_one_screen()
  H.add_one_of()
  refused(settings('Торкнутися', 'вибрано', 'Двічі торкнутися', 'вибрано'), { 'Двічі торкнутися: його названо двічі.' })
end

function T.change_same_names()
  S.phone.entries[7].choices = { { '0', 'Уся' }, { '1', 'Більшість' }, { '2', 'уся' } }
  refused(settings('Пунктуація', 'Уся'), { 'варіантів із назвою «Уся» кілька. Який із них потрібен, скрипт не знає.' })
end

function T.change_hidden_texts()
  refused(settings('Моє привітання', 'Вітаю', 'Що озвучувати', 'Час'), {
    'Моє привітання: це текст людини, і його приховано. Щоб ти міг його змінити, треба вимкнути «Не надсилати мої тексти» в налаштуваннях скрипту.',
    'Що озвучувати: це текст людини, і його приховано.' }, HIDE)
end

function T.change_long_text()
  S.phone.values.pref_greeting = string.rep('ї', 1001)
  refused(settings('Моє привітання', 'Вітаю', 'Мій код', string.rep('9', 1001)), {
    'Моє привітання: значення задовге, ти бачиш не все. Людина може змінити його сама на екрані «Мовлення».', 'Мій код: значення задовге, можна до 1000 знаків.' })
end

function T.change_not_allowed_items()
  H.add_one_of()
  add_item('Ключ каналу', { 'NVDA Remote' }, 'pref_nvda_remote_channel_key', 'EditTextPreference')
  add_item('Набір жестів', { 'Жести' }, 'pref_gesture_layout', 'ListPreference', { defaultValue = 'sandfly' }, { choices = { { 'sandfly', 'SandFly' }, { 'voiceover', 'VoiceOver' } } })
  add_item('Другий набір жестів', { 'Жести' }, 'pref_gesture_set_key', 'ListPreference', { defaultValue = '0' }, { choices = { { '0', '0' }, { '1', '1' } } })
  add_item('Клавіші з вимкненим екраном', { 'Клавіші' }, 'pref_volume_keys_screen_off', M .. 'AccessibilitySuiteSwitchPreference')
  add_item('Детальні описи', { 'Описи' }, 'pref_detailed_image_description_key', M .. 'AccessibilitySuiteSwitchPreference')
  add_item('Дерево вузлів', { 'Розробник' }, 'pref_tree_debug', M .. 'AccessibilitySuiteSwitchPreference', nil, { screen = B .. 'DeveloperPrefFragment' })
  add_item('Конфіденційний вміст', { 'Сповіщення' }, 'pref_notification_sensitive_content', 'CommandSwitchPreference', { persistent = 'false' })
  add_item('Недоступний перемикач', { 'Сповіщення' }, 'pref_closed', 'CommandSwitchPreference')
  S.phone.unreadable.pref_closed = true
  refused(settings('Ключ API Gemini', 'x', 'Ключ каналу', 'x', 'Набір жестів', 'VoiceOver', 'Другий набір жестів', '1', 'Клавіші з вимкненим екраном', 'увімкнено', 'Детальні описи', 'увімкнено',
    'Дерево вузлів', 'увімкнено', '2 секунди', 'вибрано', 'Конфіденційний вміст', 'увімкнено', 'Недоступний перемикач', 'увімкнено', 'Гучність медіа', '3',
    'Режим звуку', 'беззвучний режим', 'Довідка', 'x', 'Мовлення', 'x', 'Нове', '1', 'Коефіцієнт', '2', 'Провести двома пальцями вгору', 'NEXT'), {
    'Ключ API Gemini: скрипт цього не міняє, бо це ключ доступу або пароль. Людина може зробити це сама на екрані «Сервіси ШІ».',
    'Ключ каналу: скрипт цього не міняє, бо це ключ доступу або пароль.',
    'Набір жестів: скрипт цього не міняє, бо разом із набором міняються дії відразу всіх жестів.',
    'Другий набір жестів: скрипт цього не міняє, бо разом із набором міняються дії відразу всіх жестів.',
    'Клавіші з вимкненим екраном: скрипт цього не міняє, бо SandFly має спершу отримати дозвіл Shizuku.',
    'Детальні описи: скрипт цього не міняє, бо SandFly має спершу спитати згоди на роботу з Gemini.',
    'Дерево вузлів: скрипт цього не міняє, бо це налаштування розробника. Людина може зробити це сама на екрані «Розробник».',
    '2 секунди: скрипт цього не міняє, бо разом із затримкою міняється й активація дотиком.',
    'Конфіденційний вміст: скрипт цього не міняє, бо SandFly не дає скриптам його змінити.',
    'Недоступний перемикач: скрипт цього не міняє, бо SandFly не дає скриптам його змінити.',
    'Гучність медіа: гучності й режиму звуку самого телефону помічник не міняє.', 'Режим звуку: гучності й режиму звуку самого телефону помічник не міняє.',
    'Довідка: скрипт цього не міняє, бо це екран або кнопка.', 'Мовлення: скрипт цього не міняє, бо це екран, кнопка або пункт, якого скрипт не знає.',
    'Нове: скрипт цього не міняє', 'Коефіцієнт: скрипт цього не міняє',
    'Провести двома пальцями вгору: скрипт цього не міняє, бо SandFly не обробляє цього жесту: ним прокручують вміст додатків.' })
end

-- Повзунок, меж якого скрипт не знає.
function T.change_unknown_slider()
  refused(settings('Темп мовлення', '200'), { 'Темп мовлення: скрипт не знає меж цього повзунка.' })
end

-- SandFly сама каже, що значення не того виду.
function T.change_wrong_type()
  S.phone.values.pref_speak_time = 'так'
  refused(settings('Озвучувати час', 'увімкнено', 'Пауза', 'довга'), { 'Озвучувати час: SandFly не приймає такого значення.', 'Пауза: SandFly не приймає такого значення.' })
  check(has(table.concat(S.log, '\n'), 'SandFly не приймає значення для default/pref_pause'), 'у журналі видно, для чого')
end

function T.change_bad_input()
  local told = ai({ 'change' }, { 'change', { settings = 'усе' } }, { 'change', { settings = { number = 1, value = 'x' } } }, { 'change', { macros = '{"name":"x","steps":[]}' } },
    { 'change', { macros = '[{' } }, { 'change', { macros = '', settings = setmetatable({}, S.ARRAY) } })
  start(OPEN)
  ask('Зміни')
  S.run(60000)
  for i, part in ipairs({ 'передай, що змінити, у settings, menus або macros', 'settings має бути списком', 'settings має бути списком', 'macros має бути списком',
    'macros має бути списком', 'macros має бути списком' }) do
    check(told[i].is_error and has(told[i].content, 'Нічого не змінено: ' .. part), i .. ': ' .. told[i].content)
  end
  finish()
  no_errors()
end

-- Без дозволу ШІ не знає про зміну, а якщо все ж спробує, нічого не вийде.
function T.change_is_off()
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') }, { 'read_macros' }, { 'read_menus' }, { 'find_commands', { query = 'читати' } })
  start({ claude_api_key = 'CLAUDE-KEY' })
  ask('Зміни')
  S.run(30000)
  for i = 1, 3 do same(told[i].content, 'Такої дії немає.', 'дія ' .. i) end
  check(not has(told[4].content, 'READ_FROM_TOP'), 'внутрішніх імен не видно')
  local system = H.system_of(S.requests[1])
  check(has(system, 'Змінювати налаштування ти зараз не можеш.') and has(system, 'якщо ввімкнути «Дозволити зміни»'), 'сказано, як дозволити')
  check(not has(system, 'через change') and not has(system, '%s'), 'про зміну не сказано')
  same(#S.writes, 0, 'нічого не записано')
  finish()
  no_errors()
end
function T.change_is_on()
  local told = ai({ 'find_commands', { query = 'читати від початку' } })
  start(HIDE)
  ask('?')
  S.run(30000)
  check(has(told[1].content, 'Читати від початку = READ_FROM_TOP (Читання): '), told[1].content)
  local system = H.system_of(S.requests[1])
  check(has(system, 'зроби це через change') and not has(system, 'ти зараз не можеш') and not has(system, '%s'), 'вказівки про зміну')
  finish()
  no_errors()
end

---------------------------------------------------------------------------------------------------
-- Відмова людини й збої

for name, answer in pairs({ button = function(w) w:press('Не змінювати') end, back = function(w) w:back() end }) do
  T['change_refused_by_' .. name] = function()
    local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
    start(HIDE)
    local before = state()
    ask('Зміни')
    answer(request())
    S.run(20000)
    same(told[1].content, 'Людина не погодилася. Нічого не змінено.', 'що сказано ШІ')
    same(state(), before, 'нічого не змінено')
    same(#S.writes, 0, 'нічого не записано')
    same(S.storage.history, nil, 'нічого не запам\'ятано')
    check(not button().visible, 'скасовувати нічого')
    check(has(S.window():screen(), 'Готово   <- фокус'), 'відповідь')
    finish()
    no_errors()
  end
end

function T.change_storage_full()
  S.storage_limit = 20
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  same(told[1].content, 'Нічого не змінено: не вдалося запам\'ятати старих значень, щоб потім їх повернути.', 'що сказано ШІ')
  same(#S.writes, 0, 'нічого не записано')
  same(S.phone.values.pref_speak_time, false, 'не змінено')
  check(not button().visible, 'скасовувати нічого')
  finish()
  no_errors()
end

-- SandFly не взяла значення: скрипт не каже, що змінив.
function T.change_not_kept()
  S.phone.stubborn.pref_speak_time = true
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, але SandFly не змінила цього: Мовлення, Озвучувати час.', 'що сказано ШІ')
  check(has(table.concat(S.spoken, '|'), 'Не все вдалося змінити'), 'сказано голосом')
  check(not button().visible, 'скасовувати нічого')
  finish()
  no_errors()
end
function T.change_partly_kept()
  S.phone.stubborn.pref_speak_time = true
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено', 'Пунктуація', 'Уся') })
  start(HIDE)
  local before = state()
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, але SandFly не змінила цього: Мовлення, Озвучувати час. Решту змінено.', 'що сказано ШІ')
  S.window():press('Скасувати останню зміну')
  undo_request({ 'Мовлення, Пунктуація: зараз «Уся», стане «Більшість».' }):press('Скасувати зміну')
  S.run(3000)
  same(state(), before, 'усе як було')
  finish()
  no_errors()
end
-- Назву профілю бачить лише людина, навіть коли змінити не вдалося.
function T.change_not_kept_in_profile()
  H.add_gesture_profiles('abc-1')
  S.phone.stubborn.pref_gesture_profiles = true
  local told = ai({ 'change', settings('Провести пальцем угору', 'DESCRIBE_IMAGE') })
  start(HIDE)
  ask('Зміни')
  request({ 'Жести, Жести одним пальцем, Провести пальцем угору, у профілі жестів «ТАЄМНИЙ ПРОФІЛЬ»: було «Історія буфера обміну», стане «Описати зображення».' }):press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, але SandFly не змінила цього: Жести, Жести одним пальцем, Провести пальцем угору.', 'що сказано ШІ')
  finish()
  no_errors()
end

function T.change_write_error()
  S.phone.write_fails = true
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  same(told[1].content, 'Не вийшло: у скрипті або в SandFly сталася помилка.', 'що сказано ШІ')
  check(has(table.concat(S.log, '\n'), 'IllegalStateException'), 'подробиці в журналі')
  finish()
  no_errors()
end

-- Поки людина читала запит, те саме змінили в SandFly.
function T.change_meanwhile()
  local told = ai({ 'change', settings('Пунктуація', 'Уся') })
  start(HIDE)
  ask('Зміни')
  local w = request()
  S.phone.values.pref_punctuation = '2'
  w:press('Змінити')
  S.run(20000)
  same(told[1].content, 'Нічого не змінено: доки людина відповідала, у SandFly щось змінилося. Прочитай значення знову.', 'що сказано ШІ')
  same(S.phone.values.pref_punctuation, '2', 'лишилося, як поставила людина')
  finish()
  no_errors()
end

-- Людина відкрила екран SandFly, і вікно згоди показати не можна.
function T.change_in_sandfly()
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  S.in_sandfly = true
  S.run(20000)
  same(told[1].content, 'На екранах самого SandFly помічник не відкривається. Вийдіть із них і спробуйте ще раз.', 'що сказано ШІ')
  same(#S.writes, 0, 'нічого не записано')
  finish()
  no_errors()
end

-- Людина довго думає: час на відповідь не спливає, і «Ще чекаю» не звучить.
function T.change_slow_human()
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  local w = request()
  local spoken = #S.spoken
  S.run(900000)
  same(#S.spoken, spoken, 'поки людина думає, скрипт мовчить')
  check(not w.closed, 'вікно чекає')
  w:press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  check(has(S.window():screen(), 'Готово   <- фокус'), S.window():screen())
  finish()
  no_errors()
end

-- Зміну зроблено, а відповідь не надійшла: про це знають і людина, і ШІ.
function T.change_then_error()
  local raws = {}
  ai({ 'change', settings('Озвучувати час', 'увімкнено') }, function() return H.claude_error(529, 'overloaded_error') end,
    function(r) raws[1] = r.body.messages[1].content return H.claude_error(529, 'overloaded_error') end,
    function(r) raws[2] = r.body.messages[1].content return text('Готово') end,
    function(r) raws[3] = r.body.messages[3].content return text('Готово') end)
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  H.problem('Зміну зроблено, але відповіді немає. Claude зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.', 'Зміни')
  same(S.phone.values.pref_speak_time, true, 'змінено')
  check(button().visible and button().enabled, 'скасувати можна')
  ask('Ще раз')
  S.run(20000)
  H.problem('Claude зараз перевантажений.', 'Ще раз')
  check(not has(S.window():screen(), 'Зміну зроблено'), 'цього разу нічого не змінено')
  ask('Утретє')
  S.run(20000)
  ask('Дякую')
  S.run(20000)
  local note = 'Від скрипту: Те, що людина просила змінити минулого разу, уже змінено, хоча твоєї відповіді вона не отримала.\n\nПитання: '
  same(raws[1], note .. 'Ще раз', 'ШІ знає про зміну')
  same(raws[2], note .. 'Утретє', 'після невдачі каже ще раз')
  same(raws[3], 'Дякую', 'після відповіді вже не каже')
  check(has(S.window():screen(), 'Ви запитали: Дякую'), 'людина цієї примітки не бачить')
  finish()
  no_errors()
end

---------------------------------------------------------------------------------------------------
-- Скасування

-- Робить кілька змін по черзі: { назва, значення }.
local function make(list, options)
  local steps = {}
  for i, c in ipairs(list) do
    steps[i * 2 - 1], steps[i * 2] = { 'change', settings(c[1], c[2]) }, 'Готово ' .. i
  end
  local told = ai(table.unpack(steps))
  start(options or HIDE)
  for i = 1, #list do
    ask('Зміна ' .. i)
    request():press('Змінити')
    S.run(20000)
    check(has(S.window():screen(), 'Готово ' .. i), S.window():screen())
  end
  return told
end

function T.undo_one_by_one()
  make({ { 'Озвучувати час', 'увімкнено' }, { 'Пунктуація', 'Уся' }, { 'Озвучувати час', 'вимкнено' } })
  local w = S.window()
  for _, line in ipairs({ 'Мовлення, Озвучувати час: зараз «вимкнено», стане «увімкнено».', 'Мовлення, Пунктуація: зараз «Уся», стане «Більшість».',
    'Мовлення, Озвучувати час: зараз «увімкнено», стане «вимкнено».' }) do
    check(button().visible, 'є що скасувати')
    w:press('Скасувати останню зміну')
    undo_request({ line }):press('Скасувати зміну')
    S.run(3000)
  end
  values_are({ pref_speak_time = false, pref_punctuation = '1' })
  check(not button().visible, 'більше нічого')
  finish()
  no_errors()
end

function T.undo_declined()
  make({ { 'Озвучувати час', 'увімкнено' } })
  S.window():press('Скасувати останню зміну')
  undo_request():press('Лишити як є')
  S.run(3000)
  same(S.phone.values.pref_speak_time, true, 'лишилося')
  same(#S.writes, 1, 'нічого не записано')
  check(button().visible, 'скасувати ще можна')
  finish()
  no_errors()
end

-- Після закриття вікна SandFly вивантажує скрипт. Скасування працює й тоді, навіть коли зміни вже не дозволено.
function T.undo_by_command()
  make({ { 'Озвучувати час', 'увімкнено' } })
  finish()
  S.settings.allowChanges = false
  S.settings.claude_api_key = ''
  S.load()
  S.command('undo')
  undo_request({ 'Мовлення, Озвучувати час: зараз «увімкнено», стане «вимкнено».' }):press('Скасувати зміну')
  S.run(3000)
  same(S.phone.values.pref_speak_time, false, 'повернуто')
  check(has(S.spoken[#S.spoken], 'Скасовано'), 'сказано')
  S.command('undo')
  S.run(3000)
  check(has(S.spoken[#S.spoken], 'Скасовувати нічого'), 'сказано')
  same(#S.windows, 3, 'зайвого вікна немає')
  check(S.idle(), 'спокій')
  no_errors()
end

function T.undo_old_sandfly()
  make({ { 'Озвучувати час', 'увімкнено' } })
  finish()
  S.phone.no_service = true
  S.command('undo')
  S.run(3000)
  check(has(S.spoken[#S.spoken], 'SandFly ще не готовий.'), S.spoken[#S.spoken])
  no_errors()
end

-- Кнопка є відразу, якщо скрипт пам'ятає зміни з минулого разу.
function T.undo_button_after_reopening()
  make({ { 'Озвучувати час', 'увімкнено' } })
  finish()
  S.load()
  S.command()
  S.run(2000)
  check(has(S.window():screen(), '[кнопка] Скасувати останню зміну\n[кнопка] Закрити'), S.window():screen())
  finish()
  no_errors()
end

function T.undo_changed_since()
  make({ { 'Пунктуація', 'Уся' } })
  S.phone.values.pref_punctuation = '2'
  S.window():press('Скасувати останню зміну')
  undo_request({ 'Мовлення, Пунктуація: стане «Більшість». Відтоді тут змінили щось іще, і це теж зникне.' }):press('Скасувати зміну')
  S.run(3000)
  same(S.phone.values.pref_punctuation, '1', 'повернуто')
  finish()
  no_errors()
end

function T.undo_not_kept()
  make({ { 'Пунктуація', 'Уся' } })
  S.phone.stubborn.pref_punctuation = true
  S.window():press('Скасувати останню зміну')
  undo_request():press('Скасувати зміну')
  S.run(3000)
  check(has(S.spoken[#S.spoken], 'Повернути старі значення не вдалося. Подробиці в журналі скрипту.'), S.spoken[#S.spoken])
  check(button().visible, 'можна спробувати ще раз')
  finish()
  no_errors()
end

-- Після скасування ШІ дізнається про нього з наступним питанням.
function T.undo_is_told()
  local raws = {}
  ai({ 'change', settings('Пунктуація', 'Уся') }, 'Готово', function(r) raws[1] = r.body.messages[5].content return text('Добре') end,
    function(r) raws[2] = r.body.messages[7].content return text('Добре') end)
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  S.window():press('Скасувати останню зміну')
  undo_request():press('Скасувати зміну')
  S.run(3000)
  ask('Що тепер?')
  S.run(20000)
  same(raws[1], 'Від скрипту: Людина скасувала останню зміну, яку ти зробив. Нинішні значення прочитай знову.\n\nПитання: Що тепер?', 'ШІ знає')
  ask('А ще?')
  S.run(20000)
  same(raws[2], 'А ще?', 'двічі не каже')
  finish()
  no_errors()
end

function T.undo_ten_only()
  local list = {}
  for i = 1, 12 do list[i] = { 'Озвучувати час', i % 2 == 1 and 'увімкнено' or 'вимкнено' } end
  make(list)
  local count = 0
  while button().visible do
    S.window():press('Скасувати останню зміну')
    undo_request():press('Скасувати зміну')
    S.run(3000)
    count = count + 1
  end
  same(count, 10, 'пам\'ятає десять')
  finish()
  no_errors()
end

-- Місця мало: забуває найдавніші, але останню пам'ятає.
function T.undo_little_room()
  S.storage_limit = 700
  make({ { 'Озвучувати час', 'увімкнено' }, { 'Пунктуація', 'Уся' }, { 'Емодзі', 'Ні' }, { 'Озвучувати пароль', 'вимкнено' } })
  local kept = #S.decode(S.storage.history)
  check(kept >= 1 and kept < 4, 'лишилося ' .. kept)
  S.window():press('Скасувати останню зміну')
  undo_request({ 'Мовлення, Озвучувати пароль: зараз «вимкнено», стане «увімкнено».' }):press('Скасувати зміну')
  S.run(3000)
  same(S.phone.values.pref_speak_passwords, true, 'повернуто')
  finish()
  no_errors()
end

-- Поки відкрито запит, команди з меню не відкривають ще одного вікна.
function T.commands_while_asking()
  ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  local w = request()
  w.focused = 'щось інше'
  S.command()
  S.run(500)
  same(w.focused, 'line1', 'фокус повернуто на запит')
  S.command('undo')
  S.run(500)
  check(has(S.spoken[#S.spoken], 'Скасовувати нічого'), S.spoken[#S.spoken])
  same(#S.windows, 2, 'вікон два')
  w:press('Змінити')
  S.run(20000)
  S.window():press('Скасувати останню зміну')
  w = undo_request()
  S.command('undo')
  S.run(500)
  check(has(S.spoken[#S.spoken], 'Спершу дайте відповідь у вікні, яке вже відкрито.'), S.spoken[#S.spoken])
  w:back()
  S.run(500)
  finish()
  no_errors()
end

-- У новому вікні SandFly фокуса не ставить: його ставить скрипт.
function T.request_focus_by_script()
  S.phone.focuses_windows = false
  ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  request():back()
  S.run(20000)
  finish()
  no_errors()
end

---------------------------------------------------------------------------------------------------
-- Жести й клавіші гучності

local FREE = 'Провести пальцем униз, потім ліворуч' -- жест, на який нічого не призначено
local FREE_PATH = 'Жести, Жести одним пальцем, ' .. FREE

function T.change_gesture()
  full(settings(FREE, 'CLIPBOARD'), { FREE_PATH .. ': було «не призначено», стане «Історія буфера обміну».' },
    { pref_shortcut_down_left = 'CLIPBOARD' }, { FREE_PATH .. ': зараз «Історія буфера обміну», стане «не призначено».' }, HIDE)
end

-- Розкладка іншої програми й додатковий набір жестів: у них свої записи.
function T.change_gesture_in_other_set()
  S.phone.layout, S.phone.gesture_set = 'voiceover', 1
  S.phone.values['pref_shortcut_down_left_voiceover-1'] = 'DESCRIBE_IMAGE'
  full(settings(FREE, 'UNASSIGNED'), { FREE_PATH .. ': було «Описати зображення», стане «не призначено».' },
    { ['pref_shortcut_down_left_voiceover-1'] = 'UNASSIGNED', pref_shortcut_down_left = 'немає' }, nil, HIDE)
end

-- Людина бачить у запиті назви своїх макросів, а ШІ про них не дізнається.
function T.change_gesture_with_hidden_macro()
  full(settings('Провести пальцем угору, потім праворуч', 'CLIPBOARD'),
    { 'Жести, Жести одним пальцем, Провести пальцем угору, потім праворуч: було «ТАЄМНИЙ МАКРОС», стане «Історія буфера обміну».' },
    { pref_shortcut_up_right = 'CLIPBOARD' }, nil, HIDE)
end

local function add_macros()
  S.phone.values.pref_macros = S.encode({
    { id = '17', name = 'ТАЄМНИЙ МАКРОС', shortcut = 'abc123', folder = 'ТАЄМНА ТЕКА', steps = {
      { type = 'command', command = 'NEXT' }, { type = 'speak_text', text = 'ТАЄМНІ СЛОВА' } } },
    { id = '18', name = 'Два', app = 'com.whatsapp', steps = { { type = 'wait', ms = 500 } } },
    { id = '19', name = 'два', steps = { { type = 'stop' } } },
  })
end

-- Макрос і додаток ШІ називає за назвою й пакетом: внутрішніх записів він не знає.
function T.change_gesture_by_name()
  add_macros()
  full(function(r)
    return { settings = { { number = item_id(r, FREE), value = 'MACRO:таємний макрос' }, { number = item_id(r, 'Торкнутися трьома пальцями'), value = 'OPEN_APP:com.whatsapp' } } }
  end, { FREE_PATH .. ': було «не призначено», стане «ТАЄМНИЙ МАКРОС».',
    'Жести, Жести трьома пальцями, Торкнутися трьома пальцями: було «Описати, що на екрані», стане «Відкрити WhatsApp».' },
    { pref_shortcut_down_left = 'MACRO:17', pref_shortcut_3tap = 'OPEN_APP:com.whatsapp/com.whatsapp.Main' })
end

function T.change_gesture_wrong()
  add_macros()
  refused(settings(FREE, 'типово', 'Торкнутися трьома пальцями', 'OPEN_APP:com.nothing', 'Провести пальцем угору', 'MACRO:Два', 'Клавіша вимкнення мікрофона', 'MENU:Немає'), {
    FREE .. ': типової дії жесту скрипт не знає.', 'Торкнутися трьома пальцями: додатка com.nothing на телефоні немає.',
    'Провести пальцем угору: назву «Два» мають кілька макросів або меню.', 'Клавіша вимкнення мікрофона: команди «MENU:Немає» немає.' })
end

function T.change_volume_key()
  full(settings('Клавіша вимкнення мікрофона', 'NEXT'), { 'Клавіші, Клавіша вимкнення мікрофона: було «Читати від початку», стане «Наступний елемент».' },
    { pref_mute_key = 'NEXT' }, { 'Клавіші, Клавіша вимкнення мікрофона: зараз «Наступний елемент», стане «Читати від початку».' }, HIDE)
end
function T.change_volume_key_to_default()
  full(settings('Клавіша вимкнення мікрофона', 'типово'), { 'Клавіші, Клавіша вимкнення мікрофона: було «Читати від початку», стане «не призначено».' },
    { pref_mute_key = 'немає' }, nil, HIDE)
end

-- Останній жест для наступного чи попереднього елемента забрати не можна.
function T.change_last_navigation()
  refused(settings('Провести пальцем униз', 'CLIPBOARD'), { 'Нічого не змінено: зник би останній жест для наступного елемента, а без нього телефоном не можна користуватися.' })
end
function T.change_last_navigation_back()
  refused(settings('Провести пальцем угору', 'UNASSIGNED'), { 'зник би останній жест для попереднього елемента' })
end
-- Перенести на інший жест можна. Свайп двома пальцями не рахується: SandFly його не обробляє.
function T.change_navigation_moved()
  S.phone.gestures.pref_shortcut_2up = 'NEXT'
  full(settings('Провести пальцем униз', 'PREVIOUS', 'Провести пальцем угору', 'NEXT'),
    { 'Жести, Жести одним пальцем, Провести пальцем униз: було «Наступний елемент», стане «Попередній елемент».',
      'Жести, Жести одним пальцем, Провести пальцем угору: було «Попередній елемент», стане «Наступний елемент».' },
    { pref_shortcut_down = 'PREVIOUS', pref_shortcut_up = 'NEXT' }, nil, HIDE)
end
function T.change_navigation_on_passed_gesture()
  S.phone.gestures.pref_shortcut_2up = 'NEXT'
  refused(settings('Провести пальцем униз', 'CLIPBOARD'), { 'зник би останній жест для наступного елемента' })
end

---------------------------------------------------------------------------------------------------
-- Профілі

-- Поки діє профіль жестів, міняється він, а екран «Жести» лишається.
function T.change_gesture_profile()
  H.add_gesture_profiles('abc-1')
  local place = ', у профілі жестів «ТАЄМНИЙ ПРОФІЛЬ»'
  full(settings('Провести пальцем угору', 'DESCRIBE_IMAGE', 'Торкнутися трьома пальцями', 'PREVIOUS'),
    { 'Жести, Жести одним пальцем, Провести пальцем угору' .. place .. ': було «Історія буфера обміну», стане «Описати зображення».',
      'Жести, Жести трьома пальцями, Торкнутися трьома пальцями' .. place .. ': було «Описати, що на екрані», стане «Попередній елемент».' },
    function()
      json_is('pref_gesture_profiles', {
        { id = 'default_text', name = 'Навігація за текстом', gestures = { pref_shortcut_down = 'READ_FROM_TOP' } },
        { id = 'abc-1', name = 'ТАЄМНИЙ ПРОФІЛЬ', gestures = { pref_shortcut_up = 'DESCRIBE_IMAGE', pref_shortcut_down = 'NEXT', pref_shortcut_down_left = 'MACRO:17',
          pref_shortcut_2up = 'NEXT', pref_shortcut_3tap = 'PREVIOUS' } },
        { id = 'empty', name = 'ТАЄМНИЙ ПОРОЖНІЙ', gestures = setmetatable({}, S.ARRAY) }, -- SandFly читає це як порожній перелік
      })
      values_are({ pref_shortcut_up = 'немає', pref_shortcut_3tap = 'немає' })
    end,
    { 'Жести, Жести одним пальцем, Провести пальцем угору' .. place .. ': зараз «Описати зображення», стане «Історія буфера обміну».',
      'Жести, Жести трьома пальцями, Торкнутися трьома пальцями' .. place .. ': зараз «Попередній елемент», стане «Описати, що на екрані».' }, HIDE)
end
function T.change_built_in_gesture_profile()
  H.add_gesture_profiles('default_text')
  full(settings('Провести пальцем униз', 'NEXT'),
    { 'Жести, Жести одним пальцем, Провести пальцем униз, у профілі жестів «Навігація за текстом»: було «Читати від початку», стане «Наступний елемент».' },
    function() end, nil, HIDE)
end
-- Останній жест рахується з урахуванням профілю.
function T.change_last_navigation_in_profile()
  H.add_gesture_profiles('abc-1')
  refused(settings('Провести пальцем униз', 'CLIPBOARD'), { 'зник би останній жест для наступного елемента' }, HIDE)
end
function T.change_gesture_profile_unknown()
  S.phone.values.pref_gesture_profile, S.phone.values.pref_gesture_profiles = 'abc-1', '{зламано'
  refused(settings(FREE, 'CLIPBOARD'), { FREE .. ': не вдалося дізнатися, чи діє профіль жестів, тому міняти жест не можна.' }, HIDE)
end

function T.change_voice_profile()
  H.add_voice_profile('12')
  local place = ', у голосовому профілі «ТАЄМНИЙ ГОЛОС»'
  full(settings('Гучність мовлення', '100', 'Темп мовлення', '300', 'Говорити фразами', 'вимкнено', 'Озвучувати час', 'увімкнено'),
    { 'Мовлення, Гучність мовлення' .. place .. ': було «80%», стане «100%».', 'Мовлення, Темп мовлення' .. place .. ': було «225%», стане «300%».',
      'Мовлення, Говорити фразами' .. place .. ': було «увімкнено», стане «вимкнено».', 'Мовлення, Озвучувати час: було «вимкнено», стане «увімкнено».' },
    { pref_voice_profile_12_volume = '100', pref_voice_profile_12_rate = '3.0', pref_voice_profile_12_phrases = false, pref_speak_time = true,
      pref_speech_volume = '65', pref_rate_volume = '1.5', pref_speak_in_phrases = 'немає' },
    { 'Мовлення, Гучність мовлення' .. place .. ': зараз «100%», стане «80%».', 'Мовлення, Темп мовлення' .. place .. ': зараз «300%», стане «225%».',
      'Мовлення, Говорити фразами' .. place .. ': зараз «вимкнено», стане «увімкнено».', 'Мовлення, Озвучувати час: зараз «увімкнено», стане «вимкнено».' }, HIDE)
end
function T.change_voice_profile_engine()
  H.add_voice_profile('12')
  S.phone.values.pref_voice_profile_12_language, S.phone.values.pref_voice_profile_12_voice = 'uk', 'anna'
  full(settings('Синтезатор', 'com.google.android.tts'), nil,
    { pref_voice_profile_12_engine = 'com.google.android.tts', pref_voice_profile_12_language = 'немає', pref_voice_profile_12_voice = 'немає', pref_tts_engine = 'com.google.android.tts' },
    nil, HIDE)
end
function T.change_voice_profile_unknown()
  H.add_voice_profile('12')
  S.phone.values.pref_voice_profile_ids = true
  refused(settings('Гучність мовлення', '100'), { 'Гучність мовлення: не вдалося дізнатися, чи діє голосовий профіль, тому міняти це не можна.' }, HIDE)
end

---------------------------------------------------------------------------------------------------
-- Меню

local function add_menus(tree)
  for _, c in ipairs({ { 'SCRIPT_COMMANDS', 'Команди скриптів' }, { 'TYPO', 'Пропозиції виправлень' }, { 'MATH', 'Математика' } }) do
    table.insert(S.phone.commands, { id = c[1], title = c[2], category = 'Меню' })
  end
  S.phone.menu_rows = {
    { command = 'TYPO', show = 'pref_show_typo_setting_key' }, { command = 'SCRIPT_COMMANDS' }, { command = 'READ_FROM_TOP', show = 'pref_show_read_setting_key' },
    { command = 'MATH', show = 'pref_show_math_setting_key' }, { command = 'CLIPBOARD', show = 'pref_show_clipboard_setting_key', default = false },
  }
  local v = S.phone.values
  v.pref_custom_menus = S.encode({
    { id = '3', name = 'ТАЄМНЕ МЕНЮ', items = { { command = 'CLIPBOARD' }, { command = 'SCRIPT:1' }, { id = 'sub-1', name = 'ТАЄМНЕ ПІДМЕНЮ', items = { { command = 'NEXT' } } } } },
    { id = '4', name = 'ТАЄМНЕ ДРУГЕ', items = setmetatable({}, S.ARRAY) },
  })
  if tree then
    v.pref_sandfly_menu_tree = S.encode({ seen = { 'TYPO', 'SCRIPT_COMMANDS', 'READ_FROM_TOP', 'MATH', 'CLIPBOARD' }, items = {
      { command = 'READ_FROM_TOP' }, { id = 'sub-2', name = 'ТАЄМНА ПАПКА', items = { { command = 'MATH' }, { command = 'MACRO:17' } } }, { command = 'TYPO' } } })
    v.pref_show_typo_setting_key, v.pref_show_read_setting_key, v.pref_show_math_setting_key, v.pref_show_clipboard_setting_key = true, true, true, false
  end
end
local ALL = { 'TYPO', 'SCRIPT_COMMANDS', 'READ_FROM_TOP', 'MATH', 'CLIPBOARD' }

function T.read_menus_shown()
  add_menus(true)
  local told = ai({ 'read_menus' })
  start(OPEN)
  ask('Що в меню?')
  S.run(20000)
  same(told[1].content, [[Меню 1: Меню SandFly
1 Читати від початку = READ_FROM_TOP
2 підменю «ТАЄМНА ПАПКА». Його пункти: меню 4
3 Пропозиції виправлень = TYPO
Меню 2: Меню «ТАЄМНЕ МЕНЮ»
4 Історія буфера обміну = CLIPBOARD
5 ТАЄМНИЙ СКРИПТ: команда = SCRIPT:1
6 підменю «ТАЄМНЕ ПІДМЕНЮ». Його пункти: меню 5
Меню 3: Меню «ТАЄМНЕ ДРУГЕ»
Меню 4: Підменю «ТАЄМНА ПАПКА»
7 Математика = MATH
8 ТАЄМНИЙ МАКРОС = MACRO:17
Меню 5: Підменю «ТАЄМНЕ ПІДМЕНЮ»
9 Наступний елемент = NEXT]], 'меню')
  finish()
  no_errors()
end
function T.read_menus_hidden()
  add_menus(true)
  local told = ai({ 'read_menus' })
  start(HIDE)
  ask('Що в меню?')
  S.run(20000)
  same(told[1].content, [[Меню 1: Меню SandFly
1 Читати від початку = READ_FROM_TOP
2 підменю, назву приховано. Його пункти: меню 2
3 Пропозиції виправлень = TYPO
Меню 2: Підменю
4 Математика = MATH
5 приховано, це дія, яку додав користувач: скрипт, макрос, додаток, меню чи профіль
Власних меню людини тут не видно, і змінити їх не можна.]], 'меню')
  finish()
  no_errors()
end

-- Меню, якого людина ще не міняла: запису немає, діють перемикачі.
function T.change_default_menu()
  add_menus()
  full({ menus = { { menu = 1, items = { '3', '1-2', 'CLIPBOARD' } } } },
    { 'Меню SandFly: змінити.', 'Додати: Історія буфера обміну.', 'Прибрати: Математика.', 'Новий порядок:',
      'Читати від початку', 'Пропозиції виправлень', 'Команди скриптів', 'Історія буфера обміну' },
    function()
      json_is('pref_sandfly_menu_tree', { seen = ALL, items = { { command = 'READ_FROM_TOP' }, { command = 'TYPO' }, { command = 'SCRIPT_COMMANDS' }, { command = 'CLIPBOARD' } } })
      values_are({ pref_show_typo_setting_key = true, pref_show_read_setting_key = true, pref_show_math_setting_key = false, pref_show_clipboard_setting_key = true })
    end,
    { 'Меню SandFly: змінити.', 'Додати: Математика.', 'Прибрати: Історія буфера обміну.', 'Новий порядок:',
      'Пропозиції виправлень', 'Команди скриптів', 'Читати від початку', 'Математика' }, HIDE, { { 'read_menus' } })
end

-- Підменю з прихованою назвою і чужою командою можна переставляти за номерами.
function T.change_menu_with_hidden_parts()
  add_menus(true)
  full({ menus = { { menu = 1, items = { 2, 1 } }, { menu = '2', items = { '5', '4', 'NEXT' } } } },
    { 'Меню SandFly: змінити.', 'Прибрати: Пропозиції виправлень.', 'Новий порядок:', 'підменю «ТАЄМНА ПАПКА»', 'Читати від початку',
      'Підменю «ТАЄМНА ПАПКА»: змінити.', 'Додати: Наступний елемент.', 'Новий порядок:', 'ТАЄМНИЙ МАКРОС', 'Математика', 'Наступний елемент' },
    function()
      json_is('pref_sandfly_menu_tree', { seen = ALL, items = {
        { id = 'sub-2', name = 'ТАЄМНА ПАПКА', items = { { command = 'MACRO:17' }, { command = 'MATH' }, { command = 'NEXT' } } }, { command = 'READ_FROM_TOP' } } })
      values_are({ pref_show_typo_setting_key = false, pref_show_read_setting_key = true, pref_show_math_setting_key = true, pref_show_clipboard_setting_key = false })
    end, nil, HIDE, { { 'read_menus' } })
end

-- Нове меню, а тоді пункт у меню SandFly й жест, які його відкривають, — одним проханням.
function T.create_menu_and_use_it()
  add_menus()
  full(function(r)
    return { menus = { { name = ' Читання ', items = { 'READ_FROM_TOP', 'DESCRIBE_SCREEN' } }, { menu = 1, items = { '1-4', 'MENU:Читання' } } },
      settings = { { number = item_id(r, FREE), value = 'MENU:читання' } } }
  end, { 'Меню «Читання»: створити. Пункти:', 'Читати від початку', 'Описати, що на екрані',
    'Меню SandFly: змінити.', 'Додати: Читання.', 'Новий порядок:', 'Пропозиції виправлень', 'Команди скриптів', 'Читати від початку', 'Математика', 'Читання',
    FREE_PATH .. ': було «не призначено», стане «Читання».' },
    function()
      local menus = S.decode(S.phone.values.pref_custom_menus)
      same(#menus, 3, 'меню стало три')
      same(canon(menus[3]), canon({ id = 'new-id-1', name = 'Читання', items = { { command = 'READ_FROM_TOP' }, { command = 'DESCRIBE_SCREEN' } } }), 'нове меню')
      same(canon(menus[1].items[3]), canon({ id = 'sub-1', name = 'ТАЄМНЕ ПІДМЕНЮ', items = { { command = 'NEXT' } } }), 'решта ціла')
      local items = S.decode(S.phone.values.pref_sandfly_menu_tree).items
      same(items[5].command, 'MENU:new-id-1', 'пункт у меню SandFly')
      same(S.phone.values.pref_shortcut_down_left, 'MENU:new-id-1', 'жест')
    end,
    { 'Меню «Читання»: видалити.', 'Меню SandFly: змінити.', 'Прибрати: Читання.', 'Новий порядок:', 'Пропозиції виправлень', 'Команди скриптів', 'Читати від початку', 'Математика',
      FREE_PATH .. ': зараз «Читання», стане «не призначено».' }, HIDE, { { 'read_menus' } })
end

-- Пункт переїжджає з підменю у власне меню, а меню SandFly лишається, яким було.
function T.change_own_menu_and_submenu()
  add_menus(true)
  full({ menus = { { menu = 5, items = { 'PREVIOUS' } }, { menu = 2, items = { '6', '9', '4', 'OPEN_APP:com.whatsapp' } } } },
    { 'Підменю «ТАЄМНЕ ПІДМЕНЮ»: змінити.', 'Додати: Попередній елемент.', 'Прибрати: Наступний елемент.', 'Новий порядок:', 'Попередній елемент',
      'Меню «ТАЄМНЕ МЕНЮ»: змінити.', 'Додати: Наступний елемент; Відкрити WhatsApp.', 'Прибрати: ТАЄМНИЙ СКРИПТ: команда.', 'Новий порядок:',
      'підменю «ТАЄМНЕ ПІДМЕНЮ»', 'Наступний елемент', 'Історія буфера обміну', 'Відкрити WhatsApp' },
    function()
      json_is('pref_custom_menus', {
        { id = '3', name = 'ТАЄМНЕ МЕНЮ', items = { { id = 'sub-1', name = 'ТАЄМНЕ ПІДМЕНЮ', items = { { command = 'PREVIOUS' } } }, { command = 'NEXT' }, { command = 'CLIPBOARD' },
          { command = 'OPEN_APP:com.whatsapp/com.whatsapp.Main' } } },
        { id = '4', name = 'ТАЄМНЕ ДРУГЕ', items = setmetatable({}, S.ARRAY) },
      })
      for key in pairs(S.writes[1]) do same(key, 'pref_custom_menus', 'записано лише власні меню') end
    end, nil, OPEN, { { 'read_menus' } })
end

function T.change_menu_wrong()
  add_menus(true)
  refused({ menus = { { menu = 1, items = { '1', 'READ_FROM_TOP' } }, { menu = 9, items = { '1' } }, { menu = 2, items = { '77' } }, { menu = 2, items = { 'ЛЕТІТИ' } }, { menu = 2 },
    { items = { '1' } }, { name = 'таємне друге', items = { 'NEXT' } }, { menu = 2, items = { '4', '4-5' } } } }, {
    'Меню 1 із menus: Читати від початку: названо двічі.', 'Меню 2 із menus: номери меню застаріли', 'Меню 3 із menus: пункту 77 у меню немає.', 'Меню 4 із menus: команди «ЛЕТІТИ» немає.',
    'Меню 5 із menus: потрібен увесь вміст меню в items.', 'Меню 6 із menus: для нового меню потрібна назва в name, а для наявного — номер у menu.',
    'Меню 7 із menus: меню «таємне друге» уже є.', 'Меню 8 із menus: Історія буфера обміну: названо двічі.' }, OPEN, { { 'read_menus' } })
end
function T.change_menu_not_read()
  add_menus(true)
  refused({ menus = { { menu = 1, items = { '1' } } } }, { 'Меню 1 із menus: номери меню застаріли, або меню ще не прочитано. Виклич read_menus і візьми номери звідти.' }, HIDE)
end
function T.change_menu_changed_since()
  add_menus(true)
  refused(function()
    S.phone.values.pref_custom_menus = S.encode({ { id = '4', name = 'ТАЄМНЕ ДРУГЕ', items = { { command = 'NEXT' } } } })
    return { menus = { { menu = 1, items = { '1' } }, { menu = 1, items = { 'NEXT' } }, { name = 'Нове', items = { '1' } } } }
  end, { 'Меню 1 із menus: номери меню застаріли', 'Меню 2 із menus: номери меню застаріли', 'Меню 3 із menus: номери меню застаріли' },
    OPEN, { { 'read_menus' } })
end
-- Підменю стоїть рівно в одному місці.
function T.change_menu_two_places()
  add_menus(true)
  refused({ menus = { { menu = 2, items = { '4', '2' } } } }, { 'menus: підменю «ТАЄМНА ПАПКА» стоїть у двох місцях.' }, OPEN, { { 'read_menus' } })
end
function T.change_menu_lost_submenu()
  add_menus(true)
  refused({ menus = { { menu = 1, items = { '1' } }, { menu = 4, items = { '7' } } } }, { 'menus: ти міняєш підменю, якого вже немає в жодному меню.' }, OPEN, { { 'read_menus' } })
end
function T.change_menu_nothing_new()
  add_menus(true)
  local told = ai({ 'read_menus' }, { 'change', { menus = { { menu = 1, items = { '1-3' } } } } })
  start(HIDE)
  ask('Зміни')
  S.run(20000)
  same(told[2].content, 'Нічого не змінено: усе вже саме так.', 'що сказано ШІ')
  same(#S.windows, 1, 'запиту не було')
  same(#S.writes, 0, 'нічого не записано')
  finish()
  no_errors()
end
-- Довге меню: у вікні найбільше 50 частин, решта стоїть разом в останньому рядку.
function T.change_long_menu()
  add_menus()
  for i = 1, 60 do table.insert(S.phone.commands, { id = 'LONG_' .. i, title = 'Команда ' .. i, category = 'Багато' }) end
  local items = {}
  for i = 1, 60 do items[i] = 'LONG_' .. i end
  local told = ai({ 'change', { menus = { { name = 'Довге', items = items } } } })
  start(HIDE)
  ask('Зміни')
  local w = request()
  same(#w.items, 50, 'частин у вікні')
  same(w.items[48].label, table.concat((function() local t = {} for i = 47, 60 do t[#t + 1] = 'Команда ' .. i end return t end)(), '\n'), 'останній рядок')
  w:press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  finish()
  no_errors()
end

-- Перемикачі на екрані «Меню SandFly» лише повторюють меню. Інші там звичайні.
local MIRROR = { 'Меню SandFly' }
local function add_mirror()
  add_menus()
  add_item('Математика', MIRROR, 'pref_show_math_setting_key', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'true' }, { screen = B .. 'CommandMenuFragment' })
  add_item('Кругове меню', MIRROR, 'pref_radial', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'false' }, { screen = B .. 'CommandMenuFragment' })
end
function T.change_menu_switch()
  add_mirror()
  refused(settings('Математика', 'вимкнено'), { 'Математика: це пункт меню SandFly, тому міняй саме меню: прочитай його через read_menus і передай у menus.' }, HIDE)
end
function T.change_menu_screen_switch()
  add_mirror()
  full(settings('Кругове меню', 'увімкнено'), { 'Меню SandFly, Кругове меню: було «вимкнено», стане «увімкнено».' }, { pref_radial = true }, nil, HIDE)
end

---------------------------------------------------------------------------------------------------
-- Макроси

function T.read_macros_shown()
  add_macros()
  local told = ai({ 'read_macros' }, { 'read_macros', { names = { 'таємний макрос', 'Немає' } } })
  start(OPEN)
  ask('Які макроси?')
  S.run(20000)
  same(told[1].content:sub(1, 200):match('^(.-)\n\n(## Macros)') ~= nil, true, told[1].content:sub(1, 200))
  check(has(told[1].content, 'Макроси: ТАЄМНИЙ МАКРОС; Два; два.\n\n## Macros\n'), told[1].content:sub(1, 300))
  check(has(told[1].content, '### Do steps') and has(told[1].content, 'Up to 200 values are kept'), 'формат увесь')
  check(not has(told[1].content, '\n## Menus') and not has(told[1].content, '\n## Gesture'), 'інших розділів немає')
  local json, rest = told[2].content:match('^(.-)\n(.*)$')
  same(canon(S.decode(json)), canon({ name = 'ТАЄМНИЙ МАКРОС', folder = 'ТАЄМНА ТЕКА', steps = { { type = 'command', command = 'NEXT' }, { type = 'speak_text', text = 'ТАЄМНІ СЛОВА' } } }), 'макрос')
  same(rest, 'Макросу «Немає» не видно.', 'чого немає')
  finish()
  no_errors()
end
function T.read_macros_hidden()
  add_macros()
  local told = ai({ 'read_macros' }, { 'read_macros', { names = { 'Два' } } })
  start(HIDE)
  ask('Які макроси?')
  S.run(20000)
  check(has(told[1].content, 'Наявних макросів людини не видно, і змінити їх не можна.\n\n## Macros\n'), told[1].content:sub(1, 300))
  same(told[2].content, 'Макросу «Два» не видно.', 'приховано')
  finish()
  no_errors()
end
function T.read_macros_none()
  local told = ai({ 'read_macros' })
  start(OPEN)
  ask('Які макроси?')
  S.run(20000)
  check(has(told[1].content, 'Макроси: немає жодного.\n\n## Macros\n'), told[1].content:sub(1, 300))
  finish()
  no_errors()
end

-- Новий макрос, меню й жест, які його запускають, — одним проханням.
local MAIL = [=[ [{"name":"Нова пошта","app":"com.google.android.gm","actions":true,"actionsCondition":[{"test":"focused","kind":"editable","not":true}],
  "condition":[{"test":"locked","not":true}],"folder":"Пошта","silentStop":true,"onConnect":{"kind":"named","name":"Pixel Buds"},"onDisconnect":{"kind":"bluetooth"},"steps":[
  {"type":"open_app","app":"OPEN_APP:com.google.android.gm"},
  {"type":"wait_until","condition":[{"test":"item","label":"Написати"},{"test":"keyboard","or":true}]},
  {"type":"if","condition":[{"test":"app","package":"com.whatsapp"}]},
  {"type":"stop"},
  {"type":"end_if"},
  {"type":"tap","label":"Написати","kind":"clickable","timeout":5000,"regex":false},
  {"type":"command","command":"READ_FROM_TOP"},
  {"type":"do","do":"copy_text","text":"Вітаю «всіх»","number":0}]}] ]=]
function T.create_macro_and_use_it()
  add_menus()
  full(function(r)
    return { macros = MAIL, menus = { { menu = 1, items = { '1-4', 'MACRO:нова пошта' } } }, settings = { { number = item_id(r, FREE), value = 'MACRO:Нова пошта' } } }
  end, { 'Макрос «Нова пошта»: створити. Кроки:', 'Працює лише в додатку Gmail.', 'Працює лише за умови: Екран розблоковано.',
    'Запускається сам, коли під\'єднується «Pixel Buds».', 'Запускається сам, коли від\'єднується пристрій Bluetooth.',
    'Є в меню «Дії» за умови: Елемент у фокусі не є: Доступний для редагування.', 'Лежить у папці «Пошта».',
    '1. Відкрити Gmail', '2. Чекати, доки Елемент на екрані: Написати або Клавіатуру показано', '3. Якщо Додаток на передньому плані: WhatsApp', '4. Зупинити макрос', '5. Кінець «Якщо»',
    '6. Торкнутися: Написати, Доступний для натискання', '7. Читати від початку', '8. Копіювати текст: Вітаю «всіх»',
    'Меню SandFly: змінити.', 'Додати: Нова пошта.', 'Новий порядок:', 'Пропозиції виправлень', 'Команди скриптів', 'Читати від початку', 'Математика', 'Нова пошта',
    FREE_PATH .. ': було «не призначено», стане «Нова пошта».' },
    function()
      local macros = S.macros_from(S.phone.values.pref_macros)
      same(#macros, 1, 'макрос один')
      same(macros[1].id, 'new-id-1', 'id')
      same(#macros[1].steps, 8, 'усі кроки')
      same(macros[1].steps[1].app, 'OPEN_APP:com.google.android.gm/com.google.android.gm.Start', 'додаток')
      same(S.phone.values.pref_shortcut_down_left, 'MACRO:new-id-1', 'жест')
      same(S.decode(S.phone.values.pref_sandfly_menu_tree).items[5].command, 'MACRO:new-id-1', 'меню')
    end,
    { 'Макрос «Нова пошта»: видалити.', 'Меню SandFly: змінити.', 'Прибрати: Нова пошта.', 'Новий порядок:', 'Пропозиції виправлень', 'Команди скриптів', 'Читати від початку', 'Математика',
      FREE_PATH .. ': зараз «Нова пошта», стане «не призначено».' }, HIDE, { { 'read_macros' }, { 'read_menus' } })
end

-- Наявний макрос спершу треба прочитати. Його id, ярлик на екрані й папка лишаються.
function T.replace_macro()
  add_macros()
  full({ macros = '[{"name":"Таємний макрос","steps":[{"type":"command","command":"NEXT"},{"type":"command","command":"MACRO:17"},{"type":"wait","ms":250}]}]' },
    { 'Макрос «Таємний макрос»: замінити той, що є. Кроки:', 'Лежить у папці «ТАЄМНА ТЕКА».', '1. Наступний елемент', '2. ТАЄМНИЙ МАКРОС', '3. Зачекати 250 мілісекунд' },
    function()
      local macros = S.decode(S.phone.values.pref_macros)
      same(#macros, 3, 'макросів стільки ж')
      same(canon(macros[1]), canon({ id = '17', name = 'Таємний макрос', shortcut = 'abc123', folder = 'ТАЄМНА ТЕКА', steps = {
        { type = 'command', command = 'NEXT' }, { type = 'command', command = 'MACRO:17' }, { type = 'wait', ms = 250 } } }), 'замінено')
      same(canon(macros[2]), canon({ id = '18', name = 'Два', app = 'com.whatsapp', steps = { { type = 'wait', ms = 500 } } }), 'решта ціла')
    end,
    { 'Макрос «Таємний макрос»: повернути попередній. Кроки:', 'Лежить у папці «ТАЄМНА ТЕКА».', '1. Наступний елемент', '2. Озвучити: ТАЄМНІ СЛОВА' },
    OPEN, { { 'read_macros', { names = { 'ТАЄМНИЙ МАКРОС' } } } })
end
function T.replace_macro_not_read()
  add_macros()
  refused({ macros = '[{"name":"ТАЄМНИЙ МАКРОС","steps":[{"type":"stop"}]}]' },
    { 'Макрос 1: макрос із такою назвою вже є. Щоб замінити його, спершу прочитай його через read_macros, інакше дай іншу назву.' }, OPEN, { { 'read_macros' } })
end
-- Поки ШІ писав, людина сама змінила макрос.
function T.replace_macro_changed_since()
  add_macros()
  refused(function()
    S.phone.values.pref_macros = S.encode({ { id = '17', name = 'ТАЄМНИЙ МАКРОС', steps = { { type = 'stop' } } } })
    return { macros = '[{"name":"ТАЄМНИЙ МАКРОС","steps":[{"type":"stop"}]}]' }
  end, { 'макрос із такою назвою вже є' }, OPEN, { { 'read_macros', { names = { 'ТАЄМНИЙ МАКРОС' } } } })
end
function T.replace_macro_two_same_names()
  add_macros()
  refused({ macros = '[{"name":"Два","steps":[{"type":"stop"}]}]' }, { 'макрос із такою назвою вже є' }, OPEN, { { 'read_macros', { names = { 'Два' } } } })
end
function T.replace_macro_hidden()
  add_macros()
  refused({ macros = '[{"name":"два","steps":[{"type":"stop"}]}]' }, { 'Макрос 1: макрос із такою назвою вже є. Дай іншу назву.' }, HIDE, { { 'read_macros' } })
end

function T.change_macro_wrong()
  local list = {
    { '{"steps":[{"type":"stop"}]}', 'потрібні назва в name і кроки в steps.' },
    { '{"name":"a","steps":[]}', 'потрібні назва в name і кроки в steps.' },
    { '{"name":"b"}', 'потрібні назва в name і кроки в steps.' },
    { '{"name":"c","steps":[{"type":"stop"},{"type":"fly"}]}', 'SandFly не прийняла кроку 2 або одного з кроків перед ним: не знає такого type, або бракує обов\'язкового поля.' },
    { '{"name":"d","steps":[{"type":"tap","text":"Написати"}]}', 'SandFly не прийняла кроку 1' },
    { '{"name":"e","steps":[{"type":"tap","label":"Написати","kind":"button"}]}', 'SandFly не прийняла поля steps.1.kind.' },
    { '{"name":"f","app":"не пакет","steps":[{"type":"stop"}]}', 'SandFly не прийняла поля app.' },
    { '{"name":"g","steps":[{"type":"if","condition":[{"test":"sun"}]},{"type":"end_if"}]}', 'SandFly не прийняла поля steps.1.condition.1.' },
    { '{"name":"h","steps":[{"type":"if","condition":[{"test":"keyboard"}]}]}', 'крок 1: «Якщо» без «Кінець “Якщо”».' },
    { '{"name":"i","steps":[{"type":"stop"},{"type":"exit_loop"}]}', 'крок 2: «Вийти із циклу» поза циклом.' },
    { '{"name":"j","steps":[{"type":"command","command":"ЛЕТІТИ"}]}', 'команди «ЛЕТІТИ» немає.' },
    { '{"name":"k","steps":[{"type":"open_app","app":"com.nothing"}]}', 'додатка com.nothing на телефоні немає.' },
    { '{"name":"l","steps":[{"type":"command"}]}', 'команди «nil» немає.' },
    { '{"name":"m","steps":[{"type":"stop"}],"onConnect":{"kind":"named"}}', 'SandFly не прийняла поля onConnect.' },
  }
  local macros, parts = {}, {}
  for i, one in ipairs(list) do macros[i], parts[i] = one[1], 'Макрос ' .. i .. ': ' .. one[2] end
  refused({ macros = '[' .. table.concat(macros, ',') .. ']' }, parts)
end

function T.change_too_long()
  local steps = {}
  for i = 1, 5 do steps[i] = '{"type":"speak_text","text":"' .. string.rep('слово ', 700) .. '"}' end
  refused({ macros = '[{"name":"Довгий","steps":[' .. table.concat(steps, ',') .. ']}]' },
    { 'Нічого не змінено: змін забагато для одного запиту, людина не побачила б їх усіх. Передай їх частинами.' })
end

-- Після зміни прочитати налаштування не вдалося. Зміну зроблено, і ШІ про це знає.
function T.change_then_unreadable()
  S.phone.after_write = function() S.phone.bad_gestures = '{}' end
  local told = ai({ 'change', settings('Озвучувати час', 'увімкнено') })
  start(HIDE)
  ask('Зміни')
  request():press('Змінити')
  S.run(20000)
  same(told[1].content, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  check(has(table.concat(S.log, '\n'), 'Не вдалося прочитати налаштування після зміни'), 'подробиці в журналі')
  finish()
end

-- Те саме через OpenRouter: аргументи дії там — текст.
function T.change_openrouter()
  local told
  S.answer = function(n, r)
    if n == 1 then
      return H.router('{"role":"assistant","content":null,"tool_calls":[' .. H.rcall('c1', 'change',
        '{"settings":[{"number":' .. item_id(r, 'Озвучувати час') .. ',"value":"увімкнено"}]}') .. ']}', 'tool_calls')
    end
    told = r.body.messages[#r.body.messages].content
    return H.rtext('Готово')
  end
  start({ openrouter_api_key = 'OPENROUTER-KEY', allowChanges = true })
  ask('Зміни')
  request({ 'Мовлення, Озвучувати час: було «вимкнено», стане «увімкнено».' }):press('Змінити')
  S.run(20000)
  same(told, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  same(S.phone.values.pref_speak_time, true, 'змінено')
  finish()
  no_errors()
end

-- Те саме через Gemini: у нього дії передаються інакше.
function T.change_gemini()
  local told
  S.answer = function(n, r)
    if n == 1 then
      return H.gemini('[{"type":"function_call","id":"f1","name":"change","arguments":{"settings":[{"number":' .. item_id(r, 'Озвучувати час') .. ',"value":"увімкнено"}]}}]', 'requires_action')
    end
    told = r.body.input[#r.body.input].result[1].text
    return H.gtext('Готово')
  end
  start({ gemini_api_key = 'GEMINI-KEY', allowChanges = true })
  ask('Зміни')
  request({ 'Мовлення, Озвучувати час: було «вимкнено», стане «увімкнено».' }):press('Змінити')
  S.run(20000)
  same(told, 'Людина погодилася, усе змінено.', 'що сказано ШІ')
  same(S.phone.values.pref_speak_time, true, 'змінено')
  finish()
  no_errors()
end
