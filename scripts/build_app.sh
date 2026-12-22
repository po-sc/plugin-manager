#!/bin/bash
# Собирает «Plugin Manager.app» (universal: arm64 + x86_64), подписывает ad-hoc и пакует в PluginManager.zip.
# Использование: scripts/build_app.sh [версия]   (по умолчанию — из тега v*, иначе 1.0.0)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  VERSION="$(git describe --tags --exact-match 2>/dev/null | sed 's/^v//' || true)"
fi
if [ -z "$VERSION" ]; then
  # Не на теге: «последний тег-dev» (например 2.0.0-dev) — такая сборка считает себя старше релиза 2.0.0.
  LAST="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)"
  VERSION="${LAST:-0.0.0}-dev"
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

APP_NAME="Plugin Manager"
DIST="dist"
APP="$DIST/$APP_NAME.app"

echo "→ swift build (release, universal), версия $VERSION ($BUILD_NUMBER)"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/PluginManager"

echo "→ $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ru.lproj"
cp "$BIN" "$APP/Contents/MacOS/PluginManager"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# ru.lproj — чтобы стандартные меню (Правка, Окно) были на русском
printf '"CFBundleName" = "Plugin Manager";\n' > "$APP/Contents/Resources/ru.lproj/InfoPlist.strings"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>com.poscripty.pluginmanager</string>
  <key>CFBundleExecutable</key><string>PluginManager</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>ru</string>
  <key>CFBundleLocalizations</key><array><string>ru</string></array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSDocumentsFolderUsageDescription</key><string>Чтобы найти пресеты плагинов в папке «Документы» (они показываются без галочки, решаешь ты).</string>
  <key>NSMusicFolderUsageDescription</key><string>Чтобы найти пресеты и настройки плагинов в папке «Музыка».</string>
  <key>NSDesktopFolderUsageDescription</key><string>Чтобы найти данные плагинов, если они лежат на Рабочем столе.</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 poscripty</string>
</dict>
</plist>
PLIST

echo "→ codesign (ad-hoc)"
codesign --force --deep -s - "$APP"
codesign --verify --deep "$APP"

echo "→ $DIST/PluginManager.zip"
rm -f "$DIST/PluginManager.zip"
ditto -c -k --keepParent "$APP" "$DIST/PluginManager.zip"

lipo -archs "$APP/Contents/MacOS/PluginManager"
ls -lh "$DIST/PluginManager.zip"
echo "Готово: $APP"
