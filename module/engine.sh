#!/system/bin/sh
# Run via ctl.sh under KernelSU BusyBox. Each immutable slot contains all
# rule data needed to rebuild or restore its mount.
set -eu
set -o pipefail
umask 077
export LC_ALL=C
mod=${0%/*}
state=$1; shift
target=/system/etc/hosts
action=${1:-status}
arg=${2:-}
days=7

fail() { echo "$1" >&2; exit 1; }
mkdir -p "$state"
exec 9>"$state/lock"
if [ "$action" = sync ]; then flock 9; else flock -n 9 || fail "规则处理中，请稍后再试"; fi
. "$mod/counter.sh"
now=$(date +%s)
slot=a
if [ -s "$state/current" ]; then
    read -r slot < "$state/current"
    case "$slot" in a|b) ;; *) fail "配置异常" ;; esac
fi

# Never detach a mount owned by another module.
ours=
for name in "$slot" a b; do
    if [ "$state/$name/hosts" -ef "$target" ]; then
        ours=$name
        slot=$name
        break
    fi
done
is_foreign() {
    [ -z "$ours" ] && grep -q ' /system/etc/hosts ' /proc/self/mountinfo
}
if [ "$action" = remove ]; then
    rm -f "$state/schedule"
    if [ -n "$ours" ]; then umount "$target" || fail "卸载 hosts 失败"; fi
    counter_stop || fail "清理雪隐计数规则失败"
    rm -rf "$state"
    exit 0
fi

old=$state/$slot
other=b; [ "$slot" = b ] && other=a
new=$state/$other
enabled=1
profile=ads
auto=1
if [ -f "$state/interval" ]; then read -r days < "$state/interval"; fi
case "$days" in 1|3|7|14|30) ;; *) days=7;; esac
[ ! -f "$state/manual" ] || auto=0
if [ -s "$old/config" ]; then read -r enabled profile < "$old/config"; fi

select_rule() {
    case "$profile" in
        ads) suffix=Only.Ads ;;
        privacy) suffix=No.Unwelcome ;;
        push) suffix=No.Privacy ;;
        full) suffix='' ;;
        *) fail "无效的订阅" ;;
    esac
    title="!Title: AWAvenue Ads Rule${suffix:+ ($suffix)}"
    file="AWAvenue-Ads-Rule-hosts${suffix:+-$suffix}.txt"
    builtin=$mod/rules/$file
}

schedule() {
    if [ -z "$ours" ] || [ "$auto" = 0 ] || [ "$enabled" = 0 ] || [ -f "$mod/disable" ] || [ -f "$mod/remove" ]; then
        rm -f "$state/schedule"
        return
    fi
    checked=$now
    retry=0
    if [ -f "$old/$profile.checked" ]; then read -r checked < "$old/$profile.checked"; fi
    if [ -f "$old/$profile.retry" ]; then read -r retry < "$old/$profile.retry"; fi
    due=$((checked+days*86400))
    if [ "$retry" -gt "$due" ]; then due=$retry; fi
    if [ ! -f "$state/schedule" ] || [ "$(cat "$state/schedule")" != "$due" ]; then
        echo "$due" > "$state/next"
        mv -f "$state/next" "$state/schedule"
    fi
    if [ -x "$mod/snowveil-timer" ] && (exec 8>"$state/timer.lock"; flock -n 8); then
        "$mod/snowveil-timer" "$state" "$mod" </dev/null >/dev/null 2>&1 9>&- || :
    fi
}
report() {
    active=0; conflict=0; running=0
    [ -z "$ours" ] || active=1
    if is_foreign; then conflict=1; fi
    if [ "$active" = 1 ] && [ -f "$old/counted" ]; then
        if [ "$hits" = null ]; then counter_start || :; fi
    else
        hits=null
        counter_stop || :
    fi
    if [ -f "$state/schedule" ] && ! (exec 8>"$state/timer.lock"; flock -n 8); then running=1; fi
    printf '{"enabled":%s,"active":%s,"conflict":%s,"profile":"%s","auto":%s,"running":%s,"days":%s,' \
        "$enabled" "$active" "$conflict" "$profile" "$auto" "$running" "$days"
    printf '"hits":%s,' "$hits"
    cat "$old/meta"
    printf '}\n'
}
case "$action" in
    wake)
        # Android can rebuild OUTPUT between service.sh and boot completion.
        if [ -n "$ours" ] && [ -f "$old/counted" ]; then counter_start || :; fi
        schedule; exit 0 ;;
    status) if [ -f "$old/meta" ]; then schedule; report; exit; fi ;;
    lookup)
        case "$arg" in ''|*[!a-z0-9.-]*) fail "无效域名";; esac
        if grep -Fxq "$arg" "$old/allow"; then echo allow
        elif grep -Fxq "$arg" "$old/deny"; then echo custom
        elif grep -Fxq "$arg rule" "$old/index"; then echo rule
        else echo none; fi
        exit ;;
    interval)
        case "$arg" in 1|3|7|14|30) days=$arg;; *) fail "无效的检查周期";; esac
        echo "$days" > "$state/period.tmp"
        mv "$state/period.tmp" "$state/interval"
        schedule; report; exit ;;
    auto)
        case "$arg" in 1) rm -f "$state/manual";; 0) touch "$state/manual";; *) fail "开关无效";; esac
        auto=$arg; schedule; report; exit ;;
    enable) case "$arg" in 0|1) enabled=$arg;; *) fail "开关无效";; esac ;;
    profile) profile=$arg ;;
    sync)
        [ "$enabled$auto" = 11 ] && [ -f "$state/schedule" ] || exit 0
        read -r due < "$state/schedule"
        [ "$now" -ge "$due" ] || exit 0
        [ ! -f "$mod/disable" ] && [ ! -f "$mod/remove" ] || { schedule; exit 0; }
        # In case of an offline device, retry tomorrow instead of spinning.
        echo "$((now+86400))" > "$state/retry.tmp"
        mv "$state/retry.tmp" "$old/$profile.retry"
        schedule ;;
    apply|update|allow|deny) ;;
    *) fail "未知操作" ;;
esac
select_rule
rm -rf "$new"
mkdir "$new"
for f in "$old"/*.txt "$old"/*.checked "$old"/*.retry; do
    [ ! -f "$f" ] || cp "$f" "$new/"
done
for list in allow deny; do
    : > "$new/$list.in"
    if [ "$action" = "$list" ]; then
        if [ "$arg" != '-' ]; then
            case "$arg" in ''|*[!a-zA-Z0-9+/=]*) fail "名单编码错误";; esac
            printf '%s' "$arg" | base64 -d > "$new/$list.in" || fail "名单解码失败"
        fi
    elif [ -f "$old/$list" ]; then
        cp "$old/$list" "$new/$list.in"
    fi
done

download() {
    [ -x /system/bin/curl ] || fail "系统缺少 curl，无法在线更新"
    for base in 'https://raw.githubusercontent.com/TG-Twilight/AWAvenue-Ads-Rule/main/Filters' \
                'https://gcore.jsdelivr.net/gh/TG-Twilight/AWAvenue-Ads-Rule@main/Filters'; do
        if /system/bin/curl -q -fsS --proto '=https' --connect-timeout 8 --max-time 15 \
            --max-filesize 2097152 -o "$new/incoming" "$base/$file" 2>/dev/null; then return; fi
    done
    fail "更新失败，已保留原规则"
}
stamp() { awk '$1=="!Update" && $2=="time:" { print $3 "T" $4; exit }' "$1"; }
src="$builtin"
if [ -s "$new/$profile.txt" ] && [ ! "$(stamp "$builtin")" \> "$(stamp "$new/$profile.txt")" ]; then
    src="$new/$profile.txt"
fi
if [ "$action" = sync ] || [ "$action" = update ]; then
    download
    [ "$(stamp "$new/incoming")" \> "$(stamp "$src")" ] || \
        [ "$(stamp "$new/incoming")" = "$(stamp "$src")" ] || fail "收到旧版或无效规则"
    mv -f "$new/incoming" "$new/$profile.txt"
    src="$new/$profile.txt"
    echo "$now" > "$new/$profile.checked"
    rm -f "$new/$profile.retry"
fi
[ -f "$new/$profile.checked" ] || echo "$now" > "$new/$profile.checked"
: > "$new/allow"; : > "$new/deny"
awk -v title="$title" -v out="$new" -f "$mod/compile.awk" "$src" "$new/allow.in" "$new/deny.in" >&2
rm "$new/allow.in" "$new/deny.in"
echo "$enabled $profile" > "$new/config"

# Only rewrite the compiled list. Leave the original OEM entries untouched.
if [ "$action" != status ] && [ "$enabled" = 1 ]; then
    if is_foreign; then fail "其他模块已挂载 hosts"; fi
    if counter_start; then
        if [ -z "$ours" ] || [ ! -f "$old/counted" ]; then
            trap 'counter_stop || :' EXIT
        fi
        sed -i "s/^0[.]0[.]0[.]0 /$sink /;s/^:: /::ffff:$sink /" "$new/hosts"
        touch "$new/counted"
    fi
fi
if [ -n "$ours" ]; then cp "$old/base" "$new/base"; else cp "$target" "$new/base"; fi
{ cat "$new/base"; printf '\n# Snowveil\n'; cat "$new/hosts"; } > "$new/combined"
mv "$new/combined" "$new/hosts"
chmod 0644 "$new/hosts"
chcon --reference="$target" "$new/hosts" || fail "无法设置 hosts 安全上下文"
echo "$other" > "$state/pending"

# The old mount stays live throughout downloading and compilation.
replace=0
if [ "$action" != status ]; then
    if [ -n "$ours" ]; then
        if [ "$enabled" = 1 ] && cmp -s "$new/hosts" "$old/hosts"; then
            # Reuse the bound inode. This also makes an unchanged refresh gapless.
            rm "$new/hosts"
            ln "$old/hosts" "$new/hosts" || fail "无法复用当前挂载"
        else
            umount "$target" || fail "无法卸载旧规则"
            replace=1
        fi
    else
        replace=1
    fi
fi
rollback() {
    if [ "$replace" = 1 ]; then
        if [ "$new/hosts" -ef "$target" ]; then umount "$target" || fail "无法回退挂载"; fi
        if [ -n "$ours" ]; then mount -o bind "$old/hosts" "$target" || fail "请重新应用规则"; fi
    fi
    fail "应用失败，已恢复原配置"
}
if [ "$replace" = 1 ] && [ "$enabled" = 1 ]; then
    mount -o bind "$new/hosts" "$target" || rollback
    [ "$new/hosts" -ef "$target" ] || rollback
fi
mv -f "$state/pending" "$state/current" || rollback
trap - EXIT
old=$new
ours=
if [ "$old/hosts" -ef "$target" ]; then ours=$other; fi
schedule
report
