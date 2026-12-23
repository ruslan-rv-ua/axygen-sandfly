-- Диктофон: записує звук із мікрофона, може працювати без жодного слова.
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
  id = 'axygen.voice-recorder',
  name = 'Диктофон',
  version = '2026.12.23.1',
  author = 'Ruslan Iskov',
  description = 'Записує звук із мікрофона. Перший жест починає запис, другий зупиняє. Про початок, кінець і помилки повідомляє вібрацією або звуком, а за бажанням і голосом.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/voice-recorder.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди. Запис триває і без нього.
  onDemand = true,
  -- speech: говорити й показувати текст на брайлівському дисплеї.
  -- java: запис звуку й збереження файлу засобами Android, яких немає в sf.
  permissions = { 'speech', 'java' },
  settings = {
    {
      key = 'signal',
      type = 'list',
      title = 'Сигнали',
      default = 'vibration',
      options = {
        { value = 'vibration', label = 'Вібрація' },
        { value = 'sound', label = 'Звук' },
        { value = 'both', label = 'Вібрація і звук' },
      },
    },
    {
      key = 'speak',
      type = 'switch',
      title = 'Повідомляти голосом',
      summary = 'Коли вимкнено, є лише сигнали: один короткий — початок, два короткі — кінець, один довгий — помилка.',
      default = false,
    },
    {
      key = 'quality',
      type = 'list',
      title = 'Якість запису',
      default = 'medium',
      options = {
        { value = 'low', label = 'Економна, 64 кбіт/с' },
        { value = 'medium', label = 'Звичайна, 128 кбіт/с' },
        { value = 'high', label = 'Висока, 256 кбіт/с' },
      },
    },
    {
      key = 'share',
      type = 'switch',
      title = 'Поділитися після запису',
      summary = 'Відкриває меню Android «Поділитися», щойно запис зупинено.',
      default = false,
    },
  },
  commands = {
    { id = 'toggle', title = 'Почати або зупинити запис' },
    { id = 'status', title = 'Сказати стан запису' },
  },
}

local BIT_RATES = { low = 64000, medium = 128000, high = 256000 }
local SAMPLING_RATE = 44100
local FOLDER = 'Диктофон'

-- Коротший за це запис Android може не зберегти взагалі.
local SHORT_MS = 2000

-- Кожен сигнал — чергування «сигнал, пауза, сигнал», у мілісекундах. Ритм вібрації та звуку той самий.
local SIGNALS = {
  start = { pattern = { 120 }, tone = 880 },
  stop = { pattern = { 120, 150, 120 }, tone = 660 },
  failure = { pattern = { 900 }, tone = 220 },
}
local TONE_DELAY_MS = 300

---------------------------------------------------------------------------------------------------
-- Повідомлення

local function signal(name)
  local wanted = SIGNALS[name]
  local mode = sf.settings.get('signal')
  if mode ~= 'sound' then
    sf.vibrate(wanted.pattern)
  end
  for i, ms in ipairs(wanted.pattern) do
    if i % 2 == 1 and mode ~= 'vibration' then
      sf.playTone(wanted.tone, ms)
    end
    sf.sleep(ms)
  end
  if mode ~= 'vibration' then
    -- Звук виходить із динаміка трохи пізніше. Чекаємо, щоб він не потрапив у запис.
    sf.sleep(TONE_DELAY_MS)
  end
end

-- Сигнал, текст на брайлівському дисплеї і, якщо ввімкнено, голос.
local function report(name, text)
  signal(name)
  sf.braille.show(text)
  if sf.settings.get('speak') then
    -- Чекаємо, щоб слова на початку не потрапили в запис.
    sf.speak(text, { interrupt = true, wait = true })
  end
end

-- Останній підсумок лишається для команди «Сказати стан запису».
local function finish(name, text)
  sf.storage.set('last', text)
  report(name, text)
end

local function count(number, one, few, many)
  local tens, ones = number % 100, number % 10
  local word = many
  if tens < 11 or tens > 14 then
    if ones == 1 then
      word = one
    elseif ones >= 2 and ones <= 4 then
      word = few
    end
  end
  return number .. ' ' .. word
end

