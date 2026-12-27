#!/system/bin/sh
set -eu
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version=//p' module/module.prop)
zip="$PWD/dist/Snowveil-$version-arm64.zip"
[ -f "$zip" ] || { echo "请先运行 sh build.sh" >&2; exit 1; }
clang -fno-termux-rpath -Wall -Wextra -Werror tests/loopback.c -o .work/loopback
d=$(su -c '/data/adb/ksu/bin/busybox mktemp -d /data/adb/snowveil-test.XXXXXX')
case "$d" in /data/adb/snowveil-test.??????) ;; *) exit 1;; esac
trap 'su -c "rm -rf $d"' EXIT
bb=/data/adb/ksu/bin/busybox
su -c "mkdir '$d/module' && cp '$PWD/tests/private.sh' '$PWD/.work/loopback' '$d/' &&
    $bb unzip -q '$zip' -d '$d/module' && chmod 755 '$d/module/snowveil-timer' '$d/loopback' &&
    $bb unshare -mn --propagation private $bb ash -o standalone '$d/private.sh' '$d'"
