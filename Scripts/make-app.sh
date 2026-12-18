#!/usr/bin/env bash
#
# Baut CameraBridge.app: kompiliert die Swift-Binary (release), stellt das .app-Bundle zusammen
# (inkl. gebündelter Node-Laufzeit) und signiert es von innen nach außen.
#
# Voraussetzung: Scripts/bundle-runtime.sh wurde ausgeführt (./Runtime existiert).
#
# Env-Overrides:
#   CODESIGN_IDENTITY   Signatur-Identität. Standard: "nicx Selfsign" (falls im Schlüsselbund),
#                       sonst ad-hoc ("-"). Ad-hoc lässt macOS Berechtigungen bei jedem Build vergessen.
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUNTIME="$ROOT/Runtime"
APP="$ROOT/dist/CameraBridge.app"
ENTITLEMENTS="$ROOT/Resources/CameraBridge.entitlements"

if [[ -z "${CODESIGN_IDENTITY:-}" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"nicx Selfsign"'; then
    CODESIGN_IDENTITY="nicx Selfsign"
  else
    CODESIGN_IDENTITY="-"
  fi
fi
IDENTITY="$CODESIGN_IDENTITY"

# Läuft die App aus genau diesem dist/, würde der Build ihr das Bundle unter den Füßen löschen.
RUNNING="$(pgrep -f "$APP/Contents/MacOS/CameraBridge" || true)"
if [[ -n "$RUNNING" ]]; then
  echo "ABBRUCH: CameraBridge läuft gerade aus $ROOT/dist (PID: ${RUNNING//$'\n'/ })." >&2
  echo "         Erst die App beenden (Menüleiste -> Camera Bridge beenden), dann erneut bauen." >&2
  exit 1
fi

# Der Keystone-Dienst (LaunchDaemon) und seine ffmpeg-Prozesse laufen aus diesem Bundle: ein Neubau würde
# ihnen die Dateien unter den Füßen löschen und das Signieren scheitern lassen.
KS="$(pgrep -f "$APP/Contents/Resources/Runtime/python" || true)"
if [[ -n "$KS" ]]; then
  echo "ABBRUCH: Der Keystone-Dienst läuft aus $APP (PID: ${KS//$'\n'/ })." >&2
  echo "         Erst stoppen:  sudo launchctl bootout system/app.camerabridge.keystone" >&2
  echo "         Nach dem Bau neu starten: sudo launchctl bootstrap system /Library/LaunchDaemons/app.camerabridge.keystone.plist" >&2
  exit 1
fi

if [[ ! -x "$RUNTIME/node/bin/node" ]]; then
  echo "error: $RUNTIME/node nicht gefunden – erst Scripts/bundle-runtime.sh ausführen." >&2
  exit 1
fi

echo "==> Release-Binary bauen"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/CameraBridge"

echo "==> App-Bundle zusammenstellen"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$BIN" "$APP/Contents/MacOS/CameraBridge"
cp -R "$RUNTIME" "$APP/Contents/Resources/Runtime"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] && cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/" || true

echo "==> Signieren (Identität: $IDENTITY)"
sign() {
  codesign --force --options runtime --timestamp=none --entitlements "$ENTITLEMENTS" -s "$IDENTITY" "$1"
}
echo "    Node-Binary…"
sign "$APP/Contents/Resources/Runtime/node/bin/node"
# Native Node-Module (.node) in den npm-Abhängigkeiten, falls vorhanden
while IFS= read -r -d '' f; do sign "$f"; done < <(find "$APP/Contents/Resources/Runtime/onvif-server" -type f \( -name '*.node' -o -name '*.dylib' \) -print0)
# Python, Keystone-Module und ffmpeg bleiben bewusst mit ihrer ursprünglichen Signatur: wird die
# Python-Binary neu signiert (andere Kennung, Hardened Runtime), gilt die macOS-Freigabe „Lokales
# Netzwerk“ nicht mehr, und Keystone erreicht Protect nicht ("No route to host").
echo "    App-Binary…"
sign "$APP/Contents/MacOS/CameraBridge"
echo "    Bundle…"
sign "$APP"

echo "==> Signatur prüfen"
codesign --verify --strict --verbose=2 "$APP" 2>&1 | tail -3 || true

echo "==> Fertig: $APP"
echo "    Starten mit: open \"$APP\"   (Kamera-Symbol in der Menüleiste)"
