#!/bin/bash
# ---------------------------------------------------------------------------
# P1 topology:  host_<login>-1   and   routeur_<login>   (no link, like the
# subject's diagram).  Both nodes must simply be up and consoleable.
# ---------------------------------------------------------------------------
p1_up() {
  info "P1 - two docker nodes in GNS3 style"
  node_start "$P1_HOST"   "$IMG_HOST"
  node_start "$P1_ROUTER" "$IMG_ROUTER"
  apply "$P1_HOST"   "P1/$P1_HOST"
  apply "$P1_ROUTER" "P1/$P1_ROUTER"
}

# ---------------------------------------------------------------------------
# P1 verification - exactly what the subject asks for part 1:
#
#   image 1 : "a system of your choice + at least busybox or an equivalent"
#   image 2 : zebra/quagga + BGPD active and configured + OSPFD active and
#             configured + an IS-IS routing engine + busybox
#   both    : working nodes you can connect to
#   and     : "No IP address should be configured by default"
# ---------------------------------------------------------------------------
check_p1() {
  echo
  info "P1 - image 1: $P1_HOST"
  expect     "node is running"                       node_running "$P1_HOST"
  expect_out "busybox is present"      'BusyBox'     sh_in "$P1_HOST" busybox
  expect_out "/bin/sh is busybox ash"  'busybox'     sh_in "$P1_HOST" readlink -f /bin/sh
  expect_out "iproute2 available"      'bin/ip$' \
                                     sh_in "$P1_HOST" sh -c 'command -v ip' 
  # "No IP address should be configured by default": the IMAGE, before any
  # node configuration is applied (a fresh container, nothing mounted)
  expect_empty "image has no IPv4 address by default" \
      fresh "$IMG_HOST" ip -4 -o addr show scope global
  expect_empty "still no IPv4 address after the P1 config" \
      sh_in "$P1_HOST" ip -4 -o addr show scope global

  echo
  info "P1 - image 2: $P1_ROUTER"
  expect     "node is running"                       node_running "$P1_ROUTER"
  expect_out "busybox is present"      'BusyBox'     sh_in "$P1_ROUTER" busybox

  # the four routing engines the subject enumerates
  for d in zebra bgpd ospfd isisd; do
      expect "$d is ACTIVE"            sh_in "$P1_ROUTER" pidof "$d"
  done
  expect_out "daemons file enables them" 'zebra=yes' \
                                         sh_in "$P1_ROUTER" cat /etc/frr/daemons

  # ... and that they are *configured*, not just running
  expect_out "bgpd is configured"   'router bgp 65001' \
      sh_in "$P1_ROUTER" vtysh -c 'show running-config'
  expect_out "ospfd is configured"  'router ospf' \
      sh_in "$P1_ROUTER" vtysh -c 'show running-config'
  expect_out "isisd is configured"  'router isis' \
      sh_in "$P1_ROUTER" vtysh -c 'show running-config'
  # the instance exists even with zero neighbours: it answers for the table
  expect_out "BGP instance is live" 'prefixes displayed|BGP table version' \
      sh_in "$P1_ROUTER" vtysh -c 'show ip bgp'
  expect_out "OSPF instance is live" 'Router ID: 1\.1\.1\.254' \
      sh_in "$P1_ROUTER" vtysh -c 'show ip ospf'
  expect_out "IS-IS instance is live" 'Area BADASS' \
      sh_in "$P1_ROUTER" vtysh -c 'show isis summary'

  # the image's boot path (frr-start on the empty frr.conf) adds no address
  expect_empty "image has no IPv4 address by default, FRR started" \
      fresh "$IMG_ROUTER" sh -c 'frr-start >/dev/null 2>&1 && ip -4 -o addr show scope global'
  expect_empty "still no global IPv4 after the P1 config, loopback included" \
      sh_in "$P1_ROUTER" ip -4 -o addr show scope global
  expect_out "BGP router-id is configured without an interface IP" 'bgp router-id 1\.1\.1\.254' \
      sh_in "$P1_ROUTER" vtysh -c 'show running-config'
}
