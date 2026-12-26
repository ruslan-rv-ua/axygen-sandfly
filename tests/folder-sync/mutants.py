"""Псує копію скрипту по одному місцю й дивиться, чи помітять це перевірки.

Запуск: python tests/folder-sync/mutants.py
"""
import os
import subprocess
import sys
import tempfile

sys.stdout.reconfigure(encoding='utf-8')
HERE = os.path.dirname(os.path.abspath(__file__))
LUA = os.environ.get('LUA') or os.path.expanduser('~/AppData/Local/Programs/Lua/bin/lua')
TEST = os.path.join(HERE, 'folder_sync_test.lua')
SCRIPT = os.path.join(HERE, '..', '..', 'scripts', 'folder-sync.lua')

MUTANTS = [
    ('недописаний файл', ' and last_look[file.path] == stamp', ''),
    ('запис до встановлення', '  done[path] = entry\n  save_done()\n  local ok, id', '  local ok, id'),
    ('перевірка коду', '  check_syntax(path, kind, package)\n', ''),
    ('завеликий файл', 'if size > MAX_SIZE[kind] then', 'if false then'),
    ('конфлікт', "if file.name:find('sync-conflict', 1, true) then", 'if false then'),
    ('заміна самого себе', 'if replaced_self then', 'if false then'),
    ('старі помилки', 'seen[id] = seen[id] or os.time() * 1000', ''),
    ('повтор помилки', 'not entry.told[key] and', ''),
    ('межа помилок', ' and entry.count ~= MAX_TOLD', ''),
    ('повтор про біду', "if sf.storage.get('trouble') ~= phrase then", 'if true then'),
    ('повторна спроба командою', '      entry.stamp = nil\n', ''),
    ('видалений файл', '      done[path] = nil\n      forgot = true\n', ''),
    ('довгий журнал', 'if #old <= LOG_KEEP then', 'if true then'),
    ('службові записи', "if item.level ~= 'DEBUG' then", 'if true then'),
    ('вид запису', 'getLevel():name()', 'getLevel()'),
    ('код з архіву', "'UTF-8'):toString()", "'UTF-8')"),
    ('закрите вікно', '      forget_problems(function(item) return shown[item] end)\n', ''),
    ('виправлена помилка', '  forget_problems(function(item) return item.file == file.name end)\n', ''),
    ('друге вікно', 'if window_open or not unseen[1] then', 'if not unseen[1] then'),
    ('два файли', '      other.id = nil\n', ''),
    ('доступ на команду', 'elseif by_command then', 'elseif false then'),
    ('перенесені записи', '        seen[entry.id] = fresh[1].time\n', ''),
]


def passes(path):
    return subprocess.run([LUA, TEST, path], capture_output=True, timeout=120).returncode == 0


with open(SCRIPT, encoding='utf-8') as file:
    source = file.read()
if not passes(SCRIPT):
    sys.exit('Перевірки не проходять і без псування')
missed = 0
with tempfile.TemporaryDirectory() as folder:
    spoiled = os.path.join(folder, 'spoiled.lua')
    for name, old, new in MUTANTS:
        if source.count(old) != 1:
            sys.exit('Немає такого місця у скрипті: ' + name)
        with open(spoiled, 'w', encoding='utf-8', newline='') as file:
            file.write(source.replace(old, new))
        found = not passes(spoiled)
        missed += not found
        print(('помічено' if found else 'НЕ ПОМІЧЕНО') + ': ' + name)
sys.exit(1 if missed else 0)
