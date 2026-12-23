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
start_app() { local log="$1"; shift; env TYPESETTER_AUTO_CONFIRM=1 "$@" "$APP" >"$LOGS/$log" 2>&1 & PID=$!; }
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
sys.exit(0 if any(r["present"] == want and r["fileName"].startswith("E2E-") for r in m["records"].values()) else 1)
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

echo "== Team: Mac A maakt team Studio en deelt zijn fonts"
TEAM="$ICLOUD/Studio Team"
rm -rf "$SUPPORT" "$LIB" "$TEAM" "$RUNNER_TEMP/support-mac-a" "$RUNNER_TEMP/support-mac-b"
rm -f "$FONTS"/E2E-*.ttf
mkdir -p "$TEAM"
cp "$SRC" "$FONTS/E2E-Team.ttf"
start_app e2e-team-a.log TYPESETTER_JOIN_TEAM="$TEAM" TYPESETTER_TEAM_NAME=Studio TYPESETTER_E2E_SHARE_ALL=1
wait_for "team.json is aangemaakt" test -f "$TEAM/team.json"
team_has_font() { ls "$TEAM/Fonts/" 2>/dev/null | grep -q 'E2E-Team.ttf'; }
wait_for "font staat in de teammap" team_has_font
stop_app

echo "== Team: Mac B (eigen bibliotheek, zonder het font) wordt lid"
mv "$SUPPORT" "$RUNNER_TEMP/support-team-a"
rm -rf "$LIB"
rm "$FONTS/E2E-Team.ttf"
start_app e2e-team-b.log TYPESETTER_JOIN_TEAM="$TEAM"
wait_for "teamfont is op Mac B geïnstalleerd" test -f "$FONTS/E2E-Team.ttf"
has_collection() { ls "$HOME/Library/FontCollections/" 2>/dev/null | grep -q 'Studio'; }
wait_for "Font Book-collectie 'Team – Studio' bestaat" has_collection
sleep 3
B_ID=$(cat "$SUPPORT/device-id")
if manifest_says "$B_ID" true; then
  echo "✗ teamfont is in de persoonlijke bibliotheek van Mac B beland"; exit 1
fi
echo "✓ teamfont staat niet in de persoonlijke bibliotheek van Mac B"
stop_app

echo "== Collecties: Mac A maakt een collectie in Font Book"
rm -rf "$SUPPORT" "$LIB" "$TEAM"
FAMILY=$(python3 - "$SRC" <<'PY'
import struct, sys
data = open(sys.argv[1], 'rb').read()
num = struct.unpack('>H', data[4:6])[0]
for i in range(num):
    tag, _, off, _ = struct.unpack('>4sIII', data[12 + 16*i:28 + 16*i])
    if tag == b'name':
        _, count, strings = struct.unpack('>HHH', data[off:off+6])
        for j in range(count):
            pid, eid, lid, nid, length, o = struct.unpack('>6H', data[off+6+12*j:off+18+12*j])
            if nid == 1 and pid == 3:
                print(data[off+strings+o:off+strings+o+length].decode('utf-16-be')); sys.exit()
PY
)
echo "familie van het testfont: $FAMILY"
swift scripts/ci-collection.swift make "E2E Collectie" "$FAMILY"
swift scripts/ci-collection.swift show "E2E Collectie" || true
ls -la "$HOME/Library/FontCollections/" || true
start_app e2e-coll-a.log
A_ID=$(for _ in $(seq 1 30); do test -f "$SUPPORT/device-id" && break; sleep 1; done; cat "$SUPPORT/device-id")
manifest_has_collection() {
  python3 - "$LIB/Devices/$1.json" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
c = (m.get("collections") or {}).get("E2E Collectie")
sys.exit(0 if c and c["present"] and c["members"] else 1)
PY
}
wait_for "collectie staat in het manifest van Mac A" manifest_has_collection "$A_ID"
python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['collections'])" "$LIB/Devices/$A_ID.json"
stop_app

echo "== Collecties: Mac B (zonder de collectie) krijgt hem"
mv "$SUPPORT" "$RUNNER_TEMP/support-coll-a"
swift scripts/ci-collection.swift delete "E2E Collectie"
start_app e2e-coll-b.log
has_e2e_collection() { test -f "$HOME/Library/FontCollections/E2E Collectie.collection"; }
wait_for "collectie is op Mac B gemaakt" has_e2e_collection
swift scripts/ci-collection.swift show "E2E Collectie"

echo "== Collecties: Mac B verwijdert hem terwijl de app draait"
sleep 5
swift scripts/ci-collection.swift delete "E2E Collectie"
B_ID=$(cat "$SUPPORT/device-id")
collection_deleted() {
  python3 - "$LIB/Devices/$1.json" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
c = (m.get("collections") or {}).get("E2E Collectie")
sys.exit(0 if c and not c["present"] else 1)
PY
}
# De app kijkt naar de map met collecties; anders vangt de ronde van 5 minuten het op.
wait_for "manifest van Mac B zegt: collectie verwijderd" collection_deleted "$B_ID"
stop_app

