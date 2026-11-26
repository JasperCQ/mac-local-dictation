#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="${1:-$HOME/Applications/快捷键听写.app}"
installed="$HOME/Applications/快捷键听写.app"
previous_signer=$(codesign -dv --verbose=2 "$installed" 2>&1 | sed -n 's/^Authority=//p' | head -1)
identity="${SIGN_IDENTITY:-${previous_signer:--}}"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
swiftc -target arm64-apple-macos14.0 -O Sources/*.swift -o "$app/Contents/MacOS/ShortcutDictation"
cp Resources/recognize.py Resources/proofread.py "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
