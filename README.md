# BADASS — BGP At Doors of Autonomous Systems is Simple

Network lab for the 42 *BADASS* subject: GNS3 + Docker, a VXLAN, and a small
BGP EVPN data centre.

The whole environment is described in code. There is no "install Ubuntu in
VirtualBox, click next, remember what you did" step:

```sh
make up        # builds the VM and opens a VirtualBox window with GNS3 running
```

---

## What `make up` gives you

A VirtualBox VM (`bento/ubuntu-22.04`, 4 vCPU / 4 GB) that boots straight into
an XFCE desktop with **GNS3 already open**, and inside it:

| | |
|---|---|
| Docker engine | the backend GNS3 builds its nodes from |
| `badass/host:latest` | image 1 — alpine (= busybox), no IP by default |
| `badass/router:latest` | image 2 — alpine + FRRouting: `zebra`, `bgpd`, `ospfd`, `isisd` |
| `/badass` | this repository, shared with your host — edit configs here |

The subject requires the project to be done **inside a VM**; it is. The VM is
just reproducible instead of hand-made.

### Host-side commands

```sh
make up          # build + boot (first run downloads ~700 MB and takes a while)
make gui         # re-open the VM window
make ssh         # shell in the VM
make p1          # run the part 1 checks, no GUI needed
make p2          # static VXLAN: ping, FDB and packet inspection
make p2m         # multicast VXLAN, including multicast packet inspection
make p3          # staged EVPN learning, all host pairs and OSPF/VXLAN capture
make halt        # stop   /   make destroy   to throw it away
```

---

## Two ways to run a part

**1. GNS3 (the deliverable).** Open the `P1` project, press ▶. Every node
boots unconfigured (routers with their FRR daemons running on an empty
configuration). Right-click → *Console*, then apply the node's committed file
by pasting it:

```sh
cat > /tmp/cfg <<'EOF'
# ... paste the whole content of e.g. P1/routeur_pzinurov here ...
EOF
sh /tmp/cfg
```

Going through a file keeps `set -e` from killing the console shell on error.

**2. The headless lab (the fast loop).** The same images and the *same*
configuration files, wired with plain `veth` pairs instead of ubridge:

```sh
vagrant ssh
sudo /badass/lab/run.sh test p1     # build it, then check it
sudo /badass/lab/run.sh shell routeur_pzinurov
sudo /badass/lab/run.sh down
```

This is what keeps the project honest: a part is "done" when `run.sh test`
goes green, not when the canvas looks right.

---

## Layout

```
Vagrantfile          the VM
provision/           how the VM is built, step by step
P1/images/host/     image 1  (busybox end device)
P1/images/router/   image 2  (FRR router / VTEP)
lab/                 headless topology builder + checks
tools/pack-images.sh adds the docker images to a GUI-exported project
P1/ P2/ P3/          one commented configuration file per piece of equipment
```

The per-equipment files in `P1/`, `P2/` and `P3/` are the real thing: the same
file is pasted into a GNS3 console and executed by the headless lab. The images
carry no node configuration.

---

## Addressing

All equipment names carry group member login `pzinurov`. Role prefixes make
the equipment easy to identify during evaluation: `host_` for end devices,
`routeur_` for routers and `Switch_` for the P2 underlay switch. The subject
requires a consistent name containing a member's login; leading underscores
in its examples are not required.

P3 uses `routeur_pzinurov-1` for the RR and `routeur_pzinurov-2..4` for VTEPs.
The node configuration filename, GNS3 node name and FRR hostname match.
Both P2 modes use `P2/P2.gns3project`. Apply the `_s` files to the routers
for static VXLAN or the `_g` files for multicast VXLAN.

Renaming requires updating `lab/env.sh`, the GNS3 node names,
node configuration filenames and their internal references together, followed
by rebuilding images and exports; changing `LOGIN` alone is insufficient.

