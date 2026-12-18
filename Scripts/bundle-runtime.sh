#!/usr/bin/env bash
#
# Lädt die Laufzeit, die in die .app gebündelt wird, nach ./Runtime:
#   Runtime/node/bin/node        Node.js (offizielles nodejs.org-Release, SHA-256 geprüft)
#   Runtime/onvif-server/        daniela-hase/onvif-server (MIT) auf festem Commit + npm-Abhängigkeiten
#   Runtime/python/              CPython 3.13 (python-build-standalone, relocatable)
#   Runtime/keystone/            seeARMS/keystone (Apache-2.0) auf festem Commit + pip-Abhängigkeiten (--target)
#   Runtime/ffmpeg/ffmpeg        statisches ffmpeg – NICHT hier geladen, siehe Scripts/fetch-ffmpeg.sh
#
# Keine Homebrew-Abhängigkeit: Node kommt direkt von nodejs.org, npm läuft mit dem heruntergeladenen Node.
#
# Env-Overrides:
#   NODE_VERSION    Node-Release            (Standard: v26.15.1)
#   ONVIF_COMMIT    Commit von onvif-server (Standard: 7aa2c541b67b1a2760887a1706d7a5e45e5ae1a4)
#   PBS_RELEASE / PY_VERSION   python-build-standalone-Release und CPython-Version (Standard: 20260610 / 3.13.14)
#   KEYSTONE_COMMIT Commit von keystone   (Standard: 069b8d4c5c7ded883f78bd17e1c81a9ceb275ccf)
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RUNTIME="$ROOT/Runtime"

NODE_VERSION="${NODE_VERSION:-v26.15.1}"
ONVIF_COMMIT="${ONVIF_COMMIT:-7aa2c541b67b1a2760887a1706d7a5e45e5ae1a4}"

PBS_RELEASE="${PBS_RELEASE:-20260610}"
PY_VERSION="${PY_VERSION:-3.13.14}"   # Keystone unterstützt nur CPython 3.12/3.13
KEYSTONE_COMMIT="${KEYSTONE_COMMIT:-069b8d4c5c7ded883f78bd17e1c81a9ceb275ccf}"

case "$(uname -m)" in
  arm64) NODE_ARCH=arm64 ;;
  x86_64) NODE_ARCH=x64 ;;
  *) echo "error: unbekannte Architektur $(uname -m)" >&2; exit 1 ;;
esac

TARBALL="node-${NODE_VERSION}-darwin-${NODE_ARCH}.tar.gz"
BASE="https://nodejs.org/dist/${NODE_VERSION}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> Node ${NODE_VERSION} (${NODE_ARCH}) laden"
curl -fSL "$BASE/$TARBALL" -o "$WORK/$TARBALL"
curl -fSL "$BASE/SHASUMS256.txt" -o "$WORK/SHASUMS256.txt"

echo "==> SHA-256 prüfen"
EXPECTED="$(grep " ${TARBALL}\$" "$WORK/SHASUMS256.txt" | awk '{print $1}')"
ACTUAL="$(shasum -a 256 "$WORK/$TARBALL" | awk '{print $1}')"
if [[ -z "$EXPECTED" || "$EXPECTED" != "$ACTUAL" ]]; then
  echo "error: Prüfsumme stimmt nicht (erwartet '$EXPECTED', erhalten '$ACTUAL')." >&2
  exit 1
fi
echo "    ok ($ACTUAL)"

echo "==> Node entpacken"
tar -xzf "$WORK/$TARBALL" -C "$WORK"
NODE_DIR="$WORK/node-${NODE_VERSION}-darwin-${NODE_ARCH}"

echo "==> onvif-server (Commit ${ONVIF_COMMIT:0:7}) laden"
git clone --quiet https://github.com/daniela-hase/onvif-server.git "$WORK/onvif-server"
git -C "$WORK/onvif-server" checkout --quiet "$ONVIF_COMMIT"

echo "==> Anpassung: Kameraname als ONVIF-Modell melden"
# onvif-server meldet jedem Gerät das Modell "Cardinal"; Protect leitet daraus den Standardnamen ab
# ("Onvif Cardinal") – alle Kameras hießen gleich. Mit dem Namen aus der Konfiguration als Modell
# heißt jede Kamera bei der Aufnahme schon richtig.
sed -i '' "s/Model: 'Cardinal',/Model: this.config.name,/" "$WORK/onvif-server/src/onvif-server.js"
if ! grep -q "Model: this.config.name," "$WORK/onvif-server/src/onvif-server.js"; then
  echo "error: Namens-Anpassung ließ sich nicht anwenden (onvif-server geändert?)." >&2
  exit 1
