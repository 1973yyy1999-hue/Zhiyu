#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
DEST="${1:-$PWD/枝语.app}"
TEMP_BUILD=$(mktemp -d)
APP="$TEMP_BUILD/枝语.app"
shift || :
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ui" cache
cp src/Info.plist "$APP/Contents/"
cp src/config.toml icon/Branch.icns "$APP/Contents/Resources/"
cp ui/* "$APP/Contents/Resources/ui/"
xcrun swiftc -swift-version 5 -O -target arm64-apple-macos14 -module-cache-path cache src/Codex.swift src/main.swift "$@" -o "$APP/Contents/MacOS/Zhiyu"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"
ditto --noextattr "$APP" "$DEST"
codesign --verify "$DEST"
