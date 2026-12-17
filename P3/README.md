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

## The evaluation sequence, in the made P3 — demo script

`make up` opens P3 built for the evaluation's order:

- **nothing runs when it opens** — you start every node yourself;
- **a router configures itself** when started (its file runs);
- **a host does not**: it starts with no IP. Its file waits in the node,
  under `/config`, until you run it.

Open a node's console by double-clicking it. `vtysh` exists only on the
routers; on a host it gives `vtysh: not found`. The console prompt does not
show the node's name: run `hostname` if unsure.

After any step, `make test P=p3` on your machine (or
`/badass/scripts/check.sh p3` in the VM) checks what that step must show.
It sees which hosts are running and works out the step by itself.

### Step 1 — routers only: only type 3 routes

Select the four routers → right-click → ▶ *Start*. Wait ~20 s for OSPF,
then BGP.

```
routeur_pzinurov-1 / # vtysh -c "show bgp l2vpn evpn"
 *>i [3]:[0]:[32]:[1.1.1.2]
 *>i [3]:[0]:[32]:[1.1.1.3]
 *>i [3]:[0]:[32]:[1.1.1.4]
Displayed 3 out of 3 total prefixes          no [2]
```

> **Say:** one type 3 route per VTEP — "I am a VTEP for VNI 10, send me the
> BUM traffic". The RR (router ID 1.1.1.1) is no VTEP: it only reflects the
> leaves' routes, so all three are `*>i` (learned over iBGP). On a leaf, its
> own route shows as `*>`, without the `i`.

### Step 2 — one host, no IP: a type 2 route appears

▶ *Start* `host_pzinurov-1` only.

```
host_pzinurov-1    / # ip addr
    eth1: ... link/ether 02:42:..:..:..:01
          inet6 fe80::.../64 scope link       no "inet" line: no IPv4
routeur_pzinurov-1 / # vtysh -c "show bgp l2vpn evpn"
Route Distinguisher: 1.1.1.2:2
 *>i [2]:[0]:[48]:[02:42:..:..:..:01]         the host's eth1 MAC
                    1.1.1.2                   behind leaf routeur_pzinurov-2
Displayed 4 out of 4 total prefixes
routeur_pzinurov-2 / # vtysh -c "show evpn mac vni 10"
02:42:..:..:..:01 local        eth1          learned on the leaf's host port
```

> **Say:** no IP was configured. When the port came up, the host's kernel
> sent IPv6 link-local frames by itself (duplicate address check, MLD). The
> leaf learned their source MAC on `br0`, and FRR advertised it as a type 2
> route. It is MAC-only — no `[IPlen]:[IP]` part — because the host has no
> address and `br0` has none either.

The host also has an `eth0`, with its own MAC: it is plugged into nothing,
so that MAC never shows up. `host_pzinurov-1` is on **eth1**,
`host_pzinurov-2` and `-3` on **eth0**.

If no MAC shows up after a few seconds, bounce the host's port — still
with no IPv4 — and look again: `ip link set eth1 down; ip link set eth1 up`.

### Step 3 — all hosts, with addresses: ping and capture

▶ *Start* `host_pzinurov-2` and `-3`. Then in **each** host's console, once:

```
host_pzinurov-1 / # sh /config/host_pzinurov-1     20.1.1.1/24 on eth1
host_pzinurov-2 / # sh /config/host_pzinurov-2     20.1.1.2/24 on eth0
host_pzinurov-3 / # sh /config/host_pzinurov-3     20.1.1.3/24 on eth0
host_pzinurov-N / # ip -4 addr                     check: inet 20.1.1.N/24
```

Running a file twice prints `RTNETLINK answers: File exists`: the address is
already there. It is harmless.

Capture: right-click the link `routeur_pzinurov-1` ↔ `routeur_pzinurov-2` →
*Start capture*, display filter `vxlan || ospf`. Then ping:

```
host_pzinurov-1 / # ping -c 4 20.1.1.2         64 bytes from 20.1.1.2 ...
host_pzinurov-1 / # ping -c 4 20.1.1.3
routeur_pzinurov-1 / # vtysh -c "show bgp l2vpn evpn"
                                               three [2] + three [3]: 6 out of 6
```

Keep `-c 4`: `ping -c 20.1.1.2` fails with `invalid number`. A ping that
says `Network unreachable` comes from a host with no IPv4 yet — run its
`/config` file.

In Wireshark, open one VXLAN packet: outer IP `1.1.1.2 ↔ 1.1.1.3` (the
loopbacks), UDP 4789, **VNI 10**, and inside it `20.1.1.1 → 20.1.1.2`, ICMP.
OSPF Hellos go to 224.0.0.5 every 10 s: keep the capture running for 10 s or
more. Before any host talks, an ARP between two routers is normal: that is the
underlay finding its neighbour.

> **Say:** even with IPs set, the type 2 routes stay MAC-only: `br0` has no
> address and no ARP suppression, so FRR never pairs a MAC with an IP.

### If the evaluator asks to stop the hosts again

■ *Stop* the three hosts. Their type 2 routes **stay**: a stopped GNS3
container does not take the leaf's port down (`ip link` still shows it
`UP,LOWER_UP`), so the leaf keeps each MAC until its bridge forgets it, 300 s
by default. Do not wait — on each leaf, take its host port down and up. That
drops the MACs learned on it, and FRR withdraws their type 2 routes:

```
routeur_pzinurov-2 / # ip link set eth1 down; ip link set eth1 up
routeur_pzinurov-3 / # ip link set eth0 down; ip link set eth0 up
routeur_pzinurov-4 / # ip link set eth0 down; ip link set eth0 up
routeur_pzinurov-1 / # vtysh -c "show bgp l2vpn evpn"      3 out of 3, only [3]
```

### Before the evaluation

- Rehearse once on your own VM.
- **Do not close the VirtualBox window**: closing it shuts the VM down.
- A VM made before this version still has the old P3 (everything
  auto-started and configured): quit GNS3 and run `make rebuild` once.

### Commands, in one place

| where | command | shows |
|---|---|---|
| any router | `vtysh -c "show bgp l2vpn evpn"` | type 2 and type 3 routes |
| any router | `vtysh -c "show bgp l2vpn evpn summary"` | BGP sessions (on the RR: the three leaves) |
| any router | `vtysh -c "show ip ospf neighbor"` | OSPF neighbours, `Full` |
| any router | `vtysh -c "show ip route"` | the loopbacks, learned by OSPF (`O`) |
| a leaf | `vtysh -c "show evpn vni"` | VNI 10 on vxlan10, its remote VTEPs |
| a leaf | `vtysh -c "show evpn mac vni 10"` | each MAC: local, or behind which VTEP |
| a leaf | `ip -d link show vxlan10` | VXLAN id 10, local 1.1.1.x, dstport 4789 |
| a leaf | `bridge fdb show br br0` | the bridge's MAC table |
| a host | `ip addr` / `ip -4 addr` | its addresses (none until its file runs) |
| a host | `sh /config/host_pzinurov-N` | gives it its IPv4 |
| a host | `ping -c 4 20.1.1.X` | reach another host through the VXLAN |
| your machine | `make test P=p3` | checks the current step |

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
