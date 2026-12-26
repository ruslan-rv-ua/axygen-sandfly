---
id: decision-1
title: Підтримуємо лише останні збірки SandFly
date: '2026-12-26T03:30:37Z'
status: accepted
---
## Context

<!-- SECTION:CONTEXT:BEGIN -->
SandFly швидко змінюється, а власник користується лише останніми збірками.
<!-- SECTION:CONTEXT:END -->

## Decision

<!-- SECTION:DECISION:BEGIN -->
Скрипти пишемо для останніх збірок SandFly. Довідник і код читаємо з гілки master.
<!-- SECTION:DECISION:END -->

## Consequences

<!-- SECTION:CONSEQUENCES:BEGIN -->
Сумісності зі старішими версіями, зокрема 0.8.0, не пропонуємо й окремо не перевіряємо. Якщо скрипт не може працювати на старій збірці, він каже про це зрозумілими словами, а опис називає потрібну збірку.
<!-- SECTION:CONSEQUENCES:END -->

## Alternatives

<!-- SECTION:ALTERNATIVES:BEGIN -->
Підтримувати й 0.8.0.
<!-- SECTION:ALTERNATIVES:END -->

