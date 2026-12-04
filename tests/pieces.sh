#!/bin/bash
# A video made in pieces, changed again and again in the same place as the app does it (one take, one folder of
# pieces): after each change, every frame must be exactly the frame a whole render draws, compared pixel for pixel
# before the encoder (ROGER_DRAWN), whether its piece was made now or found from before. A piece found that should
# have been made again (a frame whose print didn't change when its picture did) fails here. Also: a frame's print
# always draws the same pixels; the pieces join into a whole video; and what didn't change isn't made again.
set -e; cd "$(dirname "$0")/.."
S=${STUDIO:-$PWD/$(find build/test/Roger.app -name studio -type f | head -1)}; B=$PWD/build/pieces; TAKE=tests/takes/t1795611836824
rm -rf $B; mkdir -p $B; T=$B/take; mkdir -p $T; cp -R $TAKE/. $T/; rm -rf $T/art; cp $T/edit.json $B/edit0.json
swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/frames.swift -o $B/frames 2>&1 | grep error && exit 1
bad=0; : > $B/seen.txt
# name|what must be made again (all; some: not all; none; any: a cut moves where the face is on average, and with
# it the framing of the whole video, a hair, so it may be all)|the orders, as Claude would give them (each from the take
# as polished, as an undo and a new change would be)
cat > $B/states.txt <<'STATES'
plain|all|[]
cinema|all|[{"op":"set","at":-1,"piece":"filter","set":{"style":"cinema"}}]
cinema-from-10s|some|[{"op":"set","at":104,"piece":"filter","set":{"style":"cinema"}}]
fades|some|[{"op":"set","at":-1,"with":"start","piece":"transition","set":{"style":"black"}},{"op":"set","at":59,"piece":"transition","set":{"style":"crossfade"}},{"op":"set","at":-1,"with":"end","piece":"transition","set":{"style":"black"}}]
zoom|some|[{"op":"zoom","at":110},{"op":"set","at":110,"piece":"zoom","set":{"style":"dramatic"}}]
shadows|some|[{"op":"set","at":26,"piece":"imww4zcrf0","set":{"shadow":true}},{"op":"set","at":104,"piece":"imww4zcrf1","set":{"shadow":true}}]
zoom-again|none|[{"op":"zoom","at":110},{"op":"set","at":110,"piece":"zoom","set":{"style":"dramatic"}}]
cut-late|any|[{"op":"cut","from":120,"to":122}]
cut-early|any|[{"op":"cut","from":17,"to":18}]
plain-again|some|[]
STATES
# (read from 3: what runs inside may read what's typed, and ffmpeg does)
while IFS='|' read -r name expect ops <&3; do
  cp $B/edit0.json $T/edit.json
  ROGER_PROMPTS=$PWD/Resources/prompts $B/frames $T $T "$ops"
  # Cuts and zooms are in the edit: the take is cut again, as the app does, and the scene made on what that gives
  "$S" recut $T/original.mp4 $T/edit.json < $T/choices.json
  ROGER_PROMPTS=$PWD/Resources/prompts $B/frames $T $T "$ops"
  "$S" prints $T/original.mp4 $T/edit.json $T/frame.json > $B/prints.txt
  rm -f $B/made.txt $B/whole.txt
  ROGER_DRAWN=$B/made.txt "$S" parts $T/original.mp4 $T/edit.json $B/parts.mp4 $B/q $T/frame.json $B/pieces 3 > /dev/null 2> $B/parts.err || { echo "$name: FAIL, the engine stopped"; tail -2 $B/parts.err; bad=1; continue; }
  ROGER_DRAWN=$B/whole.txt "$S" render $T/original.mp4 $T/edit.json $B/whole.mp4 $B/q $T/frame.json > /dev/null 2>&1
  python3 - "$name" "$expect" $B/prints.txt $B/made.txt $B/whole.txt $B/seen.txt <<'PY' || bad=1
import sys
name, expect, prints, made, whole, seen = sys.argv[1:]
p = open(prints).read().split()
drawn = dict(l.split() for l in open(made) if l.strip()) if __import__('os').path.exists(made) else {}
truth = dict(l.split() for l in open(whole) if l.strip())
known = dict(l.split() for l in open(seen) if l.strip())
bad = []
for n, h in drawn.items():   # what a print draws is always the same
    k = p[int(n)]
    if k in known and known[k] != h: bad.append(f"frame {n}: its print drew other pixels before")
    known[k] = h
for i, k in enumerate(p):
    if known.get(k) != truth.get(str(i)): bad.append(f"frame {i}: not the frame a whole render draws" + (" (found from before)" if str(i) not in drawn else ""))
if expect == 'none' and drawn: bad.append("made again what was there")
if expect == 'some' and not 0 < len(drawn) < len(p): bad.append(f"made {len(drawn)} of {len(p)}: it should have kept some")
open(seen, 'w').write(''.join(f"{k} {v}\n" for k, v in known.items()))
print(f"{name:14} {len(p)} frames, {len(drawn)} made now" + ("" if not bad else f": FAIL, {len(bad)} wrong; first: {bad[0]}"))
sys.exit(1 if bad else 0)
PY
  n1=$(ffprobe -v error -count_frames -select_streams v -show_entries stream=nb_read_frames -of csv=p=0 $B/parts.mp4)
  [ "$n1" == "$(wc -l < $B/prints.txt | tr -d ' ')" ] || { echo "$name: FAIL, the joined video has $n1 frames"; bad=1; }
  p=$(ffmpeg -nostdin -v info -i $B/whole.mp4 -i $B/parts.mp4 -lavfi psnr -f null - 2>&1 | grep -o "min:[0-9.inf]*" | cut -d: -f2)
  [ "$p" == "inf" ] || [ "$(echo "$p >= 40" | bc)" == 1 ] || { echo "$name: FAIL, the joined video against the whole one: worst frame $p dB"; bad=1; }
done 3< $B/states.txt
[ $bad == 0 ] && echo "pieces: ok" || { echo "pieces: FAILED"; exit 1; }
