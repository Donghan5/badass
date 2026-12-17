#!/bin/sh
# Check the part that is open in GNS3 - run in the VM, or "make test" outside.
#
#   /badass/scripts/check.sh [p1|p2|p3]     no argument: guessed from the nodes
#
# Open the project in GNS3 first: its nodes start and configure themselves -
# except P3, which opens stopped: start its routers, then its hosts step by
# step (P3/README.md). Run this at each step: it checks what that step must show.
# This script only LOOKS. It runs commands in the nodes' containers and compares
# the answers with what the part must show; it never configures anything, so
# what passes here is exactly what the evaluator will see.
#
# P2: open P2 (static) or P2-multicast - the mode is read from vxlan10.

pass=0 fail=0

die() {
    echo "check.sh: $*" >&2
    exit 2
}

# GNS3 names its containers GNS3.<...> and gives each the node's name as hostname
NODES=$(docker ps -q --filter name=GNS3. \
        | xargs -r docker inspect -f '{{.Config.Hostname}} {{.Id}}')

cid() {
    [ $# -eq 1 ] || die "usage: cid NODE"
    echo "$NODES" | awk -v n="$1" '$1 == n { print $2 }'
}

on() {
    [ $# -eq 2 ] || die "usage: on NODE COMMAND"
    docker exec "$(cid "$1")" sh -c "$2" 2>/dev/null
}

has() {
    [ $# -eq 3 ] || die "usage: has NODE COMMAND TEXT"
    on "$1" "$2" | grep -qF -- "$3"
}

at_least() {
    [ $# -eq 4 ] || die "usage: at_least COUNT NODE COMMAND REGEX"
    [ "$(on "$2" "$3" | grep -cE -- "$4")" -ge "$1" ]
}

ping_ok() {
    [ $# -eq 2 ] || die "usage: ping_ok NODE IP"
    on "$1" "ping -c 1 -W 2 $2" >/dev/null
}

no_ipv4() {
    [ $# -eq 1 ] || die "usage: no_ipv4 NODE"
    # a node that is not running gives no output either: that must fail
    addrs=$(on "$1" 'ip -4 addr') || return 1
    ! echo "$addrs" | grep inet | grep -qvF 'inet 127.0.0.1/'
}

mac_of() {
    [ $# -eq 2 ] || die "usage: mac_of NODE PREFIX"
    on "$1" "cat /sys/class/net/\$(ip -4 addr | awk '/inet $2/ { print \$NF }')/address"
}

# P3: host N is plugged into routeur_pzinurov-(N+1), host 1 on eth1, the others on eth0
port_of() {
    [ $# -eq 1 ] || die "usage: port_of HOST_NUMBER"
    if [ "$1" = 1 ]; then echo eth1; else echo eth0; fi
}

mac_on() {
    [ $# -eq 2 ] || die "usage: mac_on NODE IFACE"
    on "$1" "cat /sys/class/net/$2/address"
}

has_ipv4() {
    [ $# -eq 1 ] || die "usage: has_ipv4 NODE"
    has "$1" 'ip -4 addr' 'inet 20.1.1.'
}

advertises() {
    [ $# -eq 2 ] || die "usage: advertises ROUTER MAC"
    [ -n "$2" ] && has "$1" "vtysh -c 'show bgp l2vpn evpn route type macip'" "$2"
}

no_type2() {
    [ $# -eq 1 ] || die "usage: no_type2 ROUTER"
    # a router that does not answer must fail, not pass as "no route"
    routes=$(on "$1" "vtysh -c 'show bgp l2vpn evpn route type macip'") || return 1
    ! echo "$routes" | grep -q '\[2\]:\['
}

learned() {
    [ $# -eq 4 ] || die "usage: learned ROUTER COMMAND HOST PREFIX"
    m=$(mac_of "$3" "$4"); [ -n "$m" ] && has "$1" "$2" "$m"
}

report() {
    [ $# -eq 2 ] || die "usage: report EXIT_STATUS DESCRIPTION"
    if [ "$1" = 0 ]; then pass=$((pass + 1)); echo "  ok    $2"
    else                  fail=$((fail + 1)); echo "  FAIL  $2"; fi
}

check() {
    [ $# -ge 2 ] || die "usage: check DESCRIPTION COMMAND..."
    desc=$1; shift
    "$@"; report $? "$desc"
}

await() {
    [ $# -ge 3 ] || die "usage: await SECONDS DESCRIPTION COMMAND..."
    end=$(($(date +%s) + $1)) desc=$2; shift 2
    until "$@"; do
        [ "$(date +%s)" -ge "$end" ] && { report 1 "$desc (waited)"; return; }
        sleep 2
    done
    report 0 "$desc"
}

p1() {
    R=routeur_pzinurov
    for d in zebra bgpd ospfd isisd; do
        await 30 "$R runs $d" on $R "pidof $d >/dev/null"
    done
    await 30 "$R: BGP configured (AS 65001)" has $R "vtysh -c 'show running-config'" "router bgp 65001"
    check    "$R: OSPF configured"           has $R "vtysh -c 'show running-config'" "router ospf"
    check    "$R: IS-IS configured"          has $R "vtysh -c 'show running-config'" "router isis"
    for n in host_pzinurov-1 $R; do
        check "$n has no IPv4 address" no_ipv4 "$n"
    done
}

p2() {
    R1=routeur_pzinurov-1 R2=routeur_pzinurov-2 H1=host_pzinurov-1 H2=host_pzinurov-2
    if has $R1 "ip -d link show vxlan10" "group 239.1.1.1"; then
        echo "  (multicast mode)"
        peer1="group 239.1.1.1" peer2="group 239.1.1.1"
    else
        echo "  (static mode)"
        peer1="remote 10.1.1.2" peer2="remote 10.1.1.1"
    fi
    await 30 "$R1: vxlan10 is VNI 10, $peer1" has $R1 "ip -d link show vxlan10" "id 10 $peer1"
    await 30 "$R2: vxlan10 is VNI 10, $peer2" has $R2 "ip -d link show vxlan10" "id 10 $peer2"
    for r in $R1 $R2; do
        check "$r: vxlan10 and eth1 in br0" \
            at_least 2 "$r" "ip link show master br0" ' (vxlan10|eth1)[:@]'
    done
    await 30 "$H1 -> $H2 (30.1.1.2)" ping_ok $H1 30.1.1.2
    await 30 "$H2 -> $H1 (30.1.1.1)" ping_ok $H2 30.1.1.1
    await 30 "$R1 learned $H2's MAC through vxlan10" learned $R1 "bridge fdb show dev vxlan10" $H2 30.1.1.
    await 30 "$R2 learned $H1's MAC through vxlan10" learned $R2 "bridge fdb show dev vxlan10" $H1 30.1.1.
}

p3() {
    RR=routeur_pzinurov-1
    await 60 "$RR: 3 OSPF neighbours Full" \
        at_least 3 $RR "vtysh -c 'show ip ospf neighbor'" Full
    await 60 "$RR: 3 BGP sessions Established" \
        at_least 3 $RR "vtysh -c 'show bgp neighbors'" 'BGP state = Established'
    for n in 2 3 4; do      # type 3: every leaf knows every VTEP, itself included
        await 60 "routeur_pzinurov-$n: type 3 routes from the three VTEPs" \
            at_least 3 routeur_pzinurov-$n "vtysh -c 'show bgp l2vpn evpn route type multicast'" \
                '\[32\]:\[1\.1\.1\.[234]\]'
    done
    # The hosts: the evaluation's three steps, told apart by what is running.
    #   step 1  no host running            no type 2 route anywhere
    #   step 2  a host running, no IPv4    its MAC still in a type 2 route
    #   step 3  hosts with addresses       type 2 routes, and they ping
    up= addressed=
    for h in 1 2 3; do
        [ -n "$(cid host_pzinurov-$h)" ] || continue
        up="$up $h"
        has_ipv4 host_pzinurov-$h && addressed="$addressed $h"
    done
    if [ -z "$up" ]; then
        echo "  (step 1: no host running)"
        before=$fail
        for n in 1 2 3 4; do
            await 30 "routeur_pzinurov-$n: no type 2 route" no_type2 routeur_pzinurov-$n
        done
        [ $fail = $before ] || echo "  hosts just stopped? A leaf keeps their MACs 300 s: bounce its host port (P3/README.md)"
        return
    fi
    [ "$up" != "$addressed" ] && echo "  (step 2: a host is running with no IPv4)"
    for h in $up; do
        case " $addressed " in
            *" $h "*) ;;
            *) check "host_pzinurov-$h is up with no IPv4" true ;;
        esac
        # its MAC, read from its port - not through an IPv4 it may not have
        m=$(mac_on host_pzinurov-$h "$(port_of $h)")
        for n in 1 2 3 4; do    # the RR and every leaf, its own and the remote ones
            await 30 "routeur_pzinurov-$n: type 2 route for host_pzinurov-$h's MAC" \
                advertises routeur_pzinurov-$n "$m"
        done
    done
    # each host starts on its own: wait for each one, not only the first
    for a in $addressed; do for b in $addressed; do
        [ $a = $b ] && continue
        await 30 "host_pzinurov-$a -> 20.1.1.$b" ping_ok host_pzinurov-$a 20.1.1.$b
    done; done
    case "$up" in
        " 1 2 3") [ "$addressed" = "$up" ] && echo "  (step 3: all hosts up, with addresses)" ;;
        *)        echo "  not every host is up and addressed: step 3 (ping between all three) not checked" ;;
    esac
}

part=$1
if [ -z "$part" ]; then
    if   [ -n "$(cid routeur_pzinurov-4)" ]; then part=p3
    elif [ -n "$(cid routeur_pzinurov)"   ]; then part=p1
    elif [ -n "$(cid routeur_pzinurov-1)" ]; then part=p2
    else echo "No BADASS node is running: open P1, P2, P2-multicast or P3 in GNS3 (P3 opens stopped: start its routers)."; exit 2
    fi
fi
case $part in
    p1) need=routeur_pzinurov   ;;
    p2) need=routeur_pzinurov-2 ;;
    p3) need=routeur_pzinurov-4 ;;
    *)  echo "usage: $0 [p1|p2|p3]"; exit 2 ;;
esac
[ -z "$(cid $need)" ] && { echo "$part is not the project open in GNS3 (no $need running)."; exit 2; }

dup=$(echo "$NODES" | awk '{ print $1 }' | sort | uniq -d)
[ -n "$dup" ] && { echo "Two projects are running (twice: $dup) - close one."; exit 2; }

echo "$part:"
$part
echo "$pass/$((pass + fail)) passed"
[ $fail = 0 ]
