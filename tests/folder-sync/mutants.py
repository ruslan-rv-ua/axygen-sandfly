"""Псує копію скрипту по одному місцю й дивиться, чи помітять це перевірки.

Запуск: python tests/folder-sync/mutants.py
"""
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

sys.stdout.reconfigure(encoding='utf-8')
HERE = os.path.dirname(os.path.abspath(__file__))
LUA = os.environ.get('LUA') or os.path.expanduser('~/AppData/Local/Programs/Lua/bin/lua')
TEST = os.path.join(HERE, 'folder_sync_test.lua')
SCRIPT = os.path.join(HERE, '..', '..', 'scripts', 'folder-sync.lua')

MUTANTS = [
    ('недописаний файл', ' and last_look[file.path] == stamp', ''),
    ('запис до встановлення', '  done[file.path] = entry\n  save_done()\n', ''),
    ('перевірка коду', '  check_syntax(file.path, file.kind, package)\n', ''),
    ('завеликий файл', 'if file.size > MAX_SIZE[file.kind] then', 'if false then'),
    ('конфлікт', "if file.name:find('sync-conflict', 1, true) then", 'if false then'),
    ('заміна самого себе', 'if done[file.path].id == manifest.id and', 'if false and'),
    ('старі помилки', 'seen[id] = seen[id] or os.time() * 1000', ''),
    ('повтор помилки', 'not entry.told[key] and', ''),
    ('межа помилок', ' and entry.count ~= MAX_TOLD', ''),
    ('повтор про біду', "if sf.storage.get('trouble') ~= phrase then", 'if true then'),
    ('повторна спроба командою', '      entry.stamp = nil\n', ''),
    ('видалений файл', '        done[path] = nil\n        forgot = true\n', ''),
    ('довгий журнал', 'if #old <= LOG_KEEP then', 'if true then'),
    ('службові записи', "if item.level ~= 'DEBUG' then", 'if true then'),
    ('вид запису', 'getLevel():name()', 'getLevel()'),
    ('код з архіву', "'UTF-8'):toString()", "'UTF-8')"),
    ('закрите вікно', '      forget_problems(function(item) return shown[item] end)\n', ''),
    ('виправлена помилка', '  forget_problems(function(item) return item.file == file.label end)\n', ''),
    ('друге вікно', 'if window_open or not unseen[1] then', 'if not unseen[1] then'),
    ('два файли', '      other.id = nil\n', ''),
    ('доступ на команду', 'elseif by_command then', 'elseif false then'),
    ('основні жести', "file.name:lower() == 'main.json'", 'false'),
    ('чужі списки', "if list and whole(list:length()) > 0 then", 'if false then'),
    ('відкинуті кроки', 'if lost > 0 then', 'if false then'),
    ('незакрита умова', '      if problem then\n        remarks', '      if false then\n        remarks'),
    ('другий прохід', 'if applied > 1 and process(file) then', 'if false then'),
    ('порожній файл', 'if whole(result:getGestures()) == 0 and', 'if false and'),
    ('зауваження', 'entry.failed = remarks[1] and true or nil', 'entry.failed = nil'),
    ('перенесені записи', '        seen[entry.id] = fresh[1].time\n', ''),
]


def passes(path):
    return subprocess.run([LUA, TEST, path], capture_output=True, timeout=120).returncode == 0


def spoiled(folder, number):
    return os.path.join(folder, f'spoiled{number}.lua')


with open(SCRIPT, encoding='utf-8') as file:
    source = file.read()
if not passes(SCRIPT):
    sys.exit('Перевірки не проходять і без псування')
missed = 0
with tempfile.TemporaryDirectory() as folder:
    for number, (name, old, new) in enumerate(MUTANTS):
        if source.count(old) != 1:
            sys.exit('Немає такого місця у скрипті: ' + name)
        with open(spoiled(folder, number), 'w', encoding='utf-8', newline='') as file:
            file.write(source.replace(old, new))
    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda number: not passes(spoiled(folder, number)), range(len(MUTANTS))))
    for (name, _, _), found in zip(MUTANTS, results):
        missed += not found
        print(('помічено' if found else 'НЕ ПОМІЧЕНО') + ': ' + name)
sys.exit(1 if missed else 0)
