#!/bin/bash
# The engine against a reference engine, on a take of tests/takes: time, peak memory and every frame compared (PSNR).
#   tests/bench.sh keep        → the engine built now becomes the reference (build/bench/studio-ref)
#   tests/bench.sh             → the engine built now against the reference: final, final with picture shadows, making of
# A frame under 40 dB, or a video of another length, fails. ROGER_TIMING=1 adds the time of each stage.
set -e; cd "$(dirname "$0")/.."
B=$PWD/build/bench; mkdir -p $B; S=$(find build/test/Roger.app -name studio -type f | head -1); TAKE=tests/takes/t1795611836824
if [ "$1" == "keep" ]; then cp "$S" $B/studio-ref; echo "reference kept"; exit 0; fi
[ -f $B/studio-ref ] || { echo "no reference: tests/bench.sh keep (with the engine to compare against)"; exit 1; }
cp "$S" $B/studio-new
# The cases: the take as polished, and every look of tests/frames.txt (filters, fades, zooms, shadows…)
fresh() { [ -f "$1" ] && [ -z "$(find Shared App/Core tests/$2 -newer "$1" -name '*.swift' | head -1)" ]; }
fresh $B/frames frames.swift || { swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/frames.swift -o $B/frames 2>&1 | grep error && exit 1; }
CASES="plain"; rm -rf $B/plain; mkdir -p $B/plain; cp -R $TAKE/. $B/plain/
while IFS='|' read -r name times ops; do
  [ -z "$name" ] || [[ "$name" == \#* ]] || [ "$name" == plain ] && continue
  rm -rf $B/$name; mkdir -p $B/$name; cp -R $TAKE/. $B/$name/; rm -rf $B/$name/art
  ROGER_PROMPTS=$PWD/Resources/prompts $B/frames $B/$name $B/$name "$ops"; CASES="$CASES $name"
done < tests/frames.txt
bad=0
measure() {  # name, then the command
  local name=$1; shift
  /usr/bin/time -l "$@" > /dev/null 2> $B/$name.err || { echo "FAIL: the engine stopped"; tail -3 $B/$name.err; bad=1; return; }
  echo "$(grep -E 'real' $B/$name.err | awk '{print $1}') s  $(( $(grep 'peak memory footprint' $B/$name.err | awk '{print $1}') / 1048576 )) MB"
}
hear() {  # reference video, new video: the sound, sample by sample (as decoded)
  ffmpeg -v error -y -i $1 -map 0:a:0 -ac 1 -ar 48000 -f f32le $1.pcm; ffmpeg -v error -y -i $2 -map 0:a:0 -ac 1 -ar 48000 -f f32le $2.pcm
  python3 - "$1.pcm" "$2.pcm" <<'EOF2' || bad=1
import sys, array, math
a = array.array('f'); a.frombytes(open(sys.argv[1], 'rb').read())
b = array.array('f'); b.frombytes(open(sys.argv[2], 'rb').read())
n = min(len(a), len(b)); sig = sum(x * x for x in a[:n]) or 1e-12; err = sum((x - y) ** 2 for x, y in zip(a[:n], b[:n]))
snr = 99.0 if err == 0 else 10 * math.log10(sig / err)
ok = abs(len(a) - len(b)) <= 1024 and snr >= 40
print(f"sound: {len(a)} against {len(b)} samples, {snr:.1f} dB" + ("" if ok else ": FAIL"))
sys.exit(0 if ok else 1)
EOF2
}
compare() {  # reference video, new video
  local n1=$(ffprobe -v error -count_packets -select_streams v -show_entries stream=nb_read_packets -of csv=p=0 $1)
  local n2=$(ffprobe -v error -count_packets -select_streams v -show_entries stream=nb_read_packets -of csv=p=0 $2)
  [ "$n1" == "$n2" ] || { echo "FAIL: $n1 frames against $n2"; bad=1; return; }
  ffmpeg -v error -i $1 -i $2 -lavfi "psnr=stats_file=$2.psnr" -f null -
  python3 - "$2.psnr" <<'EOF' || bad=1
import sys
v=[]
for l in open(sys.argv[1]):
    d=dict(x.split(':') for x in l.split()); v.append(float(d['psnr_avg']) if d['psnr_avg']!='inf' else 99)
s=sorted(v); low=sum(1 for x in v if x < 40)
print(f"{len(v)} frames, worst {s[0]:.1f} dB, median {s[len(s)//2]:.1f} dB" + (f", {low} under 40: FAIL" if low else ""))
sys.exit(1 if low else 0)
EOF
}
for c in $CASES; do
  for e in ref new; do
    printf "%-8s %-4s " $c $e; (cd $B/$c && measure $c-$e ../studio-$e render original.mp4 edit.json ../$c-$e.mp4 ../p frame.json)
  done
  printf "%-8s same? " $c; compare $B/$c-ref.mp4 $B/$c-new.mp4; printf "%-8s       " $c; hear $B/$c-ref.mp4 $B/$c-new.mp4
done
# The making of, as the app decides it, over the reference's final, so only the making of differs
fresh $B/check-making check-making.swift || { swiftc -O -swift-version 5 -parse-as-library Shared/*.swift App/Core/*.swift tests/check-making.swift -o $B/check-making 2>&1 | grep error && exit 1; }
for e in ref new; do
  $B/check-making $TAKE "$B/plain-ref.mp4" "$B/making-$e.mp4"
  printf "%-8s %-4s " making $e; measure making-$e $B/studio-$e making $B/making-$e.mp4.json
done
printf "%-8s same? " making; compare $B/making-ref.mp4 $B/making-new.mp4; printf "%-8s       " making; hear $B/making-ref.mp4 $B/making-new.mp4
[ "$ROGER_TIMING" ] && grep -h -A12 "making-of:" $B/making-new.err || true
[ $bad == 0 ] && echo "bench: ok" || { echo "bench: FAILED"; exit 1; }
