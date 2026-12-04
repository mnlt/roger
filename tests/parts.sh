#!/bin/bash
# A render in pieces is the same video as a render in one go: picture frame by frame and sound sample by sample, for
# several looks and piece sizes (pieces end where their frames say: some fall inside a crossfade); and stopped halfway,
# run again, it makes only the pieces that weren't whole and still comes out the same. Uses the cases tests/bench.sh
# made in build/bench. (Pieces found from a video before: tests/pieces.sh)
set -e; cd "$(dirname "$0")/.."
S=$PWD/$(find build/test/Roger.app -name studio -type f | head -1); B=$PWD/build/bench; bad=0
[ -d $B/fades ] || { echo "parts: run tests/bench.sh first (it makes the cases)"; exit 1; }
frames() { ffprobe -v error -count_frames -select_streams v -show_entries stream=nb_read_frames -of csv=p=0 $1; }
same() {  # whole, pieces, label
  local n1=$(frames $1) n2=$(frames $2)
  local p=$(ffmpeg -nostdin -v info -i $1 -i $2 -lavfi psnr -f null - 2>&1 | grep -o "min:[0-9.inf]*" | cut -d: -f2)
  ffmpeg -nostdin -v error -y -i $1 -map 0:a:0 -f f32le $B/w.pcm; ffmpeg -nostdin -v error -y -i $2 -map 0:a:0 -f f32le $B/p.pcm
  local snd=$(python3 -c "
import array,math
a=array.array('f');a.frombytes(open('$B/w.pcm','rb').read());b=array.array('f');b.frombytes(open('$B/p.pcm','rb').read())
n=min(len(a),len(b));e=sum((x-y)**2 for x,y in zip(a[:n],b[:n]));s=sum(x*x for x in a[:n])
print('%d %.1f'%(abs(len(a)-len(b)), 99 if e==0 else 10*math.log10(s/max(e,1e-30))))")
  local ok=1; [ "$n1" == "$n2" ] || ok=0; [ "$p" == "inf" ] || [ "$(echo "$p >= 40" | bc)" == 1 ] || ok=0
  [ "$(echo $snd | cut -d' ' -f1)" -le 1024 ] && [ "$(echo "$(echo $snd | cut -d' ' -f2) >= 40" | bc)" == 1 ] || ok=0
  printf "%-28s frames %s/%s, worst frame %s dB, sound %s dB" "$3" $n1 $n2 $p "$(echo $snd | cut -d' ' -f2)"
  [ $ok == 1 ] && echo || { echo "  FAIL"; bad=1; }
}
for c in plain fades shadows; do
  (cd $B/$c && "$S" render original.mp4 edit.json $B/whole-$c.mp4 $B/q frame.json > /dev/null 2>&1)
  for sec in 3 7.4 10; do
    rm -rf $B/pieces; (cd $B/$c && "$S" parts original.mp4 edit.json $B/parts-$c.mp4 $B/q frame.json $B/pieces $sec > /dev/null 2> $B/parts.err) || { echo "$c $sec: FAIL"; tail -2 $B/parts.err; bad=1; continue; }
    same $B/whole-$c.mp4 $B/parts-$c.mp4 "$c, pieces of ${sec}s"
  done
done
# Stopped halfway: pieces of 1 s, killed as soon as two are done, then run again
rm -rf $B/pieces $B/stopped.mp4; cd $B/fades
"$S" parts original.mp4 edit.json $B/stopped.mp4 $B/q frame.json $B/pieces 1 > /dev/null 2>&1 & P=$!
whole() { ls $B/pieces/ 2>/dev/null | grep -c '^[0-9a-f]*\.mp4$' || true; }   # a piece is named once it's whole
until [ "$(whole)" -ge 2 ]; do sleep 0.02; kill -0 $P 2>/dev/null || break; done; kill -9 $P 2>/dev/null || true; wait $P 2>/dev/null || true
before=$(whole); [ -f $B/stopped.mp4 ] && { echo "stopped: it had already finished, can't test"; bad=1; }
"$S" parts original.mp4 edit.json $B/stopped.mp4 $B/q frame.json $B/pieces 1 > /dev/null 2> $B/again.err
cd - > /dev/null
echo "stopped with $before pieces whole; run again, $(grep -o '[0-9]* of [0-9]* to make' $B/again.err)"
same $B/whole-fades.mp4 $B/stopped.mp4 "stopped at $before pieces, run again"
[ $bad == 0 ] && echo "parts: ok" || { echo "parts: FAILED"; exit 1; }
