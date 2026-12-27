#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p dist .work
sh native/build-timer.sh .work/snowveil-timer
readelf -h .work/snowveil-timer | grep -q 'AArch64' || { echo '需要 Android arm64 clang'; exit 1; }
python3 build.py
