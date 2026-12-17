# P3 — BGP EVPN in a small data centre

```
                        routeur_pzinurov-1      spine / route reflector, lo 1.1.1.1
                 eth0 /      | eth1      \ eth2
   10.1.1.0/30       /  10.1.1.4/30       \     10.1.1.8/30
               eth0 /        | eth1        \ eth2
         routeur_pzinurov-2    routeur_pzinurov-3    routeur_pzinurov-4      leaves = VTEPs
         lo 1.1.1.2     lo 1.1.1.3     lo 1.1.1.4
             | eth1         | eth0         | eth0
       host_pzinurov-1  host_pzinurov-2  host_pzinurov-3
         20.1.1.1         20.1.1.2         20.1.1.3
```

The same VXLAN as P2 (VNI 10, `vxlan10`, `br0`), now on three leaves — and
nothing is flooded or written by hand to find the other routers any more:

- **Underlay — OSPF**, area 0: makes every loopback, 1.1.1.1 to 1.1.1.4,
  reachable. The tunnels run loopback to loopback.
- **Overlay — BGP EVPN**, AS 1: each leaf has one session, to `routeur_pzinurov-1`,
  which *reflects* what one leaf says to the others. Plain iBGP never passes a
  route from one peer to another; a route reflector is allowed to, so no full
  mesh is needed. It accepts leaves dynamically (`bgp listen range`).
- A leaf announces two kinds of routes:
  - **type 3** — "I am a VTEP for VNI 10", as soon as `vxlan10` exists. It
    tells the others where to send broadcasts.
  - **type 2** — "MAC xx:xx is behind me", as soon as a host talks. It tells
    the others where to send frames for that MAC. That is why the tunnel is
    created with `nolearning`: MACs come from BGP, not from watching traffic.

Each router's file has `ip` commands for the Linux side (addresses,
`vxlan10`, `br0`), then a `vtysh` block for the routing protocols. The links
between routers are OSPF *point-to-point*: two routers per link need no
designated router, so OSPF skips its 40 s election. A host's
file is just its address.

## Build it by hand in GNS3

GNS3 basics (templates, adding and renaming nodes): `P1/README.md`.

1. *File → New blank project*, named e.g. `my-P3` — not `P3`, which
   `make rebuild` rebuilds.
2. Nodes: 4 × **badass router**, 3 × **badass host**.
3. Rename: `routeur_pzinurov-1` … `routeur_pzinurov-4`, `host_pzinurov-1` … `host_pzinurov-3`.
4. Links (*Add a link*):

   | from | to |
   |---|---|
   | routeur_pzinurov-1 eth0 | routeur_pzinurov-2 eth0 |
   | routeur_pzinurov-1 eth1 | routeur_pzinurov-3 eth1 |
   | routeur_pzinurov-1 eth2 | routeur_pzinurov-4 eth2 |
   | routeur_pzinurov-2 eth1 | host_pzinurov-1 eth1 |
   | routeur_pzinurov-3 eth0 | host_pzinurov-2 eth0 |
   | routeur_pzinurov-4 eth0 | host_pzinurov-3 eth0 |

Optional, to look like the subject's picture: with *Annotate → Draw an
ellipse*, *Draw a rectangle* and *Add a note*, draw a red ellipse around the
spine and the leaves with the note `OSPF` / `Lo + BGP`, a blue rectangle
around the three leaves with the note `Leafs`, and the note `RR` beside
`routeur_pzinurov-1`. A new shape is filled solid white and hides what is under it:
right-click a shape → *Style*: *Fill color* with *Alpha channel* `0`, so
the nodes show through, and the *Border color* red or blue. The
fully made P3 has them drawn already.

## Configure — in the subject's order

The subject shows the routes appearing step by step. To reproduce it:

1. Start only the four routers (right-click each → *Start*) and paste their
   files (type `sh` and Enter before each paste — why: the main `README.md`).
2. Wait a few seconds for OSPF, then BGP. On a leaf, `vtysh -c "show bgp l2vpn
   evpn"` shows three **type 3** routes, one per VTEP, and no type 2: no host
   is up yet.
3. Start `host_pzinurov-1` and **do not paste its file yet**: the host has no
   IPv4 address (`ip -4 addr` shows only 127.0.0.1). A **type 2** route with
   its MAC still appears on every leaf. The leaf learns a MAC from the source
   of any frame the host sends, and a host needs no IP to send one. When
   GNS3 brings the host's interface up, the kernel sends IPv6 link-local
   frames by itself (duplicate address check, router solicitation, MLD).
4. Now paste `host_pzinurov-1`'s file, then start the two other hosts and
   paste theirs. They can ping each other.

To see it done instead: `make up` — it opens on P3, built for the
evaluation's order: see the next section.

## The evaluation sequence, in the made P3

The evaluation asks for three states, in this order: all hosts off and
**only type 3** routes; **one host started with no IP**, and its type 2
route; then all hosts with addresses, ping and capture. The made P3 is built
for exactly this:

