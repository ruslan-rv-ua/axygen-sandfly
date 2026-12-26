#!/bin/bash
# run_all.sh: усі сценарії, кожен в окремому процесі, по 8 одночасно
export LUA="${LUA:-$HOME/AppData/Local/Programs/Lua/bin/lua}"
export SCRIPT="${SCRIPT:-../../scripts/settings-assistant.lua}"
cd "$(dirname "$0")"
one() {
  case $1 in
    no_java) export NO_JAVA=1;;
    big_phone) export FILLER=700 COMMANDS=740;;
  esac
  "$LUA" assistant_test.lua "$SCRIPT" "$1" 2>&1 | head -${LINES_MAX:-26}
}
export -f one
"$LUA" assistant_test.lua "$SCRIPT" list | tr -d '\r' | xargs -P 8 -I{} bash -c 'one "$1" > "out_$1.txt"' _ {}
cat out_*.txt | grep -v '^ДОБРЕ'
echo "Разом: добре $(cat out_*.txt | grep -c '^ДОБРЕ'), збоїв $(cat out_*.txt | grep -c '^ЗБІЙ')"
rm -f out_*.txt
