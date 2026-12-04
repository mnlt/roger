#!/bin/bash
# The engine's pictures against the ones that were right: each look in tests/frames.txt is drawn on a take of tests/takes
# and some of its frames compared with build/../tests/frames-ref (on this Mac: they show the person). --accept keeps the new ones as right.
set -e; cd "$(dirname "$0")/.."
B=build/tests; mkdir -p $B; REF=tests/frames-ref; mkdir -p $REF
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/frames.swift -o $B/frames 2>&1 | grep -E "error" && exit 1
S=$(find build/test/Roger.app -name studio -type f | head -1)
TAKE=t1795611836824; bad=0
while IFS='|' read -r name times ops; do
  [ -z "$name" ] || [[ "$name" == \#* ]] && continue
  W=$B/frames-$name; rm -rf $W; mkdir -p $W; cp -R tests/takes/$TAKE/. $W/; rm -rf $W/art
  ROGER_PROMPTS=$PWD/Resources/prompts $B/frames $W $W "$ops"
  # Cuts and zooms are in the edit: the take is cut again, as the app does, and the scene made on what that gives
  if [[ "$ops" == *'"op":"cut"'* || "$ops" == *'"op":"zoom"'* ]]; then
    $S recut $W/original.mp4 $W/edit.json < $W/choices.json && ROGER_PROMPTS=$PWD/Resources/prompts $B/frames $W $W "$ops"
  fi
  $S render $W/original.mp4 $W/edit.json $W/out.mp4 $W/progress $W/frame.json > $W/render.txt 2>&1 || { echo "FAIL $name: the engine stopped"; tail -3 $W/render.txt; bad=1; continue; }
  for t in $times; do
    ffmpeg -nostdin -y -v error -ss $t -i $W/out.mp4 -frames:v 1 -vf scale=270:-2 $W/$t.png
    R=$REF/$name-$t.png
    if [ "$1" == "--accept" ] || [ ! -f $R ]; then cp $W/$t.png $R; echo "kept  $name at $t"; continue; fi
    p=$(ffmpeg -nostdin -v info -i $W/$t.png -i $R -lavfi psnr -f null - 2>&1 | grep -o "average:[0-9.inf]*" | cut -d: -f2)
    if [ "$p" != "inf" ] && [ "$(echo "$p < 32" | bc)" == "1" ]; then echo "FAIL $name at $t: differs (psnr $p) — see $W/$t.png against $R"; bad=1; else echo "ok    $name at $t"; fi
  done
done < tests/frames.txt
[ $bad == 0 ] && echo "frames: ok" || { echo "frames: FAILED"; exit 1; }