**P1** — one host, one router, no link.
`routeur_pzinurov` runs BGP AS 65001, OSPF and IS-IS area `49.0001`, all with
router-id `1.1.1.254` (a protocol identifier, not a loopback address).
No interface address: *"No IP address should be
configured by default."*

**P2** — VXLAN **VNI 10**, bridge `br0`, device `vxlan10`, UDP 4789.

| | |
|---|---|
| underlay | `10.1.1.0/24` — `routeur_pzinurov-1` `.1`, `routeur_pzinurov-2` `.2`, through `Switch_pzinurov` |
| overlay | `30.1.1.0/24` — `host_pzinurov-1` `.1`, `host_pzinurov-2` `.2` |
| static mode | `*_s` configs — `remote 10.1.1.x` |
| multicast mode | `*_g` configs — `group 239.1.1.1` |

**P3** — BGP EVPN, AS 1 (iBGP), `routeur_pzinurov-1` is the route reflector.

| | |
|---|---|
| loopbacks | `1.1.1.1` (RR) … `1.1.1.4`, advertised by OSPF area 0 |
| p2p links | `10.1.1.0/30`, `10.1.1.4/30`, `10.1.1.8/30` |
| overlay | `20.1.1.0/24` on VNI 10, `host_pzinurov-1..3` = `.1 .2 .3` |
| VTEP source | the loopback — the tunnel survives any underlay reroute |

---

## Status

| part | state |
|---|---|
| P1 | headless checks: 20/20; main and auxiliary consoles use separate port pairs; no global IPv4 on any interface |
| P2 static | headless checks: 12/12, including bidirectional ping, remote MAC learning on both routers and VXLAN/ICMP capture |
| P2 multicast | headless checks: 13/13, including multicast VXLAN packets |
| P3 | headless checks: 25/25, covering OSPF, initial EVPN type 3 routes, absence of type 2 before host activation, MAC-only type 2 reflection, all six directed host pairs and OSPF/VXLAN/ICMP capture |

Checks were run with rootless Podman in an isolated network namespace on the
development host. The GNS3 projects are drawn by hand in the VM's GUI.

`sudo /badass/lab/run.sh test p3` starts hosts with their access interfaces down,
waits for EVPN routes, then sends ARP probes from `0.0.0.0` to demonstrate MAC
learning without assigning IPv4. It finally applies host addresses and tests
connectivity. For manual staged inspection use `up p3 --staged`.

## Building the GNS3 projects (GUI, GNS3 2.2)

**1. Templates — once.** *Edit → Preferences → Docker → Docker containers →
New*:

| wizard page | badass host | badass router |
|---|---|---|
| server | *Run this Docker container locally* | same |
| image | *Existing image* → `badass/host:latest` | `badass/router:latest` |
| name | `host` | `routeur` |
| adapters | 2 | 4 |
| start command | empty (image `CMD`) | empty (starts FRR, then `/bin/sh`) |
| console type | telnet | telnet |
| environment | empty | empty |

Then *Edit* the template → *General settings* → *Default name format*:
`host_pzinurov-{0}` / `routeur_pzinurov-{0}`, so dropped nodes get the login
in their name. The node name is also the container's hostname.

**2. Topology.** *File → New blank project* named `P1`, `P2`, or `P3`.
Drag the templates from *End devices* onto the canvas, rename a node
with right-click → *Change hostname* where the default does not fit
(`routeur_pzinurov` in P1), cable with *Add a link*, ▶ to start, right-click →
*Console*, paste the node's file (see *Two ways to run a part*).

**3. Export.** *File → Export portable project*, save as `P1/P1.gns3project`
(tick *Include base images*; it changes nothing for Docker). GNS3 never packs
Docker images, so add them afterwards:

```sh
make pack          # = sh tools/pack-images.sh P1/P1.gns3project ... in the VM
```

**4. Import on a fresh machine.**

```sh
unzip -o P1/P1.gns3project load-images.sh 'docker-images/*' -d /tmp/p1
sh /tmp/p1/load-images.sh
# GNS3: File -> Import portable project -> P1/P1.gns3project
```

