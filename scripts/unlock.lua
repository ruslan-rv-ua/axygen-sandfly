-- Розблокування: вводить збережений PIN-код на екрані блокування за одним жестом.
-- Copyright (C) 2026 Ruslan Iskov
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

local manifest = {
  id = 'axygen.unlock',
  name = 'Розблокування',
  version = '2026.12.26',
  author = 'Ruslan Iskov',
  description = 'Вводить збережений PIN-код на екрані блокування за одним жестом. PIN-код зберігає зашифрованим. Пароля й графічного ключа не вводить.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/unlock.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- screen: знайти кнопки панелі PIN-коду.
  -- actions: натиснути їх і провести пальцем угору.
  -- speech: говорити й заглушати SandFly під час уведення.
  -- dialogs: вікно, у якому змінюють PIN-код.
  -- java: дізнатися, чи телефон заблоковано, і зашифрувати PIN-код. У sf цього немає.
  permissions = { 'screen', 'actions', 'speech', 'dialogs', 'java' },
  settings = {
    {
      key = 'sound',
      type = 'list',
      title = 'Під час уведення PIN-коду',
      default = 'start',
      options = {
        { value = 'start', label = 'Один сигнал на початку' },
        { value = 'mute', label = 'Заглушати SandFly' },
        { value = 'speak', label = 'Не заглушати SandFly' },
        { value = 'beep', label = 'Сигнал на кожну цифру' },
      },
    },
    {
      key = 'pause',
      type = 'list',
      title = 'Пауза між цифрами',
      default = 'short',
      options = {
        { value = 'short', label = 'Коротка' },
        { value = 'medium', label = 'Середня' },
        { value = 'long', label = 'Довга' },
      },
    },
  },
  commands = {
    { id = 'unlock', title = 'Розблокувати телефон' },
    { id = 'change', title = 'Змінити PIN-код' },
  },
}

-- Екран блокування завжди належить цій системній програмі. Іншим програмам Android не дає взяти
-- таку назву, тож підробленій панелі PIN-код не дістанеться.
local SYSTEM_UI = 'com.android.systemui'

-- У назві має бути api_key: лише такі дані SandFly не записує у файл експорту налаштувань.
local PIN_KEY = 'pin_api_key'
local FAILURES_KEY = 'failures'
local KEY_ALIAS = 'axygen.unlock'

local MIN_DIGITS, MAX_DIGITS = 4, 16
local MAX_FAILURES = 2

-- Тривалості в мілісекундах.
local PAUSES = { short = 100, medium = 250, long = 500 }
local CHECK_MS = 100 -- між перевірками екрана
local COVERED_MS = 1000 -- скільки чекати, доки з екрана зникне чуже вікно
local SWIPE_MS = 200
local PAD_MS = 1500 -- скільки чекати на панель PIN-коду
local ENABLE_MS = 1000 -- скільки чекати, доки поле PIN-коду стане доступним
local RESULT_MS = 3000 -- скільки чекати, доки телефон перевірить PIN-код
local MUTE_MS = 10000 -- більше SandFly не дозволяє
local BEEP_HZ, BEEP_MS = 880, 40
local START_MS = 100 -- сигнал на початку один, тож довший, щоб його не пропустити

-- Ідентифікатори, за якими видно, що просить телефон. Так вони звуться в самому Android.
local IDS = '^(key_?[0-9]|delete_button)$|sim_?(pin|puk|perso)|pukEntry|lockPattern|passwordEntry|pinEntry'
local ENTER_ID = '^key_?enter$'

-- Підписи на випадок, коли ідентифікаторів немає. На кнопці цифри бувають ще й літери: «2 ABC».
-- Певніші йдуть першими: «5G» буває позначкою мережі, а «3 нові» — сповіщенням.
local DIGIT_LABELS = {
  '^[0-9]$',
  '^[0-9][\\s,.]*((?-i:\\p{Lu}{3,5})|\\+)$',
  '^[0-9][\\s,.]*[\\p{L}+]{1,5}$',
}
local ENTER_LABEL = '^(enter|ok|ок|ввести|ввід|введення|готово|підтвердити|done|confirm)$'
local DELETE_LABEL = '^(delete|backspace|видалити|стерти)$'

