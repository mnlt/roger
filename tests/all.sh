#!/bin/bash
# Everything that's checked, in order of how fast it is. tests/all.sh [--quick: without asking Claude]
set -o pipefail; cd "$(dirname "$0")/.."; ok=1
./build.sh > build/tests-build.txt 2>&1 || { tail -5 build/tests-build.txt; echo "build: FAILED"; exit 1; }; echo "build: ok"
B=build/tests; mkdir -p $B
# The engine builds for an iPhone too (Engine/ and Shared/, without the command line), against the iOS SDK
files=(); for f in Engine/*.swift Shared/*.swift; do [ "$f" != Engine/studio.swift ] && files+=("$f"); done
xcrun --sdk iphoneos swiftc -typecheck -target arm64-apple-ios26.0 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -swift-version 5 -parse-as-library "${files[@]}" > $B/iphone.txt 2>&1 \
  && echo "iphone: ok" || { grep error $B/iphone.txt | head -5; echo "iphone: FAILED"; ok=0; }
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-catalog.swift -o $B/check-catalog 2>&1 | grep error && exit 1
ROGER_PROMPTS=$PWD/Resources/prompts $B/check-catalog || ok=0
# A video's journey: the rules on stories with a known answer
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-journey.swift -o $B/check-journey 2>&1 | grep error && exit 1
$B/check-journey || ok=0
# A list's rules (the 27 Nov video: in order, with its naming word, never in the hook's copy, gone after; own backgrounds)
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-list-rules.swift -o $B/check-list-rules 2>&1 | grep error && exit 1
ROGER_PROMPTS=$PWD/Resources/prompts $B/check-list-rules || ok=0
# What somebody said is drawn as said: pink on blue stays; only a colour or a place nobody said is filled in
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-said.swift -o $B/check-said 2>&1 | grep error && exit 1
$B/check-said || ok=0
# A shortcut is put as it was saved, the same each time
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-shortcuts.swift -o $B/check-shortcuts 2>&1 | grep error && exit 1
$B/check-shortcuts || ok=0
# The making of the Pedro take: four moments, each where its change starts
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-making.swift -o $B/check-making 2>&1 | grep error && exit 1
# The rest runs on real recordings (tests/takes, not in git: they are people's faces). Without them, skipped, and said so
if [ -d tests/takes/t1795611836824 ]; then
  m=$($B/check-making tests/takes/t1795611836824 | grep -c "^hold"); [ "$m" == "4" ] && echo "making: ok" || { echo "making: FAILED ($m moments)"; ok=0; }
  $B/check-making tests/takes/t1795611836824 --asked || ok=0
  tests/frames.sh | tail -1 || ok=0
  # A video changed again and again keeps the pieces whose frames didn't change, and never one that did (~4 min)
  tests/pieces.sh | tail -1 || ok=0
  [ "$1" == "--quick" ] || { python3 tests/asks.py > $B/asks.txt 2>&1; r=$?; grep -A1 "^FAIL" $B/asks.txt; tail -1 $B/asks.txt; [ $r == 0 ] || ok=0; }
else echo "making, frames, pieces, asks: skipped (no recordings in tests/takes)"; fi
[ $ok == 1 ] && echo "ALL OK" || { echo "SOMETHING FAILED"; exit 1; }
