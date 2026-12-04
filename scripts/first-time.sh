#!/bin/bash
# What someone sees the first time: a copy of Roger with another identity and nothing of theirs. Each run starts from zero
set -e; cd "$(dirname "$0")/.."; F="build/Roger first time.app"
pkill -f "Roger first time.app/Contents/MacOS/Roger" || true
tccutil reset Camera app.roger.mac.first >/dev/null 2>&1 || true; tccutil reset Microphone app.roger.mac.first >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/Roger first time" "$F"; cp -R build/Roger.app "$F"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier app.roger.mac.first" "$F/Contents/Info.plist"
codesign --force --options runtime --entitlements Resources/Roger.entitlements --sign "Apple Development" "$F"
open "$F"