-- Чому PIN-код не введено. Ключі — те, що повертає look().
local REASONS = {
  covered = 'Екран блокування закриває інша програма, наприклад дзвінок',
  closed = 'Панель PIN-коду не відкрилася. Відкрийте її самі й повторіть жест',
  password = 'Телефон просить пароль, а скрипт уводить лише PIN-код',
  pattern = 'Телефон просить графічний ключ, а скрипт уводить лише PIN-код',
  sim = 'Телефон просить код SIM-картки. Введіть його самі',
}

---------------------------------------------------------------------------------------------------
-- Допоміжне

local function trim(text)
  return tostring(text or ''):match('^%s*(.-)%s*$')
end

local function try(what, fn)
  local ok, result = pcall(fn)
  if not ok then
    sf.log.warn(what .. ': ' .. tostring(result))
  end
  return ok, result
end

-- Повторює перевірку, доки вона не вдасться або не мине час.
local function wait_until(ms, check)
  local started = sf.clock()
  while not check() do
    if sf.clock() - started >= ms then
      return false
    end
    sf.sleep(CHECK_MS)
  end
  return true
end

---------------------------------------------------------------------------------------------------
-- Android

-- Служба SandFly потрібна як контекст Android. Під цією назвою її запускає сам Android, і вона
-- однакова у 0.8.0 та новіших версіях.
local function system_service(name)
  return java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance():getSystemService(name)
end

local function get_keyguard()
  local ok, keyguard = try('keyguard', function()
    return system_service('keyguard')
  end)
  return ok and keyguard or nil
end

local function is_open(keyguard)
  return not keyguard:isKeyguardLocked()
end

-- Чи чекає якась SIM-картка на свій PIN-код або PUK-код.
local function is_sim_waiting()
  local waiting = false
  try('SIM state', function()
    local telephony = system_service('phone')
    for slot = 0, 1 do
      local state = telephony:getSimState(slot)
      waiting = waiting or state == 2 or state == 3 -- PIN_REQUIRED, PUK_REQUIRED
    end
  end)
  return waiting
end

---------------------------------------------------------------------------------------------------
-- Збережений PIN-код

-- Ключ шифрування створює й тримає сам Android. Прочитати ключ не можна, скопіювати на інший
-- телефон теж, тому без цього телефона збережене ні на що не придатне.

local function key_store()
  local store = java.import('java.security.KeyStore'):getInstance('AndroidKeyStore')
  store:load(nil)
  return store
end

local function create_key()
  local String = java.import('java.lang.String')
  local function list_of(text)
    local list = java.array(String, 1)
    list[1] = text
    return list
  end
  local builder = java.new(java.import('android.security.keystore.KeyGenParameterSpec$Builder'), KEY_ALIAS, 3) -- ENCRYPT і DECRYPT
  builder:setBlockModes(list_of('GCM'))
  builder:setEncryptionPaddings(list_of('NoPadding'))
  builder:setKeySize(256)
  local generator = java.import('javax.crypto.KeyGenerator'):getInstance('AES', 'AndroidKeyStore')
  generator:init(builder:build())
  return generator:generateKey()
end

local function encrypt(pin)
  local Base64 = java.import('android.util.Base64')
  local cipher = java.import('javax.crypto.Cipher'):getInstance('AES/GCM/NoPadding')
  cipher:init(1, create_key()) -- ENCRYPT_MODE
  local data = cipher:doFinal(java.new(java.import('java.lang.String'), pin):getBytes())
  return {
    iv = Base64:encodeToString(cipher:getIV(), 2), -- NO_WRAP
    data = Base64:encodeToString(data, 2),
  }
end

