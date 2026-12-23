-- Світло Рівне: графік відключень електроенергії в Рівному та області.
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
  id = 'axygen.power-rivne',
  name = 'Світло Рівне',
  version = '2026.12.23.6',
  author = 'Ruslan Iskov',
  description = 'Графік відключень електроенергії в Рівному та області за даними Рівнеобленерго.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/power-rivne.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- network: sf.fetch. speech: sf.speak. dialogs: вікно з результатом і список черг.
  -- java: відкрити сайт обленерго на старіших Android, які не знають центру, що видав його сертифікат.
  permissions = { 'network', 'speech', 'dialogs', 'java' },
  settings = {
    {
      key = 'turn',
      type = 'list',
      title = 'Черга',
      options = {
        { value = 'none', label = 'Не вибрано' },
        '1.1', '1.2', '2.1', '2.2', '3.1', '3.2',
        '4.1', '4.2', '5.1', '5.2', '6.1', '6.2',
      },
    },
    {
      key = 'skipPast',
      type = 'switch',
      title = 'Пропускати години, які вже завершились',
      default = true,
    },
  },
  commands = {
    { id = 'schedule', title = 'Графік відключень' },
    { id = 'next', title = 'Коли наступне відключення' },
  },
}

local URL = 'https://www.roe.vsei.ua/disconnections'
local DAY = 24 * 60 -- хвилин
local TURNS = { '1.1', '1.2', '2.1', '2.2', '3.1', '3.2', '4.1', '4.2', '5.1', '5.2', '6.1', '6.2' }

---------------------------------------------------------------------------------------------------
-- Сторінка сайту

local function plain(html)
  local text = html:gsub('<[^>]*>', ' ')
  text = text:gsub('&nbsp;', ' '):gsub('&ndash;', '-'):gsub('&#8211;', '-')
  text = text:gsub('\u{A0}', ' '):gsub('–', '-'):gsub('—', '-')
  return (text:gsub('%s+', ' '):match('^ ?(.-) ?$'))
end

