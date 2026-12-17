# P2 — a VXLAN, static then multicast

```
 host_pzinurov-1                                                  host_pzinurov-2
 30.1.1.1  eth1                                                      eth1  30.1.1.2
             |                                                         |
           eth1                                                      eth1
 routeur_pzinurov-1  eth0 ── e0  Switch_pzinurov  e1 ── eth0  routeur_pzinurov-2
 10.1.1.1                                                              10.1.1.2
           └──────────── vxlan10 · VNI 10 · UDP 4789 ─────────────────┘
```

The two hosts share one Ethernet segment, 30.1.1.0/24, though a whole other
network sits between them (10.1.1.0/24, the *underlay*). Each router wraps the
host's frames in UDP — VXLAN — and sends them to the other router. Inside a
router, the bridge `br0` joins the host's port and the tunnel into one segment.

| file | what it does |
|---|---|
| `host_pzinurov-1`, `-2` | the host's address, on eth1 |
| `routeur_pzinurov-N_s` | **static**: the tunnel points at the other router, written by hand — `remote 10.1.1.x` |
| `routeur_pzinurov-N_g` | **multicast**: the tunnel joins group 239.1.1.1 instead, with no peer list at all — `group 239.1.1.1` |

The routers' routing daemons stay idle here: both routers sit on the same
switch, so there is nothing to route.

## Build it by hand in GNS3

GNS3 basics (templates, adding and renaming nodes): `P1/README.md`.

1. *File → New blank project*, named e.g. `my-P2` — not `P2`, which
   `make rebuild` rebuilds.
2. Nodes: 2 × **badass host**, 2 × **badass router**, 1 × **Ethernet switch**
   (*Browse Switches* — built into GNS3, nothing to configure on it).
3. Rename: `host_pzinurov-1`, `host_pzinurov-2`, `routeur_pzinurov-1`,
   `routeur_pzinurov-2`, `Switch_pzinurov`.
4. Links: click *Add a link* (the cable, bottom of the left toolbar), click
   the first node and pick its port, click the second node and pick its port.
   Click *Add a link* again to stop. *Show/Hide interface labels* puts the
   port names on the canvas.

   | from | to |
   |---|---|
   | host_pzinurov-1 eth1 | routeur_pzinurov-1 eth1 |
   | routeur_pzinurov-1 eth0 | Switch_pzinurov Ethernet0 |
   | routeur_pzinurov-2 eth0 | Switch_pzinurov Ethernet1 |
   | host_pzinurov-2 eth1 | routeur_pzinurov-2 eth1 |

5. ▶ *Start/Resume all nodes*.

Optional, to look like the subject's picture: *Annotate → Draw an ellipse*
around the switch and the two routers, then *Annotate → Add a note* `VXLAN`
beside it. A new shape is filled solid white and hides what is under it:
right-click a shape → *Style*: *Fill color* with *Alpha channel* `0`, so
the nodes show through, and the *Border color* red. The fully made P2 has
them drawn already.

## Configure

**Static:** paste each file into its node's console — for the routers, the
`_s` files. Type `sh` and Enter before each paste (why: the main
`README.md`).

**Multicast:** in a project built by hand, ■ stop and ▶ start all nodes
(that wipes their network), then paste the `_g` files instead.

Do **not** do that in the made `P2` project: there a restart runs the `_s`
files again by itself, so pasting `_g` on top fails on the first line
(`ip addr add`: *File exists*). There, open the made `P2-multicast` project
instead. Or, to switch live, first undo the static setup on each router,
then paste its `_g` file:

```
ip link del vxlan10; ip link del br0; ip addr flush dev eth0
```

`P2/P2.gns3project` holds the static mode only. `P2-multicast` exists in
the VM (made by `make up` / `make rebuild`), not as an exported file.

## What to show

```
host_pzinurov-1    / # ping 30.1.1.2            replies - the hosts are on one segment
routeur_pzinurov-1 / # ip -d link show vxlan10
      static:     vxlan id 10 remote 10.1.1.2 local 10.1.1.1 dev eth0 ... dstport 4789
      multicast:  vxlan id 10 group 239.1.1.1 dev eth0 ... dstport 4789
routeur_pzinurov-1 / # brctl showmacs br0       the other side's MACs, learned on the
                                                tunnel's port ("is local?" no)
routeur_pzinurov-1 / # ip maddr show dev eth0   multicast: 239.1.1.1 joined
```

**Wireshark:** right-click the link `routeur_pzinurov-1` ↔ `Switch_pzinurov` →
*Start capture*, then ping. Every ICMP packet travels inside a VXLAN header
(VNI 10, UDP 4789) between 10.1.1.1 and 10.1.1.2. In multicast mode the
broadcasts, such as the first ARP, go to 239.1.1.1.

The made projects have already pinged by the time you capture, so the hosts
know each other's MAC and no ARP is sent. To catch the first ARP going to
239.1.1.1, run `ip neigh flush all` on both hosts, start the capture, then
ping. A ping that works proves nothing about multicast: the ARP to
239.1.1.1 does.

GNS3's Ethernet switch has no IGMP snooping: it floods multicast to every
port, which is why the group works here with no querier. In a real network
the underlay must carry multicast (IGMP snooping, PIM) — that burden is one
reason P3 drops multicast for BGP EVPN.

**MTU.** VXLAN adds 50 bytes (inner Ethernet 14 + VXLAN 8 + UDP 8 + outer
IP 20). `vxlan10` is tied to `eth0` (MTU 1500), so it gets MTU 1450 while
the hosts stay at 1500: a plain ping works, but `ping -s 1472` gets no
reply — the frame is too big for the tunnel and is dropped. The real fix:
raise the underlay MTU to at least 1550, or set the hosts to 1450.

Static or multicast, the routers still learn MACs by watching traffic cross
the tunnel ("flood and learn"). P3 replaces that with BGP.

To see it done instead: *File → Open project* → `P2`
(static) or `P2-multicast`.

## Save it

■ → *File → Export portable project* → `/badass/P2/P2.gns3project`.
