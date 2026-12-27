#!/bin/sh
set -eu
dir=$(dirname "$0")
${CC:-clang} -fno-termux-rpath -std=gnu11 -Wall -Wextra -Werror -Oz -fPIE -pie -Wl,-z,max-page-size=16384 \
  -Wl,--gc-sections -Wl,-z,relro,-z,now -s "$dir/timer.c" -o "${1:-$dir/../snowveil-timer}"
