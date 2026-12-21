#!/bin/bash
# End-to-end test op een Mac van GitHub: speelt twee Macs na met de echte app.
#   1. "Mac A" heeft een font en zet het in de (nep-)iCloud-map.
#   2. "Mac B" (nieuwe ID, font weg) krijgt het font terug uit de bibliotheek.
#   3. Mac B verwijdert het font terwijl de app draait.
#   4. Mac A start weer en haalt het font weg (naar de Prullenmand).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="$PWD/build/Typesetter.app/Contents/MacOS/Typesetter"
ICLOUD="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
LIB="$ICLOUD/Typesetter"
FONTS="$HOME/Library/Fonts"
SUPPORT="$HOME/Library/Application Support/Typesetter"
FONT="$FONTS/E2E-Test.ttf"
LOGS="${1:-$PWD}"

mkdir -p "$ICLOUD" "$FONTS"
SRC=$(find /System/Library/Fonts/Supplemental -name '*.ttf' -size -300k | head -1)
echo "testfont: $SRC"
cp "$SRC" "$FONT"

PID=""
start_app() { TYPESETTER_AUTO_CONFIRM=1 "$APP" >"$LOGS/$1" 2>&1 & PID=$!; }
stop_app() { kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; }
wait_for() { # beschrijving, commando
  local what="$1"; shift
  for _ in $(seq 1 60); do
    if "$@"; then echo "✓ $what"; return 0; fi
    sleep 1
  done
  echo "✗ $what (na 60 s)"; return 1
}
library_has_font() { ls "$LIB/Fonts/" 2>/dev/null | grep -q 'E2E-Test.ttf'; }
manifest_says() { # device-id, present(true/false)
  python3 - "$LIB/Devices/$1.json" "$2" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
want = sys.argv[2] == "true"
sys.exit(0 if any(r["present"] == want and r["fileName"].startswith("E2E-Test") for r in m["records"].values()) else 1)
PY
}

echo "== Mac A: eerste sync, uploaden"
start_app e2e-mac-a.log
wait_for "font staat in de bibliotheek" library_has_font
A_ID=$(cat "$SUPPORT/device-id")
wait_for "manifest van Mac A zegt: aanwezig" manifest_says "$A_ID" true
stop_app

echo "== Mac B: nieuwe Mac zonder het font"
mv "$SUPPORT" "$RUNNER_TEMP/support-mac-a"
rm "$FONT"
start_app e2e-mac-b.log
wait_for "font is op Mac B geïnstalleerd" test -f "$FONT"
STORED=$(ls "$LIB/Fonts/" | grep 'E2E-Test.ttf' | head -1)
cmp "$FONT" "$LIB/Fonts/$STORED" && echo "✓ inhoud klopt"
B_ID=$(cat "$SUPPORT/device-id")

echo "== Mac B: font verwijderen terwijl de app draait"
sleep 5 # buiten de 'stille' periode na de vorige ronde
rm "$FONT"
wait_for "manifest van Mac B zegt: verwijderd" manifest_says "$B_ID" false
stop_app

echo "== Mac A: weer aan, font moet verdwijnen"
mv "$SUPPORT" "$RUNNER_TEMP/support-mac-b"
mv "$RUNNER_TEMP/support-mac-a" "$SUPPORT"
cp "$SRC" "$FONT" # zoals het op Mac A nog stond
touch -t 202001010000 "$FONT"
# Zelfde inhoud als eerder: Mac A ziet geen nieuwe installatie, alleen de verwijdering van Mac B.
start_app e2e-mac-a2.log
wait_for "font is van Mac A gehaald" test ! -f "$FONT"
ls "$HOME/.Trash" | grep -q 'E2E-Test' && echo "✓ font staat in de Prullenmand" || echo "(Prullenmand niet te controleren)"
stop_app

echo "== Klaar: alle stappen geslaagd"
