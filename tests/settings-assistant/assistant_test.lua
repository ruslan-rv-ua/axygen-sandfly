-- lua assistant_test.lua <скрипт> <сценарій>
local S = dofile((arg[0]:match('^(.*[/\\])') or './') .. 'stand.lua')
local name = arg[2]
local SHOW = os.getenv('SHOW')

local function has(text, part) return tostring(text):find(part, 1, true) ~= nil end
local function check(ok, what) if not ok then error('НЕ ТАК: ' .. what, 2) end end
local function same(a, b, what)
  if a ~= b then error('НЕ ТАК: ' .. what .. '\n  є:   ' .. tostring(a) .. '\n  треба: ' .. tostring(b), 2) end
end
local q = S.encode

---------------------------------------------------------------------------------------------------
-- Перевірки кожного запиту

local function only(t, allowed, what)
  for k in pairs(t) do check(has(' ' .. allowed .. ' ', ' ' .. k .. ' '), what .. ': зайве поле ' .. tostring(k)) end
end

local SECRETS_ALWAYS = { 'OPENROUTER-KEY', 'SANDFLY-KEY', 'AIzaSECRETKEY', 'ТАЄМНА ПОМИЛКА', 'ТАЄМНИЙ КРОК', 'CLAUDE-KEY', 'GEMINI-KEY' }
local SECRETS_HIDDEN = { 'ТАЄМН', '1234987', 'MACRO:17', 'MENU:3' }

local function check_privacy(r)
  for _, s in ipairs(SECRETS_ALWAYS) do check(not has(r.raw, s), 'у запиті ' .. s) end
  if S.settings.hideTexts ~= false then
    for _, s in ipairs(SECRETS_HIDDEN) do check(not has(r.raw, s), 'у запиті ' .. s) end
  end
  check(not has(r.raw, 'pref_'), 'у запиті внутрішнє ім\'я')
end

