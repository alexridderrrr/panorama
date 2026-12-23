#!/bin/zsh
# Compile Panorama.app dans ce dossier.
set -euo pipefail
cd "${0:A:h}"
APP=Panorama.app
BUNDLE_ID=${BUNDLE_ID:-local.panorama.mac}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# L'icône et l'app se compilent en même temps.
(
  swiftc -target arm64-apple-macosx26.0 Tools/MakeIcon.swift -o "$WORK/makeicon"
  "$WORK/makeicon" Resources/Logo.svg "$WORK/AppIcon.iconset"
  iconutil -c icns "$WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
) &
ICON=$!
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx26.0 \
  Sources/*.swift -o "$APP/Contents/MacOS/Panorama"
# Ce petit lecteur est chargé par un outil de macOS : voir Sources/Media.swift.
swiftc -O -swift-version 5 -parse-as-library -emit-library -target arm64-apple-macosx26.0 \
  Tools/NowPlaying.swift -o "$APP/Contents/Resources/NowPlaying.dylib"
wait $ICON

cp Resources/Glyph.svg "$APP/Contents/Resources/"

# Les textes du code sont en français : le fichier français se déduit de l'anglais.
cp -R Resources/en.lproj "$APP/Contents/Resources/"
mkdir "$APP/Contents/Resources/fr.lproj"
sed -E 's/^("([^"\\]|\\.)*") = .*$/\1 = \1;/' Resources/en.lproj/Localizable.strings > "$APP/Contents/Resources/fr.lproj/Localizable.strings"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Panorama</string>
  <key>CFBundleDisplayName</key><string>Panorama</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Panorama</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0</string>
  <key>CFBundleVersion</key><string>8</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Panorama affiche le titre en cours et sa pochette, et commande la lecture.</string>
</dict></plist>
PLIST

codesign --force --sign - "$APP/Contents/Resources/NowPlaying.dylib"
codesign --force --sign - "$APP"
echo "OK : $PWD/$APP"
