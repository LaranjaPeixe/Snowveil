#!/system/bin/sh
MODDIR=${0%/*}
/system/bin/sh "$MODDIR/ctl.sh" apply >/dev/null || { echo "雪隐未挂载，请在 WebUI 中重试" >&2; exit 1; }
