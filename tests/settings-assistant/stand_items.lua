-- Меню й макроси SandFly для стенда: переклад CommandMenus.kt, MenuCommands.kt і Macros.kt
-- (коміт f585bf28a) на Lua. Межі, типи й напрями перевірок ті самі, тексти кроків — справжні українські.
-- Повертає функцію, яка отримує стенд і дає підставні класи.
return function(S, object, java_list, resource_id, label_of, app_label)
  local decode, encode, ARRAY = S.decode, S.encode, S.ARRAY
  local classes = {}

  ---------------------------------------------------------------------------------------------------
  -- Дрібниці org.json

  local function str(item, key)
    local v = item[key]
    if v == nil then return '' end
    if v == S.NULL then return 'null' end
    return type(v) == 'table' and encode(v) or tostring(v)
  end
  local function whole(item, key, default)
    local v = tonumber(type(item[key]) ~= 'table' and item[key] or nil)
    return v and (v < 0 and math.ceil(v) or math.floor(v)) or default
  end
  local function flag(item, key) return item[key] == true or item[key] == 'true' end
  local function clamp(v, low, high) return math.max(low, math.min(high, v)) end
  local function blank(text) return not text:find('%S') end
  local function trim(text) return text:match('^%s*(.-)%s*$') end
  local function one_of(text, list) return (' ' .. list .. ' '):find(' ' .. text .. ' ', 1, true) and text ~= '' and text or nil end
  local function is_array(v) return type(v) == 'table' and getmetatable(v) == ARRAY end
  local function array(t) return setmetatable(t, ARRAY) end
  local function cut(text, n) return utf8.len(text) > n and text:sub(1, utf8.offset(text, n + 1) - 1) or text end

  ---------------------------------------------------------------------------------------------------
  -- Макроси

  local KINDS = 'clickable long_clickable editable scrollable adjustable checkable checked selected heading enabled'
  local FIELDS = 'text description hint state tooltip id'
  local DO = 'play_sound vibrate play_tone copy_text open_link open_settings share_text set_volume set_ringer press_keys show_message set_value '
    .. 'fetch translate ask_ai device_control media set_timer set_alarm call send_message open_camera'
  local SETS_VALUE = 'set_value fetch translate ask_ai'
  local function is_value_name(name) return #name >= 1 and #name <= 64 and not name:find('[^%w_.%-]') end
  local function is_package(name) return #name <= 255 and name:find('^[%w_]+[%w_.]*$') and not name:find('%.%.') and not name:find('%.$') end

  -- Прочитана умова: список { test, … } лише з того, що SandFly розуміє.
  local function condition_from(list)
    local clauses = array({})
    if not is_array(list) then return clauses end
    for _, item in ipairs(list) do
      if type(item) == 'table' and not is_array(item) then
        local test, out = str(item, 'test'), nil
        local label = cut(str(item, 'label'), 500)
        if test == 'item' and not blank(label) then
          out = { label = label, kind = one_of(str(item, 'kind'), KINDS), regex = flag(item, 'regex') or nil, field = one_of(str(item, 'field'), FIELDS) }
        elseif test == 'focused' and (not blank(label) or one_of(str(item, 'kind'), KINDS)) then
          out = { label = trim(label), kind = one_of(str(item, 'kind'), KINDS), regex = not blank(label) and flag(item, 'regex') or nil,
            field = not blank(label) and one_of(str(item, 'field'), FIELDS) or nil }
        elseif test == 'focus_inside' and not blank(label) then
          out = { label = label, regex = flag(item, 'regex') or nil, field = one_of(str(item, 'field'), FIELDS) }
        elseif test == 'app' and str(item, 'package') ~= '' then
          out = { package = str(item, 'package') }
        elseif test == 'keyboard' or test == 'locked' then
          out = {}
        elseif test == 'value' and is_value_name(str(item, 'name')) then
          out = { name = str(item, 'name'), label = trim(label), regex = trim(label) ~= '' and flag(item, 'regex') or nil }
        end
        if out and #clauses < 20 then
          out.test, out['not'], out['or'] = test, flag(item, 'not') or nil, flag(item, 'or') or nil
          clauses[#clauses + 1] = out
        end
      end
    end
    return clauses
  end

  local function look_for(item, out)
    out.timeout = clamp(whole(item, 'timeout', 3000), 500, 60000)
    out.regex, out.field, out.kind = flag(item, 'regex') or nil, one_of(str(item, 'field'), FIELDS), one_of(str(item, 'kind'), KINDS)
    return out
  end
  local function labelled(item, out)
    out.label = str(item, 'label')
    return not blank(out.label) and look_for(item, out) or nil
  end
  local function coordinate(item, key)
    local v = tonumber(item[key])
    return v and v >= 0 and v <= 10000 and math.floor(v + 0.5) or nil
  end
  local function bare() return {} end
  local STEPS = {
    command = function(i) return str(i, 'command') ~= '' and { command = str(i, 'command') } or nil end,
    wait = function(i) return { ms = clamp(whole(i, 'ms', 0), 0, 600000) } end,
    tap = function(i) return labelled(i, {}) end,
    tap_position = function(i) local x, y = coordinate(i, 'x'), coordinate(i, 'y') return x and y and { x = x, y = y } or nil end,
    touch_hold = function(i)
      local slide = one_of(str(i, 'slide'), 'up down left right')
      return labelled(i, { hold = clamp(whole(i, 'hold', 1000), 100, 600000), slide = slide,
        distance = slide and clamp(whole(i, 'distance', 100), 1, 1000) or nil })
    end,
    act_item = function(i)
      local act, label = one_of(str(i, 'act'), 'long_press scroll_forward scroll_backward'), trim(str(i, 'label'))
      if not act or label == '' and act == 'long_press' then return nil end
      local out = look_for(i, { act = act, label = label, times = clamp(whole(i, 'times', 1), 1, 1000) })
      if label == '' then out.kind = nil end
      return out
    end,
    focus_item = function(i) return labelled(i, {}) end,
    speak_item = function(i) return labelled(i, {}) end,
    speak_text = function(i) return not blank(str(i, 'text')) and { text = cut(str(i, 'text'), 10000) } or nil end,
    ['do'] = function(i)
      local kind, name = one_of(str(i, 'do'), DO), str(i, 'name')
      if not kind or one_of(kind, SETS_VALUE) and not is_value_name(name) then return nil end
      local out = { ['do'] = kind, text = cut(str(i, 'text'), 10000), name = cut(name, 64), number = clamp(whole(i, 'number', 0), 0, 20000) }
      if out.text == '' then out.text = nil end
      if out.name == '' then out.name = nil end
      if out.number == 0 then out.number = nil end
      return out
    end,
    open_app = function(i) return str(i, 'app'):find('^OPEN_APP:[^/]+/.+') and { app = str(i, 'app') } or nil end,
    type_text = function(i) return str(i, 'text') ~= '' and { text = cut(str(i, 'text'), 10000), replace = flag(i, 'replace') } or nil end,
    ['if'] = function(i) return { condition = condition_from(i.condition) } end,
    else_if = function(i) return { condition = condition_from(i.condition) } end,
    ['else'] = bare, end_if = bare, end_repeat = bare, exit_loop = bare, stop = bare,
    ['repeat'] = function(i) return { count = clamp(whole(i, 'count', 1), 1, 1000) } end,
    repeat_while = function(i) return { condition = condition_from(i.condition) } end,
    wait_until = function(i) return { condition = condition_from(i.condition), timeout = clamp(whole(i, 'timeout', 10000), 500, 600000) } end,
  }

  local function audio_from(item)
    if type(item) ~= 'table' then return nil end
    local kind = one_of(str(item, 'kind'), 'any bluetooth wired named')
    if kind ~= 'named' then return kind and { kind = kind } or nil end
    local name = trim(str(item, 'name'))
    return name ~= '' and { kind = kind, name = name } or nil
  end

  -- Як Macros.fromJson: чого не розуміє, те мовчки відкидає.
  local function macros_from(text)
    local ok, list = pcall(decode, text)
    local macros, ids = {}, {}
    for _, item in ipairs(ok and is_array(list) and list or {}) do
      if type(item) == 'table' and item.id ~= nil and item.name ~= nil and str(item, 'id') ~= '' and not ids[str(item, 'id')] then
        ids[str(item, 'id')] = true
        local steps = array({})
        for n, step in ipairs(is_array(item.steps) and item.steps or {}) do
          local read = n <= 200 and type(step) == 'table' and STEPS[str(step, 'type')]
          local out = read and read(step)
          if out then
            out.type = str(step, 'type')
            steps[#steps + 1] = out
          end
        end
        local condition, actions = condition_from(item.condition), condition_from(item.actionsCondition)
        local folder = item.folder ~= nil and trim(str(item, 'folder')) or ''
        macros[#macros + 1] = {
          id = str(item, 'id'), name = str(item, 'name'), steps = steps,
          condition = #condition > 0 and condition or nil, app = is_package(str(item, 'app')) and str(item, 'app') or nil,
          actions = flag(item, 'actions') or nil, actionsCondition = #actions > 0 and actions or nil,
          shortcut = str(item, 'shortcut'):find('^%x+$') and str(item, 'shortcut') or nil,
          silentStop = flag(item, 'silentStop') or nil, folder = folder ~= '' and folder or nil,
          onConnect = audio_from(item.onConnect), onDisconnect = audio_from(item.onDisconnect),
        }
      end
    end
    return macros
  end
  S.macros_from = macros_from

  local KIND_TITLES = { clickable = 'Доступний для натискання', editable = 'Доступний для редагування', heading = 'Заголовок' }
  local FIELD_TITLES = { text = 'Текст', description = 'Опис', hint = 'Підказка', state = 'Стан', tooltip = 'Спливна підказка', id = 'Ідентифікатор ресурсу' }
  local DO_TITLES = { copy_text = 'Копіювати текст', open_link = 'Відкрити посилання', call = 'Зателефонувати', set_value = 'Установити значення',
    fetch = 'Завантажити за посиланням', show_message = 'Показати повідомлення', play_sound = 'Відтворити звук' }
  local ACTS = { long_press = 'Довго натиснути', scroll_forward = 'Прокрутити вперед', scroll_backward = 'Прокрутити назад' }
  local SLIDES = { up = 'Провести вгору', down = 'Провести вниз', left = 'Провести ліворуч', right = 'Провести праворуч' }

  local function item_text(s)
    local label = s.label
    if label ~= '' and (s.field or s.regex) then
      label = label .. ' (' .. (s.field and FIELD_TITLES[s.field] or '') .. (s.field and s.regex and ', ' or '') .. (s.regex and 'регулярний вираз' or '') .. ')'
    end
    local kind = s.kind and (KIND_TITLES[s.kind] or s.kind)
    return kind and (label ~= '' and label .. ', ' .. kind or kind) or label
  end
  local function clause_text(c)
    local no = c['not']
    if c.test == 'item' then return (no and 'Немає елемента на екрані: ' or 'Елемент на екрані: ') .. item_text(c) end
    if c.test == 'focused' then return (no and 'Елемент у фокусі не є: ' or 'Елемент у фокусі: ') .. item_text(c) end
    if c.test == 'focus_inside' then return (no and 'Фокус не всередині: ' or 'Фокус усередині: ') .. item_text(c) end
    if c.test == 'app' then return (no and 'Додаток не на передньому плані: ' or 'Додаток на передньому плані: ') .. app_label(c.package) end
    if c.test == 'keyboard' then return no and 'Клавіатуру приховано' or 'Клавіатуру показано' end
    if c.test == 'locked' then return no and 'Екран розблоковано' or 'Екран заблоковано' end
    return (no and 'Не: ' or '') .. 'Значення ' .. c.name .. (c.label == '' and ' встановлено' or ' містить ' .. c.label)
  end
  local function condition_text(list)
    if #list == 0 then return 'Немає перевірок' end
    local text = clause_text(list[1])
    for i = 2, #list do text = text .. (list[i]['or'] and ' або ' or ' і ') .. clause_text(list[i]) end
    return text
  end
  local function seconds(ms) return ms % 1000 == 0 and tostring(ms // 1000) or string.format('%g', ms / 1000) end
  local function step_text(s)
    local t = s.type
    if t == 'command' then return label_of(s.command) or 'Недоступно' end
    if t == 'wait' then return 'Зачекати ' .. s.ms .. ' мілісекунд' end
    if t == 'tap' then return 'Торкнутися: ' .. item_text(s) end
    if t == 'tap_position' then return 'Дотик у ' .. s.x .. ', ' .. s.y end
    if t == 'touch_hold' then return 'Натиснути й утримувати «' .. item_text(s) .. '» ' .. seconds(s.hold) .. ' с' .. (s.slide and '. ' .. SLIDES[s.slide] .. ' ' .. s.distance or '') end
    if t == 'focus_item' then return 'Перейти до: ' .. item_text(s) end
    if t == 'speak_item' then return 'Озвучити: ' .. item_text(s) end
    if t == 'act_item' then return ACTS[s.act] .. ': ' .. (s.label == '' and 'Список на екрані' or item_text(s)) .. (s.times > 1 and ', разів: ' .. s.times or '') end
    if t == 'speak_text' then return 'Озвучити: ' .. s.text end
    if t == 'open_app' then return label_of(s.app) or 'Недоступно' end
    if t == 'type_text' then return (s.replace and 'Замінити текст на ' or 'Ввести: ') .. s.text end
    if t == 'if' then return 'Якщо ' .. condition_text(s.condition) end
    if t == 'else_if' then return 'Інакше, якщо ' .. condition_text(s.condition) end
    if t == 'else' then return 'Інакше' end
    if t == 'end_if' then return 'Кінець «Якщо»' end
    if t == 'repeat' then return 'Повторити ' .. s.count .. ' разів' end
    if t == 'repeat_while' then return 'Повторювати, поки ' .. condition_text(s.condition) end
    if t == 'end_repeat' then return 'Кінець «Повторювати»' end
    if t == 'exit_loop' then return 'Вийти із циклу' end
    if t == 'stop' then return 'Зупинити макрос' end
    if t == 'wait_until' then return 'Чекати, доки ' .. condition_text(s.condition) end
    local title = DO_TITLES[s['do']] or s['do']
    if one_of(s['do'], SETS_VALUE) then return title .. ': ' .. (s.text or '') .. ', у ' .. s.name end
    return title .. ': ' .. (s.text or '')
  end

  local PROBLEMS = { no_if = '«Інакше, якщо», «Інакше» або «Кінець “Якщо”» без «Якщо»', after_else = '«Інакше, якщо» або «Інакше» після «Інакше»',
    no_repeat = '«Кінець “Повторювати”» без «Повторювати»', no_end_if = '«Якщо» без «Кінець “Якщо”»',
    no_end_repeat = '«Повторювати» без «Кінець “Повторювати”»', exit = '«Вийти із циклу» поза циклом' }
  -- Як Macros.analyze: перше місце, де «Якщо» й «Повторювати» не сходяться.
  local function problem_of(steps)
    local open, first = {}, nil
    local function problem(i, what) first = first or { i, what } end
    local function is_repeat(s) return s.type == 'repeat' or s.type == 'repeat_while' end
    local function innermost(i, wanted, missing)
      for k = #open, 1, -1 do
        if wanted(steps[open[k].at]) then
          if k < #open then
            problem(open[#open].at, is_repeat(steps[open[#open].at]) and 'no_end_repeat' or 'no_end_if')
            for n = #open, k + 1, -1 do open[n] = nil end
          end
          return open[#open]
        end
      end
      problem(i, missing)
    end
    local function is_if(s) return s.type == 'if' end
    for i, s in ipairs(steps) do
      if s.type == 'if' or is_repeat(s) then open[#open + 1] = { at = i }
      elseif s.type == 'else_if' or s.type == 'else' then
        local block = innermost(i, is_if, 'no_if')
        if block then
          if block.closed then problem(i, 'after_else') end
          block.closed = s.type == 'else'
        end
      elseif s.type == 'end_if' then if innermost(i, is_if, 'no_if') then open[#open] = nil end
      elseif s.type == 'end_repeat' then if innermost(i, is_repeat, 'no_repeat') then open[#open] = nil end
      elseif s.type == 'exit_loop' then
        local found = false
        for _, block in ipairs(open) do found = found or is_repeat(steps[block.at]) end
        if not found then problem(i, 'exit') end
      end
    end
    if open[1] then problem(open[1].at, is_repeat(steps[open[1].at]) and 'no_end_repeat' or 'no_end_if') end
    return first
  end
  S.macro_problem = problem_of

  for name, text in pairs(PROBLEMS) do S.phone.resources.string['macro_problem_' .. name] = text end

  local function java_steps(steps)
    local list = {}
    for i, step in ipairs(steps) do list[i] = object('Macros$Step', { raw = step }) end
    return java_list(list)
  end
  classes['screenreader.macros.Macros'] = {
    INSTANCE = object('Macros', {
      macroFromJson = function(_, text)
        local macro = macros_from(text)[1]
        return macro and object('Macros$Macro', {
          raw = macro,
          getSteps = function() return java_steps(macro.steps) end,
          getCondition = function() return object('Macros$Condition', { condition = macro.condition or {} }) end,
          getActionsCondition = function() return object('Macros$Condition', { condition = macro.actionsCondition or {} }) end,
        }) or nil
      end,
      macroToJson = function(_, macro)
        local out = {}
        for k, v in pairs(macro.raw) do if k ~= 'shortcut' then out[k] = v end end
        return encode(array({ setmetatable(out, S.OBJECT) }))
      end,
    }),
    describe = function(_, context, what)
      assert(tostring(context):find('TalkBackService'), 'describe: context')
      local is_step, step = pcall(function() return what.raw end)
      return is_step and step_text(step) or condition_text(what.condition)
    end,
    appName = function(_, _, package) return app_label(package) end,
    analyze = function(_, steps)
      local raw = {}
      for i, step in ipairs(steps.values) do raw[i] = step.raw end
      local first = problem_of(raw)
      return object('Macros$Flow', { getProblem = function()
        return first and object('Macros$Problem', { getIndex = function() return first[1] - 1 end,
          getMessage = function() return resource_id('string', 'macro_problem_' .. first[2]) end }) or nil
      end })
    end,
  }

  ---------------------------------------------------------------------------------------------------
  -- Меню

  -- Як nodesFromJson: команда або підменю.
  local function nodes_from(list, depth)
    local nodes = {}
    for _, item in ipairs((depth or 0) < 12 and list or {}) do
      if item.command ~= nil then
        nodes[#nodes + 1] = { command = str(item, 'command') }
      elseif item.items ~= nil then
        assert(is_array(item.items) and type(item.id) == 'string' and type(item.name) == 'string', 'JSONException')
        nodes[#nodes + 1] = { id = item.id, name = item.name, items = nodes_from(item.items, (depth or 0) + 1) }
      end
    end
    return nodes
  end
  local function is_default(row)
    if not row.show then return true end
    local saved = S.phone.values[row.show]
    if saved ~= nil then return saved end
    return row.default ~= false
  end
  -- Що зараз у меню SandFly. Нове в цій версії SandFly додає сама.
  function S.sandfly_menu()
    local rows, tree = S.phone.menu_rows, S.phone.values.pref_sandfly_menu_tree
    local nodes = {}
    if not tree then
      for _, row in ipairs(rows) do if is_default(row) then nodes[#nodes + 1] = { command = row.command } end end
      return nodes
    end
    local json = decode(tree)
    local seen = {}
    assert(is_array(json.seen) and is_array(json.items), 'JSONException')
    for _, command in ipairs(json.seen) do seen[command] = true end
    nodes = nodes_from(json.items)
    for _, row in ipairs(rows) do if not seen[row.command] and is_default(row) then nodes[#nodes + 1] = { command = row.command } end end
    return nodes
  end
  function S.custom_menus()
    local menus = {}
    for _, menu in ipairs(decode(S.phone.values.pref_custom_menus or '[]')) do
      menus[#menus + 1] = { id = menu.id, name = menu.name, items = nodes_from(assert(is_array(menu.items) and menu.items)) }
    end
    return menus
  end
  local function java_nodes(nodes)
    local list = {}
    for i, node in ipairs(nodes) do
      list[i] = node.command and object('CommandMenus$Command', { getValue = function() return node.command end })
        or object('CommandMenus$Submenu', { getId = function() return node.id end, getName = function() return node.name end,
          getChildren = function() return java_nodes(node.items) end })
    end
    return java_list(list)
  end
  local made = 0
  classes['screenreader.commands.CommandMenus'] = {
    newId = function() made = made + 1 return 'new-id-' .. made end,
    items = function(_, _, prefs, menu)
      assert(tostring(prefs):find('Prefs') and menu == 'sandfly')
      return java_nodes(S.sandfly_menu())
    end,
  }
  classes['screenreader.commands.MenuCommands'] = {
    rows = function()
      local list = {}
      for i, row in ipairs(S.phone.menu_rows) do
        local name = 'show_row_' .. i
        if row.show then S.phone.resources.string[name] = row.show end
        list[i] = object('MenuCommands$Row', { getValue = function() return row.command end, getMenuOnly = function() return false end,
          getShowKey = function() return row.show and resource_id('string', name) or 0 end })
      end
      return java_list(list)
    end,
  }
  return classes
end
