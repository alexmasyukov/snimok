#!/bin/zsh
# Самопроверка собранного приложения: пять независимых частей параллельно.
# ./test.sh [папка для картинок]   другую сборку проверяет APP=<путь> ./test.sh
cd "${0:A:h}"
OUT="${1:-build/selftest}"; mkdir -p "$OUT"
BIN="${APP:-build/Снимок.app}/Contents/MacOS/Snimok"
[[ -x "$BIN" ]] || { echo "Нет $BIN, сначала ./build.sh"; exit 1; }
PARTS=(editor scroll ocr tables video)
pids=()
for part in $PARTS; do
  "$BIN" --selftest "$OUT" --part $part > "$OUT/$part.log" 2>&1 & pids+=($!)
done
code=0
for pid in $pids; do wait $pid || code=1; done
for part in $PARTS; do cat "$OUT/$part.log"; done
exit $code
