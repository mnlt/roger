#!/bin/bash
# Drives the test build of Roger as a person would, with a script on stdin (say …, undo, seek 4.2, shot name, wait 1…),
# in its own home (never the person's), and prints what it did. "shot name" saves a picture of the window to <home>/name.png.
# tests/drive.sh <home> [VAR=value …] < script
H=$1; shift; cat > $H/script.txt; cd "$(dirname "$0")/.."
env "$@" ROGER_HOME=$H ROGER_SCRIPT=$H/script.txt build/test/Roger.app/Contents/MacOS/Roger > $H/out.txt 2>&1 & P=$!
seen=0
for i in $(seq 1 6000); do sleep 0.3; W=$(grep -o "^window [0-9]*" $H/out.txt | head -1 | cut -d' ' -f2)
  n=$(grep -c "^shot " $H/out.txt); if [ "$n" -gt "$seen" ]; then seen=$n; nm=$(grep "^shot " $H/out.txt | tail -1 | awk '{print $2}'); screencapture -x -o -l$W $H/$nm.png 2>/dev/null || { R=$(swift tests/winrect.swift $W 2>/dev/null); [ -n "$R" ] && screencapture -x -R$R $H/$nm.png; }; fi
  grep -q ^done $H/out.txt && break; kill -0 $P 2>/dev/null || { echo DIED; break; }; done
kill -9 $P 2>/dev/null; grep -v "^20\|AVF\|WARN\|^shot" $H/out.txt
