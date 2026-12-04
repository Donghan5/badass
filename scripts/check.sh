#!/bin/sh
# Check the part that is open in GNS3 - run in the VM, or "make test" outside.
#
#   /badass/scripts/check.sh [p1|p2|p3]     no argument: guessed from the nodes
#
# Open the project in GNS3 first: its nodes start and configure themselves.
# This script only LOOKS. It runs commands in the nodes' containers and compares
# the answers with what the part must show; it never configures anything, so
# what passes here is exactly what the evaluator will see.
#
# P2: open P2 (static) or P2-multicast - the mode is read from vxlan10.

pass=0 fail=0

# ------------------------------------------------------------------ helpers --
# GNS3 names its containers GNS3.<...> and gives each the node's name as hostname
NODES=$(docker ps -q --filter name=GNS3. \
        | xargs -r docker inspect -f '{{.Config.Hostname}} {{.Id}}')

cid() {         # cid NODE -> its container id, empty if not running
    echo "$NODES" | awk -v n="$1" '$1 == n { print $2 }'
}

on() {          # on NODE "command"  - run a command inside a node
    docker exec "$(cid "$1")" sh -c "$2" 2>/dev/null
}

has() {         # has NODE "command" TEXT  - the command's output contains TEXT
    on "$1" "$2" | grep -qF -- "$3"
}

at_least() {    # at_least N NODE "command" REGEX  - N or more output lines match
    [ "$(on "$2" "$3" | grep -cE -- "$4")" -ge "$1" ]
}

ping_ok() {     # ping_ok NODE IP
    on "$1" "ping -c 1 -W 2 $2" >/dev/null
}

no_ipv4() {     # no_ipv4 NODE  - nothing but 127.0.0.1
    # a node that is not running gives no output either: that must fail
    addrs=$(on "$1" 'ip -4 addr') || return 1
    [ -z "$(echo "$addrs" | grep inet | grep -vF 'inet 127.0.0.1/')" ]
}

mac_of() {      # mac_of NODE PREFIX  - MAC of the interface holding PREFIX.x
    on "$1" "cat /sys/class/net/\$(ip -4 addr | awk '/inet $2/ { print \$NF }')/address"
}

learned() {     # learned ROUTER "command" HOST PREFIX  - HOST's MAC in the output
    m=$(mac_of "$3" "$4"); [ -n "$m" ] && has "$1" "$2" "$m"
}

report() {      # report OK DESCRIPTION
    if [ "$1" = 0 ]; then pass=$((pass + 1)); echo "  ok    $2"
    else                  fail=$((fail + 1)); echo "  FAIL  $2"; fi
}

check() {       # check DESCRIPTION command...  - must be true now
    desc=$1; shift
    "$@"; report $? "$desc"
}

await() {       # await SECONDS DESCRIPTION command...  - must become true in time
    end=$(($(date +%s) + $1)) desc=$2; shift 2
    until "$@"; do
        [ "$(date +%s)" -ge "$end" ] && { report 1 "$desc (waited)"; return; }
        sleep 2
    done
    report 0 "$desc"
}

# -------------------------------------------------------------------- parts --
p1() {
    R=routeur_pzinurov
    for d in zebra bgpd ospfd isisd; do
        await 30 "$R runs $d" on $R "pidof $d >/dev/null"
    done
    await 30 "$R: BGP configured (AS 65001)" has $R "vtysh -c 'show running-config'" "router bgp 65001"
    check    "$R: OSPF configured"           has $R "vtysh -c 'show running-config'" "router ospf"
    check    "$R: IS-IS configured"          has $R "vtysh -c 'show running-config'" "router isis"
    for n in host_pzinurov-1 $R; do
        check "$n has no IPv4 address" no_ipv4 $n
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
            at_least 2 $r "ip link show master br0" ' (vxlan10|eth1)[:@]'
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
    # each host starts on its own: wait for each one, not only the first
    for a in 1 2 3; do for b in 1 2 3; do
        [ $a = $b ] && continue
        await 30 "host_pzinurov-$a -> 20.1.1.$b" ping_ok host_pzinurov-$a 20.1.1.$b
    done; done
    for h in 1 2 3; do      # type 2: the RR reflects every host's MAC
        await 30 "$RR: type 2 route for host_pzinurov-$h's MAC" \
            learned $RR "vtysh -c 'show bgp l2vpn evpn route type macip'" host_pzinurov-$h 20.1.1.
    done
}

# --------------------------------------------------------------------- main --
part=$1
if [ -z "$part" ]; then
    if   [ -n "$(cid routeur_pzinurov-4)" ]; then part=p3
    elif [ -n "$(cid routeur_pzinurov)"   ]; then part=p1
    elif [ -n "$(cid routeur_pzinurov-1)" ]; then part=p2
    else echo "No BADASS node is running: open P1, P2, P2-multicast or P3 in GNS3."; exit 2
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
