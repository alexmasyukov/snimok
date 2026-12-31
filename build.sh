#!/bin/zsh
# Собирает build/Снимок.app. С аргументом install ещё и копирует его в /Applications.
set -euo pipefail
cd "${0:A:h}"
APP="build/Снимок.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
swiftc -O -swift-version 5 -target arm64-apple-macosx15.0 Sources/*.swift -o "$APP/Contents/MacOS/Snimok"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Snimok</string>
<key>CFBundleIdentifier</key><string>local.snimok</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Снимок</string>
<key>CFBundleDisplayName</key><string>Снимок</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
# Постоянная подпись, чтобы доступ к экрану не слетал после пересборки.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
if [[ "${1:-}" == install ]]; then
  rm -rf "/Applications/Снимок.app"
  cp -R "$APP" /Applications/
  echo "Установлено в /Applications/Снимок.app"
else
  echo "Готово: $PWD/$APP"
fi
