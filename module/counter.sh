#!/system/bin/sh
# Sourced under the engine lock. IPv4-mapped IPv6 connections also use IPv4
# OUTPUT. Reject TCP immediately with RST to avoid kernel SYN retransmissions.
sink=127.83.86.1
tag=snowveil-v1
ipt=/system/bin/iptables
owner=$state/counter-owned
hits=null

counter_rule() {
    case "$2" in tcp) reject=tcp-reset ;; udp) reject=icmp-port-unreachable ;; esac
    "$ipt" -w 2 "$1" OUTPUT -d "$sink/32" -p "$2" -m comment --comment "$tag" \
        -j REJECT --reject-with "$reject" 2>/dev/null
}

# Read both exact rules in one snapshot, without resetting any counters.
# Reject ambiguous output rather than guessing a number or adding duplicates.
counter_read() {
    "$ipt" -w 2 -v -S OUTPUT 2>/dev/null | awk -v dst="$sink/32" -v tag="$tag" '
        $1=="-P" && $2=="OUTPUT" { listed=1 }
        $1=="-A" && ($4==dst || index($0, "--comment " tag " ")) {
            if ($2!="OUTPUT" || $3!="-d" || $4!=dst || $5!="-p" ||
                $7!="-m" || $8!="comment" || $9!="--comment" || $10!=tag ||
                $11!="-c" || $12!~/^[0-9]+$/ || $14!="-j" || $15!="REJECT" ||
                $16!="--reject-with" || NF!=17 || seen[$6]++ ||
                !(($6=="tcp" && $17=="tcp-reset") ||
                  ($6=="udp" && $17=="icmp-port-unreachable"))) exit 1
            packets+=$12; found++
        }
        END {
            if (!listed) exit 1
            if (found==2) printf "%.0f\n",packets
            else if (found) print "partial"
        }
    '
}

counter_stop() {
    [ -f "$owner" ] || return 0
    # Delete by full rule specification, never by position or chain flush.
    incomplete=0
    counter_rule -D tcp || incomplete=1
    counter_rule -D udp || incomplete=1
    if [ "$incomplete" = 1 ]; then
        remaining=$(counter_read) || return 1
        [ -z "$remaining" ] || return 1
    fi
    rm -f "$owner"
}

counter_start() {
    [ -x "$ipt" ] && [ ! -f "$mod/disable" ] && [ ! -f "$mod/remove" ] || return 1
    packets=$(counter_read) || return 1
    if [ -n "$packets" ]; then
        [ -f "$owner" ] || return 1
        if [ "$packets" != partial ]; then hits=$packets; return 0; fi
        counter_stop || return 1
    fi
    # Publish the two loopback entries only when both protocols are covered.
    touch "$owner" || return 1
    if counter_rule -I udp && counter_rule -I tcp && packets=$(counter_read); then
        case "$packets" in ''|partial) ;; *) hits=$packets; return 0 ;; esac
    fi
    counter_stop || :
    return 1
}
