-- Перевірки «Оновлювача Axygen» на підставному телефоні.
-- Запуск: lua tests/update-axygen/update_axygen_test.lua [шлях до скрипту]
local SCRIPT = arg[1] or 'scripts/update-axygen.lua'
local SOURCE = 'https://raw.githubusercontent.com/ruslan-rv-ua/axygen-sandfly/main/scripts/'
local OWN = 'axygen.update-axygen'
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

local own_code
do
  local file = assert(io.open(SCRIPT, 'rb'))
  own_code = file:read('a')
  file:close()
end

-- Код скрипту з маніфестом. rest: решта коду після маніфесту.
local function code(id, name, version, permissions, rest, api)
  return ("local manifest = { id = '%s', name = '%s', version = '%s', author = 'Ruslan Iskov',\n"
    .. "  minApiVersion = %d, testedApiVersion = 10, permissions = { %s } }\n%s"):format(
    id, name, version, api or 6, permissions or '', rest or '')
end

local function manifest_of(source)
  local text = source:match('local manifest = (%b{})') or error('java.lang.ManifestException: no manifest', 0)
  return load('return ' .. text)()
end

-- Об'єкт Java. Як і на телефоні, tostring дає не його текст, а адресу.
local function object(methods)
  return setmetatable(methods, { __tostring = function() return '__jobject__: 0x1' end })
end

-- Як справжнє сховище: таблиця мусить бути або списком, або записом.
local function copy(value)
  if type(value) ~= 'table' then
    return value
  end
  local result, kind = {}, nil
  for key, item in pairs(value) do
    assert(kind == nil or kind == type(key), 'у сховище записують мішану таблицю')
    kind = type(key)
    result[key] = copy(item)
  end
  return result
end

local PERMISSIONS = { network = 7, files = 8, java = 9 }
local PERMISSION_NAMES = { [7] = 'Використовувати інтернет', [8] = 'Читати файли', [9] = 'Запускати код Java' }

