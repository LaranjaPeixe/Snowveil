#!/system/bin/sh
set -eu
BB=/data/adb/ksu/bin/busybox
T=$1
case "$T" in /data/adb/snowveil-test.??????) ;; *) exit 79;; esac
# Never detach an inherited mount until isolation is verified for the whole path.
self=$(readlink /proc/self/ns/mnt)
init=$(readlink /proc/1/ns/mnt)
[ -n "$self" ] && [ -n "$init" ] && [ "$self" != "$init" ] || exit 80
net=$(readlink /proc/self/ns/net)
initnet=$(readlink /proc/1/ns/net)
[ -n "$net" ] && [ -n "$initnet" ] && [ "$net" != "$initnet" ] || exit 80
/system/bin/ip link set lo up
awk '$5=="/" || $5=="/system" || $5=="/system/etc" || $5=="/system/etc/hosts" {
    for (i=7; i<=NF && $i!="-"; i++) if ($i~/^(shared|master):/) exit 1
}' /proc/self/mountinfo || exit 81
if grep -q ' /system/etc/hosts ' /proc/self/mountinfo; then
    [ /data/adb/snowveil/a/hosts -ef /system/etc/hosts ] ||
        [ /data/adb/snowveil/b/hosts -ef /system/etc/hosts ] || exit 82
    umount /system/etc/hosts
    ! grep -q ' /system/etc/hosts ' /proc/self/mountinfo || exit 83
    echo 'Isolated installed Snowveil mount'
fi
state=$T/state
# Redirect the staging copy of the launcher into this private namespace.
cp /system/etc/hosts "$T/original"
sed -i "s/-t 1 -m/-t $$ -m/;s|/data/adb/snowveil|$state|g" "$T/module/ctl.sh"
grep -Fq "nsenter -t $$ -m -n" "$T/module/ctl.sh" || exit 84
grep -Fq "engine.sh\" $state " "$T/module/ctl.sh" || exit 85
# Only the official rule download needs a network outside the isolated loopback.
sed -i "s|/system/bin/curl|$T/mockcurl|g" "$T/module/engine.sh"
cat > "$T/mockcurl" <<'SCRIPT'
#!/system/bin/sh
exec /data/adb/ksu/bin/busybox nsenter -t 1 -n -- /system/bin/curl "$@"
SCRIPT
chmod 755 "$T/mockcurl"
run() { /system/bin/sh "$T/module/ctl.sh" "$@"; }
trap 'rm -f "$state/schedule"' EXIT
expect() { case "$1" in *"$2"*) ;; *) echo "Expected $2; got $1" >&2; exit 1;; esac; }
encode() { printf '%s' "$1" | base64 | tr -d '\n'; }
rules() { /system/bin/iptables -w 2 -S OUTPUT | grep -c -- '--comment snowveil-v1 ' || :; }
before=$(date +%s)
result=$(run apply)
echo "$result"
expect "$result" '"active":1'
expect "$result" '"count":662'
expect "$result" '"hits":0,'
expect "$result" '"running":1'
due=$(cat "$state/schedule")
[ "$due" -ge "$((before+604800))" ] && [ "$due" -le "$(($(date +%s)+604800))" ] || exit 2
expect "$(run interval 3)" '"days":3'
[ "$(cat "$state/schedule")" = "$((due-345600))" ]
expect "$(run interval 7)" '"days":7'
[ "$(cat "$state/schedule")" = "$due" ]
head -6 /system/etc/hosts
ls -lZ /system/etc/hosts
echo 'Timer:'
pid=
for p in $(pidof snowveil-timer); do
    if [ "$(readlink /proc/"$p"/exe)" = "$T/module/snowveil-timer" ]; then pid=$p; fi
