-- lua change_all.lua <скрипт> <never|opened>     запускає його run.sh
-- Просить справжній скрипт змінити кожне налаштування SandFly, погоджується, а тоді все скасовує.
-- Друкує, що скрипт показав людині, що відповів ШІ і що саме записав у SandFly.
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
local classes = { SandFlyPreferenceFragment = S.BASE .. 'SandFlyPreferenceFragment' }
for _, e in ipairs(data.entries) do if val(e.opens) then classes[e.opens:match('[^.]*$')] = e.opens end end
p.gestures = data.gestures
p.menu_rows = {}
local used = { NEXT = true, PREVIOUS = true, READ_FROM_TOP = true, CLIPBOARD = true }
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
    if STATE == 'opened' and e.persistent and val(e.default) ~= nil and e.kind ~= 'gesture' then
      p.values[key] = type(e.default) == 'table' and S.set(e.default) or e.default
    end
    -- Перемикачі, які лише повторюють меню SandFly.
    if e.screen == 'CommandMenuFragment' and key:find('_setting_key$') then
      p.menu_rows[#p.menu_rows + 1] = { command = 'ROW_' .. i, show = key }
    end
  end
end
S.settings.claude_api_key, S.settings.allowChanges, S.settings.hideTexts = 'CLAUDE-KEY', true, false

-- Нове значення словами, не таке, як зараз.
local function wanted(e, now)
  local k = e.kind
  if k == 'switch' then return now:find('увімкнено', 1, true) and 'вимкнено' or 'увімкнено' end
  if k == 'list' or k == 'multi' then
    if not val(e.choices) then
      -- Замість числа SandFly прийме лише число.
      local number = math.tointeger(tonumber(now:match('^%d+')))
      return number and tostring(number + 1) or 'моє значення'
    end
    local names = {}
    for _, c in ipairs(e.choices) do
      local name = c[2]:gsub('%s+', ' ')
      if now:gsub(', типово$', '') ~= name then names[#names + 1] = name end
    end
    if k == 'list' then return names[#names] end
    return names[1] .. '; ' .. names[#names]
  end
  if k == 'slider' then return '42' end
  if k == 'text' then return now:find('^%d+') and '7000' or 'Мій текст «так»' end
  if k == 'radio' then return 'вибрано' end
  if k == 'command' then return 'READ_FROM_TOP' end
  if k == 'gesture' then return data.gestures[e.key] == 'CLIPBOARD' and 'READ_FROM_TOP' or 'CLIPBOARD' end
  if e.path[#e.path] and (val(e.key) or ''):find('_quiet_') or (val(e.key) or ''):find('summary_time') then return '7:05' end
  return 'щось'
end

local function reply(content, stop)
  return { body = '{"id":"m","type":"message","role":"assistant","model":"x","content":[' .. content .. '],"stop_reason":"' .. stop .. '","usage":{"input_tokens":1,"output_tokens":1}}' }
end
local function use(id, tool, input) return '{"type":"tool_use","id":"' .. id .. '","name":"' .. tool .. '","input":' .. S.encode(input) .. '}' end
local function results(r)
  local list = {}
  for _, b in ipairs(r.body.messages[#r.body.messages].content) do list[#list + 1] = b.content end
  return list
end

S.check = function() end
S.memory = 1024 * 1024 -- у тій самій Lua лежать і всі дані підставного телефону
-- Розмова росте, тому для кожних дев'яти пунктів відкриваємо вікно заново.
local main
local function open()
  if main then main:press('Закрити') S.run(3000) end
  S.windows, S.requests, S.log, S.spoken = {}, {}, {}, {}
  S.load() S.command() S.run(3000)
  main = S.window()
end
local function state()
  local list = {}
  for k, v in pairs(p.values) do
    if type(v) == 'table' then local t = { table.unpack(v.items) } table.sort(t) v = '{' .. table.concat(t, '|') .. '}' end
    list[#list + 1] = k .. '=' .. (math.type(v) or type(v)) .. ' ' .. tostring(v)
  end
  table.sort(list)
  return table.concat(list, '\n')
end
local before = state()

-- Питання, на яке ШІ відповідає діями зі списку. Повертає відповіді скрипту й показане людині.
local function talk(calls)
  local answers, shown, done = {}, {}, false
  S.answer = function(_, r)
    if #answers < #calls and r.body.messages[#r.body.messages].content ~= 'Далі' then
      answers[#answers + 1] = results(r)[1]
    end
    local call = calls[#answers + 1]
    if call then return reply(use('t' .. #answers, call[1], call[2]), 'tool_use') end
    done = true
    return reply('{"type":"text","text":"готово"}', 'end_turn')
  end
  main:type('question', 'Далі') main:submit('question')
  for _ = 1, 1000 do
    S.run(1100)
    local w = S.window()
    if w ~= main and not w.closed then
      local lines = {}
      for _, c in ipairs(w.items) do if c.type == 'label' then lines[#lines + 1] = c.label end end
      shown[#answers + 1] = table.concat(lines, ' / ')
      w:press('Змінити')
    elseif done and main.by_id.ask.enabled then
      return answers, shown
    end
  end
  error('питання не закінчилося: ' .. main:screen():sub(1, 1500) .. '\n' .. table.concat(S.errors, '\n') .. '\n' .. table.concat(S.log, '\n', math.max(1, #S.log - 12)))
end

local function undo_all()
  while main.by_id.undo.visible do
    main:press('Скасувати останню зміну')
    S.run(1100)
    S.window():press('Скасувати зміну')
    S.run(1100)
  end
end

-- GESTURES=1: лише жести, інакше все інше. PART="номер кількість": лише своя частина, щоб працювати кількома процесами.
local GESTURES = os.getenv('GESTURES')
local part, parts = (os.getenv('PART') or '0 1'):match('(%d+) (%d+)')
local batch = {}
local function flush()
  if #batch == 0 then return end
  open()
  local reads = {}
  for i, n in ipairs(batch) do reads[i] = n end
  local now = {}
  for line in (talk({ { 'read_settings', { settings = reads } } })[1] .. '\n'):gmatch('(.-)\n') do
    local n, rest = line:match('^(%d+) (.*)$')
    if n then
      local title = data.entries[tonumber(n)].title
      now[tonumber(n)] = rest:sub(#title + 3):gsub(' Пояснення: .*', ''):gsub(' Варіанти: .*', ''):gsub('%.$', '')
    end
  end
  local calls, words = {}, {}
  for i, n in ipairs(batch) do
    words[i] = wanted(data.entries[n], now[n] or '')
    calls[i] = { 'change', { settings = { { number = n, value = words[i] } } } }
  end
  local first = #S.writes
  local answers, shown = talk(calls)
  local write = first
  for i, n in ipairs(batch) do
    local e, records = data.entries[n], {}
    if shown[i] then
      write = write + 1
      for key, v in pairs(S.writes[write]) do
        local kind = type(v) == 'table' and 'set' or v == 'немає' and 'none' or math.type(v) or type(v)
        if kind == 'set' then v = table.concat(v.items, '|') end
        records[#records + 1] = key .. '=' .. kind .. '=' .. tostring(v)
      end
      table.sort(records)
    end
    print((table.concat({ n, e.kind, tostring(val(e.key)), words[i], now[n] or '', shown[i] or '', answers[i], table.concat(records, ' & ') }, '\t'):gsub('\n', ' ')))
  end
  assert(write == #S.writes, 'зайві записи')
  undo_all()
  if state() ~= before then print('СТАН НЕ ПОВЕРНУВСЯ після ' .. table.concat(batch, ',')) before = state() end
  batch = {}
end
local count = 0
for n, e in ipairs(data.entries) do
  if (e.kind == 'gesture') == (GESTURES ~= nil) then
    if count // 9 % parts == tonumber(part) then batch[#batch + 1] = n end
    count = count + 1
    if count % 9 == 0 then flush() end
  end
end
flush()
for _, e in ipairs(S.errors) do io.stderr:write(e, '\n') end
for _, l in ipairs(S.log) do if l:find('^warn') or l:find('^error') then io.stderr:write(l, '\n') end end
