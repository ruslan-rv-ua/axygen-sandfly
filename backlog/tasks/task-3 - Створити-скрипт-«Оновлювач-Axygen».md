---
id: TASK-3
title: Створити скрипт «Оновлювач Axygen»
status: In Progress
assignee: []
created_date: '2026-12-26T05:36:18Z'
updated_date: '2026-12-26T05:43:48Z'
field_updated_at:
  content: '2026-12-26T05:43:48.625Z'
labels: []
dependencies: []
documentation:
  - doc-1
  - doc-5
decisions:
  - decision-1
  - decision-2
  - decision-3
  - decision-4
modified_files:
  - scripts/update-axygen.lua
  - scripts/update-axygen.md
  - scripts/README.md
  - tests/update-axygen/update_axygen_test.lua
ordinal: 3000
workflow_history:
  - at: '2026-12-26T05:36:19Z'
    status: In Progress
  - at: '2026-12-26T05:39:29Z'
    checked: {ac: [1, 2, 3], dod: [1, 2, 3]}
---

## Description

<!-- SECTION:DESCRIPTION:BEGIN -->
«Оновлювач» оновлює всі встановлені скрипти з усіх джерел, бо перевірка SandFly іншого не вміє. Власник хоче окремий скрипт, який оновлює лише скрипти з цього репозиторію. До того ж SandFly не оновлює скриптів, які вперше встановлено з файлу або через «Синхронізацію з папкою»: вона не знає їхнього джерела.
<!-- SECTION:DESCRIPTION:END -->

## Acceptance Criteria
<!-- AC:BEGIN -->
- [x] #1 Команда оновлює лише встановлені скрипти, чий id починається з axygen., і лише з цього репозиторію
- [x] #2 Скрипт із помилкою в новому коді лишається старим, а причину сказано
- [x] #3 Нові дозволи надано без питань і названо в результаті
- [ ] #4 Скрипт оновлює сам себе й каже результат
- [ ] #5 Перевірено на телефоні
<!-- AC:END -->

## Definition of Done
<!-- DOD:BEGIN -->
- [x] #1 Опис скрипту й таблицю в scripts/README.md оновлено, якщо зміна їх стосується
- [x] #2 Перевірки на комп'ютері пройшли
- [x] #3 Сказано, що саме перевірено на телефоні, а що ні
<!-- DOD:END -->

## Implementation Plan

<!-- SECTION:PLAN:BEGIN -->
1. Скрипт scripts/update-axygen.lua: файл кожного встановленого скрипту axygen.* завантажує через sf.fetch, порівнює версію, перевіряє синтаксис, встановлює через ScriptStore. Себе оновлює останнім.
2. Перевірки в tests/update-axygen на підставному телефоні.
3. Опис, рядок у scripts/README.md, документ із рішеннями.
4. Викласти на GitHub, далі власник перевіряє на телефоні.
<!-- SECTION:PLAN:END -->

## Implementation Notes

<!-- SECTION:NOTES:BEGIN -->
Скрипт, опис і перевірки готові, викладено на GitHub. На комп'ютері: 37 перевірок без збоїв, усі 24 навмисні поломки помічено. На телефоні ще нічого не перевірено, перелік того, що перевірити, — у doc-5.

На телефоні: команда працює, завантаження й порівняння версій теж, результат «Нових версій немає» сказано. Встановлення нової версії й оновлення самого себе ще не перевірено.
<!-- SECTION:NOTES:END -->