local function duration(ms)
  local seconds = ms // 1000
  local hours, minutes = seconds // 3600, seconds % 3600 // 60
  seconds = seconds % 60
  local parts = {}
  if hours > 0 then
    parts[#parts + 1] = count(hours, 'година', 'години', 'годин')
  end
  if minutes > 0 then
    parts[#parts + 1] = count(minutes, 'хвилина', 'хвилини', 'хвилин')
  end
  if seconds > 0 or #parts == 0 then
    parts[#parts + 1] = count(seconds, 'секунда', 'секунди', 'секунд')
  end
  return table.concat(parts, ' ')
end

---------------------------------------------------------------------------------------------------
-- Поточний запис

-- Скрипт вивантажується за 2 секунди після команди, і змінні Lua зникають. Тому об'єкти запису
-- лежать у System.getProperties(): вони живуть, доки працює SandFly, навіть із вимкненим екраном.
local KEY = 'axygen.voice-recorder.'

local function properties()
  return java.import('java.lang.System'):getProperties()
end

local function now()
  return java.import('android.os.SystemClock'):elapsedRealtime()
end

local function current()
  local kept = properties()
  local recorder = kept:get(KEY .. 'recorder')
  if not recorder then
    return nil
  end
  return {
    recorder = recorder,
    file = kept:get(KEY .. 'file'),
    uri = kept:get(KEY .. 'uri'),
    started = math.tointeger(tonumber(tostring(kept:get(KEY .. 'started')))) or now(),
  }
end

local function keep(recording)
  local kept = properties()
  kept:put(KEY .. 'file', recording.file)
  kept:put(KEY .. 'uri', recording.uri)
  kept:put(KEY .. 'started', tostring(recording.started))
  kept:put(KEY .. 'recorder', recording.recorder)
end

local function forget()
  local kept = properties()
  for _, name in ipairs({ 'recorder', 'file', 'uri', 'started' }) do
    kept:remove(KEY .. name)
  end
end

local function try(what, fn)
  local ok, result = pcall(fn)
  if not ok then
    sf.log.warn(what .. ': ' .. tostring(result))
  end
  return ok, result
end

---------------------------------------------------------------------------------------------------
-- Android

-- Служба SandFly потрібна як контекст Android. Під цією назвою її запускає сам Android, і вона
-- однакова у 0.8.0 та новіших версіях. Клас SandFlyService не підходить: у 0.8.0 його ще немає.
local function get_service()
  local ok, service = try('SandFly service', function()
    return java.import('com.google.android.marvin.talkback.TalkBackService'):getInstance()
  end)
  return ok and service or nil
end

local function sdk()
  return java.import('android.os.Build$VERSION').SDK_INT
end

-- Створює порожній файл у медіатеці. Для цього не потрібен доступ до всіх файлів.
local function create_file(service)
  local ContentValues = java.import('android.content.ContentValues')
  local Media = java.import('android.provider.MediaStore$Audio$Media')
  local MimeTypeMap = java.import('android.webkit.MimeTypeMap')

  -- Папка Recordings є лише від Android 12.
  local parent = sdk() >= 31 and 'Recordings' or 'Music'
  -- Тип беремо в самого телефона: якщо він не відповідає закінченню, Android допише ще одне.
  local mime = MimeTypeMap:getSingleton():getMimeTypeFromExtension('m4a') or 'audio/mp4'
  local values = java.new(ContentValues)
  values:put('_display_name', os.date('%Y-%m-%d_%H-%M-%S') .. '.m4a')
  values:put('mime_type', tostring(mime))
  values:put('relative_path', parent .. '/' .. FOLDER)
  local uri = service:getContentResolver():insert(Media.EXTERNAL_CONTENT_URI, values)
  if not uri then
    error('MediaStore insert gave nothing')
  end
  return uri
end

local function delete_file(service, uri)
  if uri then
    try('delete', function()
      service:getContentResolver():delete(uri, nil, nil)
    end)
  end
end

local function close(recording)
  if recording.recorder then
    try('release', function() recording.recorder:release() end)
  end
  if recording.file then
    try('close', function() recording.file:close() end)
  end
end

local function share(service, uri)
  local Intent = java.import('android.content.Intent')
  local intent = java.new(Intent, 'android.intent.action.SEND')
  intent:setType('audio/mp4')
  intent:putExtra('android.intent.extra.STREAM', uri)
  intent:addFlags(1) -- FLAG_GRANT_READ_URI_PERMISSION
  local chooser = Intent:createChooser(intent, 'Поділитися записом')
  chooser:addFlags(0x10000000) -- FLAG_ACTIVITY_NEW_TASK
  service:startActivity(chooser)
end

---------------------------------------------------------------------------------------------------
-- Початок і кінець запису

local function start()
  local service = get_service()
  if not service then
    finish('failure', 'Диктофон не підтримує цієї версії SandFly')
    return
  end
  if sdk() < 29 then
    finish('failure', 'Для запису потрібен Android 10 або новіший')
    return
  end
  if service:checkSelfPermission('android.permission.RECORD_AUDIO') ~= 0 then
    finish('failure', 'Дозвольте SandFly доступ до мікрофона')
    return
  end

  local recording = {}
  local created = try('create file', function()
    recording.uri = create_file(service)
    recording.file = service:getContentResolver():openFileDescriptor(recording.uri, 'rw')
    if not recording.file then
      error('no file descriptor')
    end
  end)
  if not created then
    close(recording)
    delete_file(service, recording.uri)
    finish('failure', 'Не вдалося створити файл запису')
    return
  end

  local ready = try('prepare', function()
    local recorder = java.new(java.import('android.media.MediaRecorder'))
    recording.recorder = recorder
    recorder:setAudioSource(1) -- MIC
    recorder:setOutputFormat(2) -- MPEG_4
    recorder:setAudioEncoder(3) -- AAC
    recorder:setAudioEncodingBitRate(BIT_RATES[sf.settings.get('quality')] or BIT_RATES.medium)
    recorder:setAudioSamplingRate(SAMPLING_RATE)
    recorder:setAudioChannels(1)
    recorder:setOutputFile(recording.file:getFileDescriptor())
    recorder:prepare()
  end)

  local started = false
  if ready then
    -- Сигнал звучить до початку, щоб не потрапити в запис. Якщо запис не почнеться, буде ще
    -- сигнал помилки.
    sf.speech.stop()
    report('start', 'Запис')
    started = try('start', function()
      recording.recorder:start()
      recording.started = now()
      keep(recording)
    end)
  end
  if not started then
    forget()
    close(recording)
    delete_file(service, recording.uri)
    finish('failure', 'Не вдалося почати запис. Можливо, мікрофон зайнятий')
    return
  end

  sf.storage.set('active', true)
  -- Перший виклик вмикає вимірювання гучності. Під час зупинки він покаже, чи був хоч якийсь звук.
  try('amplitude', function() recording.recorder:getMaxAmplitude() end)
end

local function stop(recording)
  local service = get_service()
  local length = now() - recording.started
  -- Спершу забуваємо запис: хай що станеться далі, наступна команда почне новий.
  forget()
  sf.storage.remove('active')

  local measured, loudest = try('amplitude', function()
    return recording.recorder:getMaxAmplitude()
  end)
  local stopped = try('stop', function() recording.recorder:stop() end)
  close(recording)

  if not stopped then
    if length < SHORT_MS then
      delete_file(service, recording.uri)
      finish('failure', 'Запис закороткий, нічого не збережено')
    else
      finish('failure', 'Запис зупинено з помилкою. Файл може не відкритися')
    end
    return
  end

  -- Android не повідомляє, що закрив мікрофон: він просто записує тишу. Сумніви лише для довших
  -- записів, бо за перші миті гучність може бути ще не виміряна.
  if measured and loudest == 0 and length >= SHORT_MS then
    finish('failure', 'Запис збережено, ' .. duration(length) .. ', але в ньому тиша. Можливо, мікрофон був зайнятий')
    return
  end
  finish('stop', 'Запис збережено, ' .. duration(length))

  if sf.settings.get('share') then
    if not try('share', function() share(service, recording.uri) end) then
      report('failure', 'Запис збережено, але меню «Поділитися» не відкрилося')
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Команди

local busy = false -- запис саме починається або зупиняється

sf.onCommand('toggle', function()
  if busy then
    return
  end
  busy = true
  local ok, err = pcall(function()
    local recording = current()
    if recording then
      stop(recording)
    else
      start()
    end
  end)
  busy = false
  if not ok then
    sf.log.error(tostring(err))
    finish('failure', 'Помилка диктофона')
  end
end)

-- Ця команда говорить завжди: її виконують саме для того, щоб почути відповідь.
sf.onCommand('status', function()
  local ok, text = pcall(function()
    local recording = current()
    if recording then
      return 'Триває запис, ' .. duration(now() - recording.started)
    elseif sf.storage.get('active') and not busy then
      return 'Запису немає. Попередній обірвався, бо SandFly перезапустився'
    end
    local last = sf.storage.get('last')
    return last and 'Запису немає. Останнє повідомлення: ' .. last or 'Запису немає'
  end)
  if not ok then
    sf.log.error(tostring(text))
    text = 'Помилка диктофона'
  end
  sf.braille.show(text)
  sf.speak(text, { interrupt = true })
end)