local function decrypt(saved)
  local Base64 = java.import('android.util.Base64')
  local key = key_store():getKey(KEY_ALIAS, nil)
  if not key then
    error('no key')
  end
  local spec = java.new(java.import('javax.crypto.spec.GCMParameterSpec'), 128, Base64:decode(saved.iv, 2))
  local cipher = java.import('javax.crypto.Cipher'):getInstance('AES/GCM/NoPadding')
  cipher:init(2, key, spec) -- DECRYPT_MODE
  return java.new(java.import('java.lang.String'), cipher:doFinal(Base64:decode(saved.data, 2))):toString()
end

local function store_pin(pin)
  local saved = encrypt(pin)
  if decrypt(saved) ~= pin then
    error('the saved PIN does not read back')
  end
  sf.storage.set(PIN_KEY, saved)
  sf.storage.remove(FAILURES_KEY)
end

local function forget_pin()
  sf.storage.remove(PIN_KEY)
  sf.storage.remove(FAILURES_KEY)
  try('delete key', function() key_store():deleteEntry(KEY_ALIAS) end)
end

local function has_failed_too_often()
  return (sf.storage.get(FAILURES_KEY) or 0) >= MAX_FAILURES
end

-- Повертає PIN-код, або nil і пояснення.
local function load_pin()
  local saved = sf.storage.get(PIN_KEY)
  if type(saved) ~= 'table' then
    return nil, 'PIN-код ще не збережено. Розблокуйте телефон і виконайте команду «Змінити PIN-код»'
  end
  if has_failed_too_often() then
    return nil, 'Збережений PIN-код двічі не підійшов. Розблокуйте телефон і збережіть PIN-код ще раз'
  end
  local ok, pin = try('decrypt', function() return decrypt(saved) end)
  if not ok or not tostring(pin):match('^%d+$') then
    return nil, 'Не вдалося прочитати збережений PIN-код. Розблокуйте телефон і збережіть PIN-код ще раз'
  end
  return pin
end

---------------------------------------------------------------------------------------------------
-- Екран блокування

