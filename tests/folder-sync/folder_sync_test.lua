-- Перевірки «Синхронізації з папкою» на підставному телефоні.
-- Запуск: lua tests/folder-sync/folder_sync_test.lua [шлях до скрипту]
local SCRIPT = arg[1] or 'scripts/folder-sync.lua'
local good, bad = 0, 0

local function check(value, what)
  if value then
    good = good + 1
  else
    bad = bad + 1
    print('ЗБІЙ: ' .. what)
  end
end

local function same(got, want, what)
  check(got == want, what .. '\n  є:     ' .. tostring(got) .. '\n  треба: ' .. tostring(want))
end

-- Об'єкт Java. Як і на телефоні, tostring дає не його текст, а адресу.
local function object(methods)
  return setmetatable(methods, { __tostring = function() return '__jobject__: 0x1' end })
end

local function quote(text)
  return '"' .. text:gsub('[\\"]', '\\%0'):gsub('\n', '\\n') .. '"'
end

-- Читає JSON так, як org.json на телефоні: об'єкт і список мають методи Java, порядок полів зберігається.
local parse_json
function parse_json(text)
  local at = 1
  local function fail() error('org.json.JSONException: Unterminated object at character ' .. at, 0) end
  local value
  local function skip() at = text:find('[^%s]', at) or #text + 1 end
  local function string_value()
    local result = {}
    at = at + 1
    while text:sub(at, at) ~= '"' do
      if at > #text then fail() end
      if text:sub(at, at) == '\\' then at = at + 1 end
      result[#result + 1] = text:sub(at, at)
      at = at + 1
    end
    at = at + 1
    return table.concat(result)
  end
  local function write(item)
    if type(item) == 'table' then return item:toString() end
    return type(item) == 'string' and quote(item) or tostring(item)
  end
  function value()
    skip()
    local first = text:sub(at, at)
    if first == '{' or first == '[' then
      local map, keys, list = {}, {}, first == '[' and {} or nil
      at = at + 1
      skip()
      while text:sub(at, at) ~= (list and ']' or '}') do
        if at > #text then fail() end
        if list then
          list[#list + 1] = value()
        else
          if text:sub(at, at) ~= '"' then fail() end
          local key = string_value()
          skip()
          if text:sub(at, at) ~= ':' then fail() end
          at = at + 1
          if map[key] == nil then keys[#keys + 1] = key end
          map[key] = value()
        end
        skip()
        if text:sub(at, at) == ',' then at = at + 1 skip() end
      end
      at = at + 1
      if list then
        return object({ list = list, length = function() return #list end,
          toString = function()
            local parts = {}
            for i, item in ipairs(list) do parts[i] = write(item) end
            return '[' .. table.concat(parts, ',') .. ']'
          end,
          getString = function(_, i) return assert(list[i + 1]) end,
          optJSONObject = function(_, i) local item = list[i + 1] return type(item) == 'table' and item.map and item or nil end,
          getJSONObject = function(_, i) return assert(list[i + 1]) end })
      end
      return object({ map = map,
        toString = function()
          local parts = {}
          for _, key in ipairs(keys) do parts[#parts + 1] = quote(key) .. ':' .. write(map[key]) end
          return '{' .. table.concat(parts, ',') .. '}'
        end,
        names = function() return parse_json(#keys > 0 and '["' .. table.concat(keys, '","') .. '"]' or '[]') end,
        has = function(_, key) return map[key] ~= nil end,
        remove = function(_, key)
          map[key] = nil
          for i, name in ipairs(keys) do if name == key then table.remove(keys, i) end end
        end,
        optJSONObject = function(_, key) local item = map[key] return type(item) == 'table' and item.map and item or nil end,
        getJSONObject = function(_, key) return assert(map[key]) end,
        optJSONArray = function(_, key) local item = map[key] return type(item) == 'table' and item.list and item or nil end,
        getJSONArray = function(_, key) return assert(map[key]) end,
        optString = function(_, key) return tostring(map[key] or '') end,
        getString = function(_, key) return assert(map[key]) end })
    elseif first == '"' then
      return string_value()
    end
    local word = text:match('^[%w.+-]+', at) or fail()
    at = at + #word
    if word == 'true' or word == 'false' then return word == 'true' end
    return math.tointeger(word) or tonumber(word) or fail()
  end
  return value()
end

-- Те саме, але звичайними таблицями, як json.decode у скриптах.
local function decode(text)
  local function plain(item)
    if type(item) ~= 'table' then return item end
    local result = {}
    for key, value in pairs(item.map and item.list == nil and item.map or item.list) do result[key] = plain(value) end
    return result
  end
  return plain(parse_json(text))
end

-- Телефон: файли, SandFly з її сховищем скриптів і годинник, який рухається лише від пауз.
local function phone(options)
  local P = { files = {}, scripts = {}, logs = {}, said = {}, storage = {}, now = 1000000, installs = 0,
    settings = { folder = 'SandFly' }, access = true, folder = true,
    macros = {}, profiles = {}, layout = {}, apps = {}, twins = {}, imports = 0 }
  for key, value in pairs(options or {}) do
    P[key] = value
  end

  function P:put(name, text, time)
    self.files[name] = { text = text, modified = time or self.now }
  end

  function P:log(id, level, text)
    self.logs[id] = self.logs[id] or {}
    table.insert(self.logs[id], 1, { time = self.now * 1000 + #self.logs[id] + 1, level = level, text = text })
  end

  function P:speech()
    local text = table.concat(self.said, '|')
    self.said = {}
    return text
  end

  -- Текст відкритого вікна, рядки через «|». Далі людина його закриває.
  function P:window()
    local window = self.shown
    if not window then return '' end
    local lines = {}
    for _, item in ipairs(window.items) do
      if item.type == 'label' then lines[#lines + 1] = item.label end
    end
    assert(#window.items <= 50 and window.items[#window.items].close)
    self.shown = nil
    window.closed = true
    self:wait(20)
    return table.concat(lines, '|')
  end

  -- Копія через «JSON», як робить справжнє сховище.
  local function copy(value)
    if type(value) ~= 'table' then
      return value
    end
    local result = {}
    for key, item in pairs(value) do
      assert(type(key) == 'string' or type(key) == 'number')
      result[key] = copy(item)
    end
    return result
  end

  local function manifest_of(source)
    local text = source:match('local manifest = (%b{})')
    if not text then
      error('io.github.ManifestException: The script has no manifest', 0)
    end
    local manifest = load('return ' .. text)()
    for _, key in ipairs({ 'id', 'name', 'author', 'minApiVersion', 'testedApiVersion' }) do
      if not manifest[key] then
        error('io.github.ManifestException: The manifest needs ' .. key, 0)
      end
    end
    return manifest
  end

  -- Map із вмістом файлів. Вміст — масив байтів, тож у Lua це об'єкт, а не текст.
  local function java_map(files)
    local count = 0
    for _ in pairs(files) do count = count + 1 end
    return { raw = files, size = function() return count end,
      get = function(_, name) return files[name] and object({ text = files[name] }) end }
  end

  -- Макроси й профілі SandFly віддає з внутрішніми номерами, і команди теж посилаються на номери.
  local function number(name) return 'n' .. name:gsub('.', function(char) return ('%02x'):format(char:byte()) end) end
  local function numbered(text)
    return (text:gsub('"MACRO:([^"]+)"', function(name) return P.macros[name] and '"MACRO:' .. number(name) .. '"' end))
  end
  local function gestures_json(gestures)
    local keys = {}
    for key, command in pairs(gestures) do keys[#keys + 1] = quote(key) .. ':' .. quote(command) end
    table.sort(keys)
    return '{' .. table.concat(keys, ',') .. '}'
  end
  local function sorted(map)
    local names, i = {}, 0
    for name in pairs(map) do names[#names + 1] = name end
    table.sort(names)
    return function() i = i + 1 return names[i], map[names[i]] end
  end

  local store = {}
  function store:find(id)
    local script = P.scripts[id]
    return script and { getEnabled = function() return script.enabled end } or nil
  end
  function store:all()
    local ids = {}
    for id in pairs(P.scripts) do ids[#ids + 1] = id end
    table.sort(ids)
    return { size = function() return #ids end, get = function(_, i)
      return { getManifest = function() return { getId = function() return ids[i + 1] end } end }
    end }
  end
  function store:codeFilesOf(id) return java_map(P.scripts[id].code) end
  function store:install(package, _, enabled)
    P.installs = P.installs + 1
    local old = P.scripts[package.manifest.id]
    P.scripts[package.manifest.id] = { version = package.manifest.version, enabled = not old and enabled or old and old.enabled,
      code = package.files }
  end

  local classes = {
    TalkBackService = { getInstance = function()
      return { getString = function(_, id) assert(math.type(id) == 'integer') return 'немає кінця умови' end }
    end },
    ScriptStore = { get = function() return store end },
    JSONObject = {},
    -- Макроси зберігає без кроків невідомого виду, як SandFly. Команди знає лише свої та макроси.
    ItemFiles = { INSTANCE = {
      exportMacros = function()
        local list = {}
        for name, steps in sorted(P.macros) do
          list[#list + 1] = '{"id":"' .. number(name) .. '","name":' .. quote(name) .. ',"steps":[' .. table.concat(steps, ',') .. '],"folder":"Т"}'
        end
        for _, name in ipairs(P.twins) do list[#list + 1] = '{"id":"t' .. #list .. '","name":' .. quote(name) .. ',"steps":[]}' end
        return numbered('{"macros":[' .. table.concat(list, ',') .. ']}')
      end,
      exportGestureProfiles = function()
        local list = {}
        for name, gestures in sorted(P.profiles) do
          list[#list + 1] = '{"id":"p-' .. name .. '","name":' .. quote(name) .. ',"gestures":' .. gestures_json(gestures) .. '}'
        end
        return numbered('{"gestureProfiles":[' .. table.concat(list, ',') .. '],"macros":[]}')
      end,
      exportGestureLayout = function()
        return numbered('{"gestureProfiles":[{"name":"Жести SandFly","gestures":' .. gestures_json(P.layout) .. '}],"macros":[]}')
      end,
      exportApps = function()
        local list = {}
        for package, app in sorted(P.apps) do
          list[#list + 1] = '{"package":"' .. package .. '","name":"' .. app.name .. '","gestures":' .. gestures_json(app.gestures) .. ',"keys":{}}'
        end
        return numbered('{"apps":[' .. table.concat(list, ',') .. ']}')
      end,
      import = function(_, _, text, layout)
        P.imports = P.imports + 1
        local json = parse_json(text)
        if json.map.format == 'sandfly-settings' then return object({ summary = 'Це файл налаштувань' }) end
        local problems, counts, gestures = {}, 0, 0
        local function known(owner, command)
          local macro = command:match('^MACRO:(.*)')
          if command == 'NEXT' or macro and P.macros[macro] then return true end
          problems[#problems + 1] = owner .. ': невідома команда ' .. command
        end
        for _, macro in ipairs((json.map.macros or { list = {} }).list) do
          local steps = {}
          P.macros[macro.map.name] = steps
          for _, step in ipairs(macro.map.steps and macro.map.steps.list or {}) do
            if step.map.type == 'command' then known(macro.map.name, step.map.command) end
            if step.map.type ~= 'невідомий' then steps[#steps + 1] = step:toString() end
          end
          counts = counts + 1
        end
        for i, profile in ipairs((json.map.gestureProfiles or { list = {} }).list) do
          local target = {}
          for key, command in pairs(profile.map.gestures.map) do
            if command ~= 'DEFAULT' and known(profile.map.name, command) then target[key] = command end
          end
          if layout and i == 1 then
            for key, command in pairs(target) do P.layout[key] = command gestures = gestures + 1 end
          elseif layout then
            problems[#problems + 1] = 'Профілі жестів після першого'
          else
            P.profiles[profile.map.name] = target
            counts = counts + 1
          end
        end
        return object({
          getProblems = function()
            return { size = function() return #problems end, get = function(_, i) return problems[i + 1] end }
          end,
          getGestures = function() return gestures end,
          getCounts = function() return { size = function() return counts > 0 and 1 or 0 end } end,
          summary = (counts + gestures > 0 and 'Імпортовано: ' .. counts + gestures or 'Нічого не імпортовано')
            .. (problems[1] and '\n\nПропущено:' or ''),
        })
      end,
      describe = function(_, _, result) return result.summary end,
    } },
    Macros = {
      INSTANCE = { macroFromJson = function(_, text)
        local macro = parse_json(text).list[1]
        assert(macro.map.id ~= '')
        return { text = macro:toString(), getSteps = function() return macro.map.steps.list end,
          equals = function(self, other) return self.text == other.text end }
      end },
      analyze = function(_, steps)
        local open
        for i, step in ipairs(steps) do
          if step.map.type == 'if' then open = i elseif step.map.type == 'end_if' then open = nil end
        end
        return { getProblem = function()
          return open and { getIndex = function() return open - 1 end, getMessage = function() return 7.0 end } or nil
        end }
      end,
    },
    ScriptInstallQuestion = { Companion = { grantedAfter = function() return {} end } },
    LuaEngine = { Companion = { syntaxError = function(_, source)
      local ok, err = load(source, 'code')
      return not ok and err or nil
    end } },
    ScriptLog = { INSTANCE = { entries = function(_, id)
      local list = P.logs[id] or {}
      return {
        size = function() return #list end,
        get = function(_, i)
          local item = list[i + 1]
          return {
            getTimeMillis = function() return item.time end,
            getLevel = function() return object({ name = function() return item.level end }) end,
            getMessage = function() return item.text end,
          }
        end,
      }
    end } },
    -- Архів тут — таблиця «назва -> текст».
    ScriptPackage = { Companion = { read = function(_, content)
      local files = type(content) == 'table' and content or { ['main.lua'] = content }
      local manifest = manifest_of(files['main.lua'] or error('io.github.ManifestException: The zip has no main.lua', 0))
      return {
        manifest = manifest, files = files,
        getFiles = function() return java_map(files) end,
        getManifest = function()
          return {
            getId = function() return manifest.id end,
            getVersion = function() return manifest.version or '1' end,
            getPermissions = function() return {} end,
          }
        end,
      }
    end } },
    File = {}, String = {}, TreeMap = {}, ByteArrayOutputStream = {}, FileOutputStream = {},
    ScriptFiles = { INSTANCE = { write = function(_, code, buffer)
      buffer.content = code:size() == 1 and code.raw['main.lua'] or copy(code.raw)
    end } },
    Environment = { getExternalStorageDirectory = function() return '' end },
    Files = { readAllBytes = function(_, path)
      P.reads = (P.reads or 0) + 1
      return P.files[path].text
    end },
  }

  local function access()
    if not P.access then
      error("SandFly doesn't have All files access", 0)
    end
  end

  -- Запускає скрипт заново, як SandFly після ввімкнення екрана.
  function P:start()
    local tasks, commands, hooks = {}, {}, {}
    local time = 0
    self.shown = nil
    local function spawn(fn, at)
      tasks[#tasks + 1] = { co = coroutine.create(fn), at = at or time }
    end
    local function resume(task)
      local ok, wait = coroutine.resume(task.co)
      if not ok then
        error(debug.traceback(task.co, tostring(wait)), 0)
      end
      if coroutine.status(task.co) ~= 'dead' then
        task.at = time + wait
      end
    end
    local env = setmetatable({}, { __index = _G })
    env.sf = {
      log = { info = function() end, error = function(text) P.own_error = text end },
      clock = function() return time end,
      sleep = function(ms) coroutine.yield(ms) end,
      speak = function(text) P.said[#P.said + 1] = text end,
      run = function(fn) spawn(fn) end,
      ui = { dialog = function(form)
        if P.own_screen then error("Scripts can't use dialogs on SandFly's own screens", 0) end
        if P.no_dialogs then error('This needs the dialogs permission', 0) end
        assert(not P.shown, 'друге вікно поверх першого')
        P.shown = form
        P.windows = (P.windows or 0) + 1
        function form:wait() while not form.closed do coroutine.yield(10) end end
        return form
      end },
      setInterval = function(fn, ms)
        local function tick()
          while true do
            coroutine.yield(ms)
            spawn(fn)
          end
        end
        spawn(tick)
      end,
      onCommand = function(id, fn) commands[id] = fn end,
      onSettingChange = function(fn) hooks.setting = fn end,
      settings = { get = function(key) return P.settings[key] end },
      storage = {
        get = function(key, fallback)
          local value = copy(P.storage[key])
          if value == nil then return fallback end
          return value
        end,
        set = function(key, value) P.storage[key] = copy(value) end,
        remove = function(key) P.storage[key] = nil end,
      },
      files = {
        list = function(folder)
          access()
          if not P.folder or P.absent and folder:find(P.absent, 1, true) then return nil end
          local list = {}
          for path, file in pairs(P.files) do
            local name = path:sub(1, #folder + 1) == folder .. '/' and path:sub(#folder + 2)
            if name and not name:find('/') then
              list[#list + 1] = { name = name, size = file.size or type(file.text) == 'string' and #file.text or 7, modified = file.modified, folder = file.folder or false }
            end
          end
          table.sort(list, function(a, b) return a.name < b.name end)
          return list
        end,
        read = function(path) access() return P.files[path] and P.files[path].text end,
        write = function(path, text, how)
          access()
          local old = how and how.append and P.files[path] and P.files[path].text or ''
          if #old + #text > 1024 * 1024 then error('Files are up to 1 MB', 0) end
          P.files[path] = { text = old .. text, modified = P.now }
        end,
      },
    }
    if not self.no_java then
      env.java = {
        import = function(name)
          if P.changed_sandfly and name:find('ScriptStore') then error('java.lang.ClassNotFoundException: ' .. name, 0) end
          return assert(classes[name:match('[^.]+$')], name)
        end,
        new = function(class, a, b)
          if class == classes.File then
            local path = b or a
            return { path = path, toPath = function() return path end, mkdirs = function() P.folder = true P.absent = nil end,
              -- Телефон не розрізняє великих і малих літер. Тут досить латинських.
              exists = function()
                for name in pairs(P.files) do if name:lower() == path:lower() then return true end end
                return false
              end }
          elseif class == classes.ByteArrayOutputStream then
            return { writeTo = function(self, stream) stream.content = self.content end }
          elseif class == classes.FileOutputStream then
            return { close = function(self)
              if P.no_space then error('java.io.IOException: No space left on device', 0) end
              P.files[a.path] = { text = self.content, modified = P.now }
            end }
          elseif class == classes.JSONObject then
            return parse_json(a)
          elseif class == classes.String then
            return object({ text = a.text, toString = function() return a.text end,
              equals = function(self, other) return self.text == other.text end })
          end
          a = a.raw
          local names = {}
          for name in pairs(a) do names[#names + 1] = name end
          table.sort(names)
          return {
            firstKey = function() return names[1] end,
            higherKey = function(_, name)
              for i, item in ipairs(names) do if item == name then return names[i + 1] end end
            end,
            get = function(_, name) return object({ text = a[name] }) end,
          }
        end,
      }
    end
    env.json = { decode = decode, encode = function(item) return type(item) == 'string' and quote(item) or tostring(item) end }
    env.os = setmetatable({ time = function() return P.now end }, { __index = os })
    assert(loadfile(SCRIPT, 't', env))()

    function self:wait(ms)
      local stop = time + ms
      while true do
        local next_task
        for _, task in ipairs(tasks) do
          if coroutine.status(task.co) ~= 'dead' and task.at <= stop and (not next_task or task.at < next_task.at) then
            next_task = task
          end
        end
        if not next_task then break end
        if next_task.at > time then
          self.now = self.now + (next_task.at - time) / 1000 // 1 | 0
          time = next_task.at
        end
        resume(next_task)
      end
      time = stop
    end
    function self:command() spawn(commands.check) self:wait(2500) end
    function self:save() spawn(commands.save) self:wait(8000) end
    function self:recent() spawn(commands.recent) self:wait(100) end
    function self:set_folder(folder) self.settings.folder = folder spawn(hooks.setting) self:wait(2500) end
  end

  P:start()
  return P
end

local function script(id, version, rest)
  return "local manifest = { id = '" .. id .. "', name = 'Т', author = 'А', version = '" .. version
    .. "', minApiVersion = 1, testedApiVersion = 10 }\n" .. (rest or '')
end
local WEATHER = 'SandFly/scripts/weather.lua'
local function log_of(P) return P.files['SandFly/phone-log.txt'] and P.files['SandFly/phone-log.txt'].text or '' end
local function has(text, part, what) check(text:find(part, 1, true), what .. '\n  немає: ' .. part .. '\n  у: ' .. text) end

do -- перший запуск, зміна, без зміни
  local P = phone()
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(5000)
  same(P.scripts['a.weather'] and P.scripts['a.weather'].version, '1', 'новий файл установлено')
  same(P:speech(), '', 'про успіх мовчить')
  has(log_of(P), 'Встановлено weather.lua, версія 1', 'успіх у журналі')
  P:wait(30000)
  same(P.installs, 1, 'незмінений файл удруге не встановлюється')
  P:put(WEATHER, script('a.weather', '22'), 2000000)
  P:wait(8000)
  same(P.scripts['a.weather'].version, '22', 'зміну встановлено')
  P:start() P:wait(9000)
  same(P.installs, 2, 'після ввімкнення екрана нічого зайвого')
  P.files[WEATHER] = nil
  P:wait(4000)
  check(P.scripts['a.weather'], 'видалений файл не видаляє скрипту')
  P:put(WEATHER, script('a.weather', '22'), 2000000)
  P:wait(8000)
  same(P.installs, 3, 'повернутий файл установлено знову')
end

do -- недописаний файл
  local P = phone()
  for i = 1, 20 do
    P:put(WEATHER, script('a.weather', '1', ('-'):rep(i * 2)), i)
    P:wait(700)
  end
  same(P.installs, 0, 'поки файл росте, його не беруть')
  P:wait(6000)
  same(P.installs, 1, 'дописаний файл узято')
end

do -- помилки
  local P = phone()
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(5000)
  P:put(WEATHER, script('a.weather', '2', 'local x = (1'), 5)
  P:wait(8000)
  same(P.scripts['a.weather'].version, '1', 'помилка в коді не замінює робочого')
  same(P:speech(), '', 'про помилку не говорить, а показує вікно')
  P:start() P:wait(3000)
  check(P.shown, 'екран вимкнули, не закривши вікна: воно є знову')
  has(P:window(), "weather.lua: не встановлено. рядок 2: ", 'вікно з файлом і причиною')
  has(log_of(P), 'ПОМИЛКА у weather.lua', 'помилка в журналі')
  P:wait(20000)
  same(P:window(), '', 'закрите вікно не повертається')
  P:start() P:wait(9000)
  same(P:window(), '', 'і після ввімкнення екрана теж')
  P:command()
  has(P:window(), 'weather.lua: не встановлено', 'команда пробує ще раз')
  same(P:speech(), '', 'команда з помилкою не говорить')
  same(P.windows, 3, 'вікон рівно стільки')
  P:put(WEATHER, "local manifest = { name = 'Без id' }", 6)
  P:wait(8000)
  same(P:window(), 'weather.lua: не встановлено. The manifest needs id', 'поганий маніфест')
  P:put(WEATHER, 'local manifest', 8)
  P.own_screen = true
  P:wait(8000)
  check(not P.shown and #P.said == 0, 'на екранах SandFly вікна немає')
  P.own_screen = false
  P:wait(3000)
  check(P.shown, 'після виходу з них вікно відкрилося')
  P:window()
  P:put(WEATHER, 'local manifest = 1', 9)
  P.own_screen = true
  P:wait(8000)
  has(log_of(P), 'не встановлено: The manifest needs id', 'причина без назви класу')
  P:put(WEATHER, script('a.weather', '3'), 7)
  P:wait(8000)
  same(P.scripts['a.weather'].version, '3', 'виправлений файл установлено')
  P.own_screen = false
  P:wait(4000)
  same(P:window(), '', 'виправлену помилку вже не показує')
  for i = 1, 60 do P:put('SandFly/scripts/bad' .. i .. '.lua', 'x', 1) end
  P:wait(8000)
  local _, first = P:window():gsub('не встановлено', '')
  local _, second = P:window():gsub('не встановлено', '')
  same(first .. '+' .. second, '40+20', 'багато помилок: кілька вікон по черзі')

  P = phone({ no_dialogs = true })
  P:put(WEATHER, 'x')
  P:wait(20000)
  same(P:speech(), 'Синхронізація з папкою має помилки, але не може показати вікно. Причина в журналі скрипту', 'без дозволу на вікна каже один раз')
end

do -- що пропускати
  local P = phone()
  local text = script('a.x', '1')
  for _, name in ipairs({ 'readme.md', '.weather.lua', '.syncthing.weather.lua.tmp', '~syncthing~weather.lua.tmp', 'lua' }) do
    P:put('SandFly/scripts/' .. name, text)
  end
  P.files['SandFly/scripts/dir.lua'] = { text = '', modified = 1, folder = true }
  P:put('SandFly/scripts/weather.sync-conflict-20261226-120000-ABCDEFG.lua', text)
  P:put('SandFly/scripts/huge.zip', text)
  P.files['SandFly/scripts/huge.zip'].size = 6 * 1024 * 1024
  P:wait(15000)
  same(P.installs, 0, 'зайвого не встановлено')
  same(P.reads, nil, 'завеликий файл навіть не читали')
  same(P:window(), 'huge.zip: не встановлено. файл завеликий: .lua і .json можуть мати до 1 МБ, .zip до 5 МБ|weather.lua: файл змінено на обох пристроях. Другу версію збережено поруч, її не встановлено', 'про великий файл і конфлікт повідомлено')
end

do -- архів
  local P = phone()
  P:put('SandFly/scripts/pack.ZIP', '')
  P.files['SandFly/scripts/pack.ZIP'] = { size = 10, modified = 1, text = { ['main.lua'] = script('a.pack', '1'), ['lib/a.lua'] = 'return 1' } }
  P:wait(5000)
  check(P.scripts['a.pack'], 'архів установлено')
  P.files['SandFly/scripts/pack.ZIP'] = { size = 11, modified = 2, text = { ['main.lua'] = script('a.pack', '2'), ['lib/a.lua'] = 'return (' } }
  P:wait(8000)
  same(P.scripts['a.pack'].version, '1', 'помилка в іншому файлі архіву не пропускається')
  has(log_of(P), 'lib/a.lua', 'названо файл з архіву')
end

do -- журнали й помилки під час роботи
  local P = phone()
  P:log('a.weather', 'ERROR', 'стара помилка')
  P.now = P.now + 5
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(5000)
  same(P:window(), '', 'помилка, що була до файлу, не рахується')
  P.now = P.now + 5
  P:log('a.weather', 'DEBUG', 'Loaded')
  P:log('a.weather', 'INFO', 'привіт')
  P:log('a.weather', 'ERROR', 'timer: впало\nдеталі')
  P:wait(4000)
  same(P:window(), 'weather.lua: помилка під час роботи. timer: впало', 'помилку роботи показано')
  has(log_of(P), 'weather.lua, INFO: привіт', 'запис скрипту перенесено')
  has(log_of(P), 'ERROR: timer: впало\nдеталі', 'помилку перенесено повністю')
  check(not log_of(P):find('Loaded', 1, true), 'службових записів немає')
  check(log_of(P):find('привіт', 1, true) < log_of(P):find('впало', 1, true), 'порядок від старих до нових')
  P.now = P.now + 5
  P:log('a.weather', 'ERROR', 'timer: впало\nінші деталі')
  P:wait(4000)
  same(P:window(), '', 'про ту саму помилку не повторює')
  local _, times = log_of(P):gsub('привіт', '')
  same(times, 1, 'запис перенесено один раз')
  P:start() P:wait(5000)
  same(P:window(), '', 'після ввімкнення екрана старого не повторює')
  local before = P.windows
  for i = 1, 30 do P.now = P.now + 1 P:log('a.weather', 'ERROR', 'помилка ' .. i) P:wait(3000) P:window() end
  check(P.windows - before <= 10, 'вікна не відкриваються без кінця')
end

do -- той самий скрипт у двох файлах
  local P = phone()
  -- Порядок pairs випадковий, тому скриптів кілька: інакше помилка могла б не проявитися.
  for i = 1, 10 do P:put('SandFly/scripts/s' .. i .. '.lua', script('a.s' .. i, '1')) end
  P:wait(5000)
  for i = 1, 10 do P:put('SandFly/scripts/s' .. i .. ' (1).lua', script('a.s' .. i, '2')) end
  P:wait(8000)
  P.now = P.now + 5
  for i = 1, 10 do P:log('a.s' .. i, 'INFO', 'привіт') end
  P:wait(4000)
  local _, times = log_of(P):gsub('привіт', '')
  same(times, 10, 'запис перенесено один раз')
  for i = 1, 10 do has(log_of(P), 's' .. i .. ' (1).lua, INFO: привіт', 'названо файл, з якого встановлено') end
end

do -- вимкнений скрипт
  local P = phone()
  P.scripts['a.weather'] = { version = '0', enabled = false }
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(5000)
  same(P.scripts['a.weather'].enabled, false, 'перемикач лишився')
  has(log_of(P), 'Скрипт вимкнено', 'про вимкнений скрипт сказано в журналі')
end

do -- оновлює сам себе
  local P = phone()
  P:put('SandFly/scripts/folder-sync.lua', script('axygen.folder-sync', '9'))
  P:put('SandFly/scripts/zzz.lua', script('a.zzz', '1'))
  while P.installs == 0 do P:wait(5) end
  P:wait(500)
  same(P.scripts['a.zzz'], nil, 'після власної заміни зупиняється')
  P:start() P:wait(9000)
  same(P.installs, 2, 'себе не оновлює без кінця, решту бере нова копія')
end

do -- немає доступу, папки, дозволу, внутрішніх частин
  local P = phone({ access = false })
  P:wait(20000) P:start() P:wait(9000)
  has(P:window(), 'не може прочитати папку. Дозвольте SandFly доступ', 'немає доступу: вікно')
  same(P.windows, 2, 'одне вікно, яке повернулося після ввімкнення екрана')
  P:command() P:wait(9000)
  same(P:window(), '', 'на команду доступ просить сама SandFly')
  P.access = true
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(8000)
  same(P.installs, 1, 'доступ дали: працює')

  P = phone({ folder = false })
  P:wait(9000)
  same(P:window(), '', 'немає папки: сам не каже')
  P:command()
  same(P:window(), 'У папці SandFly немає підпапок scripts, macros і gestures. Їх створить команда «Записати з телефону в папку»', 'немає папки: вікно на команду')
  P.folder = true
  P:command()
  same(P:speech(), 'Файлів у папці немає. Їх додасть команда «Записати з телефону в папку»', 'порожня папка')
  P:put(WEATHER, script('a.weather', '1'))
  P:command()
  same(P:speech(), 'Перенесено файлів: 1', 'команда встановлює')
  P:command()
  same(P:speech(), 'Нового немає', 'нічого нового')
  P:put('Інша/папка/scripts/b.lua', script('a.b', '1'))
  P:set_folder(' Інша/папка/ ')
  same(P:speech(), 'Перенесено файлів: 1', 'інша папка')
  check(P.files['Інша/папка/phone-log.txt'], 'журнал в іншій папці')

  P = phone({ no_java = true })
  P:wait(9000)
  same(P:window(), 'Синхронізація з папкою не працює: вимкнено дозвіл на код Java. Увімкніть його на сторінці скрипту', 'немає java')
  P = phone({ changed_sandfly = true })
  P:wait(9000)
  has(P:window(), 'Синхронізація з папкою не працює з цією версією SandFly', 'SandFly змінилася')
end

local function macro(name, ...)
  return '{"format":"sandfly-items","version":1,"macros":[{"name":"' .. name .. '","steps":[' .. table.concat({ ... }, ',') .. ']}]}'
end
local function gestures(...)
  local list = {}
  for i, command in ipairs({ ... }) do list[i] = '{"name":"П' .. i .. '","gestures":{"up":"' .. command .. '"}}' end
  return '{"gestureProfiles":[' .. table.concat(list, ',') .. ']}'
end
local function run(command) return '{"type":"command","command":"' .. command .. '"}' end

do -- макроси
  local P = phone()
  P:put('SandFly/macros/a.json', '```json\n' .. macro('Пошта', run('NEXT')) .. '\n```')
  P:wait(5000)
  check(P.macros['Пошта'], 'макрос додано, текст навколо JSON не заважає')
  same(P:window() .. P:speech(), '', 'про успіх мовчить')
  has(log_of(P), 'Встановлено macros/a.json, Імпортовано: 1', 'макрос у журналі')
  P:wait(20000)
  same(P.imports, 1, 'удруге не переносить')
  P:put('SandFly/macros/a.json', macro('Пошта', run('NEXT'), '{"type":"невідомий"}', '{"type":"if"}'), 5)
  P:wait(8000)
  same(P:window(), 'macros/a.json: взято не все. Пошта: SandFly не зрозуміла кроків: 1|macros/a.json: взято не все. Пошта, крок 2: немає кінця умови', 'відкинутий крок і незакрита умова')
  P:put('SandFly/macros/a.json', '{"macros":[', 6)
  P:wait(8000)
  has(P:window(), 'macros/a.json: не встановлено. ', 'зіпсований JSON')
  P:put('SandFly/macros/a.json', '{"macros":[{"name":}]}', 7)
  P:wait(8000)
  has(P:window(), 'не встановлено. Unterminated object', 'причина від розбирача')
  P:put('SandFly/macros/a.json', '{"macros":[]}', 8)
  P:wait(8000)
  same(P:window(), 'macros/a.json: не встановлено. Нічого не імпортовано', 'порожній файл')
  P:put('SandFly/macros/a.json', '{"format":"sandfly-settings"}', 9)
  P:wait(8000)
  same(P:window(), 'macros/a.json: не встановлено. Це файл налаштувань', 'чужий файл')
  local before = P.imports
  P:put('SandFly/macros/a.json', gestures('NEXT'), 10)
  P:put('SandFly/gestures/k.json', '{"apps":[],"keymaps":[{"name":"К"}]}', 10)
  P:put('SandFly/macros/b.lua', script('a.b', '1'), 10)
  P:put('SandFly/scripts/c.json', macro('В', run('NEXT')), 10)
  P:wait(8000)
  same(P:window(), 'macros/a.json: не встановлено. у цій папці не може бути gestureProfiles|gestures/k.json: не встановлено. у цій папці не може бути keymaps', 'чужі списки')
  same(P.imports + P.installs, before, 'нічого зайвого не перенесено')
end

do -- макроси, які згадують один одного
  local P = phone()
  P:put('SandFly/macros/a.json', macro('А', run('MACRO:Б')))
  P:put('SandFly/macros/b.json', macro('Б', run('NEXT')))
  P:put('SandFly/gestures/x.json', gestures('MACRO:А'))
  P:wait(8000)
  same(P:window(), '', 'порядок файлів не заважає')
  same(P.profiles['П1'].up, 'MACRO:А', 'профіль жестів додано')
  same(P.imports, 4, 'удруге взято лише той файл, що був неповний')
  P:put('SandFly/macros/a.json', macro('А', run('NEMA')), 5)
  P:wait(8000)
  same(P:window(), 'macros/a.json: взято не все. А: невідома команда NEMA', 'невідома команда')
  P:put('SandFly/macros/a.json', macro('А', run('NEMA')), 55)
  P:put('SandFly/macros/c.json', macro('В', run('NEXT')), 55)
  P:wait(8000)
  local _, times = log_of(P):gsub('невідома команда NEMA', '')
  same(times, 2, 'зауваження в журналі по разу на кожну зміну файлу')
  P:window()
  local before = P.imports
  P:wait(20000)
  same(P.imports, before, 'сам не повторює')
  P:command()
  check(P.imports > before, 'команда пробує ще раз')
  P:window()
  P:put('SandFly/macros/a.json', macro('А', ('x'):rep(0) .. (run('NEMA') .. ','):rep(29) .. run('NEMA')), 6)
  P:wait(8000)
  local text = P:window()
  has(text, 'Решта зауважень у журналі: 20', 'багато зауважень')
end

do -- жести
  local P = phone()
  P.layout.down = 'NEXT'
  P:put('SandFly/gestures/reading.json', gestures('NEXT'))
  P:wait(5000)
  check(P.profiles['П1'] and not P.layout.up, 'звичайний файл додає профіль, основних жестів не чіпає')
  P:put('SandFly/gestures/Main.json', gestures('NEXT'))
  P:wait(8000)
  same(P.layout.up, 'NEXT', 'main.json змінює основні жести')
  same(P.layout.down, 'NEXT', 'решта жестів лишається')
  P:put('SandFly/gestures/Main.json', gestures('NEXT', 'NEXT'), 5)
  P:wait(8000)
  same(P:window(), 'gestures/Main.json: взято не все. Профілі жестів після першого', 'зайвий профіль у main.json')
  P:put('SandFly/gestures/Main.json', macro('А', run('NEXT')), 6)
  P:wait(8000)
  has(P:window(), 'немає gestureProfiles', 'main.json без жестів')
end

do -- немає однієї підпапки
  local P = phone({ absent = 'gestures' })
  P:put('SandFly/macros/a.json', macro('А', run('NEXT')))
  P:command()
  same(P:speech() .. P:window(), 'Перенесено файлів: 1', 'без однієї підпапки решта працює')
end

local function text_of(P, path) return P.files['SandFly/' .. path] and P.files['SandFly/' .. path].text or 'НЕМАЄ ФАЙЛУ' end

do -- запис із телефону в порожню пам'ять
  local P = phone({ folder = false })
  P.scripts['a.one'] = { version = '1', enabled = true, code = { ['main.lua'] = script('a.one', '1') } }
  P.scripts['a.two'] = { version = '1', enabled = true, code = { ['main.lua'] = script('a.two', '1'), ['b.lua'] = 'return 1' } }
  P.macros['Б'] = { run('NEXT') }
  P.macros['А/1: "x"'] = { run('MACRO:Б') }
  P.macros['main'] = {}
  P.profiles['main'] = { up = 'MACRO:Б' }
  P.apps['com.x'] = { name = 'Пошта', gestures = { up = 'NEXT' } }
  P.layout.up = 'MACRO:Б'
  P:save()
  same(P:speech() .. P:window(), 'Записано файлів: 8', 'записано все')
  same(text_of(P, 'scripts/a.one.lua'), script('a.one', '1'), 'скрипт з одного файлу')
  same(text_of(P, 'scripts/a.two.zip')['b.lua'], 'return 1', 'скрипт з кількох файлів — архів')
  has(text_of(P, 'macros/А 1 x.json'), '"MACRO:Б"', 'макрос посилається за назвою, назва файлу без заборонених знаків')
  check(not text_of(P, 'macros/Б.json'):find('"id"'), 'без внутрішніх номерів')
  has(text_of(P, 'macros/main.json'), '"main"', 'макрос main')
  has(text_of(P, 'gestures/main.json'), '"up":"MACRO:Б"', 'основні жести')
  has(text_of(P, 'gestures/main.json'), 'Жести SandFly', 'у main.json основні жести, а не профіль')
  has(text_of(P, 'gestures/main (2).json'), '"name":"main"', 'профіль із назвою main')
  has(text_of(P, 'gestures/Пошта.json'), '"com.x"', 'жести в додатку')
  local log = log_of(P)
  has(log, 'Записано з телефону файлів: 8', 'журнал')
  P:wait(20000)
  same(P.installs + P.imports, 0, 'записане не переносить назад')
  P:save()
  same(P:speech(), 'У папці вже все є', 'удруге нічого не пише')
  P.layout.up = 'NEXT'
  P.macros['Б'] = { run('NEXT'), run('NEXT') }
  P.scripts['a.two'].code['b.lua'] = 'return 2'
  P:save()
  same(P:speech(), 'Записано файлів: 3', 'лише змінене')
  same(text_of(P, 'scripts/a.two.zip')['b.lua'], 'return 2', 'змінений архів')
  P:log('a.one', 'ERROR', 'збій')
  P:wait(4000)
  same(P:window(), 'a.one.lua: помилка під час роботи. збій', 'записаний скрипт теж під наглядом')
  P:recent()
  local recent = P:window()
  has(recent, 'a.one.lua, ERROR: збій|', 'останні зміни: спершу найновіше')
  has(recent, 'Записано з телефону файлів: 3|', 'останні зміни: запис')
  check(not recent:find('macros/Б'), 'без переліку файлів')
end

do -- запис у наявні файли
  local P = phone()
  local weather = script('a.w', '1')
  P:put('SandFly/scripts/погода.lua', weather)
  local own = '```json\n{"format":"sandfly-items","version":1,"description":"моє","macros":[{"id":"m","name":"А","steps":[' .. run('NEXT')
    .. ']},{"id":"k","name":"В","steps":[' .. run('MACRO:m') .. ']}]}\n```'
  P:put('SandFly/macros/мої.json', own)
  P:put('SandFly/gestures/main.json', gestures('NEXT'))
  P:put('SandFly/gestures/x.json', '{"gestureProfiles":[{"name":"П","gestures":{"up":"NEXT","down":"DEFAULT"}}]}')
  -- Справжня SandFly перекладає номери з файлу на свої, підставна знає лише назви.
  P.macros['m'] = {}
  P:wait(5000)
  P.macros['m'] = nil
  P.profiles['П'].down = nil
  P.macros['В'] = { run('MACRO:А') }
  P:save()
  same(P:window() .. P:speech(), 'У папці вже все є', 'те саме, але інакше записане, не чіпає')
  same(text_of(P, 'macros/мої.json'), own, 'файл лишився, як був')
  P.macros['А'] = { run('NEXT'), run('NEXT') }
  P.scripts['a.w'].code = { ['main.lua'] = script('a.w', '2') }
  P:save()
  same(P:speech(), 'Записано файлів: 2', 'змінений макрос і скрипт')
  local text = text_of(P, 'macros/мої.json')
  has(text, '"description":"моє"', 'решта файлу лишається')
  has(text, '{"id":"m","name":"А","steps":[' .. run('NEXT') .. ',' .. run('NEXT') .. ']', 'макрос оновлено, номер із файлу лишився')
  has(text, '"MACRO:m"', 'інший макрос не зачеплено')
  same(text_of(P, 'scripts/погода.lua'), script('a.w', '2'), 'скрипт записано у свій файл')
  P.layout.down = 'NEXT'
  P:save()
  has(text_of(P, 'gestures/main.json'), '"down":"NEXT"', 'main.json доповнено')
end

do -- чого не записувати
  local P = phone()
  P:put('SandFly/scripts/w.lua', script('a.w', '1'))
  P:put('SandFly/macros/a.json', macro('А', run('NEXT')))
  P:wait(5000)
  P:put('SandFly/scripts/w.lua', 'зіпсовано', 5)
  P:put('SandFly/macros/a.json', macro('А', run('NEMA')), 5)
  P:put('SandFly/macros/b.json', '{"macros":[', 5)
  P:put('SandFly/scripts/a.z.lua', 'теж зіпсовано', 5)
  P.scripts['a.z'] = { enabled = true, code = { ['main.lua'] = script('a.z', '1') } }
  P.macros['А'] = { run('NEXT') }
  P.twins = { 'Два', 'Два' }
  P:wait(8000)
  P:window()
  P.macros['А'] = { run('NEXT'), run('NEXT') }
  P.storage.done['SandFly/macros/a.json'].failed = true
  P:start()
  P:put('SandFly/macros/a.json', macro('А', run('NEMA')), 6)
  P:save()
  local window = P:window() .. '|' .. P:window()
  same(text_of(P, 'scripts/w.lua'), 'зіпсовано', 'файлу з помилкою не чіпає')
  same(text_of(P, 'scripts/a.z.lua'), 'теж зіпсовано', 'чужого файлу з такою назвою не чіпає')
  same(text_of(P, 'macros/b.json'), '{"macros":[', 'нечитаного файлу не чіпає')
  has(window, 'w.lua: не записано з телефону. У файлі помилка', 'пояснення про скрипт')
  has(window, 'a.z.lua: не записано з телефону. У цьому файлі щось інше', 'пояснення про чужий файл')
  has(window, 'кілька записів із назвою «Два»', 'однакові назви')
end

do -- макрос змінено на телефоні, а його файл із помилкою
  local P = phone()
  P:put('SandFly/macros/a.json', macro('А', run('NEXT'), '{"type":"невідомий"}'))
  P:wait(8000)
  P:window()
  P:save()
  has(text_of(P, 'macros/a.json'), 'невідомий', 'файлу, взятого не весь, не чіпає')
  has(P:window(), 'macros/a.json: не записано з телефону', 'і каже про це')
end

do -- зміну з папки спершу переносить на телефон
  local P = phone()
  P:put('SandFly/macros/a.json', macro('А', run('NEXT')))
  P:wait(5000)
  P:put('SandFly/macros/a.json', macro('А', run('NEXT'), run('NEXT')), 5)
  P:save()
  same(#P.macros['А'], 2, 'зміну з папки не затерто')
  same(P:window(), '', 'і про неї не каже як про помилку')
end

do -- назва вже зайнята файлом з іншим макросом
  local P = phone()
  P:put('SandFly/macros/Test.json', macro('Інший', run('NEXT')))
  P:wait(5000)
  P.macros['test'] = {}
  P:save()
  has(text_of(P, 'macros/Test.json'), 'Інший', 'чужий файл лишився')
  has(text_of(P, 'macros/test (2).json'), '"test"', 'макрос записано під іншою назвою файлу')
end

do -- запис не вдався
  local P = phone({ no_space = true })
  P.scripts['a.one'] = { enabled = true, code = { ['main.lua'] = script('a.one', '1') } }
  P:save()
  has(P:window(), 'a.one.lua: не записано з телефону. No space left on device', 'немає місця')
  same(P:speech(), 'Записано файлів: 1', 'решту записано')
  P = phone({ access = false })
  P:save()
  same(P:speech(), '', 'без доступу до файлів вікно дає SandFly')
end

do -- останні зміни
  local P = phone()
  P:recent()
  same(P:speech(), 'Змін ще не було', 'порожньо')
  P:put(WEATHER, script('a.w', '1'))
  P:wait(5000)
  P:log('a.w', 'INFO', 'привіт')
  P:wait(4000)
  P.own_screen = true
  P:recent()
  same(P:speech(), 'Тут вікно не відкривається. Вийдіть із налаштувань SandFly', 'на екранах SandFly')
  P.own_screen = nil
  P:recent()
  check(P.shown.items[1].label:find('^%d%d%.%d%d %d%d:%d%d, Встановлено weather.lua, версія 1$'), 'вигляд рядка: ' .. P.shown.items[1].label)
  same(#P.shown.items, 2, 'записи скриптів не показує')
  P:window()
end

do -- приклади з опису скрипту й заготовка папки
  local file = assert(io.open('scripts/folder-sync.md', 'rb'))
  local text = file:read('a'):gsub('\r', '')
  file:close()
  local P = phone()
  for path, json in text:gmatch('Збережіть його як `([^`]+)`:\n\n```json\n(.-)```') do P:put('SandFly/' .. path, json) end
  for _, folder in ipairs({ 'scripts', 'macros', 'gestures' }) do P:put('SandFly/' .. folder .. '/README.md', '# Опис') end
  P:wait(8000)
  same(P:window(), '', 'приклади без помилок')
  check(P.macros['Привіт'], 'приклад макросу')
  same(P.profiles['Мій профіль'] and P.profiles['Мій профіль'].pref_shortcut_up, 'MACRO:Привіт', 'приклад профілю жестів')
end

do -- завеликий журнал
  local P = phone()
  P:put('SandFly/phone-log.txt', ('рядок\n'):rep(95320))
  P:put(WEATHER, script('a.weather', '1'))
  P:wait(5000)
  check(#log_of(P) < 300 * 1024, 'журнал укорочено')
  has(log_of(P):sub(-200), 'Встановлено weather.lua', 'новий запис на місці')
end

print('Разом: добре ' .. good .. ', збоїв ' .. bad)
os.exit(bad == 0 and 0 or 1)
