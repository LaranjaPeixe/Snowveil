[ -x /data/adb/ksu/bin/busybox ] || abort "需要 KernelSU BusyBox"
[ -f /system/etc/hosts ] || abort "系统 hosts 不可用"
ui_print "- 雪隐 · Snowveil  by 失衡"
ui_print "- 内置秋风规则，默认仅过滤广告"
[ -x /system/bin/curl ] || ui_print "- 系统缺少 curl，仅可使用本地规则"
for f in "$MODPATH"/*.sh; do
  set_perm "$f" 0 0 0755
done
set_perm "$MODPATH/snowveil-timer" 0 0 0755
export MODULE_HOT_INSTALL_REQUEST=true
export MODULE_HOT_RUN_SCRIPT=service.sh
