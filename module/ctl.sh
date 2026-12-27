#!/system/bin/sh
# WebUI and boot scripts can start in different mount namespaces.
set -eu
BB=/data/adb/ksu/bin/busybox
MOD=$(cd "${0%/*}" && pwd -P)
[ "$(id -u)" = 0 ] || { echo '需要 root' >&2; exit 1; }
export PATH=/system/bin:/system/xbin
exec "$BB" nsenter -t 1 -m -n -- "$BB" ash -o standalone "$MOD/engine.sh" /data/adb/snowveil "$@"
