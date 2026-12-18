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

codesign --force --sign - "$APP/Contents/MacOS/bindr-mcp"
codesign --force --sign - "$APP"

echo "Built $APP"
du -sh "$APP" | awk '{print "Size: " $1}'
