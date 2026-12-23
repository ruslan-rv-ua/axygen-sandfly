-- Диктант: голосове введення тексту зі словами-знаками.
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
  id = 'axygen.dictation',
  name = 'Диктант',
  version = '2026.12.23.1',
  author = 'Ruslan Iskov',
  description = 'Голосове введення тексту зі словами-знаками: крапка, кома, абзац тощо. «Диктант» на початку фрази стирає старий текст, «видали останнє» стирає останнє слово.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/dictation.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- screen: знайти поле й прочитати його текст. actions: змінити текст поля.
  -- speech: sf.speak. java: розпізнавання мовлення Android, якого немає в sf.
  permissions = { 'screen', 'actions', 'speech', 'java' },
  settings = {
    {
      key = 'language',
      type = 'text',
      title = 'Мова розпізнавання',
      summary = 'Код мови, наприклад uk-UA. Порожнє поле: мова розпізнавача.',
      default = 'uk-UA',
    },
    { key = 'vibrate', type = 'switch', title = 'Вібрувати на початку', default = true },
  },
  commands = {
    { id = 'dictate', title = 'Диктувати' },
  },
}

-- Голосові команди, малими літерами.
local CLEAR_PHRASE = 'диктант'
local DELETE_LAST_PHRASE = 'видали останнє'
local CAPITALIZE_PHRASE = 'з великої'

-- Слова-знаки. left / right: знак пишеться без пробілу ліворуч / праворуч.
local MARKS = {
  ['крапка'] = { text = '.', left = true },
  ['кома'] = { text = ',', left = true },
  ['двокрапка'] = { text = ':', left = true },
  ['три крапки'] = { text = '...', left = true },
  ['знак питання'] = { text = '?', left = true },
  ['знак оклику'] = { text = '!', left = true },
  ['ліва дужка'] = { text = '(', right = true },
  ['права дужка'] = { text = ')', left = true },
  ['тире'] = { text = '—' },
  ['дефіс'] = { text = '-', left = true, right = true },
  ['абзац'] = { text = '\n', left = true, right = true },
}

local MAX_LISTEN_MS = 60000
local STOP_WAIT_MS = 5000
local POLL_MS = 50

---------------------------------------------------------------------------------------------------
-- Текст

-- string.upper і string.lower змінюють лише латиницю, тому кирилиця тут окремо.
local function upper_char(char)
  local cp = utf8.codepoint(char)
  if cp >= 0x430 and cp <= 0x44F then
    return utf8.char(cp - 32)
  elseif cp >= 0x450 and cp <= 0x45F then
    return utf8.char(cp - 80)
  elseif cp == 0x491 then
    return utf8.char(0x490)
  end
  return char:upper()
end

local function lower(text)
  return (text:gsub(utf8.charpattern, function(char)
    local cp = utf8.codepoint(char)
    if cp >= 0x410 and cp <= 0x42F then
      return utf8.char(cp + 32)
    elseif cp >= 0x400 and cp <= 0x40F then
      return utf8.char(cp + 80)
    elseif cp == 0x490 then
      return utf8.char(0x491)
    end
    return char:lower()
  end))
end

local function capitalize_first(text)
  return (text:gsub('^' .. utf8.charpattern, upper_char))
end

local function trim(text)
  return text:match('^%s*(.-)%s*$')
end

-- Слово для порівняння з командами: малі літери, без розділових знаків у кінці.
local function plain(word)
  return (lower(word):gsub('[.,?!:;]+$', ''))
end

