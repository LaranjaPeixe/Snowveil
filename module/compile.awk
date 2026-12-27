# Inputs: one official hosts list, then allow and deny entries.
# Only validated domain names reach hosts or the WebUI JSON.
function fail(s) { failed=1; print s; exit 1 }
function valid(d,  parts,n,i) {
    if (length(d)>253 || d !~ /^[a-z0-9.-]+$/ || d !~ /[.]/ ||
        d ~ /^[0-9.]+$/ || d ~ /[.]localhost$/ || d ~ /[.][0-9]+$/) return 0
    n=split(d,parts,".")
    for (i=1;i<=n;i++)
        if (!length(parts[i]) || length(parts[i])>63 || parts[i] ~ /^-|-$/) return 0
    return 1
}
function add(d,why) {
    if (!(d in seen)) { seen[d]=1; ordered[++total]=d }
    source[d]=why
}
{ sub(/\r$/,"") }
FILENAME==ARGV[1] {
    if ($0==title) titled=1
    if ($1=="!Total" && $2=="lines:" && $3 ~ /^[0-9]+$/) expected=$3
    if ($1=="!Version:" && $2 ~ /^[0-9A-Za-z._-]+$/) version=$2
    if ($1=="!Update" && $2=="time:" && $3 ~ /^[0-9]+-[0-9]+-[0-9]+$/) date=$3
    if (!NF || $0 ~ /^[!#]/) next
    if (NF!=2) fail("规则行格式错误")
    if (($1=="127.0.0.1" || $1=="::1") && $2=="localhost") next
    d=tolower($2)
    if (!valid(d)) fail("规则包含无效域名")
    if ($1=="0.0.0.0") v4[d]++
    else if ($1=="::") v6[d]++
    else fail("规则包含非拦截地址")
    lines++
    add(d,"rule")
    next
}
{
    if (!NF) next
    d=tolower($1)
    sub(/[.]$/,"",d)
    if (NF!=1 || !valid(d)) fail("第 " FNR " 行不是有效域名")
    key=(FILENAME==ARGV[2] ? "allow" : "deny")
    if (listed[key,d]++) next
    if (++size[key]>200) fail("每份名单最多 200 个域名")
    list[key]=list[key] (size[key]>1 ? "," : "") "\"" d "\""
    print d > (out "/" key)
    if (key=="allow") allow[d]=1
    else add(d,"custom")
}
END {
    if (failed) exit 1
    if (!titled || !version || !date || expected!=lines || lines<200)
        fail("秋风规则版本、格式或行数异常")
    for (i=1;i<=total;i++) {
        d=ordered[i]
        if (v4[d]!=v6[d]) fail("IPv4 与 IPv6 规则不完整")
        if (d in allow) continue
        count++
        print "0.0.0.0 " d "\n:: " d > (out "/hosts")
        print d,source[d] > (out "/index")
    }
    printf "\"version\":\"%s\",\"date\":\"%s\",\"count\":%d,\"allow\":[%s],\"deny\":[%s]",version,date,count,list["allow"],list["deny"] > (out "/meta")
}