- **nothing starts when it opens** — the routers start when you start them;
- **its routers configure themselves** when started (their file runs);
- **its hosts do not**: a host starts with no address. Its file waits in the
  node, under `/config`, until you run it.

`make test P=p3` (or `scripts/check.sh p3` in the VM) works at each step:
it sees which hosts are running and checks what that step must show.

**1. Routers only, only type 3.** Select the four routers → right-click →
▶ *Start*. Wait a few seconds for OSPF, then BGP:

```
routeur_pzinurov-2 / # vtysh -c "show bgp l2vpn evpn"    three [3]:... routes, no [2]
```

If hosts were running earlier (a rehearsal), stopping them is not enough:
a stopped GNS3 container does not take the leaf's port down, so the leaf
keeps the host's MAC until its bridge forgets it, 300 s by default. Do not
wait — on each leaf, take its host port down and up, which drops the MACs
learned on it, and FRR withdraws their type 2 routes:

```
routeur_pzinurov-2 / # ip link set eth1 down; ip link set eth1 up
routeur_pzinurov-3 / # ip link set eth0 down; ip link set eth0 up
routeur_pzinurov-4 / # ip link set eth0 down; ip link set eth0 up
```

**2. One host, no IP.** Start `host_pzinurov-1` alone:

```
host_pzinurov-1    / # ip -4 addr                       only 127.0.0.1
routeur_pzinurov-2 / # vtysh -c "show evpn mac vni 10"   its MAC, local, on eth1
routeur_pzinurov-3 / # vtysh -c "show bgp l2vpn evpn route type macip"
                     [2]:[0]:[48]:[<its MAC>]        learned from 1.1.1.2
```

"No IP" means nothing was *configured*. `ip addr` (without `-4`) still shows
an `fe80::` address on the host's port: the kernel gives every interface
that comes up an IPv6 link-local address on its own. Those IPv6 frames are
what teach the leaf the host's MAC. Say so before the evaluator asks.

If no MAC shows up after a few seconds (the host sent nothing yet), bounce
the host's own port — still with no IPv4 — and look again:
`ip link set eth1 down; ip link set eth1 up`. Mind the ports:
`host_pzinurov-1` is on **eth1**, `host_pzinurov-2` and `-3` on **eth0**.

**3. All hosts, with addresses.** Start the two other hosts, then in each
host's console: `sh /config/host_pzinurov-N` (N = 1, 2, 3). Ping, and
capture as below.

Rehearse this once on your own VM before the evaluation: steps 1 and 2
depend on GNS3's runtime. A VM made before this change still has the old
P3 (everything auto-started and configured): quit GNS3 and run
`make rebuild` once.

## What to show

```
routeur_pzinurov-4 / # vtysh -c "show ip route"          every loopback via OSPF, e.g.
                     O>* 1.1.1.1/32 [110/10000] via 10.1.1.9, eth2
routeur_pzinurov-4 / # vtysh -c "show bgp summary"       the session to 1.1.1.1, AS 1
routeur_pzinurov-1 / # vtysh -c "show bgp l2vpn evpn summary"   the three leaves
routeur_pzinurov-2 / # vtysh -c "show bgp l2vpn evpn"
                     [3]:[0]:[32]:[1.1.1.2]       one per VTEP
                     [2]:[0]:[48]:[02:42:...]     one per host MAC - MAC only, no IP:
                                                  br0 has no address and no ARP
                                                  suppression, so FRR never pairs
                                                  a MAC with an IP
routeur_pzinurov-4 / # vtysh -c "show evpn vni"          VNI 10 on vxlan10, 2 remote VTEPs
routeur_pzinurov-4 / # vtysh -c "show evpn mac vni 10"   each MAC: local, or behind which VTEP
host_pzinurov-1 / # ping 20.1.1.2                 and 20.1.1.3
```

**Wireshark:** capture the link `routeur_pzinurov-1` ↔ `routeur_pzinurov-2` and ping. You
see ICMP inside VXLAN (VNI 10, UDP 4789) between the loopbacks — 1.1.1.2 and
1.1.1.3 — mixed with OSPF Hellos to 224.0.0.5. Hellos go out every 10 s:
keep the capture running for at least 10 s, on a link between two routers
(a host's link carries no OSPF). The display filter `vxlan || ospf` shows
both at once.

The subject's screenshot uses interface addresses as tunnel ends instead.
In general, a tunnel between loopbacks survives an interface going down, as
long as OSPF finds another way. Here each leaf has a single uplink, so there
is no other way to show.

**MTU.** VXLAN adds 50 bytes. `vxlan10` here is not tied to an interface
(no `dev`), so it keeps MTU 1500: a full 1500-byte host frame leaves as a
~1550-byte packet, which the 1500-byte underlay fragments. A plain ping is
far below that.

## Save it

■ → *File → Export portable project* → `/badass/P3/P3.gns3project`.
