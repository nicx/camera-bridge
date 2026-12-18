#!/usr/bin/env bash
#
# Legt ein statisches ffmpeg nach Runtime/ffmpeg/ffmpeg (Keystone braucht es für Frames, Audio und den
# AI-Port-Relay; libx264 für Ereignis-Clips). Die Quelle ist bewusst NICHT fest eingebaut: ein ffmpeg-Binary
# ist ausführbarer Fremdcode, daher muss die Quelle ausdrücklich gewählt und per SHA-256 festgelegt werden.
#
#   FFMPEG_URL      Download-URL (zip oder tar.gz mit dem ffmpeg-Binary)
#   FFMPEG_SHA256   erwartete SHA-256 des Downloads
#
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${FFMPEG_URL:?FFMPEG_URL setzen (statisches arm64-macOS-ffmpeg)}"
: "${FFMPEG_SHA256:?FFMPEG_SHA256 setzen}"

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
curl -fSL "$FFMPEG_URL" -o "$WORK/ff.archive"
ACTUAL="$(shasum -a 256 "$WORK/ff.archive" | awk '{print $1}')"
[[ "$ACTUAL" == "$FFMPEG_SHA256" ]] || { echo "error: Prüfsumme stimmt nicht ($ACTUAL)" >&2; exit 1; }
mkdir "$WORK/x"
case "$FFMPEG_URL" in
  *.zip) unzip -q "$WORK/ff.archive" -d "$WORK/x" ;;
  *) tar -xf "$WORK/ff.archive" -C "$WORK/x" ;;
esac
BIN="$(find "$WORK/x" -type f -name ffmpeg | head -1)"
[[ -n "$BIN" ]] || { echo "error: kein ffmpeg im Archiv" >&2; exit 1; }
mkdir -p "$ROOT/Runtime/ffmpeg"
cp "$BIN" "$ROOT/Runtime/ffmpeg/ffmpeg"; chmod 755 "$ROOT/Runtime/ffmpeg/ffmpeg"
otool -L "$ROOT/Runtime/ffmpeg/ffmpeg" | tail -n +2
"$ROOT/Runtime/ffmpeg/ffmpeg" -hide_banner -version | head -1
