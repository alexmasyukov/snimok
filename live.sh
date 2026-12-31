#!/bin/zsh
# Проверка на настоящем экране: ./live.sh livetest или ./live.sh bench
# Другую сборку проверяет APP=<путь> ./live.sh livetest
cd "${0:A:h}"; mkdir -p build
APP="${APP:-build/Снимок.app}"
[[ -d "$APP" ]] || { echo "Нет $APP, сначала ./build.sh"; exit 1; }
R="$PWD/build/${1:-livetest}.txt"; rm -f "$R"
open -n "$APP" --args "--${1:-livetest}" "$R"
for i in {1..240}; do [[ -f "$R" ]] && break; sleep 0.5; done
[[ -f "$R" ]] || { echo "FAIL  приложение не ответило за 2 минуты"; exit 1; }
cat "$R"; echo
! grep -q FAIL "$R"
