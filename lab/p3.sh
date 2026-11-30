#!/bin/bash
# ---------------------------------------------------------------------------
# P3 topology (subject's diagram):
#
#                          routeur_<login>-1  (RR / spine)
#                   e0 /        e1 |        \ e2
#                     /            |         \
#            routeur_<login>-2      routeur_<login>-3     routeur_<login>-4     (leaves / VTEPs)
#               e1 |             e0 |          e0 |
#        host_<login>-1    host_<login>-2   host_<login>-3
#
# p3_up            -> fabric + hosts configured
# p3_up --staged   -> fabric only; the hosts stay unaddressed so that the
#                     check can show "type 3 only, no type 2 yet", then bring
#                     them up one by one exactly like the subject does.
# ---------------------------------------------------------------------------
p3_up() {
  local staged=0 host_state=up
  [ "${1:-}" = "--staged" ] && staged=1
  [ "$staged" -eq 0 ] || host_state=down

  info "P3 - BGP EVPN fabric, VNI $VNI, AS 1, route reflector $P3_RR"
  node_start "$P3_RR" "$IMG_ROUTER"
  node_start "$P3_L2" "$IMG_ROUTER"
  node_start "$P3_L3" "$IMG_ROUTER"
  node_start "$P3_L4" "$IMG_ROUTER"
  node_start "$P3_H1" "$IMG_HOST"
  node_start "$P3_H2" "$IMG_HOST"
  node_start "$P3_H3" "$IMG_HOST"

  # underlay: RR e0/e1/e2 towards the three leaves, on their own uplink port
  link "$P3_RR" eth0 "$P3_L2" eth0
  link "$P3_RR" eth1 "$P3_L3" eth1
  link "$P3_RR" eth2 "$P3_L4" eth2
  # access side
  link "$P3_L2" eth1 "$P3_H1" eth1 "$host_state"
  link "$P3_L3" eth0 "$P3_H2" eth0 "$host_state"
  link "$P3_L4" eth0 "$P3_H3" eth0 "$host_state"

  apply "$P3_RR" "P3/$P3_RR"
  apply "$P3_L2" "P3/$P3_L2"
  apply "$P3_L3" "P3/$P3_L3"
  apply "$P3_L4" "P3/$P3_L4"

  if [ "$staged" -eq 0 ]; then
    apply "$P3_H1" "P3/$P3_H1"
    apply "$P3_H2" "P3/$P3_H2"
    apply "$P3_H3" "P3/$P3_H3"
  else
    step "host interfaces left down and unaddressed (staged mode)"
  fi
}

# Run against p3_up --staged: hosts initially have down/unaddressed access ports.
# Fails when the query itself fails; only "no matching route" is an empty success.
evpn_routes() {
  local out
  out=$(sh_in "$1" vtysh -c 'show bgp l2vpn evpn') || return 1
  printf '%s\n' "$out" | grep -E '^ [* >is]+\[[23]\]:' || true
}

# no_type2 <node>  -- the EVPN query succeeds and holds no type 2 route
no_type2() {
  local routes
  routes=$(evpn_routes "$1") || return 1
  [[ $routes != *"[2]:"* ]]
}

fabric_ready() {
  sh_in "$P3_RR" vtysh -c 'show bgp l2vpn evpn summary json' |
    python3 -c 'import json,sys; p=json.load(sys.stdin).get("peers",{}); sys.exit(not (len(p)==3 and all(v.get("state")=="Established" for v in p.values())))'
}

# no pipe into grep -q: under pipefail an early-exiting grep can SIGPIPE the
# producer and turn a match into a failure
route_present() {
  local routes
  routes=$(evpn_routes "$1") || return 1
  [[ $routes == *"$2"* ]]
}

check_p3() {
  local n mac routes capture pid src dst
  expect "three EVPN sessions established on RR" retry 60 fabric_ready
  expect_out "RR has three FULL OSPF neighbors" '^3$' \
    sh -c '"$@" | grep -c "Full/"' sh \
    "$DOCKER" exec "$(container_name "$P3_RR")" vtysh -c 'show ip ospf neighbor'
  for n in 2 3 4; do
    expect "type 3 route from VTEP 1.1.1.$n" retry 20 route_present "$P3_RR" "[3]:[0]:[32]:[1.1.1.$n]"
  done
  for n in "$P3_RR" "$P3_L2" "$P3_L3" "$P3_L4"; do
    expect "$n: no type 2 route before host activation" no_type2 "$n"
  done
  for n in "$P3_L2" "$P3_L3" "$P3_L4"; do
    expect_out "$n: VNI 10 without data-plane learning" 'vxlan id 10 .*nolearning' \
      sh_in "$n" ip -d link show vxlan10
  done

  # ARP DAD probes use sender IP 0.0.0.0; they generate Ethernet frames without
  # assigning IPv4 to the host. Merely opening a console need not send a frame.
  sh_in "$P3_H1" ip link set eth1 up
  expect "unaddressed host sends Ethernet probes" sh_in "$P3_H1" arping -D -I eth1 -c 2 20.1.1.250
  expect_empty "host 1 still has no global IPv4" \
    sh_in "$P3_H1" ip -4 -o addr show scope global
  mac=$(sh_in "$P3_H1" cat /sys/class/net/eth1/address)
  expect "RR learns MAC-only type 2" retry 15 route_present "$P3_RR" "[2]:[0]:[48]:[$mac]"
  expect "remote VTEP learns reflected type 2" retry 15 route_present "$P3_L4" "[2]:[0]:[48]:[$mac]"

  for n in "$P3_H1" "$P3_H2" "$P3_H3"; do apply "$n" "P3/$n"; done
  capture=$(mktemp)
  sh_in "$P3_RR" timeout 15 tcpdump -l -nn -vv -i eth0 'udp port 4789 or ip proto 89' > "$capture" 2>&1 &
  pid=$!
  sleep 1
  for src in 1 2 3; do
    for dst in 1 2 3; do
      [ "$src" != "$dst" ] || continue
      expect "host $src reaches host $dst" retry 10 sh_in "host_${LOGIN}-$src" ping -c 1 -W 1 "20.1.1.$dst"
    done
  done
  wait "$pid" || true
  expect_out "capture contains VXLAN VNI 10" 'vni 10' cat "$capture"
  expect_out "capture contains encapsulated ICMP" 'ICMP echo' cat "$capture"
  expect_out "capture contains OSPF" 'OSPFv2' cat "$capture"
  rm -f "$capture"
}
