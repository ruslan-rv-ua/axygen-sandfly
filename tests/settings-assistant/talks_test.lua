-- Збережені розмови. Завантажує assistant_test.lua.
local T, X = ...
local S, has, check, same, text, gtext, rtext, answers, start, ask, show, finish, no_errors, problem =
  X.S, X.has, X.check, X.same, X.text, X.gtext, X.rtext, X.answers, X.start, X.ask, X.show, X.finish, X.no_errors, X.problem

local KEY = 'talks_not_api_key'
local RESUMED = 'Від скрипту: Це продовження збереженої розмови.'

local function saved() return S.storage[KEY] and S.decode(S.storage[KEY]) or {} end
local function screen() return S.window():screen() end
local function press(label, ms) S.window():press(label) S.run(ms or 3000) end

-- Відповідає «Відповідь на …» на кожне питання, хоч би яка служба.
local function echo()
  S.answer = function(_, r)
    local b = r.body
    local last = b.messages and b.messages[#b.messages].content or b.input[#b.input].content[1].text
    local question = last:match('Питання: ([^\n]*)$') or last
    local reply = has(r.url, 'openrouter') and rtext or b.input and gtext or text
    return reply('Відповідь на ' .. question)
  end
end
local function talk(...)
  for _, question in ipairs({ ... }) do ask(question) S.run(20000) end
end
-- SandFly вивантажила скрипт, і людина відкрила його знову.
local function reopen(settings)
  if S.window() and not S.window().closed then S.window():back() end
  S.run(3000)
  start(settings or {})
end
local function open_list()
  press('Розмови')
  same(S.window().title, 'Помічник налаштувань: Розмови', 'вікно списку')
  same(S.window().focused, 'talks', 'фокус на списку')
end
local function rows()
  local list = {}
  for i, row in ipairs(S.window().by_id.talks.rows) do list[i] = row.label:match('^[^\n]*') end
  return table.concat(list, '|')
end
-- Репліки запиту до Claude чи OpenRouter: ролі й тексти.
local function messages(r)
  local list = {}
  for _, m in ipairs(r.body.messages) do
    if m.role ~= 'system' then list[#list + 1] = m.role .. ': ' .. (type(m.content) == 'string' and m.content or m.content[1].text) end
  end
  return list
end

function T.talk_first_start()
  start()
  show()
  check(not has(screen(), 'Розмови') and not has(screen(), 'Нова розмова') and not has(screen(), 'Раніше'), screen())
  same(next(S.storage), nil, 'порожньої розмови не збережено')
  finish()
  no_errors()
end

-- Записано відразу після відповіді, лише питання й відповідь. Незакінчене не зберігається.
function T.talk_saved_at_once()
  answers({ X.claude('[' .. X.use('t1', 'find_commands', '{"query":"читати"}') .. ']', 'tool_use'), text(' **Один**\nдва '), { body = text('Пізно').body, ms = 9000 } })
  start()
  talk('Перше')
  local list = saved()
  same(#list, 1, 'розмов')
  same(#list[1].turns, 1, 'питань')
  same(list[1].turns[1].question, 'Перше', 'питання')
  same(list[1].turns[1].answer, '**Один**\nдва', 'відповідь')
  check(not has(S.storage[KEY], 'find_commands'), 'дій ШІ не збережено')
  ask('Друге')
  S.run(4000)
  S.window():back()
  S.run(20000)
  same(#saved()[1].turns, 1, 'без відповіді не зберігається')
  no_errors()
end

function T.talk_continued()
  echo()
  start()
  talk('Перше', 'Друге')
  reopen()
  check(not has(screen(), 'Перше') and not has(screen(), 'Нова розмова'), 'типово нова розмова')
  open_list()
  show('список')
  check(screen():find('* Перше | %d+ %S+, %d+:%d%d\n'), 'назва й дата: ' .. screen())
  S.window():select('talks', 'Перше')
  S.run(3000)
  show('розмова')
  same(S.window().title, 'Помічник налаштувань: Питання', 'список закрито')
  check(has(screen(), 'Ви запитали: Друге   <- фокус\n# Відповідь\nВідповідь на Друге\n[кнопка] Копіювати питання й відповідь\n# Раніше в цій розмові\n# Перше\nВідповідь на Перше\n[кнопка] Розмови\n[кнопка] Нова розмова\n[кнопка] Закрити'), screen())
  talk('Третє', 'Четверте')
  local sent = messages(S.requests[3])
  same(#sent, 5, 'реплік')
  same(table.concat(sent, '|', 1, 4), 'user: Перше|assistant: Відповідь на Перше|user: Друге|assistant: Відповідь на Друге', 'ШІ пам\'ятає')
  check(has(sent[5], 'user: ' .. RESUMED) and has(sent[5], '\n\nПитання: Третє'), sent[5])
  same(messages(S.requests[4])[7], 'user: Четверте', 'про продовження каже раз')
  same(messages(S.requests[4])[5], sent[5], 'початок запиту той самий')
  same(#saved(), 1, 'це та сама розмова')
  same(#saved()[1].turns, 4, 'питань у ній')
  same(saved()[1].turns[3].question, 'Третє', 'питання без слів скрипту')
  finish()
  no_errors()
end

-- Почато з однією службою, продовжено з іншими.
function T.talk_other_services()
  echo()
  start({ gemini_api_key = 'GEMINI-KEY', openLastTalk = true })
  talk('Перше')
  for i, keys in ipairs({ { gemini_api_key = '', openrouter_api_key = 'OPENROUTER-KEY' }, { openrouter_api_key = '', claude_api_key = 'CLAUDE-KEY' }, { claude_api_key = '', gemini_api_key = 'GEMINI-KEY' } }) do
    reopen(keys)
    talk('Питання ' .. i)
    check(has(screen(), 'Відповідь на Питання ' .. i .. '   <- фокус'), screen())
  end
  check(has(S.requests[2].url, 'openrouter') and has(S.requests[3].url, 'anthropic') and has(S.requests[4].url, 'google'), 'служби')
  same(#messages(S.requests[3]), 5, 'Claude бачить усе')
  local input = S.requests[4].body.input
  same(#input, 7, 'Gemini бачить усе')
  same(input[2].type .. input[2].content[1].type .. input[2].content[1].text, 'model_outputtextВідповідь на Перше', 'відповідь для Gemini')
  finish()
  no_errors()
end

function T.talk_new()
  echo()
  start()
  talk('Перше')
  S.window():type('question', 'Набране')
  press('Нова розмова')
  show()
  check(has(screen(), '[поле] Ваше питання про SandFly: Набране   <- фокус\n[кнопка] Запитати\n[кнопка] Розмови\n[кнопка] Закрити'), screen())
  S.window():submit('question')
  S.run(20000)
  same(table.concat(messages(S.requests[2]), '|'), 'user: Набране', 'нова розмова')
  same(#saved(), 2, 'розмов')
  open_list()
  same(rows(), 'Набране|Перше', 'найновіша перша')
  check(has(screen(), 'Відкрита зараз\n* Перше'), 'позначено відкриту')
  -- Продовжена розмова стає першою.
  S.window():select('talks', 'Перше')
  S.run(3000)
  talk('Ще')
  open_list()
  same(rows(), 'Перше|Набране', 'продовжена перша')
  -- Вибір відкритої нічого не міняє: ШІ пам'ятає її повністю.
  S.window():select('talks', 'Перше')
  S.run(3000)
  same(S.window().focused, 'answer1', 'фокус')
  talk('Іще')
  same(messages(S.requests[4])[5], 'user: Іще', 'та сама розмова, а не продовження')
  finish()
  no_errors()
end

-- Причина невдачі не переходить в іншу розмову, а слова про скасування — тим більше.
function T.talk_new_after_problem()
  answers({ text('Добре'), X.claude_error(529, 'overloaded_error'), text('Нова') })
  start()
  talk('Перше', 'Друге')
  problem('Claude зараз перевантажений.', 'Друге')
  press('Нова розмова')
  check(not has(screen(), 'перевантажений'), 'причини не видно')
  S.window():submit('question')
  S.run(20000)
  same(table.concat(messages(S.requests[3]), '|'), 'user: Друге', 'нова розмова')
  finish()
  no_errors()
end

function T.talk_open_last()
  echo()
  start({ claude_api_key = 'CLAUDE-KEY', openLastTalk = true })
  check(not has(screen(), 'Розмови'), 'розмов ще немає')
  talk('Давнє')
  press('Нова розмова')
  talk('Останнє')
  reopen()
  show()
  check(has(screen(), '[поле] Ваше питання про SandFly:    <- фокус\n[кнопка] Запитати\nВи запитали: Останнє\n# Відповідь\nВідповідь на Останнє\n'), screen())
  check(not has(screen(), 'Давнє'), 'інша розмова')
  talk('Далі')
  same(#messages(S.requests[3]), 3, 'продовження')
  reopen({ openLastTalk = false })
  check(not has(screen(), 'Останнє'), 'вимкнено — нова')
  finish()
  no_errors()
end

-- Найдовша остання відповідь і багато попередніх: усе видно рівно раз, частин не понад 50.
local function long_talk(count, lines, cut)
  local turns = {}
  for i = 1, count do turns[i] = { question = 'П' .. i .. '.', answer = 'В' .. i .. '.' } end
  local long = {}
  for i = 1, lines do long[i] = 'рядок ' .. i end
  turns[count].answer, turns[count].cut = table.concat(long, '\n'), cut
  S.storage[KEY] = S.encode(setmetatable({ { id = 'a', time = os.time(), turns = turns } }, S.ARRAY))
  start({ claude_api_key = 'CLAUDE-KEY', openLastTalk = true })
  local seen, windows = {}, 0
  while true do
    show('вікно ' .. windows)
    local w = S.window()
    check(#w.items <= 50, 'частин ' .. #w.items)
    for i, c in ipairs(w.items) do
      if c.type == 'heading' and c.label:find('^П%d') then
        seen[#seen + 1] = c.label
        same(w.items[i + 1].label, 'В' .. c.label:sub(#'П' + 1), 'відповідь під питанням')
      end
    end
    windows = windows + 1
    if not has(w:screen(), '[кнопка] Раніші повідомлення') then break end
    press('Раніші повідомлення')
    same(S.window().title, 'Помічник налаштувань: Раніші повідомлення', 'вікно')
    same(S.window().focused, 'first', 'фокус на першому питанні')
    local open = 0
    for _, other in ipairs(S.windows) do open = open + (other.closed and 0 or 1) end
    same(open, 2, 'вікон одночасно')
  end
  same(#seen, count - 1, 'усі попередні питання видно раз')
  for i, label in ipairs(seen) do same(label, 'П' .. count - i .. '.', 'від новіших до давніших') end
  if windows > 1 then press('Закрити') end
  finish()
  no_errors()
  return windows
end
function T.talk_long_answer_and_many() same(long_talk(80, 120), 5, 'вікон') end
function T.talk_long_answer_cut() same(long_talk(3, 120, true), 2, 'вікон') end
function T.talk_many_short() same(long_talk(30, 1), 2, 'вікон') end
function T.talk_just_fits() same(long_talk(20, 1), 1, 'вікон') end
function T.talk_just_over() same(long_talk(21, 1), 2, 'вікон') end

function T.talk_twenty_only()
  echo()
  start()
  for i = 1, 22 do
    talk('Питання ' .. i .. '.')
    press('Нова розмова')
  end
  same(#saved(), 20, 'розмов')
  same(saved()[1].turns[1].question .. saved()[20].turns[1].question, 'Питання 22.Питання 3.', 'лишилися останні')
  finish()
  no_errors()
end

-- Сховище повне: зникають найдавніші розмови, а зміни для скасування лишаються.
function T.talk_little_room()
  echo()
  S.storage.history = S.encode(setmetatable({ { changes = 'зміна' } }, S.ARRAY))
  S.storage_limit = 700
  start()
  for i = 1, 8 do talk('Питання ' .. i .. '.') press('Нова розмова') end
  local list = saved()
  check(#list >= 1 and #list < 8, 'розмов ' .. #list)
  same(list[1].turns[1].question, 'Питання 8.', 'остання є')
  check(has(S.storage.history, 'зміна'), 'зміни лишилися')
  finish()
  no_errors()
end

function T.talk_not_kept()
  echo()
  S.storage_limit = 50
  start()
  talk('Питання')
  show()
  check(has(screen(), 'Відповідь на Питання   <- фокус\nЦієї відповіді не збережено: у сховищі скрипту бракує місця.\n[кнопка] Копіювати'), screen())
  check(not has(screen(), '[кнопка] Розмови'), 'списку немає')
  S.storage_limit = 5000
  talk('Ще')
  check(not has(screen(), 'не збережено'), 'місце є')
  same(#saved()[1].turns, 2, 'збережено все')
  finish()
  no_errors()
end

-- Зміні бракує місця: спершу зникають розмови.
function T.talk_gives_way_to_change()
  S.answer = function(n, r)
    if n == 3 then
      local id = r.body.system[1].text:match('\n(%d+) Озвучувати час\n')
      return X.claude('[' .. X.use('t', 'change', '{"settings":[{"number":' .. id .. ',"value":"увімкнено"}]}') .. ']', 'tool_use')
    end
    return text('Добре')
  end
  start({ claude_api_key = 'CLAUDE-KEY', allowChanges = true })
  talk('Давня.') press('Нова розмова') talk('Новіша.')
  S.storage_limit = #KEY + utf8.len(S.storage[KEY]) + 100
  ask('Зміни')
  S.run(8000)
  press('Змінити', 20000)
  same(S.phone.values.pref_speak_time, true, 'змінено')
  same(#S.decode(S.storage.history), 1, 'зміну запам\'ятано')
  check(not has(S.storage[KEY] or '', 'Давня.'), 'давня розмова зникла')
  finish()
  no_errors()
end

function T.talk_delete_one()
  echo()
  start()
  talk('Перше.') press('Нова розмова') talk('Друге.') press('Нова розмова') talk('Третє.')
  open_list()
  local list = S.window()
  check(has(screen(), 'Щоб видалити одну розмову, відкрийте на ній меню «Дії» й виберіть «Видалити».'), 'підказка')
  list:action('talks', 'Друге.', 'Видалити')
  S.run(3000)
  same(S.window().title, 'Помічник налаштувань: Видалити розмову?', 'питає згоди')
  check(S.window().by_id.line1.label:find('^Друге%.\n%d'), S.window().by_id.line1.label)
  press('Не видаляти')
  same(#saved(), 3, 'без згоди не видаляє')
  list:action('talks', 'Друге.', 'Видалити')
  S.run(3000)
  S.window():back()
  S.run(3000)
  same(#saved(), 3, '«Назад» — теж не згода')
  list:action('talks', 'Друге.', 'Видалити')
  S.run(3000)
  press('Видалити')
  same(#saved(), 2, 'видалено одну')
  same(S.window().title .. rows(), 'Помічник налаштувань: РозмовиТретє.|Перше.', 'список оновлено')
  same(list.focused, 'talks', 'фокус на списку')
  check(has(S.spoken[#S.spoken], 'Видалено'), S.spoken[#S.spoken])
  press('Закрити')
  check(has(screen(), 'Ви запитали: Третє.'), 'відкрита розмова лишилася')
  finish()
  no_errors()
end

-- Видалена відкрита розмова не повертається з наступною відповіддю.
function T.talk_delete_open()
  echo()
  start()
  talk('Перше.') press('Нова розмова') talk('Друге.')
  open_list()
  S.window():action('talks', 'Друге.', 'Видалити')
  S.run(3000)
  press('Видалити')
  same(rows(), 'Перше.', 'список')
  check(not has(screen(), 'Відкрита зараз'), 'відкритої немає')
  press('Закрити')
  check(not has(screen(), 'Друге.') and not has(screen(), 'Нова розмова'), 'вікно чисте')
  talk('Третє.')
  same(table.concat(messages(S.requests[3]), '|'), 'user: Третє.', 'ШІ її не пам\'ятає')
  check(not has(S.storage[KEY], 'Друге.'), 'не повернулася')
  finish()
  no_errors()
end

function T.talk_delete_all()
  echo()
  start()
  talk('Перше.') press('Нова розмова') talk('Друге.')
  open_list()
  press('Видалити всі розмови')
  same(S.window().title, 'Помічник налаштувань: Видалити всі розмови?', 'питає згоди')
  same(S.window().by_id.line1.label, 'Буде видалено всі збережені розмови: 2.', 'скільки')
  press('Не видаляти')
  same(#saved(), 2, 'без згоди не видаляє')
  press('Видалити всі розмови')
  press('Видалити всі')
  show()
  same(S.storage[KEY], nil, 'нічого не лишилося')
  check(has(screen(), '[поле] Ваше питання про SandFly:    <- фокус\n[кнопка] Запитати\n[кнопка] Закрити'), screen())
  check(has(S.spoken[#S.spoken], 'Видалено'), S.spoken[#S.spoken])
  finish()
  no_errors()
end

-- Остання розмова видалена поодинці: список теж закривається.
function T.talk_delete_only()
  echo()
  start()
  talk('Перше.')
  reopen()
  open_list()
  S.window():action('talks', 'Перше.', 'Видалити')
  S.run(3000)
  press('Видалити')
  same(S.window().focused, 'question', 'фокус у вікні помічника')
  check(not has(screen(), 'Розмови'), screen())
  finish()
  no_errors()
end

-- Команда з меню не відкриває другого помічника, поки відкрито список.
function T.talk_command_over_list()
  echo()
  S.phone.focuses_windows = false
  start()
  talk('Перше.')
  open_list()
  S.window().focused = 'щось інше'
  local count = #S.windows
  S.command()
  S.run(2000)
  same(#S.windows, count, 'нових вікон немає')
  same(S.window().focused, 'talks', 'фокус повернуто на список')
  press('Закрити')
  S.command()
  S.run(2000)
  same(S.window().focused, 'question', 'список закрито — фокус на полі')
  finish()
  no_errors()
end

function T.talk_buttons_while_waiting()
  answers({ text('Перша'), text('Друга') })
  start()
  talk('Перше')
  ask('Друге')
  S.run(1000)
  check(has(screen(), '[кнопка вимкнена] Розмови\n[кнопка вимкнена] Нова розмова'), screen())
  S.run(20000)
  check(has(screen(), '[кнопка] Розмови\n[кнопка] Нова розмова'), screen())
  finish()
  no_errors()
end

-- Обірвана відповідь видна, але ШІ її не отримує, як і в незакритій розмові.
function T.talk_cut()
  answers({ text('Ціла'), X.claude('[{"type":"text","text":"Початок"}]', 'max_tokens'), text('Далі') })
  start({ claude_api_key = 'CLAUDE-KEY', openLastTalk = true })
  talk('Перше', 'Друге')
  reopen()
  check(has(screen(), 'Початок\nВідповідь обірвано: вона задовга.'), screen())
  talk('Третє')
  same(#messages(S.requests[3]), 3, 'реплік')
  finish()
  no_errors()
end

-- Перша відповідь у продовженій розмові обірвана: про продовження ШІ чує ще раз.
function T.talk_cut_after_reopening()
  answers({ text('Ціла'), X.claude('[{"type":"text","text":"Початок"}]', 'max_tokens'), text('Далі') })
  start({ claude_api_key = 'CLAUDE-KEY', openLastTalk = true })
  talk('Перше')
  reopen()
  talk('Друге', 'Третє')
  check(has(messages(S.requests[3])[3], RESUMED), messages(S.requests[3])[3])
  finish()
  no_errors()
end

-- SandFly зупинила скрипт посеред роботи: розмова у вікні лишається, і ШІ її пам'ятає.
function T.talk_after_deadline()
  echo()
  start()
  talk('Перше')
  local export = S.phone.gestures
  S.phone.gestures = setmetatable({}, { __pairs = function() local t = os.clock() while os.clock() - t < 0.25 do end return next, export end })
  ask('Друге')
  S.run(30000)
  check(S.timeouts >= 1, 'скрипт зупинено')
  S.phone.gestures = export
  S.run(260000)
  problem('Відповідь не надійшла вчасно.', 'Друге')
  talk('Друге')
  same(#messages(S.requests[2]), 3, 'ШІ пам\'ятає перше питання')
  finish()
  check(#S.errors == 0, 'помилки')
end

-- Тексти зі старої розмови йдуть до ШІ й тоді, коли їх знову приховано. Так вирішив власник.
function T.talk_with_texts_continued()
  echo()
  start({ claude_api_key = 'CLAUDE-KEY', hideTexts = false })
  talk('Що робить макрос «Ранок»?')
  reopen({ hideTexts = true, openLastTalk = true })
  local spoken = #S.spoken
  talk('А ще?')
  check(has(messages(S.requests[2])[1], 'макрос «Ранок»'), 'текст надіслано')
  same(#S.spoken, spoken + 1, 'мовчки')
  finish()
  no_errors()
end

-- Номери меню, прочитані в іншій розмові, у новій не діють: ШІ їх не бачив.
function T.talk_menus_read_again()
  local told
  local function change() return X.claude('[' .. X.use('t2', 'change', '{"menus":[{"menu":1,"items":["1"]}]}') .. ']', 'tool_use') end
  answers({ X.claude('[' .. X.use('t1', 'read_menus', '{}') .. ']', 'tool_use'), text('Ось'), change,
    function(r) told = X.results(r)[1].content return text('Гаразд') end })
  start({ claude_api_key = 'CLAUDE-KEY', allowChanges = true })
  talk('Що в меню?')
  press('Нова розмова')
  talk('Зміни меню')
  check(has(told, 'Виклич read_menus'), told)
  finish()
  no_errors()
end

-- Майже повне сховище: на повільному телефоні все вкладається у дві секунди.
function T.talk_big_storage()
  echo()
  local list = setmetatable({}, S.ARRAY)
  for i = 1, 20 do
    local turns = setmetatable({}, S.ARRAY)
    for k = 1, 10 do turns[k] = { question = 'Питання ' .. i .. '.' .. k, answer = string.rep('слово слово слово\n', 135) } end
    list[i] = { id = 'id' .. i, time = os.time() - i * 100000, turns = turns }
  end
  S.storage[KEY] = S.encode(list)
  check(utf8.len(S.storage[KEY]) > 450000, 'обсяг ' .. utf8.len(S.storage[KEY]))
  start({ claude_api_key = 'CLAUDE-KEY', openLastTalk = true })
  talk('Ще')
  open_list()
  S.window():select('talks', 'Питання 20.1')
  S.run(3000)
  check(has(screen(), 'Питання 20.10'), 'відкрито давню')
  print(string.format('  найдовший відрізок із повним сховищем: %.0f мс', S.longest))
  finish()
  no_errors()
end

-- Рік показано, лише коли він не теперішній.
function T.talk_dates()
  local list = setmetatable({}, S.ARRAY)
  for i, at in ipairs({ os.time({ year = os.date('*t').year, month = 1, day = 1, hour = 0, min = 5 }), os.time({ year = 2020, month = 8, day = 24, hour = 14, min = 0 }) }) do
    list[i] = { id = 'id' .. i, time = at, turns = { { question = 'Давнє ' .. i, answer = 'Так' } } }
  end
  S.storage[KEY] = S.encode(list)
  start()
  open_list()
  check(has(screen(), '* Давнє 1 | 1 січня, 0:05\n* Давнє 2 | 24 серпня 2020, 14:00\n'), screen())
  press('Закрити')
  finish()
  no_errors()
end
