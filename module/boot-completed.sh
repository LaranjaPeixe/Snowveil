#!/system/bin/sh
[ -f /data/adb/snowveil/schedule ] || [ -f /data/adb/snowveil/counter-owned ] || exit 0
exec /system/bin/sh "${0%/*}/ctl.sh" wake >/dev/null
