#!/bin/zsh
# Проверка на настоящем экране: ./live.sh livetest или ./live.sh bench
cd "${0:A:h}"; mkdir -p build
R="$PWD/build/${1:-livetest}.txt"; rm -f "$R"
open -n build/Снимок.app --args "--${1:-livetest}" "$R"
for i in {1..80}; do [[ -f "$R" ]] && break; sleep 0.5; done
cat "$R"; echo
! grep -q FAIL "$R"