-- Повертає { updated, days = { { date, cells = { ['1.1'] = текст } } } }, або nil, якщо таблиці
-- немає чи її будова інша. Стовпці шукаємо за підписами черг, а рядки за датами.
local function parse(html)
  local first = html:find('<table', 1, true)
  local last = first and html:find('</table', first, true)
  if not last then
    return nil
  end
  local columns = nil
  local days = {}
  for tr in html:sub(first, last):gsub('<!%-%-.-%-%->', ''):gmatch('<tr.->(.-)</tr>') do
    local cells = {}
    for td in tr:gmatch('<t[dh].->(.-)</t[dh]>') do
      cells[#cells + 1] = plain(td)
    end
    local date = cells[1] and cells[1]:match('^%d%d%.%d%d%.%d%d%d%d$')
    if date and columns then
      local day = { date = date, cells = {} }
      for index, turn in pairs(columns) do
        day.cells[turn] = cells[index]
      end
      days[#days + 1] = day
    elseif not columns then
      local found = {}
      for index, text in ipairs(cells) do
        if text:match('^%d%.%d$') then
          found[index] = text
        end
      end
      if next(found) then
        columns = found
      end
    end
  end
  if #days == 0 then
    return nil
  end
  return { updated = html:match('Оновлено:%s*(%d%d%.%d%d%.%d%d%d%d%s+%d%d:%d%d)'), days = days }
end

-- Відключення з тексту клітинки: список { from, to } у хвилинах від початку доби.
local function ranges_of(cell)
  local ranges = {}
  for h1, m1, h2, m2 in cell:gmatch('(%d%d?)[:.](%d%d)%s*%-%s*(%d%d?)[:.](%d%d)') do
    local from, to = h1 * 60 + m1, h2 * 60 + m2
    if to <= from then
      to = to + DAY -- через північ
    end
    ranges[#ranges + 1] = { from = math.tointeger(from), to = math.tointeger(to) }
  end
  table.sort(ranges, function(a, b)
    return a.from < b.from
  end)
  return ranges
end

---------------------------------------------------------------------------------------------------
-- Отримання графіка

-- Записує причину помилки з'єднання в журнал і повертає, що сказати користувачеві.
local function connection_problem(err)
  local reason = tostring(err)
  local info = sf.device.info()
  sf.log.warn('Android ' .. tostring(info.androidVersion) .. ': ' .. reason)
  -- Ця помилка доходить сюди, лише коли користувач вимкнув скрипту дозвіл java.
  if reason:find('Trust anchor', 1, true) then
    return 'Щоб відкрити сайт обленерго на цьому телефоні, увімкніть скрипту дозвіл java.'
  end
  return "Немає зв'язку із сайтом обленерго."
end

-- Відкриває сторінку засобами Android без перевірки, хто видав сертифікат. sf.fetch так не вміє.
-- Вимкнено перевірку лише для цього з'єднання. Скрипт нічого не надсилає, тільки читає графік.
-- SandFly зупиняє код, що працює без перерви понад 2 секунди. Відлік починається знову після
-- sf.sleep, тому робота поділена на короткі кроки.
local function fetch_unverified()
  local clock_ms = java.import('android.os.SystemClock')
  local started = clock_ms:elapsedRealtime()
  local function log(text)
    sf.log.info(text .. ', ' .. math.floor(clock_ms:elapsedRealtime() - started) .. ' мс')
  end
  local factory = java.import('android.net.SSLCertificateSocketFactory'):getInsecure(6000, nil)
  local connection = java.new(java.import('java.net.URL'), URL):openConnection()
  connection:setSSLSocketFactory(factory)
  connection:setConnectTimeout(6000)
  connection:setReadTimeout(6000)
  log("Пряме з'єднання підготовлено")
  sf.sleep(10)
  local ok, result = pcall(function()
    local status = connection:getResponseCode()
    sf.sleep(10)
    log('Сайт відповів, код ' .. tostring(status))
    if status ~= 200 then
      return { ok = false, status = status }
    end
    local stream = java.new(java.import('java.io.InputStreamReader'), connection:getInputStream(), 'UTF-8')
    local reader = java.new(java.import('java.io.BufferedReader'), stream)
    local lines = {}
    local line = reader:readLine()
    while line do
      lines[#lines + 1] = tostring(line)
      if #lines % 100 == 0 then
        sf.sleep(10)
      end
      line = reader:readLine()
    end
    log('Прочитано рядків: ' .. #lines)
    sf.sleep(10)
    return { ok = true, status = status, body = table.concat(lines, '\n') }
  end)
  pcall(function()
    connection:disconnect()
  end)
  if not ok then
    error(result, 0)
  end
  return result
end

-- Завантажує сторінку обленерго. Повертає те саме, що pcall(sf.fetch, ...).
local function fetch_page()
  local ok, response = pcall(sf.fetch, URL, { timeout = 15000 })
  -- Так Android пише, коли не знає центру, який видав сертифікат сайту.
  if ok or not java or not tostring(response):find('Trust anchor', 1, true) then
    return ok, response
  end
  sf.log.info('SandFly не довіряє сертифікату сайту, відкриваю сайт напряму')
  sf.speak('Завантажую графік')
  -- Якщо SandFly зупинить скрипт посеред роботи, користувач усе одно про це почує.
  local timer = sf.setTimeout(function()
    sf.log.error('Пряме завантаження не завершилося за 40 секунд')
    sf.speak('Графік не завантажився. Причина в журналі скрипту.')
  end, 40000)
  local direct_ok, direct = pcall(fetch_unverified)
  sf.clearTimer(timer)
  return direct_ok, direct
end

-- Повертає графік і попередження, якщо графік збережений. Без графіка повертає nil і помилку.
local function load_schedule()
  local ok, response = fetch_page()
  local problem
  if not ok then
    problem = connection_problem(response)
  elseif not response.ok then
    problem = 'Сайт обленерго повернув помилку ' .. response.status .. '.'
  else
    local schedule = parse(response.body)
    if schedule then
      sf.log.info('Графік отримано, днів: ' .. #schedule.days .. ', оновлено: ' .. (schedule.updated or 'невідомо'))
      sf.storage.set('schedule', schedule)
      return schedule
    end
    problem = 'Не вдалося прочитати графік на сайті обленерго.'
    sf.log.warn('The page has no schedule table in the expected form')
  end
  local saved = sf.storage.get('schedule')
  if saved then
    return saved, problem .. ' Збережений графік.'
  end
  return nil, problem
end

-- Скільки днів від сьогодні до дати: 0 сьогодні, 1 завтра, менше 0 минуло.
local function days_from_today(date)
  local day, month, year = date:match('(%d+)%.(%d+)%.(%d+)')
  local now = os.date('*t')
  local today = os.time({ year = now.year, month = now.month, day = now.day, hour = 12 })
  local other = os.time({
    year = math.tointeger(tonumber(year)),
    month = math.tointeger(tonumber(month)),
    day = math.tointeger(tonumber(day)),
    hour = 12,
  })
  return math.floor(os.difftime(other, today) / 86400 + 0.5)
end

-- Дні графіка від сьогодні для черги: { offset, date, text, ranges }.
local function upcoming(schedule, turn)
  local days = {}
  for _, day in ipairs(schedule.days) do
    local offset = days_from_today(day.date)
    local text = day.cells[turn]
    if offset >= 0 and text then
      days[#days + 1] = { offset = offset, date = day.date, text = text, ranges = ranges_of(text) }
    end
  end
  table.sort(days, function(a, b)
    return a.offset < b.offset
  end)
  return days
end

---------------------------------------------------------------------------------------------------
-- Текст для користувача

local function clock(minutes)
  local rest = minutes % DAY
  -- Кінець доби обленерго пише як 24:00.
  if rest == 0 and minutes > 0 then
    return '24:00'
  end
  return string.format('%02d:%02d', rest // 60, rest % 60)
end

local function count(number, one, few, many)
  local form = many
  if number % 10 == 1 and number % 100 ~= 11 then
    form = one
  elseif number % 10 >= 2 and number % 10 <= 4 and (number % 100 < 12 or number % 100 > 14) then
    form = few
  end
  return number .. ' ' .. form
end

local function duration(minutes)
  local parts = {}
  if minutes >= 60 then
    parts[1] = count(minutes // 60, 'годину', 'години', 'годин')
  end
  if minutes % 60 > 0 then
    parts[#parts + 1] = count(minutes % 60, 'хвилину', 'хвилини', 'хвилин')
  end
  return table.concat(parts, ' ')
end

local function day_name(day)
  return day.offset == 0 and 'Сьогодні' or day.offset == 1 and 'Завтра' or day.date
end

local function minutes_now()
  local now = os.date('*t')
  return now.hour * 60 + now.min
end

-- Що сказати про день, у клітинці якого немає годин.
local function without_hours(day)
  if day.text == '' then
    return day_name(day) .. ': відключень у графіку немає'
  elseif day.text:find('чікується', 1, true) then
    return day_name(day) .. ': графік ще очікується'
  end
  return day_name(day) .. ': ' .. day.text
end

-- Додає до lines день і кожне його відключення окремим рядком.
local function add_day(lines, day)
  if #day.ranges == 0 then
    lines[#lines + 1] = without_hours(day)
    return
  end
  local skip = day.offset == 0 and sf.settings.get('skipPast')
  local hours = {}
  for _, range in ipairs(day.ranges) do
    if not skip or range.to > minutes_now() then
      hours[#hours + 1] = 'з ' .. clock(range.from) .. ' до ' .. clock(range.to)
    end
  end
  if #hours == 0 then
    lines[#lines + 1] = day_name(day) .. ': усі відключення за графіком уже минули'
    return
  end
  lines[#lines + 1] = day_name(day) .. ':'
  table.move(hours, 1, #hours, #lines + 1, lines)
end

-- Показує вікно, де кожен рядок є окремим елементом: між ними переходять свайпом.
local function show(title, lines)
  local items = {}
  for index, line in ipairs(lines) do
    items[index] = { type = 'label', label = line }
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  local ok, err = pcall(sf.ui.dialog, { title = title, items = items })
  if not ok then
    -- Наприклад, користувач вимкнув скрипту дозвіл показувати вікна.
    sf.log.warn('Вікно не відкрилося: ' .. tostring(err))
    sf.speak(table.concat(lines, '\n'))
  end
end

-- Повертає чергу з налаштувань. Якщо її ще немає, показує список і запам'ятовує вибір.
-- Без черги повертає nil і пояснення.
local function get_turn()
  local turn = sf.settings.get('turn')
  if turn and turn ~= 'none' then
    return turn
  end
  local ok, chosen = pcall(sf.ui.choose, 'Виберіть свою чергу', TURNS)
  if not ok then
    -- Наприклад, користувач вимкнув скрипту дозвіл показувати вікна.
    sf.log.warn(tostring(chosen))
    return nil, 'Виберіть свою чергу в налаштуваннях скрипту'
  end
  if not chosen then
    return nil, 'Чергу не вибрано'
  end
  sf.settings.set('turn', chosen)
  -- Дає SandFly озвучити повернення до екрана, щоб воно не перебило скрипт.
  sf.sleep(500)
  return chosen
end

-- Готує дані для команди. Попередження й помилки додає до lines. Без графіка повертає nil.
local function prepare(lines)
  sf.log.info('Команду запущено')
  local turn, reason = get_turn()
  if not turn then
    lines[#lines + 1] = reason
    return nil
  end
  sf.log.info('Черга ' .. turn .. ', звертаюся до сайту обленерго')
  local schedule, warning = load_schedule()
  if warning then
    lines[#lines + 1] = warning
  end
  if not schedule then
    return nil
  end
  local days = upcoming(schedule, turn)
  local updated = schedule.updated or 'невідомо'
  if #days == 0 or days[1].offset > 0 then
    lines[#lines + 1] = 'Графіка на сьогодні немає. Останнє оновлення: ' .. updated
  end
  return days, turn, updated
end

-- Реєструє команду: fn складає рядки результату, а вікно показує їх усі разом.
local function on_command(id, title, fn)
  sf.onCommand(id, function()
    local lines = {}
    fn(lines)
    show(title, lines)
  end)
end

on_command('schedule', 'Графік відключень', function(lines)
  local days, turn, updated = prepare(lines)
  if not days or #days == 0 then
    return
  end
  for _, day in ipairs(days) do
    add_day(lines, day)
  end
  lines[#lines + 1] = 'Черга ' .. turn .. '. Станом на ' .. updated
end)

on_command('next', 'Наступне відключення', function(lines)
  local days = prepare(lines)
  if not days or #days == 0 then
    return
  end

  -- Відключення всіх днів на одній шкалі від початку сьогодні; суміжні об'єднано.
  local outages = {}
  for _, day in ipairs(days) do
    for _, range in ipairs(day.ranges) do
      local from, to = range.from + day.offset * DAY, range.to + day.offset * DAY
      local last = outages[#outages]
      if last and from <= last.to then
        last.to = math.max(last.to, to)
      else
        outages[#outages + 1] = { from = from, to = to }
      end
    end
  end

  local now = minutes_now()
  local function at(minutes)
    local offset = minutes // DAY
    if minutes % DAY == 0 then
      -- Північ належить попередній добі: «о 24:00».
      offset = math.max(offset - 1, 0)
    end
    local name = offset == 1 and 'завтра ' or offset > 1 and ('через ' .. count(offset, 'день', 'дні', 'днів') .. ' ') or ''
    return name .. 'о ' .. clock(minutes)
  end

  for _, outage in ipairs(outages) do
    if outage.from <= now and now < outage.to then
      lines[#lines + 1] = 'Зараз відключення за графіком. Увімкнення ' .. at(outage.to) .. ', через ' .. duration(outage.to - now)
      return
    elseif outage.from > now then
      lines[#lines + 1] = 'Відключення ' .. at(outage.from) .. ', через ' .. duration(outage.from - now)
      return
    end
  end

  for _, day in ipairs(days) do
    if #day.ranges > 0 then
      lines[#lines + 1] = day_name(day) .. ': відключень за графіком більше немає'
    else
      lines[#lines + 1] = without_hours(day)
    end
  end
end)
