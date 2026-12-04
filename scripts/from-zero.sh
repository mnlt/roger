#!/bin/bash
# The real app, as on a Mac that never had it: ./from-zero.sh … and back: ./from-zero.sh back
set -e; S="$HOME/Library/Application Support"; A="$S/Roger"; B="$S/Roger mine"
osascript -e 'tell application id "app.roger.mac" to quit' >/dev/null 2>&1 || true
for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "Roger.app/Contents/MacOS/Roger" >/dev/null || break; sleep 1; done
pgrep -f "Roger.app/Contents/MacOS/Roger" >/dev/null && { echo "Roger is still open: quit it first"; exit 1; }
if [ "$1" = back ]; then
  [ -d "$B" ] || { echo "nothing set aside"; exit 1; }
  # What was recorded meanwhile comes too
  if [ -d "$A/takes" ]; then for t in "$A"/takes/t*; do [ -e "$t" ] && [ ! -e "$B/takes/$(basename "$t")" ] && mv "$t" "$B/takes/"; done; fi
  if [ -d "$A/images" ]; then cp -n "$A"/images/* "$B/images/" 2>/dev/null || true; fi
  rm -rf "$A"; mv "$B" "$A"; echo "back: $(ls "$A/takes" | wc -l | tr -d ' ') videos"
else
  [ -d "$B" ] && { echo "already set aside"; exit 1; }
  mv "$A" "$B"; tccutil reset Camera app.roger.mac; tccutil reset Microphone app.roger.mac; echo "from zero: $(ls "$B/takes" | wc -l | tr -d ' ') videos set aside"
fi