local function check_tools(tools, schema, kind)
  same(#tools, S.settings.allowChanges and 5 or 2, 'скільки дій знає ШІ')
  for _, tool in ipairs(tools) do
    only(tool, 'name description ' .. schema .. (kind and ' type' or ''), 'дія')
    same(tool[schema].type, 'object', 'схема')
    same(getmetatable(tool[schema].properties), S.OBJECT, 'properties — об\'єкт')
  end
end

local function check_claude(r)
  same(r.url, 'https://api.anthropic.com/v1/messages', 'адреса')
  same(r.headers['x-api-key'], S.expected_key or 'CLAUDE-KEY', 'ключ')
  same(r.headers['anthropic-version'], '2026-10-21', 'версія')
  local b = r.body
  only(b, 'model max_tokens output_config cache_control tools system messages fallbacks', 'запит')
  local haiku = has(b.model, 'haiku')
  same(b.fallbacks, not haiku and 'default' or nil, 'fallbacks')
  same(r.headers['anthropic-beta'], not haiku and 'server-side-fallback-2026-07-01' or nil, 'beta')
  same(b.output_config.effort, 'medium', 'effort')
  same(b.cache_control.type, 'ephemeral', 'кеш')
  same(b.system[1].cache_control.type, 'ephemeral', 'кеш system')
  check_tools(b.tools, 'input_schema')
  same(#b.messages % 2, 1, 'остання репліка — користувача')
  for i, m in ipairs(b.messages) do
    same(m.role, i % 2 == 1 and 'user' or 'assistant', 'черга реплік')
    if m.role == 'assistant' then
      same(getmetatable(m.content), S.ARRAY, 'content')
      local wanted = {}
      for _, block in ipairs(m.content) do if block.type == 'tool_use' then wanted[#wanted + 1] = block.id end end
      local after = b.messages[i + 1].content
      if #wanted > 0 then
        same(#after, #wanted, 'відповідей стільки, скільки прохань')
        for k, id in ipairs(wanted) do
          same(after[k].type, 'tool_result', 'відповідь на прохання')
          same(after[k].tool_use_id, id, 'id прохання')
          check(type(after[k].content) == 'string' and after[k].content ~= '', 'порожня відповідь на прохання')
        end
      else
        check(type(after) == 'string', 'після відповіді — питання')
      end
    end
  end
end

local function check_gemini(r)
  same(r.url, 'https://generativelanguage.googleapis.com/v1beta/interactions', 'адреса')
  same(r.headers['x-goog-api-key'], S.expected_key or 'GEMINI-KEY', 'ключ')
  local b = r.body
  only(b, 'model store system_instruction tools generation_config input', 'запит')
  same(b.store, false, 'store')
  check(type(b.system_instruction) == 'string', 'system_instruction')
  same(b.generation_config.thinking_level, 'medium', 'thinking_level')
  check_tools(b.tools, 'parameters', true)
  local pending = {}
  for _, step in ipairs(b.input) do
    if step.type == 'function_call' then
      pending[step.id] = step.name
    elseif step.type == 'function_result' then
      same(step.name, pending[step.call_id], 'назва дії')
      pending[step.call_id] = nil
      check(step.result[1].text ~= '', 'порожня відповідь')
    elseif step.type == 'user_input' then
      check(next(pending) == nil, 'питання раніше за відповіді на прохання')
      same(step.content[1].type, 'text', 'питання — список частин')
    end
  end
  check(next(pending) == nil, 'прохання без відповіді')
  local last = b.input[#b.input].type
  check(last == 'user_input' or last == 'function_result', 'останній крок ' .. last)
end

local function check_openrouter(r)
  same(r.url, 'https://openrouter.ai/api/v1/chat/completions', 'адреса')
  same(r.headers.Authorization, 'Bearer ' .. (S.expected_key or 'OPENROUTER-KEY'), 'ключ')
  local b = r.body
  only(b, 'model max_tokens tools messages cache_control', 'запит')
  local claude_model = b.model:find('^anthropic/') ~= nil
  same(b.cache_control and b.cache_control.type, claude_model and 'ephemeral' or nil, 'кеш')
  local tools = {}
  for i, tool in ipairs(b.tools) do
    only(tool, 'type function', 'дія')
    same(tool.type, 'function', 'вид дії')
    tools[i] = tool['function']
  end
  check_tools(tools, 'parameters')
  local system = b.messages[1]
  same(system.role, 'system', 'спершу вказівки')
  same(system.content[1].cache_control and system.content[1].cache_control.type, claude_model and 'ephemeral' or nil, 'кеш вказівок')
  local pending, waiting = {}, 0
  for i = 2, #b.messages do
    local m = b.messages[i]
    if m.role == 'tool' then
      only(m, 'role tool_call_id content', 'відповідь на прохання')
      check(pending[m.tool_call_id], 'прохання, на яке відповідаємо')
      check(type(m.content) == 'string' and m.content ~= '', 'порожня відповідь на прохання')
      pending[m.tool_call_id], waiting = nil, waiting - 1
    else
      same(waiting, 0, 'прохання без відповіді')
      if m.role == 'assistant' then
        for _, call in ipairs(m.tool_calls or {}) do pending[call.id], waiting = true, waiting + 1 end
      else
        same(m.role, 'user', 'чия репліка')
        check(type(m.content) == 'string', 'питання')
      end
    end
  end
  same(waiting, 0, 'прохання без відповіді')
  check(b.messages[#b.messages].role ~= 'assistant', 'остання репліка не від ШІ')
end

function S.check(r)
  same(r.method, 'POST', 'метод')
  same(r.timeout, 60000, 'час очікування')
  same(r.headers['Content-Type'], 'application/json', 'тип')
  only(r.headers, 'Content-Type User-Agent x-api-key anthropic-version anthropic-beta x-goog-api-key Authorization', 'заголовки')
  check_privacy(r)
  if has(r.url, 'anthropic') then check_claude(r) elseif has(r.url, 'openrouter') then check_openrouter(r) else check_gemini(r) end
end

---------------------------------------------------------------------------------------------------
-- Відповіді ШІ

local function claude(content, stop, more)
  local reply = more or {}
  reply.body = '{"id":"msg_01","type":"message","role":"assistant","model":"claude-sonnet-5-6","content":' .. content
    .. ',"stop_reason":' .. (stop and q(stop) or 'null') .. ',"stop_sequence":null,"usage":{"input_tokens":12,'
    .. '"cache_creation_input_tokens":9000,"cache_read_input_tokens":300,"output_tokens":50}}'
  return reply
end
local function text(t) return claude('[{"type":"text","text":' .. q(t) .. '}]', 'end_turn') end
local THINK = '{"type":"thinking","thinking":"","signature":"Eq\\/abc+=="}'
local function use(id, tool, input)
  return '{"type":"tool_use","id":"' .. id .. '","name":"' .. tool .. '","input":' .. input .. '}'
end

local function gemini(steps, status, more)
  local reply = more or {}
  reply.body = '{"id":"","object":"interaction","model":"gemini-helium","status":' .. q(status) .. ',"steps":' .. steps
    .. ',"usage":{"total_input_tokens":9000,"total_cached_tokens":100,"total_output_tokens":40,"total_thought_tokens":200}}'
  return reply
end
local function gtext(t) return gemini('[{"type":"model_output","content":[{"type":"text","text":' .. q(t) .. '}]}]', 'completed') end

-- OpenRouter: перед JSON бувають порожні рядки, поки модель думає.
local function router(message, stop)
  return { body = '\n   \n{"id":"gen-1","object":"chat.completion","model":"google/gemini-helium","provider":"Google","choices":[{"index":0,"logprobs":null,"finish_reason":'
    .. q(stop) .. ',"native_finish_reason":"STOP","message":' .. message .. '}],"usage":{"prompt_tokens":9000,"completion_tokens":240,'
    .. '"total_tokens":9240,"cost":0.01,"prompt_tokens_details":{"cached_tokens":100}}}' }
end
local function rtext(t) return router('{"role":"assistant","content":' .. q(t) .. ',"refusal":null,"reasoning":null}', 'stop') end
local function rcall(id, tool, arguments)
  return '{"id":"' .. id .. '","index":0,"type":"function","function":{"name":"' .. tool .. '","arguments":' .. q(arguments) .. '}}'
end

local function answers(list)
  S.answer = function(n, r)
    local a = list[n]
    if type(a) == 'function' then a = a(r) end
    return a or error('Зайвий запит ' .. n)
  end
end

local function system_of(r)
  if has(r.url, 'openrouter') then return r.body.messages[1].content[1].text end
  return r.body.system and r.body.system[1].text or r.body.system_instruction
end
local function screen_id(r, path)
  for id, p in system_of(r):gmatch('Екран (%d+): ([^\n]+)') do if p == path then return tonumber(id) end end
  error('немає екрана ' .. path)
end
local function item_id(r, title)
  for id, t in system_of(r):gmatch('\n(%d+) ([^\n]+)') do if t == title then return tonumber(id) end end
  error('немає пункту ' .. title)
end
-- Останні відповіді скрипту на прохання ШІ.
local function results(r)
  local out = {}
  if has(r.url, 'openrouter') then
    for i = #r.body.messages, 1, -1 do
      local m = r.body.messages[i]
      if m.role ~= 'tool' then break end
      table.insert(out, 1, { content = m.content })
    end
  elseif r.body.messages then
    for _, b in ipairs(r.body.messages[#r.body.messages].content) do out[#out + 1] = b end
  else
    for i = #r.body.input, 1, -1 do
      local s = r.body.input[i]
      if s.type ~= 'function_result' then break end
      table.insert(out, 1, { content = s.result[1].text, is_error = s.is_error })
    end
  end
  return out
end

local function start(settings)
  for k, v in pairs(settings or { claude_api_key = ' CLAUDE-KEY\n' }) do S.settings[k] = v end
  S.load()
  S.command()
  S.run(1500) -- доки фокус стане на поле
end

local function ask(question, by_button)
  local w = S.window()
  w:type('question', question)
  if by_button then w:press('Запитати') else w:submit('question') end
end

-- Напис на кнопці, поки скрипт чекає.
local function waits_for(who)
  S.run(1000)
  same(S.window().by_id.ask.label, 'Чекаю на відповідь від ' .. who, 'напис на кнопці')
end

local function status() return S.window().by_id.status end
local function show(title)
  if SHOW then print('--- ' .. (title or '')) print(S.window() and S.window():screen() or 'немає вікна') end
end
-- Проблему показано, фокус на ній, поле знову доступне й питання не загублено.
local function problem(part, question)
  show(part)
  check(status().visible, 'проблему видно')
  check(has(status().label, part), 'проблема: ' .. status().label .. '\n  треба: ' .. part)
  same(S.window().focused, 'status', 'фокус')
  check(S.window().by_id.question.enabled, 'поле доступне')
  local button = S.window().by_id.ask
  check(button.enabled and button.label == 'Запитати', 'кнопка знову доступна')
  if question then same(S.window().by_id.question.value, question, 'питання лишилося') end
end
local function finish()
  local w = S.window()
  if w and not w.closed then w:back() end
  S.run(3000)
  local idle, why = S.idle()
  check(idle, 'скрипт тримає щось: ' .. tostring(why))
end
local function no_errors()
  check(#S.errors == 0, 'помилки:\n' .. table.concat(S.errors, '\n'))
  same(S.timeouts, 0, 'зупинок за часом')
end

---------------------------------------------------------------------------------------------------
local T = {}

function T.claude_gestures()
  local first
  answers({
    function(r)
      first = r
      local s = system_of(r)
      check(not has(s, 'Команда 1'), 'команд у переліку немає')
      check(has(s, '\nЕкран ' .. screen_id(r, 'Мовлення') .. ': Мовлення\n'), 'екран')
      check(not has(s, '180') and not has(s, 'Від 10 до 600'), 'значень і пояснень у переліку немає')
      return claude('[' .. THINK .. ',{"type":"text","text":"Дивлюся"},'
        .. use('toolu_1', 'read_settings', '{"screens": [' .. screen_id(r, 'Жести > Жести одним пальцем') .. '], "settings": ['
          .. item_id(r, 'Темп мовлення') .. ']}') .. ',' .. use('toolu_2', 'find_commands', '{"query":"описати екран"}') .. ']', 'tool_use')
    end,
    function(r)
      check(has(r.raw, THINK), 'думки повернуто дослівно')
      local one, two = results(r)[1].content, results(r)[2].content
      if SHOW then print(one) print('---') print(two) end
      check(has(one, 'Провести пальцем угору: Попередній елемент.'), 'жест угору')
      check(has(one, 'Провести пальцем униз: Наступний елемент.'), 'жест униз')
      check(has(one, 'Провести пальцем угору, потім праворуч: приховано, це дія, яку додав користувач'), 'макрос приховано')
      check(has(one, 'Провести пальцем униз, потім ліворуч: не призначено.'), 'вільний жест')
      check(has(one, 'Темп мовлення: 180%. Пояснення: Від 10 до 600'), 'число')
      check(has(two, 'Описати, що на екрані (Описи зображень і екрана): Жести > Жести трьома пальцями > Торкнутися трьома пальцями.'), 'команда')
      check(two:find('Описати, що на екрані') < two:find('Описати зображення'), 'найкращий збіг перший')
      return text('Провести пальцем угору: «Попередній елемент».\n\n- **Другий** рядок\n# Третій')
    end,
  })
  start()
  same(S.window().title, 'Помічник налаштувань: Питання', 'заголовок')
  show('вікно')
  ask('Що робить жест угору?')
  S.run(300)
  show('чекає')
  check(not S.window().by_id.question.enabled, 'поле вимкнене на час очікування')
  S.run(60000)
  show('відповідь')
  local screen = S.window():screen()
  check(has(screen, 'Ви запитали: Що робить жест угору?\n# Відповідь\nПровести пальцем угору: «Попередній елемент».   <- фокус\nДругий рядок\nТретій\n[кнопка] Копіювати питання й відповідь\n[кнопка] Розмови\n[кнопка] Нова розмова\n[кнопка] Закрити'), 'вікно з відповіддю')
  check(has(screen, '[поле] Ваше питання про SandFly: \n'), 'поле очищено')
  same(#S.requests, 2, 'запитів')
  finish()
  no_errors()
end

function T.claude_second_question()
  local raws = {}
  answers({
    function(r) return claude('[' .. THINK .. ',' .. use('toolu_1', 'read_settings', '{ "settings" : [' .. item_id(r, 'Озвучувати час') .. '], "note": null, "x": {} }') .. ']', 'tool_use') end,
    function(r)
      check(has(r.raw, '"note": null, "x": {} }'), 'null і {} збережено')
      check(has(results(r)[1].content, 'Озвучувати час: вимкнено.'), 'вимкнено')
      return claude('[' .. THINK .. ',{"type":"text","text":"Вимкнено 😀 \\u0456"}]', 'end_turn')
    end,
    function(r)
      check(has(r.raw, '"text":"Вимкнено 😀 \\u0456"}'), 'відповідь збережено дослівно')
      S.phone.values.pref_speak_time = true
      return claude('[' .. use('toolu_3', 'read_settings', '{"settings":[' .. item_id(r, 'Озвучувати час') .. ']}') .. ']', 'tool_use')
    end,
    function(r) check(has(results(r)[1].content, 'Озвучувати час: увімкнено, типово.'), 'свіже значення') return text('Тепер увімкнено') end,
  })
  start()
  ask('Чи озвучується час?', true)
  S.run(60000)
  ask('А тепер?', true)
  S.run(1000)
  show('чекає на другу')
  local waiting = S.window():screen()
  check(has(waiting, '\n[кнопка вимкнена] Чекаю на відповідь від Claude Sonnet 5.6   <- фокус\nВи запитали: Чи озвучується час?\n# Відповідь\nВимкнено 😀 і')
    and has(waiting, '\n[кнопка] Копіювати питання й відповідь\n'), 'поки другої немає, перша лишається')
  S.run(60000)
  check(has(S.window():screen(), 'Ви запитали: А тепер?\n# Відповідь\nТепер увімкнено'), 'друга відповідь')
  check(has(S.window():screen(), '\n# Раніше в цій розмові\n# Чи озвучується час?\nВимкнено 😀 і\n[кнопка] Розмови\n'), 'перша відповідь стоїть нижче')
  -- Кожен наступний запит починається так само, як попередній: інакше кеш не спрацює.
  for i = 2, #S.requests do
    local before, after = S.requests[i - 1].raw, S.requests[i].raw
    local prefix = before:match('^(.*)%],"fallbacks":"default"}$')
    check(prefix and after:sub(1, #prefix) == prefix, 'запит ' .. i .. ' продовжує попередній')
  end
  finish()
  no_errors()
end

function T.gemini()
  local steps = '[{"type":"thought","signature":"Cp\\/+A=","summary":[]},{"type":"function_call","id":"fc_1","name":"find_commands","arguments":{"query":"Читання"}},'
    .. '{"type":"function_call","id":"fc_2","name":"read_settings","arguments":{"screens":[1]}}]'
  answers({
    function() return gemini(steps, 'requires_action') end,
    function(r)
      check(has(r.raw, steps:sub(2, -2)), 'кроки повернуто дослівно')
      check(has(results(r)[1].content, 'Читати від початку (Читання): Клавіші > Клавіша вимкнення мікрофона.'), 'категорія цілком')
      return gtext('Відповідь один')
    end,
    function(r)
      same(#r.body.input, 8, 'кроків')
      return gtext('Відповідь два')
    end,
  })
  start({ gemini_api_key = 'GEMINI-KEY' })
  ask('Які є команди читання?')
  waits_for('Gemini Helium')
  S.run(60000)
  ask('Ще?')
  S.run(60000)
  check(has(S.window():screen(), 'Відповідь два'), 'відповідь')
  same(S.requests[1].body.model, 'gemini-helium', 'модель')
  finish()
  no_errors()
end

function T.choice_of_ai()
  answers({ text('Так') })
  start({ claude_api_key = 'CLAUDE-KEY', gemini_api_key = 'GEMINI-KEY', provider = 'claude', claude_model = 'claude-haiku-5-5' })
  ask('Є хто?')
  waits_for('Claude Haiku 5.5')
  S.run(60000)
  same(S.requests[1].body.model, 'claude-haiku-5-5', 'модель')
  finish()
  no_errors()
end

function T.choice_gemini()
  answers({ gtext('Так') })
  start({ claude_api_key = 'CLAUDE-KEY', gemini_api_key = 'GEMINI-KEY', provider = 'gemini', gemini_model = 'gemini-4-carbon' })
  ask('Є хто?')
  waits_for('Gemini 4 Carbon')
  S.run(60000)
  same(S.requests[1].body.model, 'gemini-4-carbon', 'модель')
  finish()
  no_errors()
end

function T.no_key()
  start({ claude_api_key = '  ' })
  show('немає ключа')
  same(S.window().title, 'Помічник налаштувань: Потрібен ключ', 'заголовок')
  same(S.window():screen(), table.concat({ 'Немає ключа до ШІ.   <- фокус',
    'Ключ Gemini створюють на сайті aistudio.google.com. Є безплатний рівень.',
    'Ключ Claude створюють на сайті platform.claude.com. Спершу там треба поповнити рахунок.',
    'Ключ OpenRouter створюють на сайті openrouter.ai. Спершу там треба поповнити рахунок.',
    'Введіть ключ у налаштуваннях SandFly: Скрипти, Помічник налаштувань, Налаштування.',
    'Якщо ключ уже введено в SandFly, на екрані «Сервіси ШІ», увімкніть у налаштуваннях помічника «Брати ключі із SandFly».',
    '[кнопка] Закрити' }, '\n'), 'пояснення')
  same(#S.java_calls, 0, 'ключів SandFly без дозволу не читає')
  finish()
  no_errors()
end

function T.no_key_for_chosen()
  start({ claude_api_key = 'CLAUDE-KEY', provider = 'gemini' })
  show('немає ключа вибраного')
  local screen = S.window():screen()
  check(has(screen, 'Немає ключа до Gemini.'), 'пояснення')
  check(has(screen, 'aistudio') and not has(screen, 'platform.claude.com') and not has(screen, 'openrouter.ai'), 'лише про вибрану службу')
  finish()
  no_errors()
end

-- Служба, яку скрипт бере сам. Кожен рядок: ключі в скрипті, ключі в SandFly, решта, хто відповідає, який ключ.
local SANDFLY = { gemini = 'pref_gemini_api_key', claude = 'pref_ai_claude_api_key', openrouter = 'pref_ai_openrouter_api_key' }
local REPLY = { Gemini = gtext, Claude = text, OpenRouter = rtext }
local function chooses(own, sandfly, more, who, key)
  S.phone.values.pref_gemini_api_key = nil
  for id, value in pairs(sandfly) do S.phone.values[SANDFLY[id]] = value end
  S.expected_key = key
  answers({ REPLY[who:match('^%a+')]('Так') })
  local settings = { claude_api_key = '' }
  for id, value in pairs(own) do settings[id .. '_api_key'] = value end
  for k, v in pairs(more) do settings[k] = v end
  start(settings)
  ask('Є хто?')
  waits_for(who)
  S.run(60000)
  check(has(S.window():screen(), 'Так'), 'відповідь')
  check(not has(table.concat(S.log, '|'), key), 'ключа в журналі немає')
  finish()
  no_errors()
end
local ALL = { gemini = 'SANDFLY-KEY-G', claude = 'SANDFLY-KEY-C', openrouter = 'SANDFLY-KEY-O' }
local ON = { useSandflyKeys = true }
function T.order_gemini_first() chooses({ gemini = 'G1', claude = 'C1', openrouter = 'O1' }, ALL, ON, 'Gemini Helium', 'G1') end
function T.order_claude_second() chooses({ claude = 'C1', openrouter = 'O1' }, ALL, ON, 'Claude Sonnet 5.6', 'C1') end
function T.order_own_key_first() chooses({ openrouter = 'O1' }, ALL, ON, 'OpenRouter Gemini Helium', 'O1') end
function T.sandfly_gemini() chooses({}, ALL, ON, 'Gemini Helium', 'SANDFLY-KEY-G') end
function T.sandfly_claude() chooses({}, { claude = ' SANDFLY-\u{200b}KEY-C\n', openrouter = 'O' }, ON, 'Claude Sonnet 5.6', 'SANDFLY-KEY-C') end
function T.sandfly_openrouter() chooses({}, { openrouter = 'SANDFLY-KEY-O' }, ON, 'OpenRouter Gemini Helium', 'SANDFLY-KEY-O') end
function T.sandfly_for_chosen()
  chooses({ gemini = 'G1' }, ALL, { useSandflyKeys = true, provider = 'openrouter' }, 'OpenRouter Gemini Helium', 'SANDFLY-KEY-O')
end

-- Перемикач увімкнено, а ключа немає ніде.
function T.sandfly_no_key()
  S.phone.values.pref_gemini_api_key = nil
  start({ useSandflyKeys = true })
  show('немає ніде')
  local screen = S.window():screen()
  check(has(screen, 'Немає ключа до ШІ: ні в помічнику, ні в SandFly.'), 'пояснення')
  check(has(screen, 'Або введіть його в SandFly, на екрані «Сервіси ШІ».') and not has(screen, 'увімкніть'), 'де ввести')
  same(#S.requests, 0, 'нічого не надіслано')
  finish()
  no_errors()
end

-- Вибрано OpenRouter, а ключ є лише до Gemini: мовчки на інший не переходить.
function T.sandfly_no_key_for_chosen()
  start({ useSandflyKeys = true, provider = 'openrouter', claude_api_key = 'CLAUDE-KEY' })
  local screen = S.window():screen()
  check(has(screen, 'Немає ключа до OpenRouter: ні в помічнику, ні в SandFly.'), 'пояснення')
  check(has(screen, 'openrouter.ai') and not has(screen, 'aistudio'), 'лише про вибрану службу')
  finish()
  no_errors()
end

-- Ключ є в SandFly, але перемикач вимкнено.
function T.sandfly_keys_off()
  start({ claude_api_key = '' })
  check(has(S.window():screen(), 'Немає ключа до ШІ.'), 'пояснення')
  for _, key in ipairs(S.java_calls) do check(not has(key, 'api_key'), 'ключ не читали') end
  finish()
  no_errors()
end

function T.sandfly_keys_unreadable()
  S.phone.no_keys = true
  start({ useSandflyKeys = true })
  same(#S.windows, 0, 'вікна немає')
  check(has(S.spoken[1], 'Не вдалося прочитати ключ із SandFly. Введіть його в налаштуваннях помічника.'), S.spoken[1])
  no_errors()
end

function T.sandfly_bad_key()
  S.expected_key = 'AIzaSECRETKEY'
  S.answer = function() return { status = 401, body = '{"error":{"code":"authentication","message":"Bad"}}', ms = 300 } end
  start({ useSandflyKeys = true })
  ask('Питання')
  S.run(20000)
  problem('Gemini не прийняв ключ. Перевірте його в SandFly, на екрані «Сервіси ШІ», і відкрийте помічника знову.', 'Питання')
  finish()
  no_errors()
end

-- Дії, дослівна історія з роздумами, друге питання.
function T.openrouter()
  local message
  answers({
    function(r)
      message = '{"role":"assistant","content":null,"refusal":null,"reasoning":"Думаю \\u0456","reasoning_details":[{"type":"reasoning.encrypted","data":"Cp\\/+A=","format":null,"index":0,"x":{}}],"tool_calls":['
        .. rcall('call_1', 'find_commands', '{"query":"Читання"}') .. ','
        .. rcall('call_2', 'read_settings', '{"settings":[' .. item_id(r, 'Озвучувати час') .. ']}') .. ']}'
      return router(message, 'tool_calls')
    end,
    function(r)
      check(has(r.raw, message), 'відповідь повернуто дослівно')
      check(has(results(r)[1].content, 'Читати від початку (Читання)'), 'команди')
      check(has(results(r)[2].content, 'Озвучувати час: вимкнено.'), 'значення')
      return rtext('Відповідь один')
    end,
    function(r)
      same(#r.body.messages, 7, 'реплік')
      return rtext('Відповідь два')
    end,
  })
  start({ openrouter_api_key = 'OPENROUTER-KEY' })
  ask('Чи озвучується час?')
  waits_for('OpenRouter Gemini Helium')
  S.run(60000)
  check(has(S.window():screen(), 'Відповідь один'), 'перша відповідь')
  ask('Ще?')
  S.run(60000)
  check(has(S.window():screen(), 'Відповідь два'), 'друга відповідь')
  same(S.requests[1].body.model, 'google/gemini-helium', 'модель')
  for i = 2, #S.requests do
    local prefix = S.requests[i - 1].raw:match('^(.*)%]}$')
    check(prefix and S.requests[i].raw:sub(1, #prefix) == prefix, 'запит ' .. i .. ' продовжує попередній')
  end
  check(has(table.concat(S.log, '|'), 'Токени: нові 8900, з кешу 100, відповідь 240'), 'токени в журналі')
  finish()
  no_errors()
end

function T.openrouter_claude()
  answers({ rtext('Так') })
  start({ openrouter_api_key = 'OPENROUTER-KEY', openrouter_model = 'anthropic/claude-opus-5.6' })
  ask('Є хто?')
  waits_for('OpenRouter Claude Opus 5.6')
  S.run(60000)
  check(has(S.window():screen(), 'Так'), 'відповідь')
  finish()
  no_errors()
end

function T.openrouter_haiku()
  answers({ rtext('Так') })
  start({ openrouter_api_key = 'OPENROUTER-KEY', openrouter_model = 'anthropic/claude-haiku-5.5' })
  ask('Є хто?')
  waits_for('OpenRouter Claude Haiku 5.5')
  S.run(60000)
  same(S.requests[1].body.model, 'anthropic/claude-haiku-5.5', 'модель')
  finish()
  no_errors()
end

local function other_model(typed, id)
  answers({ rtext('Так') })
  start({ openrouter_api_key = 'OPENROUTER-KEY', openrouter_model = 'openai/gpt-6.1-terra', openrouter_other_model = typed })
  ask('Є хто?')
  waits_for('OpenRouter ' .. id)
  S.run(60000)
  same(S.requests[1].body.model, id, 'модель')
  finish()
  no_errors()
end
function T.openrouter_other() other_model(' minimax/minimax-m4\n', 'minimax/minimax-m4') end
function T.openrouter_other_address() other_model('https://openrouter.ai/x-ai/grok-4.7', 'x-ai/grok-4.7') end
function T.openrouter_other_blank()
  answers({ rtext('Так') })
  start({ openrouter_api_key = 'OPENROUTER-KEY', openrouter_model = 'openai/gpt-6.1-terra', openrouter_other_model = '  ' })
  ask('Є хто?')
  waits_for('OpenRouter GPT-6.1 Terra')
  S.run(60000)
  finish()
  no_errors()
end

-- Поле «Інша модель» інших служб не стосується.
function T.other_model_only_openrouter()
  answers({ gtext('Так') })
  start({ gemini_api_key = 'GEMINI-KEY', openrouter_other_model = 'x-ai/grok-4.7' })
  ask('Є хто?')
  waits_for('Gemini Helium')
  S.run(60000)
  same(S.requests[1].body.model, 'gemini-helium', 'модель')
  finish()
  no_errors()
end

-- Аргументи дії модель зіпсувала: скрипт каже їй про це й працює далі.
function T.openrouter_bad_arguments()
  answers({
    function() return router('{"role":"assistant","content":"","tool_calls":[' .. rcall('call_1', 'find_commands', '{"query":') .. ',' .. rcall('call_2', 'fly', '') .. ']}', 'stop') end,
    function(r)
      if SHOW then print(results(r)[1].content) print(results(r)[2].content) end
      check(results(r)[1].content ~= '', 'відповідь на зіпсоване')
      same(results(r)[2].content, 'Помилка. Такої дії немає.', 'невідома дія')
      return rtext('Готово')
    end,
  })
  start({ openrouter_api_key = 'OPENROUTER-KEY' })
  ask('Питання')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), 'відповідь')
  finish()
  no_errors()
end

function T.openrouter_errors()
  local function err(status, code, message, http)
    return { status = http or status, body = '{"error":{"code":' .. code .. ',"message":' .. q(message) .. ',"metadata":{"provider_name":"Google"}},"user_id":"u"}', ms = 300 }
  end
  local current
  S.answer = function() return { status = current.status, body = current.body, ms = 300 } end
  start({ openrouter_api_key = 'OPENROUTER-KEY' })
  for i, e in ipairs({
    { err(400, 400, 'Provider returned error'), 'OpenRouter не прийняв запиту. Його пояснення: Provider returned error' },
    { err(400, 400, 'google/x is not a valid model ID'), 'OpenRouter не має моделі Gemini Helium. Виберіть іншу в налаштуваннях скрипту.' },
    { err(401, 401, 'User not found.'), 'OpenRouter не прийняв ключ. Перевірте його в налаштуваннях скрипту.' },
    { err(402, 402, 'Insufficient credits'), 'На рахунку OpenRouter закінчилися гроші.' },
    { err(403, 403, 'Budget'), 'Із цим ключем OpenRouter не дає доступу до моделі Gemini Helium.' },
    { err(404, 404, 'No endpoints found that support tool use.'), 'Модель Gemini Helium не вміє користуватися діями помічника. Виберіть іншу в налаштуваннях скрипту.' },
    { err(404, 404, 'No endpoints found'), 'OpenRouter не має моделі Gemini Helium.' },
    { err(408, 408, 'Timed out'), 'OpenRouter не дочекався відповіді моделі Gemini Helium. Спробуйте ще раз або виберіть швидшу модель.' },
    { err(429, 429, 'Rate limited'), 'Забагато запитів до OpenRouter за короткий час.' },
    { err(502, 502, 'Bad gateway'), 'На сервері OpenRouter сталася помилка.' },
    { err(503, 503, 'No provider'), 'OpenRouter зараз перевантажений.' },
    -- Помилка, про яку сказано вже у відповіді з кодом 200.
    { err(502, 502, 'Upstream', 200), 'На сервері OpenRouter сталася помилка.' },
    { { status = 200, body = '{"choices":[{"finish_reason":"error","error":{"code":429,"message":"Slow"},"message":{"role":"assistant","content":"Поча"}}]}' }, 'Забагато запитів до OpenRouter' },
    { router('{"role":"assistant","content":""}', 'content_filter'), 'OpenRouter відмовився відповідати.' },
    { router('{"role":"assistant","content":null}', 'length'), 'Відповідь виявилася задовгою.' },
    { router('{"role":"assistant","content":null}', 'stop'), 'OpenRouter нічого не відповів.' },
    { { status = 200, body = '{"choices":[]}' }, 'OpenRouter не зміг відповісти.' },
  }) do
    current = e[1]
    current.status = current.status or 200
    local before = #S.requests
    ask('Питання ' .. i)
    S.run(60000)
    problem(e[2], 'Питання ' .. i)
    same(#S.requests - before, 1, 'сам не повторює: ' .. e[2])
    same(#S.requests[#S.requests].body.messages, 2, 'розмова чиста')
  end
  finish()
  no_errors()
end

-- Кожна модель зі списків має людську назву, а в описах моделей немає зайвих.
function T.model_names()
  start({ openrouter_api_key = 'OPENROUTER-KEY' })
  answers({})
  for _, setting in ipairs(S.manifest.settings) do
    if setting.key:find('_model$') and setting.options then
      local names, found = S.source:match('\nlocal MODELS = (%b{})'), false
      for _, option in ipairs(setting.options) do
        local label = names:match("%['" .. option.value:gsub('%p', '%%%0') .. "'%] = '([^']+)'")
        check(label and option.label:sub(1, #label) == label, 'назва ' .. option.value)
        found = found or option.value == setting.default
      end
      check(found, 'типова модель є у списку ' .. setting.key)
    end
  end
  finish()
  no_errors()
end

local function tool_answers(input, tool, look)
  answers({
    function(r)
      local i = type(input) == 'function' and input(r) or input
      return claude('[' .. use('toolu_1', tool, i) .. ']', 'tool_use')
    end,
    function(r) look(results(r)[1], r) return text('Готово') end,
  })
end

local function all_values(r)
  local ids = {}
  for id in system_of(r):gmatch('Екран (%d+): ') do ids[#ids + 1] = id end
  return '{"screens":[' .. table.concat(ids, ',') .. ']}'
end

function T.values_hidden()
  tool_answers(all_values, 'read_settings', function(result)
    local t = result.content
    if SHOW then print(t) end
    for _, line in ipairs({ 'Озвучувати пароль: увімкнено.', 'Озвучувати час: вимкнено.', 'Пунктуація: Більшість.', 'Пауза: 500.',
      'Коефіцієнт: 1.5.', 'Моє привітання: приховано.', 'Мій код: приховано.', 'Що озвучувати: Час; ще 1 приховано.',
      'Клавіша вимкнення мікрофона: Читати від початку.', 'Ключ API Gemini: ключ доступу або пароль, помічник його не читає.',
      'Недоступне: помічник цього не бачить, подивитися можна на екрані «Сервіси ШІ».', 'Зламане: не вдалося прочитати.',
      'Емодзі: Так, типово.', 'Мовлення: це екран.', 'Команди: це екран, його вмісту в переліку немає.',
      'Нове: невідомо: це екран, кнопка або налаштування, якого ще не змінювали.', 'Гучність медіа: 8 із 15.',
      'Довідка: значення не має: відкриває екран або виконує дію.',
      'Провести двома пальцями вгору: SandFly не обробляє цього жесту: ним прокручують вміст додатків.',
      'Торкнутися трьома пальцями: Описати, що на екрані.' }) do check(has(t, line), line) end
    check(not has(t, 'Пояснення: '), 'пояснень для довгого переліку немає')
    check(has(t, 'Пояснення й варіанти є, лише коли запитано не більше 40 пунктів.'), 'про це сказано')
  end)
  start()
  ask('Усе')
  S.run(60000)
  for _, key in ipairs(S.java_calls) do check(not has(key, 'api_key'), 'ключ навіть не читали') end
  finish()
  no_errors()
end

function T.values_shown()
  tool_answers(all_values, 'read_settings', function(result)
    local t = result.content
    for _, line in ipairs({ 'Моє привітання: ТАЄМНЕ ПРИВІТАННЯ.', 'Мій код: 1234987.', 'Що озвучувати: ТАЄМНИЙ ПУНКТ; Час.',
      'Провести пальцем угору, потім праворуч: ТАЄМНИЙ МАКРОС.', 'Ключ API Gemini: ключ доступу або пароль, помічник його не читає.' }) do check(has(t, line), line .. '\n' .. t:sub(1, 3000)) end
  end)
  start({ claude_api_key = 'CLAUDE-KEY', hideTexts = false })
  ask('Усе')
  S.run(60000)
  finish()
  no_errors()
end

function T.script_command_name()
  S.phone.gestures.pref_shortcut_up = 'SCRIPT:1'
  tool_answers(function(r) return '{"settings":[' .. item_id(r, 'Провести пальцем угору') .. ']}' end, 'read_settings', function(result)
    check(has(result.content, 'Провести пальцем угору: ТАЄМНИЙ СКРИПТ: команда.'), result.content)
  end)
  start({ claude_api_key = 'CLAUDE-KEY', hideTexts = false })
  ask('Жест')
  S.run(60000)
  finish()
  no_errors()
end

function T.two_fingers_handled()
  S.phone.two_finger.handled = true
  tool_answers('{"query":"прокрутити"}', 'find_commands', function(result)
    check(has(result.content, 'Прокрутити вгору (Прокручування): Жести > Жести двома пальцями > Провести двома пальцями вгору.'), result.content)
    check(has(result.content, 'Команд, які додав користувач'), 'застереження')
  end)
  start()
  ask('Як прокрутити?')
  S.run(60000)
  finish()
  no_errors()
end

function T.two_fingers_unknown()
  S.phone.two_finger.broken = true
  tool_answers('{"query":"прокрутити"}', 'find_commands', function(result)
    check(has(result.content, 'Провести двома пальцями вгору.'), result.content)
  end)
  start()
  ask('Як прокрутити?')
  S.run(60000)
  check(has(table.concat(S.log, '\n'), 'Не вдалося дізнатися, чи діють свайпи двома пальцями'), 'у журналі є запис')
  finish()
  no_errors()
end

function T.search_words()
  tool_answers('{"query":"буфер обміну"}', 'find_commands', function(result)
    check(has(result.content, 'Історія буфера обміну (Редагування тексту): ні жесту, ні клавіші гучності немає.'), result.content)
  end)
  start()
  ask('?')
  S.run(60000)
  finish()
  no_errors()
end

function T.search_nothing()
  tool_answers('{"query":"борщ"}', 'find_commands', function(result)
    same(result.content, 'Нічого не знайдено. Категорії команд: Навігація; Прокручування; Описи зображень і екрана; Читання; Редагування тексту; Інше.', 'категорії')
  end)
  start()
  ask('?')
  S.run(60000)
  finish()
  no_errors()
end

function T.odd_calls()
  answers({
    claude('[' .. table.concat({ use('t1', 'format_phone', '{}'), use('t2', 'read_settings', '{}'), use('t3', 'read_settings', '{"settings":"7","screens":null}'),
      use('t4', 'read_settings', '{"settings":[99999,"x",{}],"screens":[777]}'), use('t5', 'find_commands', '{}'),
      use('t6', 'find_commands', '{"query":["a"]}'), use('t7', 'read_settings', '[]') }, ',') .. ']', 'tool_use'),
    function(r)
      local list = results(r)
      if SHOW then for i, x in ipairs(list) do print(i, x.is_error, x.content) end end
      same(list[1].is_error, true, 'невідома дія') same(list[1].content, 'Такої дії немає.', 'невідома дія')
      same(list[2].is_error, true, 'без номерів')
      check(not list[3].is_error and has(list[3].content, '\n7 '), 'одне число замість списку')
      check(has(list[4].content, 'У переліку немає: пункту 99999, екрана 777.'), list[4].content)
      check(has(list[5].content, 'Нічого не знайдено'), 'без слів')
      same(list[7].is_error, true, 'список замість об\'єкта')
      return text('Добре')
    end,
  })
  start()
  ask('?')
  S.run(60000)
  check(has(S.window():screen(), 'Добре'), 'відповідь')
  finish()
  no_errors()
end

function T.network_down()
  answers({ { error = 'Unable to resolve host', ms = 50 }, text('Є звʼязок') })
  start()
  ask('Питання')
  S.run(20000)
  problem("Немає зв'язку з Claude. Перевірте інтернет і спробуйте ще раз.", 'Питання')
  ask('Питання')
  S.run(20000)
  same(#S.requests[2].body.messages, 1, 'невдале питання забуто')
  check(has(S.window():screen(), 'Є звʼязок'), 'друга спроба')
  finish()
  no_errors()
end

function T.too_slow()
  answers({ { error = 'timeout', ms = 60010 } })
  start()
  ask('Питання')
  S.run(120000)
  problem('Claude не відповів за хвилину. Спробуйте ще раз або виберіть швидшу модель.', 'Питання')
  if SHOW then print(table.concat(S.spoken, '\n')) end
  same(#S.spoken, 5, 'сказано: чекаю, потім тричі-чотири «Ще чекаю»')
  finish()
  no_errors()
end

local function api_error(status, body, headers) return { status = status, body = body, headers = headers, ms = 300 } end
local function claude_error(status, kind, headers)
  return api_error(status, '{"type":"error","error":{"type":"' .. kind .. '","message":"Some message"},"request_id":"req_1"}', headers)
end
local function gemini_error(status, code) return api_error(status, '{"error":{"code":"' .. code .. '","message":"Some message"}}') end

local ERRORS = {
  { claude_error(400, 'invalid_request_error'), 'Claude не прийняв запиту. Його пояснення: Some message' },
  { api_error(400, ''), 'Claude не прийняв запиту.' },
  { claude_error(500, 'api_error'), 'На сервері Claude сталася помилка. Натисніть «Запитати» ще раз.' },
  { api_error(429, '{"type":"error","error":{"type":"rate_limit_error","message":"You have reached","details":{"error_code":"enforced_spend_limit_reached"}}}'),
    'Вичерпано місячний ліміт витрат Claude. Перевірте його на сайті platform.claude.com.' },
  { claude_error(401, 'authentication_error'), 'Claude не прийняв ключ. Перевірте його в налаштуваннях скрипту.' },
  { claude_error(402, 'billing_error'), 'На рахунку Claude закінчилися гроші. Поповніть його й спробуйте ще раз.' },
  { claude_error(403, 'permission_error'), 'Із цим ключем Claude не дає доступу до моделі Sonnet 5.6.' },
  { claude_error(404, 'not_found_error'), 'Claude не має моделі Sonnet 5.6. Виберіть іншу в налаштуваннях скрипту.' },
  { claude_error(413, 'request_too_large'), 'Розмова завелика.' },
  { claude_error(429, 'rate_limit_error', { ['retry-after'] = '7' }), 'Забагато запитів до Claude за короткий час.' },
  { api_error(502, '<html>Bad gateway</html>'), 'На сервері Claude сталася помилка. Натисніть «Запитати» ще раз.' },
  { api_error(503, ''), 'Claude зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.' },
  { claude_error(529, 'overloaded_error'), 'Claude зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.' },
}
function T.claude_errors()
  local current
  S.answer = function() return { status = current.status, body = current.body, headers = current.headers, ms = 300 } end
  start()
  for i, e in ipairs(ERRORS) do
    current = e[1]
    local before = #S.requests
    ask('Питання ' .. i)
    S.run(60000)
    problem(e[2], 'Питання ' .. i)
    same(#S.requests - before, 1, 'сам не повторює: ' .. e[1].status)
    same(#S.requests[#S.requests].body.messages, 1, 'розмова чиста')
  end
  finish()
  no_errors()
end

function T.gemini_errors()
  local current
  S.answer = function() return { status = current.status, body = current.body, ms = 300 } end
  start({ gemini_api_key = 'GEMINI-KEY' })
  for i, e in ipairs({
    { gemini_error(400, 'invalid_request'), 'Gemini не прийняв запиту.' },
    { gemini_error(400, 'safety'), 'Gemini відмовився відповідати.' },
    { gemini_error(401, 'authentication'), 'Gemini не прийняв ключ.' },
    { gemini_error(402, 'payment_required'), 'На рахунку Gemini закінчилися гроші.' },
    { gemini_error(403, 'permission_denied'), 'Із цим ключем Gemini не дає доступу до моделі Helium.' },
    { gemini_error(404, 'model_not_found'), 'Gemini не має моделі Helium.' },
    { gemini_error(429, 'quota_exceeded'), 'Денний ліміт Gemini вичерпано. Спробуйте завтра або виберіть іншу модель.' },
    { gemini_error(429, 'rate_limit_exceeded'), 'Забагато запитів до Gemini за короткий час.' },
    { gemini_error(500, 'api_error'), 'На сервері Gemini сталася помилка. Натисніть «Запитати» ще раз.' },
    { gemini_error(503, 'service_unavailable'), 'Gemini зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.' },
  }) do
    current = e[1]
    local before = #S.requests
    ask('Питання ' .. i)
    S.run(60000)
    problem(e[2], 'Питання ' .. i)
    same(#S.requests - before, 1, 'сам не повторює: ' .. e[2])
  end
  finish()
  no_errors()
end

-- Сервер перевантажений: скрипт каже причину й чекає, доки кнопку натисне людина.
function T.user_repeats()
  answers({ gtext('Перша відповідь'), gemini_error(503, 'service_unavailable'), gtext('Друга відповідь') })
  start({ gemini_api_key = 'GEMINI-KEY' })
  ask('Перше')
  S.run(60000)
  ask('Друге', true)
  S.run(120000)
  problem('Gemini зараз перевантажений. Зачекайте трохи й натисніть «Запитати» ще раз.', 'Друге')
  same(#S.requests, 2, 'сам не повторює')
  check(has(S.window():screen(), 'Ви запитали: Перше\n# Відповідь\nПерша відповідь\n[кнопка] Копіювати питання й відповідь'), 'перша відповідь лишилася')
  local spoken = #S.spoken
  S.run(60000)
  same(#S.spoken, spoken, 'після помилки мовчить')
  S.window():press('Запитати')
  S.run(60000)
  show('після повторного натискання')
  same(#S.requests, 3, 'запит надіслала людина')
  same(S.requests[2].raw, S.requests[3].raw, 'той самий запит')
  local screen = S.window():screen()
  check(has(screen, 'Ви запитали: Друге\n# Відповідь\nДруга відповідь   <- фокус\n[кнопка] Копіювати питання й відповідь\n# Раніше в цій розмові\n# Перше\nПерша відповідь\n[кнопка] Розмови\n'), 'друга відповідь, а під нею перша')
  check(not has(screen, 'перевантажений'), 'старої причини вже немає')
  finish()
  no_errors()
end

-- Не вдався не перший запит питання, а другий, після read_settings: повторне натискання починає з початку.
function T.user_repeats_midway()
  local function look(r) return claude('[' .. use('toolu_1', 'read_settings', '{"settings":[' .. item_id(r, 'Озвучувати час') .. ']}') .. ']', 'tool_use') end
  answers({ look, claude_error(529, 'overloaded_error'), look, text('Вимкнено') })
  start()
  ask('Чи озвучується час?')
  S.run(60000)
  problem('Claude зараз перевантажений.', 'Чи озвучується час?')
  same(#S.requests, 2, 'сам не повторює')
  S.window():press('Запитати')
  S.run(60000)
  same(#S.requests[3].body.messages, 1, 'з початку')
  check(has(S.window():screen(), 'Вимкнено   <- фокус'), 'відповідь')
  finish()
  no_errors()
end

function T.copy_button()
  answers({ text('Вільні такі жести:\n- **Угору**, потім праворуч\n- Униз'), claude('[{"type":"text","text":"Початок"}]', 'max_tokens') })
  start()
  check(not has(S.window():screen(), 'Копіювати'), 'без відповіді копіювати нічого')
  ask('Які жести вільні?')
  S.run(60000)
  local spoken = #S.spoken
  S.window():press('Копіювати питання й відповідь')
  S.run(500)
  same(S.clipboard, 'Питання: Які жести вільні?\n\nВідповідь: Вільні такі жести:\nУгору, потім праворуч\nУниз', 'скопійовано')
  same(#S.spoken, spoken + 1, 'сказано раз')
  check(has(S.spoken[#S.spoken], 'Скопійовано'), S.spoken[#S.spoken])
  -- Поки чекає на нову відповідь, копіює ту, яка у вікні.
  S.clipboard = nil
  ask('Ще?')
  S.run(1000)
  S.window():press('Копіювати питання й відповідь')
  S.run(300)
  check(has(S.clipboard, 'Питання: Які жести вільні?'), 'під час очікування — попередня')
  S.run(60000)
  S.window():press('Копіювати питання й відповідь')
  S.run(500)
  same(S.clipboard, 'Питання: Ще?\n\nВідповідь: Початок\nВідповідь обірвано: вона задовга.', 'нова відповідь')
  finish()
  no_errors()
end

function T.copy_refused()
  S.refuse.clipboard = true
  answers({ text('Добре') })
  start()
  ask('Питання')
  S.run(60000)
  S.window():press('Копіювати питання й відповідь')
  S.run(500)
  same(S.clipboard, nil, 'нічого не скопійовано')
  check(has(S.spoken[#S.spoken], 'Скрипту бракує дозволу clipboard.'), S.spoken[#S.spoken])
  finish()
  no_errors()
end

function T.odd_answers()
  local list = {
    { claude('[]', 'refusal'), 'Claude відмовився відповідати. Спробуйте поставити питання інакше.' },
    { claude('[]', 'end_turn'), 'Claude нічого не відповів.' },
    { claude('[{"type":"text","text":"  \\n "}]', 'end_turn'), 'Claude нічого не відповів.' },
    { claude('[' .. THINK .. ']', 'max_tokens'), 'Відповідь виявилася задовгою.' },
    { claude('[]', 'something_new'), 'Claude не зміг відповісти.' },
    { claude('[]', nil), 'Claude не зміг відповісти.' },
    { claude('[]', 'tool_use'), 'Claude не зміг відповісти.' },
    { { body = '' }, 'Claude надіслав незрозумілу відповідь.' },
    { { body = '<html></html>' }, 'Claude надіслав незрозумілу відповідь.' },
    { { body = '"text"' }, 'Claude надіслав незрозумілу відповідь.' },
    { { body = '{}' }, 'Claude не зміг відповісти.' },
  }
  S.answer = function(n) return list[n] and list[n][1] or text('Добре') end
  start()
  for i, e in ipairs(list) do
    ask('Питання ' .. i)
    S.run(60000)
    problem(e[2], 'Питання ' .. i)
  end
  ask('Останнє')
  S.run(60000)
  same(#S.requests[#S.requests].body.messages, 1, 'розмова чиста')
  check(has(S.window():screen(), 'Добре'), 'відповідь')
  finish()
  no_errors()
end

function T.cut_answer()
  answers({ claude('[{"type":"text","text":"Початок довгої"}]', 'max_tokens'), text('Далі') })
  start()
  ask('Питання')
  S.run(60000)
  show()
  check(has(S.window():screen(), 'Початок довгої   <- фокус\nВідповідь обірвано: вона задовга.'), 'обірвана відповідь')
  ask('Ще')
  S.run(60000)
  same(#S.requests[2].body.messages, 1, 'обірваної відповіді в розмові немає')
  check(has(S.window():screen(), '# Питання\nПочаток довгої\nВідповідь обірвано: вона задовга.\n[кнопка] Розмови'), 'позначка лишилася біля своєї відповіді')
  finish()
  no_errors()
end

function T.long_answer()
  local lines = {}
  for i = 1, 120 do lines[i] = '- пункт ' .. i end
  answers({ text(table.concat(lines, '\n')), text('Коротко') })
  start()
  ask('Питання')
  S.run(60000)
  local screen = S.window():screen()
  check(has(screen, 'пункт 1   <- фокус\nпункт 2\n'), 'початок')
  check(has(screen, '\nпункт 120\n[кнопка] Копіювати питання й відповідь\n[кнопка] Розмови\n[кнопка] Нова розмова\n[кнопка] Закрити'), 'кінець не загублено')
  ask('Ще')
  S.run(60000)
  same(#S.window().items, 14, 'стара відповідь — одна частина') -- кнопка скасування теж там, але її не видно
  finish()
  no_errors()
end

function T.endless_calls()
  S.answer = function(n) return claude('[' .. use('t' .. n, 'find_commands', '{"query":"читати"}') .. ']', 'tool_use') end
  start()
  ask('Питання')
  S.run(200000)
  problem('Claude не знайшов відповіді.', 'Питання')
  same(#S.requests, 10, 'межа')
  finish()
  no_errors()
end

function T.close_while_loading()
  start()
  ask('Питання')
  S.run(300)
  finish()
  same(#S.requests, 0, 'запиту не було')
  no_errors()
end

function T.close_while_waiting()
  answers({ claude('[' .. use('t1', 'find_commands', '{"query":"читати"}') .. ']', 'tool_use', { ms = 9000 }) })
  start()
  ask('Питання')
  S.run(5000)
  same(#S.requests, 1, 'запит є')
  S.window():back()
  S.run(20000)
  check(S.idle(), 'спокій')
  same(#S.requests, 1, 'після закриття запитів немає')
  local spoken = #S.spoken
  S.run(60000)
  same(#S.spoken, spoken, 'після закриття мовчить')
  no_errors()
end

function T.reopen_is_new_talk()
  answers({ text('Один'), text('Два') })
  start()
  ask('Перше')
  S.run(60000)
  S.window():press('Закрити')
  S.run(100)
  S.command()
  S.run(500)
  same(#S.windows, 2, 'нове вікно')
  ask('Друге')
  S.run(60000)
  same(#S.requests[2].body.messages, 1, 'нова розмова')
  finish()
  no_errors()
end

-- Вікно закрили, не дочекавшись відповіді, і відкрили знову: стара відповідь туди не потрапляє.
function T.reopen_while_waiting()
  answers({ { status = 200, body = text('Стара').body, ms = 8000 }, text('Нова') })
  start()
  ask('Перше')
  S.run(4000)
  same(#S.requests, 1, 'перший запит')
  S.window():back()
  S.command()
  S.run(500)
  S.window():type('question', 'Друге')
  S.run(20000)
  same(S.window().by_id.question.value, 'Друге', 'поле не чіпали')
  check(not has(S.window():screen(), 'Стара'), 'старої відповіді немає')
  S.window():submit('question')
  S.run(60000)
  check(has(S.window():screen(), 'Нова'), 'нова відповідь')
  finish()
  no_errors()
end

function T.bad_key()
  start({ claude_api_key = 'ключ із сайту' })
  same(#S.windows, 0, 'вікна немає')
  check(has(S.spoken[1], 'Ключ Claude введено неправильно: у ньому є зайві символи.'), S.spoken[1])
  check(not has(table.concat(S.log, '|'), 'сайту'), 'ключа в журналі немає')
  no_errors()
end

function T.command_while_open()
  start()
  S.command()
  S.run(500)
  same(#S.windows, 1, 'друге вікно не відкривається')
  same(S.window().focused, 'question', 'фокус на полі')
  finish()
  no_errors()
end

-- Поки скрипт чекає, кнопка недоступна й каже чому. Про зміну напису чути раз.
function T.button_while_waiting()
  answers({ text('Перша'), claude_error(529, 'overloaded_error'), text('Друга') })
  start()
  ask('Питання', true)
  S.run(1000)
  show('чекає')
  local screen = S.window():screen()
  check(has(screen, '[поле вимкнене] Ваше питання про SandFly: Питання\n[кнопка вимкнена] Чекаю на відповідь від Claude Sonnet 5.6   <- фокус\n[кнопка] Закрити'), 'кнопка недоступна')
  S.run(60000)
  check(has(S.window():screen(), '[кнопка] Запитати\nВи запитали: Питання\n# Відповідь\nПерша   <- фокус\n'), 'кнопка знову доступна')
  ask('Питання', true)
  S.run(60000)
  problem('Claude зараз перевантажений.', 'Питання')
  S.window():press('Запитати')
  S.run(1000)
  check(not has(S.window():screen(), 'перевантажений'), 'старої причини вже не видно')
  S.run(60000)
  check(has(S.window():screen(), 'Друга   <- фокус'), 'друга відповідь')
  if SHOW then print(table.concat(S.spoken, '\n')) end
  same(#S.spoken, 3, 'сказано раз на кожне натискання')
  for _, said in ipairs(S.spoken) do same(said:match('^[%d.]+ (.*)$'), 'Чекаю на відповідь', 'голосом коротко, без моделі') end
  finish()
  no_errors()
end

function T.focus_on_open()
  start()
  show('після відкриття')
  check(has(S.window():screen(), '[поле] Ваше питання про SandFly:    <- фокус\n[кнопка] Запитати\n'), 'фокус на полі')
  same(S.window().moved, nil, 'фокус поставив сам SandFly, скрипт його не перебивав')
  finish()
  no_errors()
end

-- У налаштуваннях SandFly вимкнено «Переміщувати фокус до нових вікон».
function T.focus_on_open_by_script()
  S.phone.focuses_windows = false
  start()
  same(S.window().focused, 'question', 'фокус на полі')
  same(S.window().moved, 1, 'поставив скрипт')
  finish()
  no_errors()
end

function T.closed_at_once()
  S.settings.claude_api_key = 'KEY'
  S.load()
  S.command()
  S.run(400)
  S.window():back()
  S.run(5000)
  same(S.window().moved, nil, 'закритого вікна не чіпає')
  finish()
  no_errors()
end

function T.empty_and_double()
  answers({ text('Один') })
  start()
  ask('   ')
  S.run(500)
  check(has(S.spoken[1], 'Спершу напишіть питання'), 'підказка')
  ask('Питання', true)
  S.window():press('Запитати') -- удруге, перш ніж кнопка стала недоступною
  S.run(200)
  check(has(S.spoken[#S.spoken], 'Ще чекаю на відповідь'), 'друге натискання')
  S.run(60000)
  same(#S.requests, 1, 'один запит')
  finish()
  no_errors()
end

local function spoken_problem(part)
  if SHOW then print(table.concat(S.spoken, '\n')) end
  same(#S.windows, 0, 'вікна немає')
  same(#S.spoken, 1, 'сказано раз')
  check(has(S.spoken[1], part), S.spoken[1])
  S.run(5000)
  check(S.idle(), 'спокій')
  no_errors()
end
function T.old_sandfly() S.phone.sandfly = '0.8.0' start() spoken_problem('Помічник не працює з цією збіркою SandFly. Йому потрібна збірка 5164 або новіша.') end
function T.old_build() S.phone.old_build = true start() spoken_problem('Помічник не працює з цією збіркою SandFly. Йому потрібна збірка 5164 або новіша.') end
function T.no_service() S.phone.no_service = true start() spoken_problem('SandFly ще не готовий.') end
function T.no_dialogs() S.refuse.dialogs = true start() spoken_problem('Скрипту бракує дозволу dialogs.') end
function T.in_sandfly() S.in_sandfly = true start() spoken_problem('На екранах самого SandFly помічник не відкривається.') end
function T.no_java() start() spoken_problem('Скрипту бракує дозволу java.') end

function T.no_network()
  S.refuse.network = true
  start()
  ask('Питання')
  S.run(60000)
  problem('Скрипту бракує дозволу network.', 'Питання')
  finish()
  no_errors()
end

function T.index_never()
  S.phone.index_never = true
  start()
  ask('Питання')
  S.run(60000)
  problem('SandFly не віддав переліку налаштувань. Спробуйте ще раз.', 'Питання')
  check(has(table.concat(S.spoken, '|'), 'Ще чекаю'), 'не мовчав')
  S.window():back()
  S.run(100)
  no_errors()
end

function T.index_empty()
  S.phone.index_empty = true
  start()
  ask('Питання')
  S.run(60000)
  problem('SandFly віддав порожній перелік налаштувань.', 'Питання')
  finish()
  no_errors()
end

function T.no_style()
  S.phone.no_style = true
  answers({ text('Добре') })
  start()
  ask('Питання')
  S.run(60000)
  check(has(S.window():screen(), 'Добре'), 'відповідь')
  finish()
  no_errors()
end

function T.bad_gestures()
  S.phone.bad_gestures = '{"gestureProfiles":[]}'
  start()
  ask('Питання')
  S.run(60000)
  problem('Сталася помилка. Її записано в журнал скрипту.', 'Питання')
  check(has(table.concat(S.log, '\n'), 'У відповіді SandFly немає жестів'), 'у журналі')
  finish()
  no_errors()
end

-- SandFly зупинив скрипт посеред роботи: про це теж треба сказати.
function T.killed()
  answers({ text('Добре') })
  start()
  local export = S.phone.gestures
  S.phone.gestures = setmetatable({}, { __pairs = function() local t = os.clock() while os.clock() - t < 0.25 do end return next, export end })
  ask('Питання')
  S.run(30000)
  check(S.timeouts >= 1, 'скрипт зупинено')
  S.phone.gestures = export
  S.run(260000)
  problem('Відповідь не надійшла вчасно. Спробуйте ще раз.', 'Питання')
  ask('Питання')
  S.run(60000)
  check(has(S.window():screen(), 'Добре'), 'після цього працює')
  finish()
  check(#S.errors == 0, 'помилки')
end

-- Довга розмова: нічого не ламається, коли запит майже мегабайт.
function T.huge_talk()
  S.answer = function() return text(string.rep('слово ', 20000)) end
  start()
  for i = 1, 6 do
    ask('Питання ' .. i)
    S.run(60000)
  end
  problem('Розмова завелика. Виберіть «Нова розмова» і поставте питання ще раз.', 'Питання 6')
  finish()
  no_errors()
end

function T.big_phone()
  tool_answers(all_values, 'read_settings', function(result, r)
    print(string.format('  перелік: %d знаків, запит: %d байтів, значення: %d байтів', utf8.len(system_of(r)), #r.raw, #result.content))
    check(has(result.content, 'Показано 400 із '), 'обрізано: ' .. result.content:sub(-300))
  end)
  start()
  ask('Усе')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  print(string.format('  найдовший відрізок без перерви: %.0f мс', S.longest))
  finish()
  no_errors()
end


---------------------------------------------------------------------------------------------------
-- Читання налаштувань: типові значення, повзунки, списки, профілі, гучність телефону

local M, B, C = S.MATERIAL, S.BASE, S.COMMANDS

-- Додає пункт і до переліку, і до опису екрана: { назва, шлях, ключ, тег, поля, решта }.
local function add_item(title, path, key, tag, fields, more)
  local e = { title = title, path = path, key = key }
  for k, v in pairs(more or {}) do e[k] = v end
  table.insert(S.phone.entries, e)
  if tag then
    local f = { key = key }
    for k, v in pairs(fields or {}) do f[k] = v end
    table.insert(S.phone.xml[5].items, { tag, f })
  end
end

-- Питає про всі екрани й перевіряє рядки. lines — те, що має бути, wrong — чого не має бути.
local function expect_values(lines, wrong, settings)
  tool_answers(all_values, 'read_settings', function(result)
    local t = '\n' .. result.content .. '\n'
    if SHOW then print(t) end
    for _, line in ipairs(lines) do check(t:find('\n%d+ ' .. line:gsub('%p', '%%%0') .. '\n'), 'немає рядка: ' .. line .. '\n' .. t:sub(1, 6000)) end
    for _, part in ipairs(wrong or {}) do check(not has(t, part), 'зайве: ' .. part) end
  end)
  start(settings)
  ask('Усе')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  finish()
  no_errors()
end

local SPEECH = { 'Мовлення' }
local SHOWN = { claude_api_key = 'CLAUDE-KEY', hideTexts = false }

-- Зміна 1: чого не міняли, те має типове значення з опису екрана, а не «невідомо».
function T.defaults()
  local r = S.phone.resources
  r.bool.from_bool = true
  r.integer.from_integer = 25
  r.string.from_string = 'b'
  r.string.pref_only_resource_default = '40'
  add_item('Записано прямо', SPEECH, 'pref_a', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'true' })
  add_item('Записано посиланням', SPEECH, 'pref_b', 'CommandSwitchPreference', { defaultValue = '@bool/from_bool' })
  add_item('Вимкнено типово', SPEECH, 'pref_c', M .. 'AccessibilitySuiteCheckBoxPreference', { defaultValue = 'false' })
  add_item('Список', SPEECH, 'pref_d', M .. 'AccessibilitySuiteListPreference', { defaultValue = '@string/from_string' }, { choices = { { 'a', 'Перший' }, { 'b', 'Другий' } } })
  add_item('Число', SPEECH, 'pref_e', 'EditTextPreference', { defaultValue = '@integer/from_integer' })
  add_item('Текст SandFly', SPEECH, 'pref_f', 'EditTextPreference', { defaultValue = 'dd MMMM' })
  add_item('Типове лише в ресурсі', SPEECH, 'pref_only_resource', 'EditTextPreference')
  add_item('Типового ніде немає', SPEECH, 'pref_g', M .. 'AccessibilitySuiteSwitchPreference')
  add_item('Повернули типове', SPEECH, 'pref_h', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'true' })
  add_item('Список, набір той самий', SPEECH, 'pref_i', 'MultiSelectListPreference', { defaultValue = '@array/included_default' }, { choices = { { 'time', 'Час' }, { 'battery', 'Заряд' } } })
  add_item('Список, набір не міняли', SPEECH, 'pref_j', 'MultiSelectListPreference', { defaultValue = '@array/included_default' }, { choices = { { 'time', 'Час' }, { 'battery', 'Заряд' } } })
  add_item('Порожній набір', SPEECH, 'pref_k', 'MultiSelectListPreference', { defaultValue = '@array/included_default' })
  add_item('Пристрої', SPEECH, 'pref_l', 'MultiSelectListPreference')
  add_item('Рівні', SPEECH, 'pref_m', 'MultiSelectListPreference')
  add_item('Дослідження дотиком', SPEECH, 'pref_explore_by_touch_reflect', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'true' })
  local v = S.phone.values
  v.pref_explore_by_touch = false -- сам перемикач нічого не зберігає
  v.pref_h, v.pref_i, v.pref_k, v.pref_l, v.pref_m = true, S.set({ 'battery', 'time' }), S.set({}), S.set({ 'ТАЄМНА КОЛОНКА', 'ТАЄМНІ НАВУШНИКИ' }), S.set({ '20', '80' })
  expect_values({ 'Записано прямо: увімкнено, типово.', 'Записано посиланням: увімкнено, типово.', 'Вимкнено типово: вимкнено, типово.',
    'Список: Другий, типово.', 'Число: 25, типово.', 'Текст SandFly: dd MMMM, типово.', 'Типове лише в ресурсі: 40, типово.',
    'Типового ніде немає: не змінювали, типове визначає сама SandFly.', 'Повернули типове: увімкнено, типово.',
    'Список, набір той самий: Заряд; Час, типово.', 'Список, набір не міняли: Заряд; Час, типово.', 'Порожній набір: нічого не вибрано.',
    'Пристрої: вибрано 2, назви приховано.', 'Рівні: 20; 80.', 'Емодзі: Так, типово.', 'Дослідження дотиком: вимкнено.' })
end

-- Зміна 2: повзунки тримають значення під іншою назвою, а записане під назвою з екрана застаріває.
local function add_sliders()
  add_item('Гучність мовлення', SPEECH, 'pref_speech_volume_seekbar_key_int', M .. 'AccessibilitySeekBarPreference', { persistent = 'false' })
  add_item('Темп мовлення', SPEECH, 'pref_speech_rate_seekbar_key_int', B .. 'SpeechRatePreference', { defaultValue = '100' })
  add_item('Висота тону мовлення', SPEECH, 'pref_speech_pitch_seekbar_key_int', M .. 'AccessibilitySeekBarPreference')
  add_item('Гучність відгуку', SPEECH, 'pref_soundback_volume_seekbar_int', B .. 'PercentSeekBarPreference', { persistent = 'false' })
  add_item('Сила вібрації', SPEECH, 'pref_vibration_strength', B .. 'PercentSeekBarPreference', { defaultValue = '100' })
  table.remove(S.phone.entries, 4) -- вигаданий «Темп мовлення»
end
function T.sliders_changed()
  add_sliders()
  local v = S.phone.values
  v.pref_speech_volume, v.pref_rate_volume, v.pref_speech_rate_seekbar_key_int, v.pref_pitch_volume = '65', '1.7500001', 100, '0.85'
  v.pref_soundback_volume, v.pref_vibration_strength = '30', 40
  expect_values({ 'Гучність мовлення: 65%.', 'Темп мовлення: 175%.', 'Висота тону мовлення: 85%.', 'Гучність відгуку: 30%.', 'Сила вібрації: 40%.' })
end
function T.sliders_default()
  add_sliders()
  S.phone.values.pref_pitch_volume = '1.0'
  S.phone.values.pref_rate_volume = '1'
  expect_values({ 'Гучність мовлення: 100%, типово.', 'Темп мовлення: 100%, типово.', 'Висота тону мовлення: 100%, типово.',
    'Гучність відгуку: 50%, типово.', 'Сила вібрації: 100%, типово.' })
end

-- Зміна 3: списки, варіанти яких SandFly додає сама; порожні тексти; «Озвучувати символи пароля».
local function add_lists()
  add_item('Синтезатор', SPEECH, 'pref_tts_engine', M .. 'AccessibilitySuiteListPreference')
  add_item('Голос', SPEECH, 'pref_tts_voice', 'ListPreference', { defaultValue = '' })
  add_item('Темп для емодзі', SPEECH, 'pref_emoji_rate', 'ListPreference', { defaultValue = '' })
  add_item('Озвучувати символи пароля', SPEECH, 'pref_speak_password_characters', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'false' })
  add_item('Текст перед часом', SPEECH, 'pref_before_time', 'EditTextPreference', { defaultValue = '' })
  add_item('Текст після часу', SPEECH, 'pref_after_time', 'EditTextPreference', { defaultValue = '' })
  local v = S.phone.values
  v.pref_tts_engine, v.pref_emoji_rate, v.pref_speak_password_characters = 'com.google.android.tts', '120', true
  v.pref_before_time, v.pref_after_time = '', 'ТАЄМНИЙ ТЕКСТ'
end
function T.lists_as_saved()
  add_lists()
  expect_values({ 'Синтезатор: com.google.android.tts (так записано в SandFly).', 'Голос: нічого окремого не вибрано, типово.',
    'Темп для емодзі: 120 (так записано в SandFly).', 'Озвучувати символи пароля: увімкнено.', 'Текст перед часом: порожньо, типово.',
    'Текст після часу: приховано.', 'Озвучувати пароль: увімкнено.' }, { 'com.google.android.tts, типово' })
end
function T.lists_as_saved_shown()
  add_lists()
  expect_values({ 'Текст перед часом: порожньо, типово.', 'Текст після часу: ТАЄМНИЙ ТЕКСТ.', 'Мій код: 1234987.' }, nil, SHOWN)
end

-- Зміна 4: вибір одного варіанта з кількох.
local ONE_OF = {
  { 'TypingMethodPrefFragment$TypingMethodPref', 'pref_typing_confirmation', 'getMethod', 'Метод набору тексту',
    { { 'Двічі торкнутися', 0 }, { 'Підняти палець', 1 }, { 'Торкнутися', 4 } } },
  { 'FocusDelayPrefFragment$FocusDelayPref', 'pref_touch_focus_time_out_key', 'getDelay', 'Затримка фокусування',
    { { '0,05 секунди', 100 }, { '0,1 секунди (типово)', 150 }, { '2 секунди', 2000 } } },
  { 'TypingFocusDelayPrefFragment$TypingFocusDelayPref', 'pref_typing_focus_time_out_key', 'getDelay', 'Затримка під час введення',
    { { '0,25 секунди', 250 }, { '0,3 секунди (типово)', 300 } } },
  { 'FocusIndicatorPrefFragment$FocusIndicatorPref', 'pref_border_color_key', 'getColorId', 'Колір',
    { { 'Типовий', '@color/first' }, { 'Червоний', '@color/red' }, { 'Синій', '@color/blue' } } },
  { 'TextFormattingAnnouncementModeFragment$AnouncementModePref', 'pref_text_formatting_announcement_mode_key', 'getModeId', 'Стиль оголошень',
    { { 'Мовлення й звук', '@string/mode_both' }, { 'Лише мовлення', '@string/mode_speech' } } },
}
local function add_one_of()
  local r = S.phone.resources
  r.color.first, r.color.red, r.color.blue = -16711681, -65536, -16776961
  r.string.mode_both, r.string.mode_speech = 'SPEECH_SOUND', 'SPEECH'
  for n, about in ipairs(ONE_OF) do
    local class, key, method, title, options = table.unpack(about)
    local fragment = B .. class:match('^(.*)%$')
    local list = {}
    for i, option in ipairs(options) do
      local name = 'option_' .. n .. '_' .. i
      r.string[name] = option[1]
      list[i] = { getTitleId = '@string/' .. name, [method] = option[2] }
      add_item(option[1], { title }, nil, nil, nil, { screen = fragment })
    end
    S.phone.options[B .. class] = list
    -- Колір має ще й свої пункти з ключами, а посилання на нього — власний ключ.
    add_item(title, SPEECH, n == 4 and 'pref_color_screen' or key, M .. 'AccessibilitySuitePreference', { fragment = fragment })
  end
  add_item('Товста рамка', { 'Колір' }, 'pref_thick_border_key', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'false' }, { screen = B .. 'FocusIndicatorPrefFragment' })
end
function T.one_of_default()
  add_one_of()
  expect_values({ 'Метод набору тексту: це екран, на ньому вибрано «Підняти палець».', 'Підняти палець: вибрано.', 'Двічі торкнутися: не вибрано.',
    'Затримка фокусування: це екран, на ньому вибрано «0,1 секунди (типово)».', '0,1 секунди (типово): вибрано.', '2 секунди: не вибрано.',
    'Затримка під час введення: це екран, на ньому вибрано «0,3 секунди (типово)».', '0,3 секунди (типово): вибрано.',
    'Колір: це екран, на ньому вибрано «Типовий».', 'Типовий: вибрано.', 'Червоний: не вибрано.', 'Товста рамка: вимкнено, типово.',
    'Стиль оголошень: це екран, на ньому вибрано «Мовлення й звук».', 'Мовлення й звук: вибрано.', 'Лише мовлення: не вибрано.' })
end
function T.one_of_changed()
  add_one_of()
  local v = S.phone.values
  v.pref_typing_confirmation, v.pref_touch_focus_time_out_key, v.pref_typing_focus_time_out_key = '4', '2000', '777'
  v.pref_border_color_key, v.pref_text_formatting_announcement_mode_key = -16776961, 'SPEECH'
  expect_values({ 'Метод набору тексту: це екран, на ньому вибрано «Торкнутися».', 'Торкнутися: вибрано.', 'Підняти палець: не вибрано.',
    'Затримка фокусування: це екран, на ньому вибрано «2 секунди».', '2 секунди: вибрано.', '0,1 секунди (типово): не вибрано.',
    'Затримка під час введення: це екран, на ньому вибрано щось, чого помічник не впізнає.', '0,3 секунди (типово): не вибрано.',
    'Колір: це екран, на ньому вибрано «Синій».', 'Синій: вибрано.', 'Типовий: не вибрано.',
    'Стиль оголошень: це екран, на ньому вибрано «Лише мовлення».', 'Лише мовлення: вибрано.' })
end

-- Зміна 5: команди на клавішах гучності.
local function add_volume_keys()
  local keys = { 'Клавіші гучності' }
  add_item('Подвійне натискання клавіші збільшення гучності', keys, 'pref_volume_up_double_press', M .. 'GestureListPreference', { defaultValue = '@string/unassigned' })
  add_item('Довге натискання клавіші зменшення гучності', keys, 'pref_volume_down_long_press', M .. 'GestureListPreference', { defaultValue = '@string/unassigned' })
  add_item('Подвійне натискання клавіші зменшення гучності', keys, 'pref_volume_down_double_press', M .. 'GestureListPreference', { defaultValue = 'NEXT' })
  S.phone.values.pref_volume_up_double_press = 'DESCRIBE_IMAGE'
end
function T.volume_keys()
  add_volume_keys()
  answers({
    claude('[' .. use('t1', 'find_commands', '{"query":"описати зображення"}') .. ',' .. use('t2', 'find_commands', '{"query":"наступний елемент"}') .. ']', 'tool_use'),
    function(r)
      local one, two = results(r)[1].content, results(r)[2].content
      check(has(one, 'Описати зображення (Описи зображень і екрана): Клавіші гучності > Подвійне натискання клавіші збільшення гучності.'), one)
      check(has(two, 'Наступний елемент (Навігація): Жести > Жести одним пальцем > Провести пальцем униз; Клавіші гучності > Подвійне натискання клавіші зменшення гучності.'), two)
      return text('Готово')
    end,
  })
  start()
  ask('Як описати зображення?')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  finish()
  no_errors()
end
function T.volume_keys_values()
  add_volume_keys()
  S.phone.values.pref_volume_down_long_press = 'MACRO:17'
  S.phone.values.pref_volume_down_double_press = 'UNASSIGNED'
  expect_values({ 'Подвійне натискання клавіші збільшення гучності: Описати зображення.',
    'Довге натискання клавіші зменшення гучності: приховано, це дія, яку додав користувач: скрипт, макрос, додаток, меню чи профіль.',
    'Подвійне натискання клавіші зменшення гучності: не призначено.' })
end

-- Зміна 6: профіль жестів і голосовий профіль.
local function add_gesture_profiles(active)
  table.insert(S.phone.entries, { title = 'Профілі жестів', key = 'pref_gesture_profiles_screen', path = { 'Жести' }, screen = B .. 'SandFlyGestureShortcutPreferenceFragment' })
  S.phone.values.pref_gesture_profile = active
  S.phone.values.pref_gesture_profiles = S.encode({
    { id = 'default_text', name = 'Навігація за текстом', gestures = { pref_shortcut_down = 'READ_FROM_TOP' } },
    { id = 'abc-1', name = 'ТАЄМНИЙ ПРОФІЛЬ', gestures = { pref_shortcut_up = 'CLIPBOARD', pref_shortcut_down = 'NEXT', pref_shortcut_down_left = 'MACRO:17', pref_shortcut_2up = 'NEXT' } },
    { id = 'empty', name = 'ТАЄМНИЙ ПОРОЖНІЙ', gestures = setmetatable({}, S.OBJECT) },
  })
end
function T.gesture_profile_hidden()
  add_gesture_profiles('abc-1')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз діє профіль з прихованою назвою.',
    'Провести пальцем угору: Історія буфера обміну, бо діє профіль жестів з прихованою назвою. Без профілю: Попередній елемент.',
    'Провести пальцем униз: Наступний елемент.', -- у профілі те саме
    'Провести пальцем униз, потім ліворуч: приховано, це дія, яку додав користувач: скрипт, макрос, додаток, меню чи профіль, бо діє профіль жестів з прихованою назвою. Без профілю: не призначено.',
    'Торкнутися трьома пальцями: Описати, що на екрані.', -- у профілі цього жесту немає
    'Провести двома пальцями вгору: SandFly не обробляє цього жесту: ним прокручують вміст додатків.' })
end
function T.gesture_profile_shown()
  add_gesture_profiles('abc-1')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз діє профіль «ТАЄМНИЙ ПРОФІЛЬ».',
    'Провести пальцем угору: Історія буфера обміну, бо діє профіль жестів «ТАЄМНИЙ ПРОФІЛЬ». Без профілю: Попередній елемент.' }, nil, SHOWN)
end
function T.gesture_profile_built_in()
  add_gesture_profiles('default_text')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз діє профіль «Навігація за текстом».',
    'Провести пальцем униз: Читати від початку, бо діє профіль жестів «Навігація за текстом». Без профілю: Наступний елемент.' })
end
function T.gesture_profile_empty()
  add_gesture_profiles('empty')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз діє профіль з прихованою назвою.', 'Провести пальцем угору: Попередній елемент.' })
end
function T.gesture_profile_none()
  add_gesture_profiles('')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз жоден профіль не діє.', 'Провести пальцем угору: Попередній елемент.' }, { 'бо діє' })
end
function T.gesture_profile_deleted()
  add_gesture_profiles('немає такого')
  expect_values({ 'Профілі жестів: це екран, його вмісту в переліку немає. Зараз жоден профіль не діє.' }, { 'бо діє' })
end
function T.gesture_profile_commands()
  add_gesture_profiles('abc-1')
  answers({
    claude('[' .. use('t1', 'find_commands', '{"query":"буфер обміну"}') .. ',' .. use('t2', 'find_commands', '{"query":"попередній елемент"}') .. ']', 'tool_use'),
    function(r)
      local one, two = results(r)[1].content, results(r)[2].content
      check(has(one, 'Історія буфера обміну (Редагування тексту): Жести > Жести одним пальцем > Провести пальцем угору, бо діє профіль жестів.'), one)
      check(has(two, 'Попередній елемент (Навігація): Жести > Жести одним пальцем > Провести пальцем угору, але зараз не діє через профіль жестів.'), two)
      return text('Готово')
    end,
  })
  start()
  ask('Яким жестом?')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  finish()
  no_errors()
end
-- Профіль перемкнули, поки вікно відкрите.
function T.gesture_profile_switched()
  add_gesture_profiles('')
  local function look(r) return claude('[' .. use('t1', 'read_settings', '{"settings":[' .. item_id(r, 'Провести пальцем угору') .. ']}') .. ']', 'tool_use') end
  answers({ look,
    function(r) check(has(results(r)[1].content, 'Провести пальцем угору: Попередній елемент.'), results(r)[1].content) return text('Один') end,
    look,
    function(r) check(has(results(r)[1].content, 'Провести пальцем угору: Історія буфера обміну, бо діє'), results(r)[1].content) return text('Два') end,
    look,
    function(r) check(has(results(r)[1].content, 'Провести пальцем угору: Попередній елемент.'), results(r)[1].content) return text('Три') end })
  start()
  ask('Перше')
  S.run(60000)
  local opened = S.xml_opened
  S.phone.values.pref_gesture_profile = 'abc-1'
  ask('Друге')
  S.run(60000)
  check(has(S.window():screen(), 'Два'), S.window():screen())
  S.phone.values.pref_gesture_profile = ''
  ask('Третє')
  S.run(60000)
  check(has(S.window():screen(), 'Три'), S.window():screen())
  same(S.xml_opened, opened, 'описи екранів удруге не читали')
  finish()
  no_errors()
end

local function add_voice_profile(active, ids)
  add_sliders()
  add_lists()
  add_item('Говорити фразами', SPEECH, 'pref_speak_in_phrases', M .. 'AccessibilitySuiteSwitchPreference', { defaultValue = 'false' })
  add_item('Прискорення мовлення', SPEECH, 'pref_speech_rate_boost', 'ListPreference', { defaultValue = '1' })
  add_item('Голосові профілі', SPEECH, 'pref_tts_voice_profiles', M .. 'AccessibilitySuitePreference', { fragment = B .. 'VoiceProfilesFragment' })
  local v = S.phone.values
  v.pref_speech_volume, v.pref_rate_volume = '65', '1.5'
  v.pref_voice_profile, v.pref_voice_profile_ids = active, ids or '1,12'
  v.pref_voice_profile_12_name, v.pref_voice_profile_12_engine, v.pref_voice_profile_12_voice = 'ТАЄМНИЙ ГОЛОС', 'com.rhvoice', ''
  v.pref_voice_profile_12_volume, v.pref_voice_profile_12_rate, v.pref_voice_profile_12_phrases = '80', '2.25', true
end
function T.voice_profile_hidden()
  add_voice_profile('12')
  expect_values({ 'Голосові профілі: це екран, його вмісту в переліку немає. Зараз діє профіль з прихованою назвою.',
    'Гучність мовлення: 80%, бо діє голосовий профіль з прихованою назвою. Без профілю: 65%.',
    'Темп мовлення: 225%, бо діє голосовий профіль з прихованою назвою. Без профілю: 150%.',
    'Висота тону мовлення: 100%, бо діє голосовий профіль з прихованою назвою. Без профілю: 100%, типово.',
    'Синтезатор: com.rhvoice (так записано в SandFly), бо діє голосовий профіль з прихованою назвою. Без профілю: com.google.android.tts (так записано в SandFly).',
    'Голос: нічого окремого не вибрано, бо діє голосовий профіль з прихованою назвою. Без профілю: нічого окремого не вибрано, типово.',
    'Говорити фразами: увімкнено, бо діє голосовий профіль з прихованою назвою. Без профілю: вимкнено, типово.',
    'Прискорення мовлення: 1 (так записано в SandFly), бо діє голосовий профіль з прихованою назвою. Без профілю: 1 (так записано в SandFly), типово.',
    'Гучність відгуку: 50%, типово.' })
end
function T.voice_profile_shown()
  add_voice_profile('12')
  expect_values({ 'Голосові профілі: це екран, його вмісту в переліку немає. Зараз діє профіль «ТАЄМНИЙ ГОЛОС».',
    'Гучність мовлення: 80%, бо діє голосовий профіль «ТАЄМНИЙ ГОЛОС». Без профілю: 65%.' }, nil, SHOWN)
end
function T.voice_profile_none()
  add_voice_profile(nil)
  expect_values({ 'Голосові профілі: це екран, його вмісту в переліку немає. Зараз жоден профіль не діє.', 'Гучність мовлення: 65%.' }, { 'бо діє' })
end
function T.voice_profile_deleted()
  add_voice_profile('2') -- є '12', але не '2'
  expect_values({ 'Голосові профілі: це екран, його вмісту в переліку немає. Зараз жоден профіль не діє.' }, { 'бо діє' })
end

-- Зміна 7: гучність телефону. Лише читання.
function T.phone_volume()
  S.phone.ringer = 'vibrate'
  expect_values({ 'Гучність медіа: 8 із 15.', 'Гучність розмови: 5 із 7.', 'Гучність дзвінка: 0 із 7, звук вимкнено.', 'Гучність сповіщень: 3 із 7.',
    'Гучність будильника: 6 із 7.', 'Спеціальні можливості: гучність: 11 із 15.', 'Гучність звуку системи: 4 із 7.', 'Режим звуку: режим вібрації.' })
end
function T.phone_volume_partly()
  S.phone.volume.accessibility = nil
  S.phone.ringer = 'нове'
  expect_values({ 'Гучність медіа: 8 із 15.', 'Спеціальні можливості: гучність: не вдалося прочитати.', 'Режим звуку: нове.' })
end

-- Зміна 8: чесно про те, чого не видно; час у годинах.
function T.unseen()
  local n = { 'Сповіщення', 'Тихі години' }
  add_item('Початок', n, 'pref_notification_quiet_start', M .. 'AccessibilitySuitePreference')
  add_item('Кінець', n, 'pref_notification_quiet_end', M .. 'AccessibilitySuitePreference')
  add_item('Час зведення', n, 'pref_notification_summary_time', M .. 'AccessibilitySuitePreference')
  add_item('Сервіс перекладу', n, 'pref_translation_service', M .. 'AccessibilitySuitePreference')
  add_item('Конфіденційний вміст', n, 'pref_notification_sensitive_content', B .. 'CommandSwitchPreference', { defaultValue = 'false', persistent = 'false' })
  add_item('Ключ каналу', { 'NVDA Remote' }, 'pref_nvda_remote_channel_key_entry', 'EditTextPreference', { persistent = 'false' })
  add_item('Адреса', { 'NVDA Remote' }, 'pref_nvda_remote_host', 'EditTextPreference', { persistent = 'false' })
  add_item('Меню краю', { 'Жести' }, 'pref_edge', M .. 'AccessibilitySuitePreference', { fragment = C .. 'EdgeMenuFragment' })
  local v = S.phone.values
  v.pref_notification_quiet_start, v.pref_notification_quiet_end, v.pref_translation_service = 1320, '425', 'ТАЄМНИЙ СЕРВІС'
  v.pref_nvda_remote_channel_key_entry = 'ТАЄМНИЙ КЛЮЧ'
  local lines = { 'Початок: 22:00.', 'Кінець: 7:05.', 'Час зведення: не змінювали, типове визначає сама SandFly.',
    'Сервіс перекладу: це кнопка. Якщо за нею щось вибирають, помічник цього не бачить.',
    'Конфіденційний вміст: помічник цього не бачить, подивитися можна на екрані «Сповіщення», «Тихі години».',
    'Ключ каналу: ключ доступу або пароль, помічник його не читає.', 'Ключ API Gemini: ключ доступу або пароль, помічник його не читає.',
    'Адреса: помічник цього не бачить, подивитися можна на екрані «NVDA Remote».', 'Меню краю: це екран, його вмісту в переліку немає.' }
  expect_values(lines, { 'ТАЄМНИЙ КЛЮЧ', 'ТАЄМНИЙ СЕРВІС' }, SHOWN)
  for _, key in ipairs(S.java_calls) do check(not has(key, 'api_key') and not has(key, 'channel_key'), 'ключ навіть не читали: ' .. key) end
end

-- Описів екранів прочитати не вдалося: скрипт працює далі й каже про це.
function T.no_descriptions()
  S.phone.no_xml = true
  answers({
    function(r) return claude('[' .. use('t1', 'read_settings', all_values(r)) .. ',' .. use('t2', 'find_commands', '{"query":"читати"}') .. ']', 'tool_use') end,
    function(r)
      for _, result in ipairs(results(r)) do
        check(not result.is_error and has(result.content, '\nНе вдалося прочитати, які значення типові. Скажи про це, якщо це стосується питання.\nНе вдалося прочитати команд на клавішах гучності. Скажи'), result.content:sub(-600))
      end
      local t = results(r)[1].content
      for _, line in ipairs({ 'Озвучувати час: вимкнено.', 'Пунктуація: Більшість.', 'Моє привітання: приховано.', 'Клавіша вимкнення мікрофона: Читати від початку.',
        'Емодзі: невідомо: це екран, кнопка або налаштування, якого ще не змінювали.', 'Ключ API Gemini: ключ доступу або пароль, помічник його не читає.',
        'Мовлення: невідомо: це екран, кнопка або налаштування, якого ще не змінювали.' }) do check(has(t, line), line .. '\n' .. t:sub(1, 3000)) end
      return text('Готово')
    end,
  })
  start()
  ask('Усе')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  check(has(table.concat(S.log, '\n'), 'Не вдалося прочитати, які значення типові: описів екранів не знайдено'), 'у журналі є запис')
  finish()
  no_errors()
end

-- Один опис зіпсовано: решту прочитано.
function T.broken_description()
  table.insert(S.phone.xml, 5, { name = 'broken', broken = 1, items = { { 'ListPreference', { key = 'pref_never_set', defaultValue = '1' } } } })
  tool_answers(all_values, 'read_settings', function(result)
    check(has(result.content, 'Емодзі: Так, типово.'), result.content)
    check(has(result.content, 'Команди: це екран, його вмісту в переліку немає.'), result.content)
    check(not has(result.content, 'Не вдалося прочитати, які'), 'зайве попередження')
  end)
  start()
  ask('Усе')
  S.run(60000)
  check(has(table.concat(S.log, '\n'), 'Не прочитано описів екранів: 1. Перша помилка: '), 'у журналі є запис')
  finish()
  no_errors()
end

-- Записи профілів зіпсовано.
function T.broken_profiles()
  add_gesture_profiles('abc-1')
  S.phone.values.pref_gesture_profiles = '[{"id":'
  S.phone.values.pref_voice_profile = 5
  S.phone.values.pref_voice_profile_ids = true
  tool_answers(all_values, 'read_settings', function(result)
    local t = result.content
    check(has(t, 'Профілі жестів: це екран, його вмісту в переліку немає. Чи діє зараз якийсь профіль, дізнатися не вдалося.'), t)
    check(has(t, 'Провести пальцем угору: Попередній елемент.'), t)
    check(has(t, '\nНе вдалося дізнатися, чи діє профіль жестів. Скажи про це, якщо це стосується питання.\nНе вдалося дізнатися, чи діє голосовий профіль. Скажи'), t:sub(-500))
  end)
  start()
  ask('Усе')
  S.run(60000)
  check(has(S.window():screen(), 'Готово'), S.window():screen())
  finish()
  no_errors()
end

-- Зміна налаштувань, жестів, меню й макросів.
assert(loadfile((arg[0]:match('^(.*[/\\])') or './') .. 'changes_test.lua'))(T, {
  S = S, SHOW = SHOW, has = has, check = check, same = same, claude = claude, text = text, use = use, gemini = gemini, gtext = gtext,
  answers = answers, router = router, rtext = rtext, rcall = rcall, item_id = item_id, results = results, system_of = system_of, start = start, ask = ask, show = show, problem = problem,
  finish = finish, no_errors = no_errors, claude_error = claude_error, add_item = add_item, SPEECH = SPEECH, add_sliders = add_sliders,
  add_lists = add_lists, add_one_of = add_one_of, add_volume_keys = add_volume_keys, add_gesture_profiles = add_gesture_profiles,
  add_voice_profile = add_voice_profile, M = M, B = B, C = C,
})

-- Збережені розмови.
assert(loadfile((arg[0]:match('^(.*[/\\])') or './') .. 'talks_test.lua'))(T, {
  S = S, has = has, check = check, same = same, claude = claude, text = text, use = use, gtext = gtext, rtext = rtext, answers = answers,
  results = results, start = start, ask = ask, show = show, problem = problem, finish = finish, no_errors = no_errors, claude_error = claude_error,
})

---------------------------------------------------------------------------------------------------
if name == 'list' then
  local names = {}
  for k in pairs(T) do names[#names + 1] = k end
  table.sort(names)
  print(table.concat(names, '\n'))
  os.exit(0)
end
local ok, err = xpcall(assert(T[name], 'немає сценарію ' .. tostring(name)), debug.traceback)
if ok then
  print('ДОБРЕ  ' .. name)
else
  print('ЗБІЙ   ' .. name .. '\n' .. tostring(err))
  if S.window() then print('--- вікно\n' .. S.window():screen()) end
  if #S.errors > 0 then print('--- помилки\n' .. table.concat(S.errors, '\n')) end
  print('--- журнал\n' .. table.concat(S.log, '\n', math.max(1, #S.log - 12)))
  print('--- сказано\n' .. table.concat(S.spoken, '\n'))
  os.exit(1)
end
if os.getenv('LOG') then print(table.concat(S.log, '\n')) end
