# Перевіряє самі перевірки: псує копію скрипту по одному місцю й дивиться, чи помітять це сценарії.
# python mutants.py      кожен рядок має починатися зі слова «помічено»
import os, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
sys.stdout.reconfigure(encoding='utf-8')
HERE = os.path.dirname(os.path.abspath(__file__))
LUA = os.environ.get('LUA') or os.path.expanduser('~/AppData/Local/Programs/Lua/bin/lua.exe')
SCRIPT = os.environ.get('SCRIPT') or os.path.join(HERE, '../../scripts/settings-assistant.lua')
MUTANTS = [
    ('типові значення не з описів', "about.default = default\n", "about.default = nil\n"),
    ('не каже «типово»', "return is_default and not profile_key and not world.planned and text .. ', типово' or text", "return text"),
    ('повзунок читає запис з екрана', "profile_key or slider and slider.key or RECORDS[item.key] or item.key", "profile_key or RECORDS[item.key] or item.key"),
    ('дослідження дотиком читає не там', "RECORDS[item.key] or item.key", "item.key"),
    ('показує тексти користувача', "elseif world.hide and not is_default and not (tonumber(value) and tonumber(about.default)) then", "elseif false then"),
    ('показує назву профілю', "if world.hide then\n    name = SANDFLY_PROFILES[profile.id]", "if false then\n    name = SANDFLY_PROFILES[profile.id]"),
    ('читає ключ каналу', "'api_key', 'channel_key',", "'api_key',"),
    ('не враховує клавіш гучності', "assign(volume_keys[key], item)", "assign(nil, item)"),
    ('не враховує профілю жестів', "return usual, special ~= usual and special or nil", "return usual, nil"),
    ('не враховує голосового профілю', "if world.voice_profile and VOICE_FIELDS[key] then", "if false then"),
    ('вибраний варіант завжди перший', "if saved == nil or tostring(option.value) == tostring(saved) then", "if true then"),
    ('групу вважає пунктом', "if not key or (described[key] and (tag:find('Screen$') or tag:find('Category$'))) then", "if not key then"),
    ('зупиняється на пропущеному описі', "while missing < 5 do", "while missing < 1 do"),
    ('час у хвилинах', "string.format('%d:%02d', minutes // 60, minutes % 60)", "tostring(minutes)"),
    ('мовчить про те, що не вдалося', "result.text = table.concat({ answer, table.unpack(world.troubles) }, '\\n')", "result.text = answer"),
    ('пам\'ятає старий профіль', "world.gesture_profile = try(", "world.gesture_profile = world.gesture_profile or try("),
    ('Claude раніше за Gemini', "local ORDER = { 'gemini', 'claude', 'openrouter' }", "local ORDER = { 'claude', 'gemini', 'openrouter' }"),
    ('бере ключі SandFly без дозволу', "if not found and sf.settings.get('useSandflyKeys') == true then", "if not found then"),
    ('ключ SandFly головніший за свій', "local found = first(own_key, false)", "local found = sf.settings.get('useSandflyKeys') == true and first(sandfly_keys(), true) or first(own_key, false)"),
    ('мовчки переходить на іншу службу', "local order = SERVICES[wanted] and { wanted } or ORDER", "local order = ORDER"),
    ('не чистить ключа із SandFly', "return (tostring(key or ''):gsub('[^!-~]', ''))", "return tostring(key or '')"),
    ('посилає не туди виправляти ключ', "from_sandfly = choice.from_sandfly,", ""),
    ('не зважає на іншу модель', "return other ~= '' and other or sf.settings", "return sf.settings"),
    ('не бачить помилки у відповіді 200', "local err = service.problem and service.problem(data)", "local err = nil"),
    ('роздуми OpenRouter губляться', "item = raw_field(raw_field(text, 'choices') or '', 'message'),", "item = json.encode(message),"),
    ('кеш Claude через OpenRouter', "chat.model:find('^anthropic/') and", "false and"),
    ('читає описи перед кожним питанням', "world.described = world.described\n    or try(", "world.described = try("),
]
# Те саме для зміни налаштувань. Ці місця мають помітити сценарії з changes_test.lua.
CHANGES = [
    ('не питає SandFly про значення', "if value ~= nil and not offered and not sandfly", "if false and not sandfly"),
    ('звіряє й готові варіанти', "put(plan, record, value, about.kind == 'list' and item.labels)", "put(plan, record, value)"),
    ('відмову вважає згодою', "local items, agreed = {}, false", "local items, agreed = {}, true"),
    ('міняє, хоч старого не запам\'ятав', "if not save_history(history) then", "save_history(history)\n  if false then"),
    ('не бачить чужих змін перед записом', "if not equal(read_record(sandfly, record.key), record.old) then", "if false then"),
    ('не перечитує записане', "wrong[record.key] = not equal(read_record(sandfly, record.key), record[field]) or nil", "wrong[record.key] = nil"),
    ('пам\'ятає більше десяти змін', "while #history > MAX_HISTORY do", "while #history > 99 do"),
    ('скасовує й те, чого не зроблено', "entry.changes = done", "entry.changes = plan.changes"),
    ('невдалу зміну лишає для скасування', "if #done == 0 then\n      table.remove(history)", "if false then\n      table.remove(history)"),
    ('скасування мовчить про чужі зміни', "touched[record.key] = not equal(read_record(sandfly, record.key), record.new)", "touched[record.key] = false"),
    ('скасовує без згоди', "'Скасувати зміну', 'Лишити як є') then\n    return\n", "'Скасувати зміну', 'Лишити як є') then\n"),
    ('ШІ не знає про скасування', "notes[#notes + 1] = 'Людина скасувала", "local _ = 'Людина скасувала"),
    ('фокус на зниклій кнопці', "if not visible then", "if false then"),
    ('друге вікно згоди водночас', "if asking then\n    fail(", "if false then\n    fail("),
    ('не ставить фокуса на перший рядок', "if not asking.closed then\n      asking:focus('line1')", "if false then\n      asking:focus('line1')"),
    ('прибирає останній жест переходу', "if has(plan.before, command) and not has(plan.after, command) then", "if false then"),
    ('рахує й жести, яких SandFly не обробляє', "if item.key and plan.world.gestures[item.key] and not plan.world.passed[item.key] then", "if item.key and plan.world.gestures[item.key] then"),
    ('міняє жест повз профіль', "if profile then\n    profile.gestures[key] = command", "if false then\n    profile.gestures[key] = command"),
    ('міняє мовлення повз профіль', "local voice = VOICE_FIELDS[key] and world.voice_profile\n", "local voice = false\n"),
    ('міняє, хоч про профіль не дізнався', "if voice == nil and VOICE_FIELDS[key] then", "if false then"),
    ('міняє прихований текст', "elseif world.hide and seen:find(HIDDEN, 1, true) then", "elseif false then"),
    ('міняє обрізаний текст', "if seen:find(CUT, 1, true) then", "if false then"),
    ('міняє ключі й паролі', "elseif (is_plain or about.kind == 'text') and is_secret(key) then", "elseif false then"),
    ('не скидає мови й голосу', "if not plan.after.planned[name] then", "if false then"),
    ('затирає вибраний голос', "if not plan.after.planned[name] then", "if true then"),
    ('ціле число пише дробовим', "return java.new(java.import('java.lang.Integer'), value)", "return value"),
    ('міняє затримку й екран розробника', "if SCREENS_BY_HAND[screen] then", "if false then"),
    ('міняє те, що міняє лише людина', "elseif BY_HAND[key] then", "elseif false then"),
    ('міняє жест, якого SandFly не обробляє', "return world.passed[key] and 'SandFly не обробляє", "return false and 'SandFly не обробляє"),
    ('міняє те, чого SandFly не зберігає', "elseif about.unsaved and not SLIDERS[key]\n", "elseif false\n"),
    ('міняє те, чого немає у профілях SandFly', "or not world.sandfly.backup:isProfileKey(world.sandfly.service, full_key(world, key)) then", "then"),
    ('міняє перемикач меню окремо', "if row.key == key then", "if false then"),
    ('бере той самий пункт двічі', "if plan.seen[key or screen] then", "if false then"),
    ('приймає будь-яку команду', "elseif text == 'UNASSIGNED' or world.titles[text]", "elseif true or world.titles[text]"),
    ('приймає задовгий текст', "if utf8.len(text) and utf8.len(text) > MAX_TEXT then", "if false then"),
    ('запит без меж', "if #table.concat(lines, '\\n') > MAX_REQUEST then", "if false then"),
    ('каже ШІ приховану назву', "titles[i] = change.title .. (world.hide and '' or change.place or '')", "titles[i] = change.title .. (change.place or '')"),
    ('помилка після зміни схожа на невдачу', "local ok, err = pcall(refresh, world)", "local ok, err = true, refresh(world)"),
    ('дає змінювати без дозволу', "if changes or not tool.changes then", "if true then"),
    ('бере старі номери пунктів меню', "elseif menus.text ~= plan.world.menus_text then", "elseif false then"),
    ('бере старі номери меню', "menu = menus.text == world.menus_text and menus.list", "menu = true and menus.list"),
    ('повторює пункт у меню', "if seen[node.command or node] then", "if false then"),
    ('ставить підменю у двох місцях', "elseif places[node] then", "elseif false then"),
    ('міняє підменю, якого вже немає', "if menu.key and not places[menu.holder] then", "if false then"),
    ('не пише перемикачів меню', "if row.key then\n        put(", "if false then\n        put("),
    ('друге меню з тією самою назвою', "if simplify(own.name) == simplify(name) then", "if false then"),
    ('замінює непрочитаний макрос', "if old or not equal(saved, world.macros_read and world.macros_read[saved.id]) then", "if old then"),
    ('не бачить двох макросів з однією назвою', "if old or not equal(saved, world.macros_read and world.macros_read[saved.id]) then", "if not equal(saved, world.macros_read and world.macros_read[saved.id]) then"),
    ('мовчить про відкинуте поле макросу', "if kept[key] == nil and not is_empty then", "if false then"),
    ('мовчить про відкинутий крок', "if not kept.steps[i] or kept.steps[i].type ~= step.type then", "if false then"),
    ('мовчить про помилку в макросі', "if problem ~= nil then", "if false then"),
    ('губить комбінацію клавіш макросу', "kept.shortcut = old.shortcut", "kept.shortcut = nil"),
    ('губить папку макросу', "kept.folder = kept.folder or kept.app == old.app and old.folder or nil", "kept.folder = kept.folder"),
]
# Те саме для збережених розмов. Ці місця мають помітити сценарії з talks_test.lua.
TALKS = [
    ('розмови потрапляють у файл експорту', "local TALKS = 'talks_not_api_key'", "local TALKS = 'talks'"),
    ('пам\'ятає більше двадцяти розмов', "for i = #talks, MAX_TALKS + 1, -1 do", "for i = #talks, 99, -1 do"),
    ('множить ту саму розмову', "local talks = without_talk(read_talks(), talk.id)\n  sf.sleep", "local talks = read_talks()\n  sf.sleep"),
    ('нова розмова в кінці списку', "table.insert(talks, 1, talk)", "talks[#talks + 1] = talk"),
    ('не звільняє місця для розмови', "elseif #talks == 1 then", "elseif true then"),
    ('зміни зникають раніше за розмови', "if #talks > 0 then\n      talks[#talks] = nil", "if false then\n      talks[#talks] = nil"),
    ('мовчить, що не збережено', "unsaved = not save_talk(talk)", "save_talk(talk)"),
    ('не зберігає відразу', "unsaved = not save_talk(talk)", "unsaved = false"),
    ('рік завжди', "at.year ~= os.date('*t').year and", "true and"),
    ('ШІ не пам\'ятає продовженої розмови', "history = remembered(service, talk.turns),", "history = {},"),
    ('ШІ отримує обірвану відповідь', "if not turn.cut then", "if true then"),
    ('ШІ не знає, що минув час', "chat.resumed = #chat.history > 0", "chat.resumed = false"),
    ('про продовження каже щоразу', "chat.resumed = false\n", "\n"),
    ('обірвана відповідь губить слова скрипту', "if not cut then", "if true then"),
    ('старі номери меню в новій розмові', "world.menus_text, world.macros_read = nil, nil", ""),
    ('нова розмова пам\'ятає стару', "talk, chat, notes, unsaved = other, nil, {}, false", "talk, notes, unsaved = other, {}, false"),
    ('стара причина в новій розмові', "talk, chat, notes, unsaved = other, nil, {}, false\n    form:set('status', { visible = false })", "talk, chat, notes, unsaved = other, nil, {}, false"),
    ('завжди відкриває останню', "sf.settings.get('openLastTalk') == true and", "true and"),
    ('ніколи не відкриває останньої', "sf.settings.get('openLastTalk') == true and", "false and"),
    ('знову відкриває вже відкриту', "if id ~= talk.id then\n      for", "if true then\n      for"),
    ('видалена відкрита розмова повертається', "if not id or id == talk.id then", "if false then"),
    ('видаляє без згоди', "if not agreed then\n        return\n      end\n      local rest", "local rest"),
    ('видаляє всі замість однієї', "local rest = id and without_talk(read_talks(), id) or {}", "local rest = {}"),
    ('старий список після видалення', "list:set('talks', { items = rows() })", ""),
    ('порожній список лишається відкритим', "if #rest == 0 then\n        list:close()\n      end", ""),
    ('фокус на зниклій кнопці «Розмови»', "form:set('talks', { visible = false })\n      form:focus('question')", "form:set('talks', { visible = false })"),
    ('не ставить фокуса на вибрану розмову', "focus_after(1000, asked or 'question')", ""),
    ('помічник відкривається поверх списку', "elseif over and not over.closed then", "elseif false then"),
    ('частин понад 50', "local OWN_ITEMS = 7", "local OWN_ITEMS = 5"),
    ('бракує місця для кнопки', "math.max((room - 1) // 2, 0)", "math.max(room // 2, 0)"),
    ('ховає те, що вміщується', "local count = from * 2 <= room and from or", "local count = from * 2 < room - 2 and from or"),
    ('кнопки доступні під час очікування', "for _, id in ipairs({ 'earlier', 'talks', 'new', 'undo' }) do", "for _, id in ipairs({ 'undo' }) do"),
    ('відповідь Gemini не в тому вигляді', "'{\"type\":\"model_output\",", "'{\"type\":\"user_input\","),
]
source = open(SCRIPT, encoding='utf-8').read()

