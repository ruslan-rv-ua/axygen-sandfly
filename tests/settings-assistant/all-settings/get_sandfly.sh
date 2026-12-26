#!/bin/bash
# Завантажує з GitHub лише потрібні частини коду SandFly, близько 50 МБ.
# Запуск: bash get_sandfly.sh <нова папка> [коміт]
set -e
TARGET="$1"
COMMIT="${2:-f585bf28a5b26beba5dd24e7a8e4099ff1b3abdd}"
[ -n "$TARGET" ] || { echo "Вкажіть нову папку"; exit 1; }
[ -e "$TARGET" ] && { echo "Папка $TARGET уже є, нічого не роблю"; exit 1; }
git clone --quiet --filter=blob:none --no-checkout https://github.com/aaron-gh/SandFly.git "$TARGET"
cd "$TARGET"
git config core.autocrlf false
git sparse-checkout set --no-cone \
  'screenreader/src/main/java/**' 'screenreader/src/phone/java/**' \
  'screenreader/src/*/res/xml/**' 'screenreader/src/*/res/values/**' 'screenreader/src/*/res/values-uk/**' \
  'utils/src/main/java/**' 'utils/src/main/res/values/**' 'utils/src/main/res/values-uk/**' \
  'braille/**/src/*/res/xml/**' 'braille/**/src/*/res/values/**' 'braille/**/src/*/res/values-uk/**' \
  'braille/**/src/*/java/**/settings/**'
git checkout --quiet "$COMMIT"
git log -1 --format='Готово: %h від %cI'
