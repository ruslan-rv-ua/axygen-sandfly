-- Погода: показує у вікні або промовляє поточну погоду у вибраному місті.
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
  id = 'axygen.weather',
  name = 'Погода',
  version = '2026.12.26.1',
  author = 'Ruslan Iskov',
  description = 'Показує у вікні або промовляє поточну погоду у вибраному місті. Дані OpenWeatherMap; потрібен власний ключ доступу.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/weather.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- network: sf.fetch. speech: sf.speak. dialogs: вікно з погодою.
  permissions = { 'network', 'speech', 'dialogs' },
  settings = {
    {
      key = 'city',
      type = 'text',
      title = 'Місто',
      summary = 'Назва міста в Україні. Для іншої країни додайте її код через кому, наприклад Warszawa,pl.',
      default = 'Здолбунів',
    },
    {
      -- У назві має бути api_key: лише такі поля SandFly не записує у файл експорту налаштувань.
      key = 'api_key',
      type = 'text',
      title = 'Ключ OpenWeatherMap',
      summary = 'Ключ доступу (API key) з облікового запису на openweathermap.org.',
    },
    {
      key = 'output',
      type = 'list',
      title = 'Як повідомляти погоду',
      options = {
        { value = 'window', label = 'Показувати у вікні' },
        { value = 'speech', label = 'Промовляти' },
      },
      default = 'window',
    },
  },
  commands = {
    { id = 'weather', title = 'Сказати погоду' },
  },
}

local function trim(text)
  return (text or ''):match('^%s*(.-)%s*$')
end

local function encode(text)
  return (text:gsub('[^%w%-_.~]', function(char)
    return string.format('%%%02X', char:byte())
  end))
end

-- Вибирає форму слова: 1 градус, 2 градуси, 5 градусів.
local function count(number, one, few, many)
  local n = math.abs(number)
  local form = many
  if n % 10 == 1 and n % 100 ~= 11 then
    form = one
  elseif n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14) then
    form = few
  end
  return (number < 0 and 'мінус ' or '') .. n .. ' ' .. form
end

local function round(number)
  return math.floor(number + 0.5)
end

local function degrees(number)
  return count(round(number), 'градус', 'градуси', 'градусів')
end

local function speak_all(city, lines)
  sf.speak(city)
  for _, line in ipairs(lines) do
    sf.speak(line)
  end
end

-- Показує вікно, де кожен рядок є окремим елементом: між ними переходять свайпом.
local function show(city, lines)
  local items = {}
  for index, line in ipairs(lines) do
    items[index] = { type = 'label', label = line }
  end
  items[#items + 1] = { type = 'button', label = 'Закрити', close = true }
  local ok, err = pcall(sf.ui.dialog, { title = city, items = items })
  if not ok then
    -- Наприклад, користувач вимкнув скрипту дозвіл показувати вікна.
    sf.log.warn('Вікно не відкрилося: ' .. tostring(err))
    speak_all(city, lines)
  end
end

local function say_weather()
  local city = trim(sf.settings.get('city'))
  local key = trim(sf.settings.get('api_key'))
  if city == '' then
    sf.speak('Вкажіть місто в налаштуваннях скрипту')
    return
  end
  if key == '' then
    sf.speak('Вкажіть ключ OpenWeatherMap у налаштуваннях скрипту')
    return
  end

  sf.speak('Дізнаюся погоду')
  local query = city:find(',', 1, true) and city or city .. ',ua'
  local ok, response = pcall(
    sf.fetch,
    'https://api.openweathermap.org/data/2.5/weather?q=' .. encode(query)
      .. '&appid=' .. encode(key) .. '&lang=uk&units=metric',
    { timeout = 15000 }
  )
  if not ok then
    -- Текст помилки не пишемо в журнал: у ньому може бути адреса з ключем.
    sf.speak("Не вдалося отримати погоду. Перевірте з'єднання з інтернетом")
    return
  end
  if response.status == 401 then
    sf.speak('OpenWeatherMap не прийняв ключ доступу')
    return
  elseif response.status == 404 then
    sf.speak('Місто не знайдено: ' .. city)
    return
  elseif not response.ok then
    sf.speak('Не вдалося отримати погоду. Код помилки: ' .. response.status)
    return
  end

  local decoded, data = pcall(function()
    return response:json()
  end)
  if not decoded or type(data) ~= 'table' or type(data.main) ~= 'table' or not data.main.temp then
    sf.speak('Незрозуміла відповідь сервера погоди')
    return
  end

  local lines = {}
  local now = data.weather and data.weather[1]
  if now and now.description then
    lines[#lines + 1] = 'Зараз ' .. now.description
  end
  lines[#lines + 1] = degrees(data.main.temp)
  if data.main.feels_like then
    lines[#lines + 1] = 'Відчувається як ' .. degrees(data.main.feels_like)
  end
  if data.main.humidity then
    lines[#lines + 1] = 'Вологість: ' .. round(data.main.humidity) .. '%'
  end
  if data.wind and data.wind.speed then
    lines[#lines + 1] = 'Вітер: ' .. count(round(data.wind.speed), 'метр', 'метри', 'метрів') .. ' на секунду'
  end

  local name = city:gsub('%s*,.*$', '')
  if sf.settings.get('output') == 'speech' then
    speak_all(name, lines)
  else
    show(name, lines)
  end
end

sf.onCommand('weather', say_weather)
