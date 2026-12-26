#!/bin/bash
# Питає скрипт про всі налаштування SandFly у двох станах і порівнює з тим, що показує екран.
# Потім просить його змінити кожне налаштування й кожен жест, перевіряє записане і все скасовує.
# bash run.sh        підсумок
# bash run.sh list   ще й кожен пункт, значення якого скрипт не назвав
# Інший файл скрипту: SCRIPT="шлях" bash run.sh
cd "$(dirname "$0")"
LUA="${LUA:-$HOME/AppData/Local/Programs/Lua/bin/lua}"
SCRIPT="${SCRIPT:-../../../scripts/settings-assistant.lua}"
# Тут перевіряємо зміст відповідей, а не швидкість, тому телефон не сповільнено.
export SLOW=0.01
for state in never opened; do "$LUA" ask_all.lua "$SCRIPT" $state > said_$state.tsv & done
wait
python report.py "$@"
echo "===== команда на клавіші гучності, має бути названо клавішу"
"$LUA" volume_key.lua "$SCRIPT" | grep 'Описати зображення'
rm -f said_never.tsv said_opened.tsv
PARTS=6
for part in $(seq 0 $((PARTS - 1))); do
  export PART="$part $PARTS"
  for state in never opened; do "$LUA" change_all.lua "$SCRIPT" $state > part_${state}_$part.tsv 2>&1 & done
  GESTURES=1 "$LUA" change_all.lua "$SCRIPT" never > part_gestures_$part.tsv 2>&1 &
done
wait
for name in never opened gestures; do cat part_${name}_*.tsv | sort -n > changed_$name.tsv; done
rm -f part_*.tsv
python change_report.py
[ -n "$KEEP" ] || rm -f changed_*.tsv
