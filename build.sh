#!/bin/zsh
# ./build.sh          собрать build/Снимок.app
# ./build.sh install  собрать и перенести в «Программы»
# ./build.sh release  собрать build/release/Snimok-<версия>.zip для публикации
set -euo pipefail
cd "${0:A:h}"
VERSION="1.1.0"
MODE="${1:-}"
OUT="build"
[[ "$MODE" == release ]] && OUT="build/release"
# Новая сборка заменяет прошлую только целиком: ошибка компиляции ничего не ломает.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Снимок.app"
mkdir -p "$OUT" "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns LICENSE "$APP/Contents/Resources/"
swiftc -O -wmo -swift-version 6 -target arm64-apple-macosx15.0 Sources/**/*.swift -o "$APP/Contents/MacOS/Snimok"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Snimok</string>
<key>CFBundleIdentifier</key><string>local.snimok</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Снимок</string>
<key>CFBundleDisplayName</key><string>Снимок</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
# Постоянная подпись, чтобы доступ к экрану не слетал после пересборки.
# В сертификате разработчика записана личная почта, поэтому релиз подписывается без него.
ID=""
[[ "$MODE" == release ]] || ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"

# Копия одна: после переноса в «Программы» в build её не остаётся, иначе Spotlight находил бы две.
if [[ "$MODE" == install ]]; then
  OUT="/Applications"
  rm -rf "build/Снимок.app"
fi
rm -rf "$OUT/Снимок.app"
mv "$APP" "$OUT/"
if [[ "$MODE" == release ]]; then
  rm -f "$OUT/Snimok-$VERSION.zip"
  ditto -c -k --keepParent "$OUT/Снимок.app" "$OUT/Snimok-$VERSION.zip"
  echo "Готово: $PWD/$OUT/Snimok-$VERSION.zip"
else
  echo "Готово: ${${OUT:#/*}:+$PWD/}$OUT/Снимок.app"
fi
