#!/bin/bash
# Sleeps the display once with the built app running in MODE, and prints what happened.
cd "$(dirname "$0")/.."; T=$(mktemp -d); X="$PWD/build/LogoGlow.app/Contents/MacOS/LogoGlow"
caffeinate -u -t 1; defaults export local.logoglow $T/prefs.plist
defaults write local.logoglow mode $1; defaults write local.logoglow level -float 0.5
open --env LOGOGLOW_TRACE=1 --stderr $T/app.txt build/LogoGlow.app; sleep 1.5
.build/debug/LiveCheck trace > $T/tr.txt & W=$!
sleep ${2:-2.5}; pmset displaysleepnow; sleep 4.5; caffeinate -u -t 1; wait $W
pkill -TERM -f "$X\$"; sleep 1.5; defaults import local.logoglow $T/prefs.plist
cat $T/app.txt $T/tr.txt | grep -E '^[0-9]' | sed 's/(\[.*//' | sort -n