echo "== Exporteren als zip"
rm -rf "$SUPPORT"
EXPORT="$RUNNER_TEMP/e2e-export.zip"
rm -f "$EXPORT"
cp "$SRC" "$FONTS/E2E-Export.ttf"
start_app e2e-export.log TYPESETTER_E2E_EXPORT="$EXPORT"
wait_for "zip-bestand is gemaakt" test -s "$EXPORT"
stop_app
unzip -l "$EXPORT" | tee -a "$LOGS/e2e-export.log"
if unzip -l "$EXPORT" | grep -q "E2E Export/E2E-Export.ttf"; then echo "✓ zip bevat het font met zijn eigen naam in een map"; else echo "✗ font niet in de zip"; exit 1; fi
mkdir -p "$RUNNER_TEMP/unzip" && unzip -oq "$EXPORT" -d "$RUNNER_TEMP/unzip"
cmp "$RUNNER_TEMP/unzip/E2E Export/E2E-Export.ttf" "$FONTS/E2E-Export.ttf"
echo "✓ inhoud is gelijk aan het origineel"

echo "== Aan- en uitzetten"
rm -rf "$SUPPORT"
SRC2=$(find /System/Library/Fonts/Supplemental -name '*.ttf' -size -300k | sed -n 2p)
echo "testfont: $SRC2"
cp "$SRC2" "$FONTS/E2E-Toggle.ttf"
swiftc -O -o "$RUNNER_TEMP/fontcheck" scripts/fontcheck.swift
toggle_active() { "$RUNNER_TEMP/fontcheck" "Library/Fonts/E2E-Toggle" >/dev/null; }
toggle_inactive() { ! toggle_active; }
toggle_record_present() {
  python3 - "$LIB/Devices/$(cat "$SUPPORT/device-id").json" <<'PY'
import json, sys
try:
    m = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(1)
records = [r for r in m["records"].values() if r["fileName"] == "E2E-Toggle.ttf"]
trashed = [t for t in m.get("trash", []) if t.get("fileName") == "E2E-Toggle.ttf" or "E2E-Toggle" in t.get("storedName", "")]
sys.exit(0 if records and all(r["present"] for r in records) and not trashed else 1)
PY
}
wait_for "macOS ziet het testfont" toggle_active
start_app e2e-toggle.log TYPESETTER_E2E_TOGGLE=1
wait_for "uitgezet: weg uit de Fonts-map" test ! -e "$FONTS/E2E-Toggle.ttf"
wait_for "uitgezet: bewaard bij Typesetter" test -f "$SUPPORT/Uitgezet/E2E-Toggle.ttf"
wait_for "macOS ziet het font niet meer" toggle_inactive
wait_for "bibliotheek: nog aanwezig, niet verwijderd" toggle_record_present
wait_for "weer aan: terug in de Fonts-map" test -f "$FONTS/E2E-Toggle.ttf"
wait_for "macOS ziet het font weer" toggle_active
test ! -e "$SUPPORT/Uitgezet/E2E-Toggle.ttf" && echo "✓ niets achtergebleven bij Typesetter"
cmp "$SRC2" "$FONTS/E2E-Toggle.ttf" && echo "✓ hetzelfde bestand"
sleep 5
wait_for "bibliotheek: nog steeds aanwezig" toggle_record_present
stop_app
grep -E "e2e-toggle|uitgezet|aangezet" "$HOME/Library/Logs/Typesetter.log" | tail -6 | tee -a "$LOGS/e2e-toggle.log"

echo "== Bijwerken vanuit de app"
UPD="$RUNNER_TEMP/update"
rm -rf "$UPD"; mkdir -p "$UPD/installed" "$UPD/new"
ditto build/Typesetter.app "$UPD/installed/Typesetter.app"
ditto build/Typesetter.app "$UPD/new/Typesetter.app"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 99.0.0" "$UPD/new/Typesetter.app/Contents/Info.plist"
codesign --force --deep -s - "$UPD/new/Typesetter.app"
(cd "$UPD/new" && ditto -c -k --sequesterRsrc --keepParent Typesetter.app "$UPD/Typesetter-99.0.0.zip")
cat > "$UPD/feed.json" <<JSON
{"version": "99.0.0", "tag": "v99.0.0-build.1", "notes": "test", "url": "file://$UPD/Typesetter-99.0.0.zip"}
JSON
env TYPESETTER_E2E_UPDATE="file://$UPD/feed.json" "$UPD/installed/Typesetter.app/Contents/MacOS/Typesetter" >"$LOGS/e2e-update.log" 2>&1 &
installed_is_new() { [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$UPD/installed/Typesetter.app/Contents/Info.plist" 2>/dev/null)" = "99.0.0" ]; }
new_app_runs() { pgrep -f "$UPD/installed/Typesetter.app/Contents/MacOS/Typesetter" >/dev/null; }
wait_for "geïnstalleerde app is bijgewerkt naar 99.0.0" installed_is_new
wait_for "bijgewerkte app is weer gestart" new_app_runs
test ! -e "$UPD/installed/Typesetter.app.old" && echo "✓ oude versie opgeruimd"
grep -E "update" "$HOME/Library/Logs/Typesetter.log" | tail -5 | tee -a "$LOGS/e2e-update.log"
pkill -f "$UPD/installed/Typesetter.app" || true

echo "== Logboek"
grep -q "ronde klaar" "$HOME/Library/Logs/Typesetter.log" && echo "✓ logboek bevat afgeronde rondes"
cp "$HOME/Library/Logs/Typesetter.log" "$LOGS/Typesetter-app.log" || true
tail -15 "$HOME/Library/Logs/Typesetter.log"

echo "== Klaar: alle stappen geslaagd"