def lua(*args):
    return subprocess.run([LUA, 'assistant_test.lua', *args], cwd=HERE, capture_output=True).stdout.decode('utf-8', 'replace')

names = [n for n in lua(SCRIPT, 'list').split() if n not in ('no_java', 'big_phone', 'huge_talk', 'killed')]
IS_CHANGE = re.compile('change|undo|menu|macro|request|asking')

# Перший сценарій, який помітив поломку. Спершу йдуть ті, що про це саме місце: так виходить швидше.
def first_failed(path, kind):
    def group(n):
        return 2 if n.startswith('talk') else 1 if IS_CHANGE.search(n) else 0
    for name in sorted(names, key=lambda n: group(n) != kind):
        if 'ЗБІЙ' in lua(path, name):
            return name

with tempfile.TemporaryDirectory() as folder, ThreadPoolExecutor(16) as pool:
    jobs = []
    for i, (name, old, new) in enumerate(MUTANTS + CHANGES + TALKS):
        if source.count(old) != 1:
            print('НЕ ЗНАЙДЕНО в скрипті:', name)
            continue
        path = os.path.join(folder, f'{i}.lua')
        open(path, 'w', encoding='utf-8', newline='\n').write(source.replace(old, new))
        jobs.append((name, pool.submit(first_failed, path, (i >= len(MUTANTS)) + (i >= len(MUTANTS) + len(CHANGES)))))
    for name, job in jobs:
        print('помічено:' if job.result() else 'НЕ ПОМІЧЕНО:', name, '|', job.result() or '')