done
if [ -n "$pid" ]; then
    grep -E 'State:|VmRSS|Threads' "/proc/$pid/status"
    grep -E 'Private_Dirty|Pss:' "/proc/$pid/smaps_rollup" | head
    grep -E 'clockid:|ticks:|it_value:' /proc/"$pid"/fdinfo/* || :
fi
run profile full
expect "$(run status)" '"count":991'
expect "$(run profile push)" '"count":759'
expect "$(run profile privacy)" '"count":894'
run profile ads
rule=1rtb.com
grep -xF "127.83.86.1 $rule" /system/etc/hosts
grep -xF "::ffff:127.83.86.1 $rule" /system/etc/hosts
[ "$(run lookup "$rule")" = rule ]
run allow "$(encode "1RTB.COM.
example.test")"
! grep -qF " $rule" /system/etc/hosts || exit 2
[ "$(run lookup "$rule")" = allow ]
run deny "$(encode "EXAMPLE.TEST
block.test
block.test")"
[ "$(run lookup example.test)" = allow ]
[ "$(run lookup block.test)" = custom ]
grep -xF '127.83.86.1 block.test' /system/etc/hosts
if run deny "$(encode 'bad;input')" ; then exit 3; fi
grep -xF '127.83.86.1 block.test' /system/etc/hosts
[ "$(rules)" = 2 ]
for ip in 127.0.0.1 '[::1]'; do
    /system/bin/curl -q -gs --noproxy '*' --max-time 1 "http://$ip:43210/" || :
done
expect "$(run status)" '"hits":0,'
ANDROID_DNS_MODE=local "$T/loopback"
expect "$(run status)" '"hits":4,'
expect "$(run profile full)" '"hits":4,'
ANDROID_DNS_MODE=local "$T/loopback"
expect "$(run profile ads)" '"hits":8,'
echo 'PASS dual-stack TCP/UDP, no lookup/localhost hits, no duplicate rule'
# Simulate a partial rule loss, then a full system firewall rebuild.
drop_test_rule() {
    /system/bin/iptables -D OUTPUT -d 127.83.86.1/32 -p "$1" -m comment \
        --comment snowveil-v1 -j REJECT --reject-with "$2"
}
drop_test_rule tcp tcp-reset
expect "$(run status)" '"hits":0,'
[ "$(rules)" = 2 ]
drop_test_rule tcp tcp-reset
drop_test_rule udp icmp-port-unreachable
[ "$(rules)" = 0 ]
run wake
[ "$(rules)" = 2 ]
ANDROID_DNS_MODE=local "$T/loopback"
expect "$(run status)" '"hits":4,'
echo 'PASS recovered missing counter rules'
run allow -
run deny -
run auto 0
sleep 0.1
[ ! -f "$state/schedule" ]
(exec 8>"$state/timer.lock"; flock -n 8)
echo 'Timer stopped'
run auto 1
expect "$(run enable 0)" '"hits":null,'
[ "$(rules)" = 0 ]
cmp "$T/original" /system/etc/hosts
expect "$(run enable 1)" '"hits":0,'
run update
run status
expect "$(run status)" '"active":1'
echo 'Testing a near-term deadline'
current="$state/$(cat "$state/current")"
echo "$(($(date +%s)-604798))" > "$current/ads.checked"
run wake
sleep 3
for i in $(seq 1 40); do
    [ "$(cat "$state/schedule")" -ge "$due" ] && break
    sleep 1
done
[ "$(cat "$state/schedule")" -ge "$due" ] || exit 4
echo 'Scheduled fetch finished'
# Simulate offline and malformed subscriptions without changing device networking.
cp /system/etc/hosts "$T/working"
printf '#!/system/bin/sh\nexit 1\n' > "$T/mockcurl"
chmod 755 "$T/mockcurl"
if run update; then exit 6; fi
cmp "$T/working" /system/etc/hosts
rm "$T/mockcurl"
cat > "$T/mockcurl" <<SCRIPT
#!/system/bin/sh
while [ "\$1" != -o ]; do shift; done
head -n 47 "$T/module/rules/AWAvenue-Ads-Rule-hosts-Only.Ads.txt" > "\$2"
SCRIPT
chmod 755 "$T/mockcurl"
if run update; then exit 7; fi
cmp "$T/working" /system/etc/hosts
echo 'Offline and partial updates preserved active hosts'
run status
run enable 0
cmp "$T/original" /system/etc/hosts
cp "$T/original" "$T/other"
mount -o bind "$T/other" /system/etc/hosts
if run enable 1; then exit 5; fi
[ "$T/other" -ef /system/etc/hosts ]
umount /system/etc/hosts
# Force a mounting error after installing both firewall rules.
cp "$T/module/engine.sh" "$T/saved-engine"
sed -i 's|^    mount -o bind "$new/hosts" "$target" |    false |' "$T/module/engine.sh"
if run enable 1; then exit 8; fi
[ "$(rules)" = 0 ]
cmp "$T/original" /system/etc/hosts
mv "$T/saved-engine" "$T/module/engine.sh"
echo 'PASS mount rollback removed counter rules'
# Keep an unrelated firewall rule intact, and simulate missing iptables.
/system/bin/iptables -A OUTPUT -d 127.83.86.2 -j REJECT
sed -i 's|^ipt=/system/bin/iptables$|ipt=/missing/iptables|' "$T/module/counter.sh"
expect "$(run enable 1)" '"hits":null,'
grep -q '^0\.0\.0\.0 ' /system/etc/hosts
grep -q '^:: ' /system/etc/hosts
[ "$(rules)" = 0 ]
sed -i 's|^ipt=/missing/iptables$|ipt=/system/bin/iptables|' "$T/module/counter.sh"
# If only one protocol can be installed, undo it and retain both null routes.
cat > "$T/partial" <<'SCRIPT'
#!/system/bin/sh
case " $* " in *" -I OUTPUT "*" -p tcp "*) exit 1 ;; esac
exec /system/bin/iptables "$@"
SCRIPT
chmod 755 "$T/partial"
sed -i "s|^ipt=/system/bin/iptables$|ipt=$T/partial|" "$T/module/counter.sh"
expect "$(run apply)" '"hits":null,'
[ "$(rules)" = 0 ]
grep -q '^0\.0\.0\.0 ' /system/etc/hosts
grep -q '^:: ' /system/etc/hosts
sed -i "s|^ipt=$T/partial$|ipt=/system/bin/iptables|" "$T/module/counter.sh"
expect "$(run apply)" '"hits":0,'
[ "$(rules)" = 2 ]
run remove
[ "$(rules)" = 0 ]
/system/bin/iptables -C OUTPUT -d 127.83.86.2 -j REJECT
cmp "$T/original" /system/etc/hosts
[ ! -d "$state" ]
echo 'PASS'
