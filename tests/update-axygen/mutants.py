"""Псує скрипт в одному місці й дивиться, чи помітять це перевірки. Запускати з кореня репозиторію."""
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

SCRIPT = 'scripts/update-axygen.lua'
TEST = 'tests/update-axygen/update_axygen_test.lua'
MUTANTS = [
    ('чіпає чужі скрипти', "id:match('^axygen%.([%w-]+)$')", "id:match('([%w-]+)$')"),
    ('себе не останнім', "if id == manifest.id then\n        own = script\n      else", "if false then\n      else"),
    ('встановлює ту саму версію', ':getVersion()) <= 0', ':getVersion()) < 0'),
    ('не дивиться на id у файлі', 'new:getId() ~= script.id', 'false'),
    ('не дивиться на версію SandFly', "~= 'COMPATIBLE'", "== 'немає'"),
    ('не перевіряє синтаксису', 'if problem then', 'if false then'),
    ('дробове число для getString', 'math.tointeger(added:next():getText())', 'added:next():getText()'),
    ('не каже про нові дозволи', 'if permissions[1] then', 'if false then'),
    ('після обриву пробує далі', 'if not offline then', 'if true then'),
    ('404 вважає помилкою', "response.status == 404 and", 'false and'),
    ('не каже про 404 для себе', '== 404 and script.id ~= manifest.id', '== 404'),
    ('не каже про збій GitHub', "fail(script, 'GitHub відповів помилкою ' .. response.status)", ''),
    ('не зберігає результату для себе', "sf.storage.set('result', report(updated, permissions, failed))", ''),
    ('лишає результат після невдачі', "          sf.storage.remove('result')\n          updated", '          updated'),
    ('каже результат двічі', "if result then\n  sf.storage.remove('result')", 'if result then'),
    ('невдалий рахує оновленим', 'updated[before[1] + 1] = nil', ''),
    ('дозволи невдалого в результаті', '            permissions[n] = nil\n', ''),
    ('помилки без вікна', 'failed[1] ~= nil or #updated > MAX_SPOKEN', '#updated > MAX_SPOKEN'),
    ('довге без вікна', '#updated > MAX_SPOKEN', 'false'),
    ('мовчить без вікна', '    if shown then\n      return', '    if true then\n      return'),
    ('друга перевірка водночас', 'if not running then', 'if true then'),
    ('не нагадує', "sf.speak('Ще перевіряю') end, REMIND_MS", 'end, REMIND_MS'),
    ('не помічає вимкненого java', 'if not java then', 'if false then'),
    ('не каже про вимкнений інтернет', "find('network permission', 1, true)", "find('немає', 1, true)"),
]


def run(mutant):
    name, old, new = mutant
    if source.count(old) != 1:
        return False, f'НЕ ЗНАЙДЕНО в скрипті: {name}'
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, 'mutant.lua')
        with open(path, 'w', encoding='utf-8', newline='') as file:
            file.write(source.replace(old, new))
        try:
            caught = subprocess.run(['lua', TEST, path], capture_output=True, timeout=5).returncode != 0
        except subprocess.TimeoutExpired:
            caught = True
    return caught, ('помічено: ' if caught else 'НЕ ПОМІЧЕНО: ') + name


sys.stdout.reconfigure(encoding='utf-8')
with open(SCRIPT, encoding='utf-8', newline='') as file:
    source = file.read().replace('\r\n', '\n')
with ThreadPoolExecutor(8) as pool:
    results = list(pool.map(run, MUTANTS))
print('\n'.join(text for _, text in results))
sys.exit(0 if all(caught for caught, _ in results) else 1)
