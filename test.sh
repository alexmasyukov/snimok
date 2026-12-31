#!/bin/zsh
# Самопроверка собранного приложения: три независимые части параллельно.
cd "${0:A:h}"
OUT="${1:-build/selftest}"; mkdir -p "$OUT"
BIN="build/Снимок.app/Contents/MacOS/Snimok"
pids=()
for part in editor scroll ocr; do
  "$BIN" --selftest "$OUT" --part $part > "$OUT/$part.log" 2>&1 & pids+=($!)
done
code=0
for pid in $pids; do wait $pid || code=1; done
cat "$OUT"/{editor,scroll,ocr}.log
exit $code
