-- Час: каже час, заряд батареї, день тижня і дату.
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
  id = 'axygen.time-and-date',
  name = 'Час',
  version = '2026.12.23',
  author = 'Ruslan Iskov',
  description = 'Каже час, заряд батареї, день тижня і дату.',
  homepage = 'https://github.com/ruslan-rv-ua/axygen-sandfly/blob/main/scripts/time-and-date.md',
  minApiVersion = 6,
  testedApiVersion = 8,
  -- Скрипт завантажується лише на час виконання команди.
  onDemand = true,
  -- speech: sf.speak.
  permissions = { 'speech' },
  commands = {
    { id = 'time', title = 'Сказати час, заряд і дату' },
  },
}

local months = {
  'січня', 'лютого', 'березня', 'квітня', 'травня', 'червня', 'липня',
  'серпня', 'вересня', 'жовтня', 'листопада', 'грудня',
}
local weekdays = {
  'неділя', 'понеділок', 'вівторок', 'середа', 'четвер', "п'ятниця", 'субота',
}

sf.onCommand('time', function()
  local now = os.date('*t')
  sf.speak(os.date('%H:%M'))
  sf.speak('Заряд ' .. sf.device.battery().level)
  sf.speak(weekdays[now.wday])
  sf.speak(os.date('%d') .. ' ' .. months[now.month])
end)
