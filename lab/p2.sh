#!/bin/bash
# ---------------------------------------------------------------------------
# P2 topology (subject's diagram):
#
#   host_<login>-1 --e1--e1-- routeur_<login>-1 --e0--e0-- Switch_<login>
#                                                            |e1
#   host_<login>-2 --e1--e1-- routeur_<login>-2 --e0---------+
#
# p2_up static      -> vxlan10 with "remote"  (configs *_s)
# p2_up multicast   -> vxlan10 with "group"   (configs *_g)
# ---------------------------------------------------------------------------
p2_up() {
  local mode=${1:-static} sfx
  case "$mode" in
    static)    sfx=_s ;;
    multicast) sfx=_g ;;
    *) die "p2_up: mode must be 'static' or 'multicast'" ;;
  esac

  info "P2 - VXLAN $VNI, $mode mode"
  node_start "$P2_H1" "$IMG_HOST"
  node_start "$P2_H2" "$IMG_HOST"
  node_start "$P2_R1" "$IMG_ROUTER"
  node_start "$P2_R2" "$IMG_ROUTER"

  switch_add "$P2_SW"
  switch_port "$P2_SW" "$P2_R1" eth0        # Switch e0
  switch_port "$P2_SW" "$P2_R2" eth0        # Switch e1
  link "$P2_H1" eth1 "$P2_R1" eth1
  link "$P2_H2" eth1 "$P2_R2" eth1

  apply "$P2_R1" "P2/${P2_R1}${sfx}"
  apply "$P2_R2" "P2/${P2_R2}${sfx}"
  apply "$P2_H1" "P2/$P2_H1"
  apply "$P2_H2" "P2/$P2_H2"
}

# Exercise both the VXLAN data plane and the packets visible on the underlay.
check_p2() {
  local mode=${1:-static} n mac capture pid
  local peer
  for n in "$P2_R1" "$P2_R2"; do
    # each VTEP must point at the OTHER one: R1 (.1) -> .2, R2 (.2) -> .1
    if [ "$n" = "$P2_R1" ]; then peer=10.1.1.2; else peer=10.1.1.1; fi
    expect_out "$n: VNI 10 and UDP 4789" 'vxlan id 10 .*dstport 4789' \
      sh_in "$n" ip -d link show vxlan10
    expect_out "$n: VXLAN attached to br0" 'master br0' \
      sh_in "$n" ip link show vxlan10
    if [ "$mode" = multicast ]; then
      expect_out "$n: multicast group" 'group 239\.1\.1\.1' \
        sh_in "$n" ip -d link show vxlan10
    else
      expect_out "$n: static remote VTEP is $peer" "remote ${peer//./\\.} " \
        sh_in "$n" ip -d link show vxlan10
    fi
  done

  capture=$(mktemp)
  sh_in "$P2_R1" timeout 12 tcpdump -l -nn -vv -i eth0 'udp port 4789' > "$capture" 2>&1 &
  pid=$!
  sleep 1
  sh_in "$P2_H1" ip neigh flush dev eth1
  expect "host 1 reaches host 2" retry 8 sh_in "$P2_H1" ping -c 1 -W 1 30.1.1.2
  expect "host 2 reaches host 1" sh_in "$P2_H2" ping -c 2 -W 1 30.1.1.1
  mac=$(sh_in "$P2_H2" cat /sys/class/net/eth1/address)
  expect_out "$P2_R1 learned host 2 MAC via 10.1.1.2" "$mac.*dst 10\.1\.1\.2" \
    sh_in "$P2_R1" bridge fdb show dev vxlan10
  mac=$(sh_in "$P2_H1" cat /sys/class/net/eth1/address)
  expect_out "$P2_R2 learned host 1 MAC via 10.1.1.1" "$mac.*dst 10\.1\.1\.1" \
    sh_in "$P2_R2" bridge fdb show dev vxlan10
  wait "$pid" || true  # timeout terminates the capture after 12 seconds
  expect_out "capture contains VXLAN VNI 10" 'vni 10' cat "$capture"
  expect_out "capture contains encapsulated ICMP" 'ICMP echo' cat "$capture"
  if [ "$mode" = multicast ]; then
    expect_out "capture contains multicast VXLAN traffic" '239\.1\.1\.1\.4789' cat "$capture"
  fi
  rm -f "$capture"
}
