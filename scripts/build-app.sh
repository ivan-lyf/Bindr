#!/bin/sh
# Builds build/Bindr.app: the menu bar app with bindr-mcp next to it in Contents/MacOS.
# Usage: scripts/build-app.sh [debug|release]   (default: release)
# Signs ad hoc for local use. Distribution needs Developer ID signing and notarization (PLAN.md §3).
set -eu

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Bindr.app"

cd "$ROOT"
swift build -c "$CONFIG" --product Bindr
swift build -c "$CONFIG" --product bindr-mcp
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Bindr" "$APP/Contents/MacOS/Bindr"
cp "$BIN/bindr-mcp" "$APP/Contents/MacOS/bindr-mcp"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"

# App icon, drawn by scripts/make-icon.swift (no image files in the repo).
ICONS="$(mktemp -d)"
swift "$ROOT/scripts/make-icon.swift" "$ICONS/icon.png"
mkdir "$ICONS/AppIcon.iconset"
for s in 16 32 128 256 512; do
    sips -z $s $s "$ICONS/icon.png" --out "$ICONS/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$ICONS/icon.png" --out "$ICONS/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONS/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONS"

codesign --force --sign - "$APP/Contents/MacOS/bindr-mcp"
codesign --force --sign - "$APP"

echo "Built $APP"
du -sh "$APP" | awk '{print "Size: " $1}'