fi

echo "==> npm-Abhängigkeiten installieren (ohne Skripte)"
( cd "$WORK/onvif-server" && PATH="$NODE_DIR/bin:/usr/bin:/bin" "$NODE_DIR/bin/node" "$NODE_DIR/lib/node_modules/npm/bin/npm-cli.js" install --omit=dev --ignore-scripts --no-audit --no-fund --loglevel=error )

echo "==> CPython ${PY_VERSION} laden (python-build-standalone ${PBS_RELEASE})"
[[ "$(uname -m)" == arm64 ]] || { echo "error: Python-Teil nur für Apple Silicon." >&2; exit 1; }
PY_ASSET="cpython-${PY_VERSION}+${PBS_RELEASE}-aarch64-apple-darwin-install_only.tar.gz"
PBS_BASE="https://github.com/astral-sh/python-build-standalone/releases/download/${PBS_RELEASE}"
curl -fSL "$PBS_BASE/$PY_ASSET" -o "$WORK/$PY_ASSET"
curl -fSL "$PBS_BASE/SHA256SUMS" -o "$WORK/PBS_SHA256SUMS"
PY_EXPECTED="$(grep " ${PY_ASSET}\$" "$WORK/PBS_SHA256SUMS" | awk '{print $1}')"
PY_ACTUAL="$(shasum -a 256 "$WORK/$PY_ASSET" | awk '{print $1}')"
if [[ -z "$PY_EXPECTED" || "$PY_EXPECTED" != "$PY_ACTUAL" ]]; then
  echo "error: Python-Prüfsumme stimmt nicht (erwartet '$PY_EXPECTED', erhalten '$PY_ACTUAL')." >&2; exit 1
fi
echo "    ok ($PY_ACTUAL)"
mkdir -p "$WORK/py" && tar -xzf "$WORK/$PY_ASSET" -C "$WORK/py"

echo "==> Keystone (Commit ${KEYSTONE_COMMIT:0:7}) laden und mit Abhängigkeiten installieren"
git clone --quiet https://github.com/seeARMS/keystone.git "$WORK/keystone-src"
git -C "$WORK/keystone-src" checkout --quiet "$KEYSTONE_COMMIT"
"$WORK/py/python/bin/python3" -m pip install --quiet --disable-pip-version-check --no-compile \
  --target "$WORK/keystone-site" "$WORK/keystone-src"

echo "==> Laufzeit zusammenstellen"
rm -rf "$RUNTIME"
mkdir -p "$RUNTIME/node/bin" "$RUNTIME/onvif-server"
cp "$NODE_DIR/bin/node" "$RUNTIME/node/bin/node"
cp "$NODE_DIR/LICENSE" "$RUNTIME/node/LICENSE"
( cd "$WORK/onvif-server" && cp -R main.js package.json src wsdl resources node_modules LICENSE "$RUNTIME/onvif-server/" )
[[ -f "$WORK/onvif-server/package-lock.json" ]] && cp "$WORK/onvif-server/package-lock.json" "$RUNTIME/onvif-server/" || true
echo "${ONVIF_COMMIT}" > "$RUNTIME/onvif-server/COMMIT"

cp -R "$WORK/py/python" "$RUNTIME/python"
rm -rf "$RUNTIME/python/lib/python3.13/test" "$RUNTIME/python/lib/python3.13/idlelib" \
       "$RUNTIME/python/lib/python3.13/tkinter" "$RUNTIME/python/share" 2>/dev/null || true
cp -R "$WORK/keystone-site" "$RUNTIME/keystone"
cp "$WORK/keystone-src/LICENSE" "$WORK/keystone-src/NOTICE" "$RUNTIME/keystone/" 2>/dev/null || true
echo "${KEYSTONE_COMMIT}" > "$RUNTIME/keystone/COMMIT"
find "$RUNTIME/python" "$RUNTIME/keystone" -type d -name '__pycache__' -prune -exec rm -rf {} + 2>/dev/null || true

echo "==> Selbsttest"
"$RUNTIME/node/bin/node" --version
( cd "$RUNTIME/onvif-server" && "$RUNTIME/node/bin/node" main.js --version )
PYTHONPATH="$RUNTIME/keystone" "$RUNTIME/python/bin/python3" -m keystone.cli --version

echo "==> Fertig: $RUNTIME ($(du -sh "$RUNTIME" | cut -f1))"
