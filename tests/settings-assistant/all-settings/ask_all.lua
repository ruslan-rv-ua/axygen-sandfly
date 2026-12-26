-- lua ask_all.lua <скрипт> <never|opened>
-- Питає справжній скрипт про кожне налаштування SandFly і друкує, що він каже.
-- never: екранів налаштувань ще не відкривали. opened: кожен екран відкривали хоч раз, тоді
-- Android записує типові значення.
local HERE = arg[0]:match('^(.*[/\\])') or './'
local DIR = HERE .. '../'
arg[0] = DIR .. 'assistant_test.lua'
local S = dofile(DIR .. 'stand.lua')
local STATE = arg[2]
local f = assert(io.open(HERE .. 'phone.json', 'rb')) local data = S.decode(f:read('a')) f:close()
local function val(v) if v == nil or tostring(v) == 'null' then return nil end return v end
local p = S.phone
p.entries, p.values, p.unreadable, p.two_finger = {}, {}, {}, { supported = true, handled = true }
p.resources, p.xml, p.options = data.resources, data.screens, data.options
-- Повна назва класу кожного екрана: її дає посилання, яке цей екран відкриває.
local classes = { SandFlyPreferenceFragment = S.BASE .. 'SandFlyPreferenceFragment' }
for _, e in ipairs(data.entries) do if val(e.opens) then classes[e.opens:match('[^.]*$')] = e.opens end end
p.gestures = data.gestures
local used = {}
for _, g in pairs(data.gestures) do used[g] = true end
p.commands = {}
for id in pairs(used) do if id ~= 'UNASSIGNED' then p.commands[#p.commands + 1] = { id = id, title = 'Команда ' .. id, category = 'Різне' } end end
for i, e in ipairs(data.entries) do
  local choices
  if val(e.choices) then choices = {} for n, c in ipairs(e.choices) do choices[n] = { c[1], c[2] } end end
  p.entries[i] = { title = e.title, key = val(e.key), path = e.path, choices = choices, screen = assert(classes[e.screen], e.screen) }
  local key = val(e.key)
  if key then
    local d = data.defaults[key]
    if d then p.resources[d[1]][key .. '_default'] = d[2] end
    -- Екран уже відкривали: Android записав типові значення.
    if STATE == 'opened' and e.persistent and val(e.default) ~= nil and e.kind ~= 'gesture' then
      p.values[key] = type(e.default) == 'table' and S.set(e.default) or e.default
    end
  end
end
S.settings.claude_api_key = 'CLAUDE-KEY'
local lines = {}
local count, seen = 0, {}
for _, e in ipairs(p.entries) do local k = table.concat(e.path, ' > ') if not seen[k] then seen[k] = true count = count + 1 end end
local STEP = tonumber(os.getenv('STEP') or 12)
local from = tonumber(os.getenv('FROM') or 1)
S.answer = function(n, r)
  local b = r.body
  if n > 1 then
    local last = b.messages[#b.messages].content
    for _, block in ipairs(last) do for line in (block.content .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = line end end
  end
  local calls = {}
  if n <= 9 and from <= count then
    for c = 1, 6 do
      if from <= count then
        local list = {}
        for s = from, math.min(count, from + STEP - 1) do list[#list + 1] = s end
        from = from + STEP
        calls[#calls + 1] = '{"type":"tool_use","id":"t' .. n .. '_' .. c .. '","name":"read_settings","input":{"screens":[' .. table.concat(list, ',') .. ']}}'
      end
    end
    return { body = '{"id":"m","type":"message","role":"assistant","model":"x","content":[' .. table.concat(calls, ',') .. '],"stop_reason":"tool_use","usage":{"input_tokens":1,"output_tokens":1}}' }
  end
  return { body = '{"id":"m","type":"message","role":"assistant","model":"x","content":[{"type":"text","text":"готово"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}' }
end
S.check = function() end
S.load() S.command() S.run(20000)
local w = S.window()
w:type('question', 'Перевірка') w:submit('question') S.run(200000)
for _, e in ipairs(S.errors) do io.stderr:write(e, '\n') end
for _, l in ipairs(S.log) do if l:find('^warn') or l:find('^error') or (STATE == 'never' and l:find('Описи')) then io.stderr:write(l, '\n') end end
if STATE == 'never' then io.stderr:write('Описів екранів: ', S.xml_opened, ', пунктів у них: ', S.xml_steps // 2, '\n') end
local answers = {}
for _, line in ipairs(lines) do
  local n, rest = line:match('^(%d+) (.*)$')
  if n then answers[tonumber(n)] = rest end
  if line:find('Показано', 1, true) then io.stderr:write(line, '\n') end
end
for i, e in ipairs(data.entries) do
  local text = answers[i]
  if text then assert(text:sub(1, #e.title + 2) == e.title .. ': ', text) text = text:sub(#e.title + 3):gsub(' Пояснення: .*', ''):gsub(' Варіанти: .*', ''):gsub('%.$', '') end
  print(table.concat({ i, e.kind, tostring(val(e.key)), e.title, (tostring(text):gsub('[\t\n]', ' ')) }, '\t'))
end