### Demonstrating both P2 modes in GNS3

1. Import `P2/P2.gns3project` and start the nodes. Apply the two router `_s`
   files and the two host files in their respective consoles.
2. Start a packet capture on either router-to-switch link before the first ping.
   From host 1 run `ping -c 3 30.1.1.2`, then from host 2 run
   `ping -c 3 30.1.1.1`. In Wireshark, use `vxlan.vni == 10` to inspect
   the encapsulated ICMP and the outer destination address.
3. On both routers, run `ip -d link show vxlan10` to check VNI 10 and the
   peer address, `bridge link show master br0` to check bridge membership,
   and `brctl showmacs br0` or `bridge fdb show dev vxlan10` to see learned
   MAC addresses.
4. Stop and start the P2 nodes in the same project. Check `ip -br addr` and
   `ip -br link` before applying the next mode. The P2 IPv4 addresses,
   `br0`, and `vxlan10` should be absent. If state persists, use a fresh
   import of the same archive. Reapply both host files and use the router
   `_g` files this time. Repeat the ping, capture, and MAC checks.
5. In multicast mode, confirm `group 239.1.1.1` in the router output.
   Use `vxlan.vni == 10 && ip.dst == 239.1.1.1` in Wireshark to show the
   initial flooded traffic, such as the ARP request. Learned unicast traffic
   can use the remote VTEP address.

### Demonstrating staged EVPN in GNS3

1. Import `P3/P3.gns3project`. Start only the four routers and apply their
   respective `P3/routeur_pzinurov-*` files from the consoles. On the route
   reflector, confirm three full OSPF adjacencies and three established EVPN
   sessions with `vtysh -c 'show ip ospf neighbor'` and
   `vtysh -c 'show bgp l2vpn evpn summary'`. Start a packet capture on the
   link between the route reflector and `routeur_pzinurov-2`.
2. On the route reflector and the VTEPs, run
   `vtysh -c 'show bgp l2vpn evpn'`. Look for type 3 (`[3]:`) routes and
   confirm that no type 2 (`[2]:`) routes are present. On a VTEP, run
   `vtysh -c 'show evpn vni'` to check VNI 10.
3. Start only `host_pzinurov-1` and leave its setup script unapplied. On
   the host, run `ip -4 -br addr show dev eth1` to confirm there is no
   IPv4 address on the access interface, and
   `cat /sys/class/net/eth1/address` to get its MAC. Look for a MAC-only
   type 2 route for that MAC on the route reflector and on a remote VTEP
   such as `routeur_pzinurov-4`. If the route is absent, check whether
   `eth1` is up and run `ip link set eth1 up` if needed. If the route
   still does not appear, run `arping -D -I eth1 -c 2 20.1.1.250` on the
   host to send ARP probes from `0.0.0.0`, then check the routes again.
4. Start the other two hosts and apply all three `P3/host_pzinurov-*`
   files in their respective consoles. Ping the other two addresses from
   each host (`20.1.1.1`, `20.1.1.2`, and `20.1.1.3`).
5. In Wireshark, use `vxlan.vni == 10 && icmp` to show the encapsulated
   echo requests and replies, and `ospf` to show the underlay packets.

The headless lab sends an explicit ARP probe for the MAC-learning stage.
Whether GNS3 starts the host interface and emits a frame on its own still
needs to be checked in the submission VM.

### Notes from building it

Things that cost real time and are worth remembering:

* **FRR 10 needs `mgmtd`.** Since FRR 9/10 the `interface … / ip address …`
  configuration is owned by `mgmtd`, not `zebra`. Without it every interface
  address in `frr.conf` is silently dropped — `vtysh -b` reports success and
  the address simply never appears. `P1/images/router/daemons` starts it first.
* **busybox `pgrep -x` matches the whole command line**, not the process name,
  so `pgrep -x zebra` never matches `/usr/lib/frr/zebra -d …`. The image uses
  `pidof` instead.
