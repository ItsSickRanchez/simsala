#!/bin/zsh
# Baut "Simsala.app" (Apple Silicon + Intel) und installiert sie nach ~/Applications.
#   ./build.sh            bauen + lokal installieren
#   ./build.sh --no-install  nur bauen
set -e
[[ -n "$OVERLAY" ]] && OVERLAY="${OVERLAY:A}"
ENV_SIGN_ID="$SIGN_ID"   # SIGN_ID von außen (z. B. SIGN_ID="Mein Zertifikat" ./build.sh) schlägt build.env
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
APP="build/Simsala.app"
FLAGS=(-D PUBLIC); BUNDLE_ID="app.simsala.mac"
# Eigene Ausgabe: OVERLAY=/ordner ./build.sh – der Ordner enthält Edition.swift, Skills.swift und optional build.env
# (z. B. BUNDLE_ID=…, FLAGS=(), SIGN_ID=…). Ohne OVERLAY entsteht die öffentliche Ausgabe.
SRC_EDITION=Edition.swift; SRC_SKILLS=Skills.swift; EXTRA_SOURCES=(); WISSEN_DIR=""
# build.env darf außerdem EXTRA_SOURCES=(…) (weitere Swift-Dateien) und WISSEN_DIR=… (Wissen, das in die App kommt) setzen.
if [[ -n "$OVERLAY" ]]; then
  SRC_EDITION="$OVERLAY/Edition.swift"; SRC_SKILLS="$OVERLAY/Skills.swift"
  [[ -f "$OVERLAY/build.env" ]] && source "$OVERLAY/build.env"
fi
[[ -n "$ENV_SIGN_ID" ]] && SIGN_ID="$ENV_SIGN_ID"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/tmp

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 -target $ARCH-apple-macos14.0 "${FLAGS[@]}" \
    ClaudePointer.swift Signals.swift "$SRC_EDITION" "$SRC_SKILLS" "${EXTRA_SOURCES[@]}" Wissen.swift Situations.swift Actions.swift Native.swift Sense.swift Describe.swift Extras.swift Setup.swift RouteTest.swift -o build/tmp/Simsala-$ARCH
done
lipo -create build/tmp/Simsala-arm64 build/tmp/Simsala-x86_64 -output "$APP/Contents/MacOS/Simsala"

# App-Icon
ICONSET=build/tmp/AppIcon.iconset; mkdir -p $ICONSET
swift tools/make-icon.swift build/tmp/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/tmp/icon.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/tmp/icon.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $ICONSET -o "$APP/Contents/Resources/AppIcon.icns"
cp -R logos "$APP/Contents/Resources/Logos"
[[ -n "$WISSEN_DIR" && -d "$WISSEN_DIR" ]] && cp -R "$WISSEN_DIR" "$APP/Contents/Resources/wissen"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Simsala</string>
  <key>CFBundleDisplayName</key><string>Simsala</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Simsala</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>Damit Simsala Termine aus deiner Auswahl in deinen Kalender eintragen kann.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>Damit Simsala Aufgaben aus deiner Auswahl als Erinnerung anlegen kann.</string>
  <key>NSMicrophoneUsageDescription</key><string>Damit du Claude deine Frage sagen kannst, statt sie zu tippen.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>Simsala wandelt deine gesprochene Frage auf dem Mac in Text um.</string>
  <key>NSScreenCaptureUsageDescription</key><string>Simsala macht einen Screenshot der Stelle, auf die du zeigst.</string>
</dict></plist>
PLIST
rm -rf build/tmp
# Signatur: macOS hängt Bedienungshilfen und Bildschirmaufnahme an die Signatur. Mit einem festen Zertifikat
# bleiben die Freigaben über Updates erhalten; ad hoc ändert sich die Signatur bei jedem Build, und die alten
# Einträge in den Systemeinstellungen gelten nicht mehr (Schalter „an“, Haken wird nie grün).
# Reihenfolge: SIGN_ID (von außen oder aus build.env) → sonst irgendein festes Zertifikat auf diesem Mac → ad hoc.
IDS=$(security find-identity -v -p codesigning 2>/dev/null)
if [[ -n "$SIGN_ID" ]] && grep -q "\"$SIGN_ID\"" <<< "$IDS"; then
  USE_ID="$SIGN_ID"
else
  USE_ID=$(sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) ".*"$/\1/p' <<< "$IDS" | head -1)
  NAME=$(sed -n 's/^ *[0-9]*) [0-9A-F]\{40\} "\(.*\)"$/\1/p' <<< "$IDS" | head -1)
  [[ -n "$SIGN_ID" ]] && echo "⚠ Zertifikat „$SIGN_ID“ fehlt auf diesem Mac."
  [[ -n "$USE_ID" ]] && echo "  Signiere stattdessen fest mit „$NAME“ (Freigaben bleiben über Updates erhalten)."
fi
if [[ -n "$USE_ID" ]]; then
  codesign --force --deep -s "$USE_ID" "$APP"
else
  codesign --force --deep -s - "$APP"
  echo "⚠ Kein Signatur-Zertifikat gefunden: ad hoc signiert. Nach jedem Build Freigaben neu erteilen"
  echo "  (Simsala löscht die alten Einträge beim Start selbst). Dauerhaft: Zertifikat anlegen, siehe README."
fi
echo "✓ Gebaut: $APP (v$VERSION)"

if [[ "$1" != "--no-install" ]]; then
  # Nach /Applications (dort findet Spotlight die App), nur ohne Schreibrecht nach ~/Applications.
  # Es bleibt genau eine Kopie liegen – zwei Kopien verwirren Spotlight und die Freigabe-Liste.
  DEST=/Applications; [[ -w "$DEST" ]] || { DEST=~/Applications; mkdir -p "$DEST"; }
  # Laufende App erst beenden: eine ausgetauschte Datei unter laufender App kostet sie die Bedienungshilfen-Rechte
  WAS_RUNNING=0; if pgrep -x Simsala >/dev/null; then WAS_RUNNING=1; pkill -x Simsala; sleep 1; fi
  for D in /Applications ~/Applications; do
    [[ -d "$D/Simsala.app" ]] && /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$D/Simsala.app/Contents/Info.plist" 2>/dev/null | grep -qx "$BUNDLE_ID" && rm -rf "$D/Simsala.app"
  done
  cp -R "$APP" "$DEST/"
  echo "✓ Installiert: $DEST/Simsala.app"
  if [[ $WAS_RUNNING == 1 ]]; then open "$DEST/Simsala.app"; echo "✓ Neu gestartet"; fi
fi