-- Телефон зі встановленими скриптами та GitHub із файлами.
local function phone(options)
  local P = { scripts = {}, order = {}, github = {}, said = {}, storage = {}, log = {}, fetched = {}, installs = {},
    now = 0, windows = 0, java = true }
  for key, value in pairs(options or {}) do
    P[key] = value
  end

  function P:add(source, granted, enabled)
    local manifest = manifest_of(source)
    local set = {}
    for _, name in ipairs(granted or manifest.permissions) do set[name] = true end
    self.scripts[manifest.id] = { manifest = manifest, code = source, granted = set, enabled = enabled ~= false }
    self.order[#self.order + 1] = manifest.id
  end

  function P:speech()
    local text = table.concat(self.said, '|')
    self.said = {}
    return text
  end

  function P:window()
    if not self.shown then return '' end
    local lines = {}
    for _, item in ipairs(self.shown.items) do
      lines[#lines + 1] = (item.type == 'heading' and '# ' or '') .. item.label
    end
    return table.concat(lines, '|')
  end

  local function java_manifest(manifest)
    return object({
      raw = manifest,
      getId = function() return manifest.id end,
      getName = function() return manifest.name end,
      getVersion = function() return manifest.version end,
      getPermissions = function() return manifest.permissions end,
      getCompatibility = function()
        return object({ name = function() return manifest.minApiVersion > 10 and 'SANDFLY_TOO_OLD' or 'COMPATIBLE' end })
      end,
    })
  end

  local function java_script(id)
    local script = P.scripts[id]
    return script and object({ id = id, getManifest = function() return java_manifest(script.manifest) end }) or nil
  end

  local store = object({
    all = function()
      return object({
        size = function() return #P.order end,
        get = function(_, i) return java_script(assert(P.order[i + 1], 'IndexOutOfBounds')) end,
      })
    end,
    find = function(_, id) return java_script(id) end,
    install = function(_, package, granted, enabled, origin)
      assert(origin == nil and enabled == true)
      local id = package.manifest.id
      if P.broken_store == id then error('java.io.IOException: Could not replace ' .. id, 0) end
      local old = assert(P.scripts[id], 'встановлено новий скрипт')
      P.installs[#P.installs + 1] = id
      P.scripts[id] = { manifest = package.manifest, code = package.code, granted = granted, enabled = old.enabled }
      -- Новий код починає працювати, коли старий зробить паузу або закінчить.
      if id == OWN then P.reload = true end
    end,
  })

  local function added(old, permissions)
    local had, list = {}, {}
    for _, name in ipairs(P.scripts[old.id].manifest.permissions) do had[name] = true end
    for _, name in ipairs(permissions) do
      if not had[name] then list[#list + 1] = name end
    end
    return list
  end

  local classes = {
    TalkBackService = { getInstance = function()
      return object({ getString = function(_, id)
        assert(math.type(id) == 'integer', 'getString чекає цілого числа')
        return PERMISSION_NAMES[id]
      end })
    end },
    HashMap = {},
    ScriptStore = { get = function() return store end },
    ScriptPackage = { Companion = object({ withMain = function(_, files, source)
      assert(files.map)
      return object({ manifest = manifest_of(source), code = source,
        getManifest = function(self) return java_manifest(self.manifest) end })
    end }) },
    ScriptInstallQuestion = { Companion = object({
      grantedAfter = function(_, old, permissions)
        local result = {}
        for _, name in ipairs(permissions) do result[name] = P.scripts[old.id].granted[name] end
        for _, name in ipairs(added(old, permissions)) do result[name] = true end
        return result
      end,
      addedPermissions = function(_, old, permissions)
        local list, at = added(old, permissions), 0
        return object({ iterator = function()
          return object({
            hasNext = function() return at < #list end,
            next = function()
              at = at + 1
              return object({ getText = function() return PERMISSIONS[list[at]] + 0.0 end })
            end,
          })
        end })
      end,
    }) },
    LuaEngine = { Companion = object({ syntaxError = function(_, source)
      local ok, err = load(source, 'code')
      return not ok and err or nil
    end }) },
    ScriptUpdater = { INSTANCE = object({ compareVersions = function(_, a, b)
      local x, y = a:gmatch('%d+'), b:gmatch('%d+')
      while true do
        local m, n = x(), y()
        if not m and not n then return 0 end
        m, n = tonumber(m or 0), tonumber(n or 0)
        if m ~= n then return m > n and 1 or -1 end
      end
    end }) },
  }

  -- Завантажує скрипт. command: чи виконати команду, як після жесту.
  function P:start(command)
    local tasks, commands, timers = {}, {}, 0
    local function spawn(fn, ...)
      local args = table.pack(...)
      tasks[#tasks + 1] = { at = P.now, co = coroutine.create(function() fn(table.unpack(args, 1, args.n)) end) }
      return tasks[#tasks]
    end
    local env = setmetatable({}, { __index = _G })
    env.java = P.java and {
      import = function(name)
        return assert(classes[name:match('[^.]+$')], 'java.lang.ClassNotFoundException: ' .. name)
      end,
      new = function(class) assert(class == classes.HashMap) return { map = true } end,
    } or nil
    if P.no_updater then classes.ScriptUpdater = nil end
    env.sf = {
      log = {
        info = function(text) P.log[#P.log + 1] = text end,
        warn = function(text) P.log[#P.log + 1] = text end,
        error = function(text) assert(type(text) == 'string') P.log[#P.log + 1] = text end,
      },
      sleep = function(ms) coroutine.yield(ms) end,
      speak = function(text) P.said[#P.said + 1] = text end,
      run = spawn,
      onCommand = function(id, fn) commands[id] = fn end,
      setInterval = function(fn, ms)
        timers = timers + 1
        local task
        task = spawn(function()
          while true do
            coroutine.yield(ms)
            fn()
          end
        end)
        task.timer = timers
        return timers
      end,
      clearTimer = function(id)
        for i = #tasks, 1, -1 do
          if tasks[i].timer == id then table.remove(tasks, i) end
        end
      end,
      fetch = function(url, fetch_options)
        assert(fetch_options.timeout <= 60000)
        assert(url:sub(1, #SOURCE) == SOURCE)
        local file = url:sub(#SOURCE + 1)
        P.fetched[#P.fetched + 1] = file
        coroutine.yield(P.slow or 100)
        if P.no_network then error('This script needs the network permission. Add it', 0) end
        if P.offline or P.offline_at == #P.fetched then error('Network error: Unable to resolve host', 0) end
        local answer = P.github[file]
        if type(answer) == 'number' then return { status = answer, ok = false, body = '' } end
        return { status = answer and 200 or 404, ok = answer ~= nil, body = answer or '404: Not Found' }
      end,
      storage = {
        get = function(key) return copy(P.storage[key]) end,
        set = function(key, value) P.storage[key] = copy(value) end,
        remove = function(key) P.storage[key] = nil end,
      },
      ui = { dialog = function(form)
        if P.no_dialogs then error('This script needs the dialogs permission', 0) end
        assert(#form.items <= 50 and form.items[#form.items].close)
        P.windows = P.windows + 1
        P.shown = form
        form.close = function() form.closed = true if P.shown == form then P.shown = nil end end
        return form
      end },
    }
    assert(load(own_code, 'code', 't', env))()
    P.press = function() spawn(commands.update, {}) end
    if command then P.press() end
    if P.press_again then P.now = P.now + 0 spawn(function() coroutine.yield(150) commands.update({}) end) end
    while true do
      local best
      for i, task in ipairs(tasks) do
        if not task.timer and (not best or task.at < tasks[best].at) then best = i end
      end
      if not best then break end
      -- Таймер спрацьовує раніше, якщо його час настав.
      for i, task in ipairs(tasks) do
        if task.timer and task.at < tasks[best].at then best = i end
      end
      local task = tasks[best]
      P.now = math.max(P.now, task.at)
      local ok, wait = coroutine.resume(task.co)
      if not ok then error(debug.traceback(task.co, tostring(wait)), 0) end
      if coroutine.status(task.co) == 'dead' then
        for i = #tasks, 1, -1 do
          if tasks[i] == task then table.remove(tasks, i) end
        end
      else
        task.at = P.now + (wait or 0)
      end
      if P.reload then
        P.reload = false
        P.shown = nil
        return P:start(false)
      end
    end
  end

  P:add(own_code)
  P.github['update-axygen.lua'] = own_code
  return P
end

local own_version = manifest_of(own_code).version
local newer_own = own_code:gsub("version = '[^']+'", "version = '2099.01.01'", 1)
local START = 'Перевіряю скрипти Axygen'

-- Новіша версія, стара версія, чужий скрипт.
do
  local P = phone()
  P:add(code('axygen.weather', 'Погода', '2026.12.24'))
  P:add(code('axygen.unlock', 'Розблокування', '2026.12.24.2'))
  P:add(code('other.script', 'Чужий', '1'))
  P:add(code('axygen', 'Теж чужий', '1'))
  P.github['weather.lua'] = code('axygen.weather', 'Погода', '2026.12.24.1')
  P.github['unlock.lua'] = code('axygen.unlock', 'Розблокування', '2026.12.24.1')
  P:start(true)
  same(P:window(), '# Оновлено 1 скрипт|Погода|Закрити', 'оновлено один')
  same(P:speech(), START, 'голосом лише про початок')
  same(table.concat(P.installs, ','), 'axygen.weather', 'встановлено лише новіше')
  same(table.concat(P.fetched, ','), 'weather.lua,unlock.lua,update-axygen.lua', 'завантажено лише свої, себе останнім')
  same(P.scripts['axygen.weather'].code, P.github['weather.lua'], 'код той самий, що на GitHub')
  P:start(true)
  same(P:window(), 'Нових версій немає|Закрити', 'вдруге нічого')
  same(P.windows, 2, 'на кожну команду одне вікно')
end

-- Скрипту немає в репозиторії: це не помилка.
do
  local P = phone()
  P:add(code('axygen.probe', 'Проба', '1'))
  P:start(true)
  same(P:window(), 'Нових версій немає|Закрити', 'невикладений скрипт не заважає')
  P.github['update-axygen.lua'] = nil
  P:start(true)
  same(P:window(), '# Не оновлено|Оновлювач Axygen — GitHub відповів помилкою 404|Закрити', 'зник репозиторій')
end

-- Нові дозволи надаються, вимкнені лишаються вимкненими, вимкнений скрипт лишається вимкненим.
do
  local P = phone()
  P:add(code('axygen.weather', 'Погода', '1', "'files', 'java'"), { 'java' }, false)
  P.github['weather.lua'] = code('axygen.weather', 'Погода', '2', "'files', 'java', 'network'")
  P:start(true)
  same(P:window(), '# Оновлено 1 скрипт|Погода|# Нові дозволи|Погода — Використовувати інтернет|Закрити', 'названо дозвіл')
  local script = P.scripts['axygen.weather']
  check(script.granted.network and script.granted.java and not script.granted.files, 'дозволи після оновлення')
  check(not script.enabled, 'вимкнений лишився вимкненим')
end

-- Помилки в новому коді, чужий id, файл без маніфесту, надто стара SandFly, збій GitHub, збій встановлення.
do
  local P = phone({ broken_store = 'axygen.f' })
  for _, id in ipairs({ 'a', 'b', 'c', 'd', 'e', 'f', 'g' }) do
    P:add(code('axygen.' .. id, id:upper(), '1'))
  end
  P.github['a.lua'] = code('axygen.a', 'A', '2', '', 'if then')
  P.github['b.lua'] = code('axygen.z', 'B', '2')
  P.github['c.lua'] = '<html>'
  P.github['d.lua'] = code('axygen.d', 'D', '2', '', '', 11)
  P.github['e.lua'] = 500
  P.github['f.lua'] = code('axygen.f', 'F', '2', "'network'")
  P.github['g.lua'] = code('axygen.g', 'G', '2')
  P:start(true)
  same(P:window(), '# Не оновлено|A — у новій версії помилка, лишилася стара|B — не вдалося прочитати файл із GitHub'
    .. '|C — не вдалося прочитати файл із GitHub|D — нова версія не підходить для цієї збірки SandFly'
    .. '|E — GitHub відповів помилкою 500|F — не вдалося встановити, лишилася стара версія'
    .. '|# Оновлено 1 скрипт|G|Закрити', 'усі причини у вікні')
  same(table.concat(P.installs, ','), 'axygen.g', 'зіпсоване не встановлено')
  same(P:speech(), START, 'з вікном голос мовчить')
  check(#P.log == 6 and P.log[1]:find('a.lua', 1, true) and P.log[1]:find('code', 1, true), 'подробиці в журналі')
  check(P.scripts['axygen.a'].manifest.version == '1', 'стара версія на місці')
  P.no_dialogs = true
  P:start(true)
  check(P:speech():find('Не оновлено: A — у новій версії помилка', 1, true), 'без вікна сказано голосом')
end

-- Багато оновлених скриптів показує вікно.
do
  local P = phone()
  for i = 1, 4 do
    P:add(code('axygen.s' .. i, 'С' .. i, '1'))
    P.github['s' .. i .. '.lua'] = code('axygen.s' .. i, 'С' .. i, '2')
  end
  P:start(true)
  same(P:window(), '# Оновлено 4 скрипти|С1|С2|С3|С4|Закрити', 'довгий список у вікні')
end

-- Інтернету немає від початку або зникає посередині; дозвіл вимкнено.
do
  local P = phone({ offline = true })
  P:add(code('axygen.weather', 'Погода', '1'))
  P:start(true)
  same(P:window(), 'Не вдалося з\'єднатися з GitHub. Перевірте інтернет|Закрити', 'немає інтернету')
  same(#P.fetched, 1, 'без інтернету далі не пробує')

  P = phone({ no_network = true })
  P:start(true)
  same(P:window(), 'Увімкніть дозвіл використовувати інтернет на сторінці скрипту Оновлювач Axygen|Закрити',
    'вимкнено дозвіл на інтернет')

  P = phone({ offline_at = 2 })
  P:add(code('axygen.a', 'A', '1'))
  P:add(code('axygen.b', 'B', '1'))
  P.github['a.lua'] = code('axygen.a', 'A', '2')
  P:start(true)
  same(P:window(), '# Не оновлено|B — не вдалося з\'єднатися з GitHub|Оновлювач Axygen — не вдалося з\'єднатися з GitHub'
    .. '|# Оновлено 1 скрипт|A|Закрити', 'інтернет зник посередині')
  same(#P.fetched, 2, 'після обриву далі не пробує')
end

-- Оновлює себе: результат каже нова версія, один раз.
do
  local P = phone()
  P.github['update-axygen.lua'] = newer_own
  P:add(code('axygen.weather', 'Погода', '1'))
  P.github['weather.lua'] = code('axygen.weather', 'Погода', '2')
  P:start(true)
  same(P:window(), '# Оновлено 2 скрипти|Погода|Оновлювач Axygen|Закрити', 'оновлено й себе')
  same(next(P.storage), nil, 'після себе нічого не лишено')
  same(P.scripts[OWN].manifest.version, '2099.01.01', 'власна версія нова')
  local windows = P.windows
  P:start(false)
  same(P.windows, windows, 'удруге результату не каже')

  P = phone()
  P.github['update-axygen.lua'] = newer_own
  P:add(code('axygen.weather', 'Погода', '1'))
  P.github['weather.lua'] = 500
  P:start(true)
  same(P:window(), '# Не оновлено|Погода — GitHub відповів помилкою 500|# Оновлено 1 скрипт|Оновлювач Axygen|Закрити',
    'вікно відкриває нова версія')

  P = phone({ broken_store = OWN })
  P.github['update-axygen.lua'] = newer_own
  P:start(true)
  same(P:window(), '# Не оновлено|Оновлювач Axygen — не вдалося встановити, лишилася стара версія|Закрити', 'себе не замінив')
  same(next(P.storage), nil, 'після невдачі нічого не лишено')
end

-- Версія 2026.12.26 залишає ще й in_window. Нова однаково відкриває вікно.
do
  local P = phone({ storage = { result = { lines = { { text = 'Оновлено 1 скрипт', items = { 'Погода' } } }, in_window = false } } })
  P:start(false)
  same(P:window(), '# Оновлено 1 скрипт|Погода|Закрити', 'запис від попередньої версії')
end

-- Дозвіл java вимкнено; внутрішня частина SandFly зникла.
do
  local P = phone({ java = false })
  P:start(true)
  same(P:window(), 'Увімкніть дозвіл запускати код Java на сторінці скрипту Оновлювач Axygen|Закрити', 'немає java')
  P = phone({ no_updater = true })
  P:start(true)
  check(P:window():find('Не вдалося оновити скрипти. Причина в журналі', 1, true), 'SandFly змінилася')
  check(P.log[1]:find('ClassNotFound', 1, true), 'причина в журналі')
end

-- Повторна команда під час роботи не починає другої перевірки. Довга робота нагадує про себе.
do
  local P = phone({ press_again = true })
  P:add(code('axygen.weather', 'Погода', '1'))
  P.github['weather.lua'] = code('axygen.weather', 'Погода', '2')
  P:start(true)
  same(P:speech(), START .. '|Ще перевіряю', 'повторна команда')
  same(P:window(), '# Оновлено 1 скрипт|Погода|Закрити', 'результат після повторної команди')
  same(#P.fetched, 2, 'друга перевірка не почалася')
  P = phone({ slow = 20000 })
  P:add(code('axygen.weather', 'Погода', '1'))
  P:start(true)
  same(P:speech(), START .. '|Ще перевіряю', 'нагадування')
end

check(own_version:match('^%d%d%d%d%.%d%d%.%d%d'), 'версія у вигляді дати')
print(('Перевірок: %d, збоїв %d'):format(good + bad, bad))
os.exit(bad == 0 and 0 or 1)
