#!/bin/bash
# Bouwt build/Typesetter.app (voor Apple Silicon én Intel) en ondertekent hem lokaal.
#
#   scripts/build-app.sh            bouwen
#   scripts/build-app.sh --install  bouwen, naar /Applications kopiëren en starten
set -euo pipefail
cd "$(dirname "$0")/.."

if xcode-select -p 2>/dev/null | grep -q CommandLineTools; then
  echo "Typesetter heeft de volledige Xcode nodig, niet alleen de Command Line Tools. Voer eenmalig uit:"
  echo "  sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi

ARCHS=(--arch arm64 --arch x86_64)
echo "▸ Bouwen…"
swift build -c release "${ARCHS[@]}" --product Typesetter
BIN_DIR="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

APP="build/Typesetter.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Typesetter" "$APP/Contents/MacOS/Typesetter"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Lettertypes van het Kinsmen-designsysteem (Inter, Space Grotesk). Alleen voor de app zelf;
# ze komen niet in je Fonts-map en worden dus ook niet gesynct.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"

# App-icoon (ontwerp "Aa.", bron: Resources/AppIcon.svg) in alle maten die macOS wil.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Geen Developer-account: "ad-hoc" ondertekenen. Werkt prima op je eigen Mac.
codesign --force --sign - "$APP"
echo "✓ $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Typesetter 2>/dev/null || true
  sleep 1
  rm -rf "/Applications/Typesetter.app"
  cp -R "$APP" /Applications/
  echo "✓ Geïnstalleerd in /Applications"
  open "/Applications/Typesetter.app"
fi