-- Вікна екрана блокування. Порожній список означає, що його закриває інша програма, наприклад
-- дзвінок: тоді нічого не можна ні натискати, ні проводити.
local function lock_roots()
  local front = sf.screen.root()
  if front then
    return front.packageName == SYSTEM_UI and { front } or {}
  end
  local roots = {}
  for _, window in ipairs(sf.screen.windows()) do
    if window.root and window.root.packageName == SYSTEM_UI then
      roots[#roots + 1] = window.root
    end
  end
  return roots
end

-- Те, що справді натискається: іноді підпис лежить усередині кнопки.
local function button_of(item)
  for _ = 1, 4 do
    if not item or item.clickable then
      return item
    end
    item = item:parent()
  end
  return nil
end

-- Панель PIN-коду — це десять різних кнопок. Якщо знайдено менше, це щось інше.
local function is_complete(digits)
  local places = {}
  for digit = 0, 9 do
    local item = digits[tostring(digit)]
    if not item then
      return false
    end
    local b = item.bounds
    local place = table.concat({ b.left, b.top, b.right, b.bottom }, ' ')
    if places[place] then
      return false
    end
    places[place] = true
  end
  return true
end

local function read_by_id(root)
  local seen = { digits = {} }
  for _, item in ipairs(root:findAll({ matches = IDS, field = 'id', visible = true }, 60)) do
    local id = item.id:match('[^/]*$'):lower()
    local digit = id:match('^key_?(%d)$')
    if digit then
      seen.digits[digit] = seen.digits[digit] or button_of(item)
    elseif id == 'delete_button' then
      seen.delete = button_of(item)
    elseif id:find('sim', 1, true) or id:find('puk', 1, true) then
      seen.sim = true
    elseif id:find('pattern', 1, true) then
      seen.pattern = true
    else
      seen.entry = item
      seen.password = id:find('password', 1, true) ~= nil
    end
  end
  return seen
end

local function read_digits_by_label(root)
  local digits = {}
  for _, label in ipairs(DIGIT_LABELS) do
    for _, item in ipairs(root:findAll({ matches = label, visible = true }, 60)) do
      local digit = trim(item.text):match('^%d') or trim(item.contentDescription):match('^%d')
      if digit then
        digits[digit] = digits[digit] or button_of(item)
      end
    end
    if is_complete(digits) then
      break
    end
  end
  return digits
end

-- Що зараз на екрані. kind: 'pad' — панель PIN-коду, 'closed' — телефон ще нічого не просить,
-- решту значень пояснено в REASONS.
local function look()
  local roots = lock_roots()
  if #roots == 0 then
    return { kind = 'covered' }
  end
  for _, root in ipairs(roots) do
    local seen = read_by_id(root)
    if seen.sim then
      return { kind = 'sim' }
    end
    if not is_complete(seen.digits) then
      seen.digits = read_digits_by_label(root)
    end
    -- Спершу цифри: поле на панелі PIN-коду буває схоже на поле пароля.
    if is_complete(seen.digits) then
      seen.kind, seen.root = 'pad', root
      return seen
    elseif seen.pattern then
      return { kind = 'pattern' }
    elseif seen.password then
      return { kind = 'password' }
    end
  end
  return { kind = 'closed' }
end

-- Проводить пальцем угору й чекає, що з'явиться. kind = 'open', якщо телефон відкрився без
-- PIN-коду.
local function swipe_and_look(keyguard)
  local screen
  for _ = 1, 2 do
    local display = sf.device.info().screen
    local x = math.floor(display.width / 2)
    sf.touch.swipe(x, math.floor(display.height * 0.8), x, math.floor(display.height * 0.3), SWIPE_MS)
    wait_until(PAD_MS, function()
      screen = is_open(keyguard) and { kind = 'open' } or look()
      return screen.kind ~= 'closed' and screen.kind ~= 'covered'
    end)
    -- Перше проведення могло лише закрити панель сповіщень. Тоді пробуємо ще раз.
    if screen.kind ~= 'closed' then
      return screen
    end
  end

  for _, root in ipairs(lock_roots()) do
    if root:find({ password = true, editable = true, visible = true }) then
      return { kind = 'password' }
    end
    -- Допоможе додати підтримку цього телефона. Тексту сповіщень у журналі не буде.
    local names = {}
    for _, item in ipairs(root:findAll({ clickable = true, visible = true }, 40)) do
      names[#names + 1] = item.id or item.className or '?'
    end
    sf.log.warn('PIN pad not found, buttons: ' .. table.concat(names, ', '))
  end
  return screen
end

---------------------------------------------------------------------------------------------------
-- Уведення

-- Заглушає SandFly, як вибрано в налаштуваннях. Повертає функцію, яка вмикає його знову.
local function hush(mode)
  if mode == 'speak' then
    return function() end
  end
  -- Разом зі звуками SandFly зникли б і сигнали скрипту, тому для них заглушаємо лише мовлення.
  local ok, mute = try('mute', function()
    return sf.feedback.mute({ speech = true, sounds = mode ~= 'beep' }, MUTE_MS)
  end)
  return function()
    if ok then
      mute.release()
    end
  end
end

local function press(item)
  return item ~= nil and item:click() == true
end

-- У полі могли лишитися цифри, введені раніше.
local function clear(pad)
  local button = pad.delete or button_of(pad.root:find({ matches = DELETE_LABEL, visible = true }))
  if not button then
    return
  end
  if not (button.longClickable and button:longClick()) then
    for _ = 1, MAX_DIGITS do
      press(button)
    end
  end
end

local function type_digits(pad, pin, mode, pause)
  for i = 1, #pin do
    local digit = pin:sub(i, i)
    if i > 1 then
      sf.sleep(pause)
    end
    if not press(pad.digits[digit]) then
      -- Панель могла перемалюватися: шукаємо кнопки ще раз.
      local again = look()
      if again.kind ~= 'pad' or not press(again.digits[digit]) then
        return false
      end
      pad.digits = again.digits
    end
    if mode == 'beep' then
      sf.playTone(BEEP_HZ, BEEP_MS)
    end
  end
  return true
end

local function find_enter(root)
  return button_of(root:find({ matches = ENTER_ID, field = 'id', visible = true })
    or root:find({ matches = ENTER_LABEL, visible = true }))
end

-- Уводить PIN-код і чекає на відповідь телефона. Повертає те, що треба сказати, або nil.
local function enter_pin(keyguard, pad, pin)
  local mode = sf.settings.get('sound')
  local pause = PAUSES[sf.settings.get('pause')] or PAUSES.short

  local release = hush(mode)
  local ok, typed = try('type', function()
    clear(pad)
    return type_digits(pad, pin, mode, pause)
  end)
  sf.sleep(PAUSES.short) -- щоб SandFly не встиг озвучити останню цифру
  -- Телефон, який перевіряє PIN-код сам, міг уже відкритися, а заглушений SandFly — про це
  -- промовчати. Тоді скажемо замість нього.
  local unheard = mode ~= 'speak' and is_open(keyguard)
  -- Вмикаємо мовлення до підтвердження, щоб було чути «Пристрій розблоковано».
  release()

  local enter
  if not is_open(keyguard) then
    if not (ok and typed) then
      try('clear', function() clear(pad) end)
      return 'Не вдалося натиснути цифри, PIN-код не введено'
    end
    try('confirm', function()
      enter = find_enter(pad.root)
      press(enter)
    end)
  end

  if wait_until(RESULT_MS, function() return is_open(keyguard) end) then
    sf.storage.remove(FAILURES_KEY)
    return unheard and 'Пристрій розблоковано' or nil
  end

  sf.storage.set(FAILURES_KEY, (sf.storage.get(FAILURES_KEY) or 0) + 1)
  if has_failed_too_often() then
    return 'PIN-код знову не підійшов. Скрипт не вводитиме його, доки ви не збережете PIN-код ще раз'
  elseif not enter then
    return 'PIN-код не підійшов, або скрипт не знайшов кнопки підтвердження'
  end
  return 'PIN-код не підійшов'
end

-- Повертає те, що треба сказати, або nil: про вдале розблокування каже сам SandFly.
local function unlock()
  local keyguard = get_keyguard()
  if not keyguard then
    return 'Розблокування не підтримує цієї версії SandFly'
  end
  if is_open(keyguard) then
    return 'Телефон уже розблоковано'
  end

  -- Іноді PIN-код не потрібен, наприклад удома з функцією Extend Unlock. Тоді досить провести
  -- пальцем, навіть якщо PIN-коду не збережено.
  local pin, problem = load_pin()
  if not pin and keyguard:isDeviceLocked() then
    return problem
  end

  -- Панель PIN-коду відкривається не одразу, тому сигнал каже, що жест спрацював.
  if sf.settings.get('sound') == 'start' then
    sf.playTone(BEEP_HZ, START_MS)
  end

  -- Чуже вікно буває й на мить, наприклад меню, яке саме закривається.
  local screen
  wait_until(COVERED_MS, function()
    screen = look()
    return screen.kind ~= 'covered'
  end)
  if screen.kind == 'closed' then
    if sf.device.info().sdk < 30 then
      return 'На цьому телефоні скрипт не може відкрити панель PIN-коду. Відкрийте її самі й повторіть жест'
    end
    screen = swipe_and_look(keyguard)
  end
  if screen.kind == 'open' then
    return nil
  elseif screen.kind ~= 'pad' then
    return REASONS[screen.kind]
  elseif not pin then
    return problem
  end

  -- Панель SIM-картки така сама на вигляд, а після трьох помилок картка блокується. Тому, якщо
  -- картка чекає на PIN-код і на екрані згадано SIM, нічого не вводимо.
  if is_sim_waiting() and screen.root:find({ contains = 'SIM', visible = true }) then
    return REASONS.sim
  end

  -- Після кількох помилок телефон на певний час вимикає поле.
  local ready = wait_until(ENABLE_MS, function()
    if screen.entry and not screen.entry.enabled then
      screen = look()
    end
    return screen.kind == 'pad' and not (screen.entry and not screen.entry.enabled)
  end)
  if not ready then
    return 'Телефон тимчасово не приймає PIN-код. Спробуйте пізніше'
  end

  return enter_pin(keyguard, screen, pin)
end

---------------------------------------------------------------------------------------------------
-- Команди

local FAILED = 'Помилка скрипту. Причину записано в його журнал'

local busy = false

-- Виконує дію й каже те, що вона повернула.
local function run(action)
  if busy then
    return
  end
  busy = true
  local ok, text = pcall(action)
  busy = false
  if not ok then
    sf.log.error(tostring(text))
    text = FAILED
  end
  if text then
    sf.message(text)
  end
end

sf.onCommand('unlock', function()
  run(unlock)
end)

-- Збереженого PIN-коду це вікно не показує: телефон може бути в чужих руках.
local function open_window()
  local keyguard = get_keyguard()
  if not keyguard then
    return 'Розблокування не підтримує цієї версії SandFly'
  end
  if not is_open(keyguard) then
    return 'Спочатку розблокуйте телефон'
  end

  local saved = sf.storage.get(PIN_KEY) ~= nil
  local state = 'PIN-код ще не збережено'
  if saved and has_failed_too_often() then
    state = 'Збережений PIN-код двічі не підійшов. Уведіть його ще раз'
  elseif saved then
    state = 'PIN-код збережено. Щоб змінити його, уведіть новий'
  end

  -- Приховане поле не може стати видимим, тому полів два, а видно завжди одне.
  local field = 'hidden'

  -- Після закриття вікна SandFly читає екран, що був під ним. Даємо йому почати.
  local function close_and_say(form, text)
    form:close()
    sf.sleep(300)
    return text
  end

  sf.ui.dialog({
    title = 'PIN-код',
    items = {
      { type = 'label', label = state },
      { type = 'edit', id = 'hidden', label = 'Новий PIN-код', password = true },
      { type = 'edit', id = 'shown', label = 'Новий PIN-код', number = true, visible = false },
      {
        type = 'switch',
        id = 'show',
        label = 'Показувати цифри',
        value = false,
        onChange = function(show, form)
          local typed = form:get(field) or ''
          form:set(field, { visible = false, value = '' })
          field = show and 'shown' or 'hidden'
          form:set(field, { visible = true, value = typed })
        end,
      },
      {
        type = 'button',
        label = 'Зберегти',
        onClick = function(form)
          run(function()
            local pin = trim(form:get(field))
            if pin == '' then
              return 'Уведіть PIN-код'
            elseif not pin:match('^%d+$') then
              return 'PIN-код має складатися лише з цифр'
            elseif #pin < MIN_DIGITS then
              return 'У PIN-коді має бути щонайменше 4 цифри'
            elseif #pin > MAX_DIGITS then
              return 'У PIN-коді має бути щонайбільше 16 цифр'
            end
            if not try('save', function() store_pin(pin) end) then
              return 'Телефон не зміг зашифрувати PIN-код, тому його не збережено'
            end
            return close_and_say(form, 'PIN-код збережено')
          end)
        end,
      },
      {
        type = 'button',
        label = 'Видалити збережений PIN-код',
        visible = saved,
        onClick = function(form)
          run(function()
            if not sf.ui.confirm('Без нього скрипт не зможе розблоковувати телефон.', {
              title = 'Видалити PIN-код?', ok = 'Видалити', cancel = 'Скасувати',
            }) then
              return nil
            end
            forget_pin()
            return close_and_say(form, 'PIN-код видалено')
          end)
        end,
      },
      { type = 'button', label = 'Скасувати', close = true },
    },
  })
  return nil
end

sf.onCommand('change', function()
  run(open_window)
end)
