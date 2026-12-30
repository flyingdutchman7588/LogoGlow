#!/bin/bash
# Runs all checks on a simulated logo, the slow ones side by side.
cd "$(dirname "$0")/.." && swift build --product CoreTests 2>&1 | grep error:
pids=(); for i in 0 1 2 3 4; do .build/debug/CoreTests $i & pids+=($!); done
bad=0; for p in "${pids[@]}"; do wait $p || bad=1; done
[ $bad = 0 ] && echo "Everything passed" || { echo "SOMETHING FAILED"; exit 1; }
