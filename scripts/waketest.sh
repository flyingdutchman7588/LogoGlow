#!/bin/bash
# For each mode given: start the built app, sleep the display once, sample the logo.
cd "$(dirname "$0")/.."; T=$(mktemp -d); X="$PWD/build/LogoGlow.app/Contents/MacOS/LogoGlow"
now(){ python3 -c 'import time;print("%.2f"%(time.time()%1000))'; }
st(){ echo "  $(now) $1 $(.build/debug/LiveCheck state | tail -1)"; }
caffeinate -u -t 1; defaults export local.logoglow $T/prefs.plist; defaults write local.logoglow level -float 0.51
for m in "$@"; do echo "== $m"; : > $T/app.txt; defaults write local.logoglow mode $m
 open --env LOGOGLOW_TRACE=1 --stderr $T/app.txt build/LogoGlow.app; sleep 3; st "awake "
 pmset displaysleepnow; sleep 6.5; st "asleep"; caffeinate -u -t 2; for i in 1 2 3 4; do st "woken "; sleep 0.4; done
 pkill -TERM -f "$X\$"; sleep 1.5; sed 's/(\[.*//;s/^/  /' $T/app.txt; done
defaults import local.logoglow $T/prefs.plist; st "end   "
