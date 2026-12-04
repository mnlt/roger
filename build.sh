#!/bin/bash
# Builds Roger.app into build/ (Debug by default): ./build.sh [Release]
set -e; cd "$(dirname "$0")"; mkdir -p build; xcodegen -q
xcodebuild -project Roger.xcodeproj -scheme Roger -configuration "${1:-Debug}" -derivedDataPath build/dd -arch arm64 build 2>&1 | grep -E "error:|BUILD" || true
# Debug never takes the place of the one in use
OUT=build; [ "${1:-Debug}" = Debug ] && OUT=build/test
mkdir -p $OUT; rm -rf $OUT/Roger.app; cp -R "build/dd/Build/Products/${1:-Debug}/Roger.app" $OUT/
