-- lua volume_key.lua <скрипт>
-- Команду призначено на клавішу гучності. Друкує, що про неї каже пошук команд. Має назвати клавішу.
local DIR = (arg[0]:match('^(.*[/\\])') or './') .. '../'
arg[0] = DIR .. 'assistant_test.lua'
local S = dofile(DIR .. 'stand.lua')
local p = S.phone
table.insert(p.entries, { title = 'Подвійне натискання клавіші збільшення гучності', key = 'pref_volume_up_double_press', path = { 'Клавіші гучності' } })
table.insert(p.xml[1].items, { S.MATERIAL .. 'GestureListPreference', { key = 'pref_volume_up_double_press', defaultValue = 'UNASSIGNED' } })
p.values.pref_volume_up_double_press = 'DESCRIBE_IMAGE'
S.settings.claude_api_key = 'K'
S.check = function() end
S.answer = function(n, r)
  if n == 1 then return { body = '{"id":"m","type":"message","role":"assistant","model":"x","content":[{"type":"tool_use","id":"a","name":"find_commands","input":{"query":"описати зображення"}}],"stop_reason":"tool_use","usage":{"input_tokens":1,"output_tokens":1}}' } end
  print(r.body.messages[#r.body.messages].content[1].content)
  return { body = '{"id":"m","type":"message","role":"assistant","model":"x","content":[{"type":"text","text":"готово"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}' }
end
S.load() S.command() S.run(20000)
local w = S.window() w:type('question', 'Як описати зображення?') w:submit('question') S.run(100000)
