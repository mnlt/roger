#!/bin/bash
# Roger, to give to others: Developer ID, approved by Apple, in a dmg → build/dist/Roger <version>.dmg
set -e; set -o pipefail; cd "$(dirname "$0")"; mkdir -p build/dist; xcodegen -q
# Who signs and notarizes: ROGER_SIGN_ID (a "Developer ID Application: …" identity) and ROGER_NOTARY_PROFILE (a notarytool
# keychain profile), from the environment or from .release.env (not in git)
[ -f .release.env ] && . ./.release.env
ID="${ROGER_SIGN_ID:?set ROGER_SIGN_ID (Developer ID Application identity)}"; PROFILE="${ROGER_NOTARY_PROFILE:?set ROGER_NOTARY_PROFILE (notarytool keychain profile)}"
V=$(grep -o 'MARKETING_VERSION: "[^"]*"' project.yml | cut -d'"' -f2)
xcodebuild -project Roger.xcodeproj -scheme Roger -configuration Release -derivedDataPath build/dd-dist -arch arm64 build ROGER_CHANNEL=release CODE_SIGN_IDENTITY="$ID" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS="--timestamp" 2>&1 | grep -E "error:|BUILD"
rm -rf build/dist/stage; mkdir -p build/dist/stage; cp -R build/dd-dist/Build/Products/Release/Roger.app build/dist/stage/
APP=build/dist/stage/Roger.app
# The helper with no entitlements at all: Xcode gives it an identifier that only its own profile allows, and another Mac may kill it for that
codesign --force --options runtime --timestamp --identifier app.roger.mac.studio --sign "$ID" "$APP/Contents/MacOS/studio"
# What brings new versions has parts of its own, inside out
F="$APP/Contents/Frameworks/Sparkle.framework"
for x in "$F"/Versions/B/XPCServices/*.xpc "$F/Versions/B/Autoupdate" "$F/Versions/B/Updater.app" "$F"; do codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$ID" "$x"; done
codesign --force --options runtime --timestamp --entitlements Resources/Roger.entitlements --sign "$ID" "$APP"
codesign --verify --deep --strict "$APP"
no() { if codesign -d --entitlements - "$1" 2>/dev/null | grep -q "$2"; then echo "$1 carries $2"; exit 1; fi; }
no "$APP" get-task-allow; no "$APP/Contents/MacOS/studio" Key; "$APP/Contents/MacOS/studio" devices >/dev/null
ditto -c -k --keepParent "$APP" build/dist/Roger.zip
xcrun notarytool submit build/dist/Roger.zip --keychain-profile $PROFILE --wait
# Stapled on a fresh copy: macOS may keep a freshly signed bundle from being written to (App Management), even by its maker
T=$(mktemp -d); ditto "$APP" "$T/Roger.app"; xcrun stapler staple "$T/Roger.app"; rm -rf "$APP"; ditto "$T/Roger.app" "$APP"; rm -rf "$T"
ln -s /Applications build/dist/stage/Applications
DMG="build/dist/Roger $V.dmg"; rm -f "$DMG"; hdiutil create -quiet -volname Roger -srcfolder build/dist/stage -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$ID" "$DMG"; xcrun notarytool submit "$DMG" --keychain-profile $PROFILE --wait; xcrun stapler staple "$DMG"
spctl -a -t open --context context:primary-signature -vv "$DMG"; spctl -a -vv "$APP"; mkdir -p build/dist/symbols; rm -rf "build/dist/symbols/Roger $V.dSYM"; cp -R build/dd-dist/Build/Products/Release/Roger.app.dSYM "build/dist/symbols/Roger $V.dSYM"
rm -rf build/dist/Roger.zip build/dist/stage