local function split(text)
  local words = {}
  for word in text:gmatch('%S+') do
    words[#words + 1] = word
  end
  return words
end

-- Чи збігаються слова з номера index із фразою.
local function matches(words, index, phrase)
  local wanted = split(phrase)
  for i, word in ipairs(wanted) do
    local said = words[index + i - 1]
    if not said or plain(said) ~= word then
      return 0
    end
  end
  return #wanted
end

local function mark_at(words, index)
  for phrase, mark in pairs(MARKS) do
    local count = matches(words, index, phrase)
    if count > 0 then
      return mark, count
    end
  end
end

-- Дописує розпізнані слова до тексту. Слова-знаки замінюються лише як окремі слова.
local function append(text, words, first)
  -- Пробіли в кінці старого тексту зайві, а нові рядки лишаються.
  local result = text:gsub('[ \t]+$', '')
  local glue = result == '' or result:find('[\n(]$') ~= nil
  local capital = false
  local i = first
  while i <= #words do
    local mark, count = mark_at(words, i)
    local capital_count = matches(words, i, CAPITALIZE_PHRASE)
    if mark then
      if not glue and not mark.left then
        result = result .. ' '
      end
      result = result .. mark.text
      glue = mark.right == true
      i = i + count
    elseif capital_count > 0 and words[i + capital_count] then
      capital = true
      i = i + capital_count
    else
      local word = words[i]
      if capital then
        word = capitalize_first(word)
        capital = false
      end
      result = result .. (glue and '' or ' ') .. word
      glue = false
      i = i + 1
    end
  end
  return result
end

local NOT_LETTERS = {}
for _, cp in utf8.codes(' \t\n()[]{}"\'«»„“”—–-,:;…') do
  NOT_LETTERS[utf8.char(cp)] = true
end

-- Робить великою першу літеру кожного речення, яке закінчилося після перших old_length байтів.
local function capitalize_sentences(text, old_length)
  local chars = {}
  for char in text:gmatch(utf8.charpattern) do
    chars[#chars + 1] = char
  end
  local start = nil
  local bytes = 0
  for i, char in ipairs(chars) do
    bytes = bytes + #char
    local after = chars[i + 1]
    local ends = (char == '.' or char == '?' or char == '!')
      -- Крапка всередині «3.5» чи «example.com» не закінчує речення.
      and (after == nil or after:find('^[%s.?!)]') ~= nil)
    if ends then
      if start and bytes > old_length then
        chars[start] = upper_char(chars[start])
      end
      start = nil
    elseif not start and not NOT_LETTERS[char] and not char:find('^[.?!]') then
      start = i
    end
  end
  return table.concat(chars)
end

-- Повертає новий текст поля і те, що треба сказати.
local function apply(old, said)
  local words = split(said)

  if matches(words, 1, DELETE_LAST_PHRASE) == #words then
    local stripped = old:gsub('%s+$', '')
    if stripped == '' then
      return old, 'Нічого видаляти'
    end
    local new = stripped:gsub('%S+$', ''):gsub('%s+$', '')
    return new, new == '' and 'Поле порожнє' or new
  end

  local first = 1
  if matches(words, 1, CLEAR_PHRASE) > 0 then
    old = ''
    first = 2
    if #words == 1 then
      return '', 'Поле порожнє'
    end
  end

  local new = capitalize_sentences(append(old, words, first), #old)
  return new, new
end

---------------------------------------------------------------------------------------------------
-- Розпізнавання мовлення Android

local ERRORS = {
  [1] = 'Немає відповіді від мережі',
  [2] = 'Помилка мережі',
  [6] = 'Нічого не почуто',
  [7] = 'Нічого не розпізнано',
  [8] = 'Розпізнавач зайнятий',
  [9] = 'Дозвольте SandFly доступ до мікрофона',
  [12] = 'Розпізнавач не підтримує цю мову',
  [13] = 'Мову розпізнавання не завантажено',
}

local session = nil -- поточний сеанс; повторна команда зупиняє запис

-- Служба SandFly потрібна як контекст Android. Під цією назвою її запускає сам Android, і вона
-- однакова у 0.8.0 та новіших версіях. Клас SandFlyService не підходить: у 0.8.0 його ще немає.
local function get_service()
  local ok, service = pcall(function()
    return java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
  end)
  if ok and service then
    return service
  end
  sf.log.error('SandFly service: ' .. tostring(service))
  return nil
end

-- Чекає на розпізнаний текст. Повертає текст, або nil і повідомлення про помилку.
local function listen()
  local service = get_service()
  if not service then
    return nil, 'Диктант не підтримує цієї версії SandFly'
  end
  local SpeechRecognizer = java.import('android.speech.SpeechRecognizer')
  local Intent = java.import('android.content.Intent')
  local Handler = java.import('android.os.Handler')
  local Looper = java.import('android.os.Looper')
  local handler = java.new(Handler, Looper:getMainLooper())
  local language = trim(sf.settings.get('language') or '')

  local state = { done = false }
  local recognizer = nil

  local function finish(text, message)
    if not state.done then
      state.text, state.message, state.done = text, message, true
    end
  end

  -- SpeechRecognizer працює лише в головному потоці. Помилка там зупинила б SandFly, тому pcall.
  local function on_main(fn)
    handler:post(java.proxy('java.lang.Runnable', {
      run = function()
        local ok, err = pcall(fn)
        if not ok then
          state.failure = tostring(err)
          finish(nil, 'Помилка розпізнавання')
        end
      end,
    }))
  end

  local function nothing() end
  local listener = java.proxy('android.speech.RecognitionListener', {
    onReadyForSpeech = nothing,
    onBeginningOfSpeech = nothing,
    onRmsChanged = nothing,
    onBufferReceived = nothing,
    onEndOfSpeech = nothing,
    onPartialResults = nothing,
    onEvent = nothing,
    onSegmentResults = nothing,
    onEndOfSegmentedSession = nothing,
    onLanguageDetection = nothing,
    onResults = function(_, results)
      local ok, text = pcall(function()
        local list = results:getStringArrayList('results_recognition')
        return list and list:size() > 0 and trim(tostring(list:get(0))) or ''
      end)
      if ok and text ~= '' then
        finish(text)
      else
        finish(nil, ok and ERRORS[7] or 'Помилка розпізнавання')
      end
    end,
    onError = function(_, code)
      local number = math.tointeger(tonumber(tostring(code)))
      state.failure = 'SpeechRecognizer error ' .. tostring(code)
      finish(nil, ERRORS[number] or 'Помилка розпізнавання')
    end,
  })

  on_main(function()
    if not SpeechRecognizer:isRecognitionAvailable(service) then
      finish(nil, 'На телефоні немає розпізнавання мовлення')
      return
    end
    recognizer = SpeechRecognizer:createSpeechRecognizer(service)
    recognizer:setRecognitionListener(listener)
    local intent = java.new(Intent, 'android.speech.action.RECOGNIZE_SPEECH')
    intent:putExtra('android.speech.extra.LANGUAGE_MODEL', 'free_form')
    intent:putExtra('calling_package', service:getPackageName())
    if language ~= '' then
      intent:putExtra('android.speech.extra.LANGUAGE', language)
    end
    recognizer:startListening(intent)
  end)

  local deadline = sf.clock() + MAX_LISTEN_MS
  local stopped = false
  while not state.done and sf.clock() < deadline do
    if session.stop and not stopped then
      stopped = true
      deadline = sf.clock() + STOP_WAIT_MS
      on_main(function()
        if recognizer then
          recognizer:stopListening()
        end
      end)
    end
    sf.sleep(POLL_MS)
  end
  finish(nil, ERRORS[7])

  on_main(function()
    if recognizer then
      recognizer:destroy()
      recognizer = nil
    end
  end)
  if state.failure then
    sf.log.warn(state.failure)
  end
  return state.text, state.message
end

---------------------------------------------------------------------------------------------------
-- Команда

local function say(text)
  sf.speak(text, { interrupt = true })
end

local function text_of(field)
  -- Деякі програми віддають підказку порожнього поля як його текст.
  if not field.text or field.text == field.hint then
    return ''
  end
  return field.text
end

-- Довжина в одиницях UTF-16, якими Android рахує позицію курсора.
local function utf16_length(text)
  local length = 0
  for _, cp in utf8.codes(text) do
    length = length + (cp > 0xFFFF and 2 or 1)
  end
  return length
end

local function dictate(field)
  local said, message = listen()
  if not said then
    say(message)
    return
  end

  local current = field:refresh()
  if not current then
    say('Поле зникло. Розпізнано: ' .. said)
    return
  end

  local old = text_of(current)
  local new, answer = apply(old, said)
  if new ~= old then
    if not current:setText(new) then
      say('Не вдалося змінити текст. Розпізнано: ' .. said)
      return
    end
    current:setSelection(utf16_length(new))
    -- SandFly може сам озвучити зміну поля; наша відповідь її перериває.
    sf.sleep(200)
  end
  say(answer)
end

sf.onCommand('dictate', function(event)
  if session then
    session.stop = true
    return
  end

  local field = event.node
  if not (field and field.editable) then
    field = sf.screen.inputFocused()
  end
  if not (field and field.editable) then
    say('Не в редакторі')
    return
  end
  if field.password then
    say('У поле пароля диктувати не можна')
    return
  end

  session = {}
  sf.speech.stop()
  if sf.settings.get('vibrate') then
    sf.vibrate(333)
  end
  local ok, err = pcall(dictate, field)
  session = nil
  if not ok then
    sf.log.error(tostring(err))
    say('Помилка диктування')
  end
end)
