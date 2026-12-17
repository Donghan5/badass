# P1 — GNS3 with two Docker images

The two images every node of every part is made of:

| image | Dockerfile | what's in it |
|---|---|---|
| `badass/host` | `host/Dockerfile` | Alpine, which *is* busybox (`sh`, `ip`, `ping`…) |
| `badass/router` | `router/Dockerfile` | the official FRRouting image: zebra, **bgpd, ospfd, isisd** started at boot |

Neither configures an IP address — *"No IP address should be configured by
default."* The subject also wants bgpd, ospfd and IS-IS *"active and
configured"*: the router node runs `P1/routeur_pzinurov` when it starts, an
instance of each with a router-id and nothing else. The same image is placed many times in P2 and P3, so each node gets
its address from its own file there.

Building the VM builds both. After editing a Dockerfile, rebuild its image in
the VM's terminal — `docker build -t badass/router /badass/P1/router`, or
`docker build -t badass/host /badass/P1/host` — then close and reopen the
GNS3 project (GNS3 creates a node's container when the project opens, from
the image as it is then).

## Build it by hand in GNS3

These are the GNS3 basics; P2 and P3 reuse them.

**The templates** are already registered: *Edit → Preferences → Docker
containers* lists *badass host* and *badass router*. To make one yourself:
*New* → *Run this Docker container on my local computer* → *Existing image*
`badass/router:latest` → a name → adapters `4` (`2` for the host) → leave the
start command empty → console type `telnet` → *Finish*.

1. *File → New blank project*, named e.g. `my-P1` — not `P1`, `P2` or `P3`,
   which `make rebuild` rebuilds.
2. Add the nodes: *Browse End Devices* (left toolbar) and drag **badass host**
   onto the canvas; *Browse Routers* and drag **badass router**.
3. Rename them — names must carry the login: right-click → *Change hostname*
   → `host_pzinurov-1` and `routeur_pzinurov`. Do it before starting: the
   name becomes the container's hostname.
4. P1 has no links.
5. ▶ *Start/Resume all nodes*. Both turn green.
6. Double-click a node (or right-click → *Console*) for its shell.
7. Configure the routing engines: in `routeur_pzinurov`'s console type `sh`,
   Enter, then paste `P1/routeur_pzinurov` (why `sh` first: the main
   `README.md`). Without this step the daemons run but
   `show running-config` has no `router bgp` / `ospf` / `isis` — a node
   built by hand has an empty start command, so it never runs the file on
   its own. The made `P1` project does it by itself.

## What to show

```
host_pzinurov-1  / # ps         /bin/sh, plus GNS3's own console shell - nothing else
host_pzinurov-1  / # ip addr    no IPv4 address but 127.0.0.1

routeur_pzinurov / # ps         watchfrr, zebra, bgpd, ospfd, isisd (and mgmtd, staticd)
routeur_pzinurov / # ip addr    no IPv4 address but 127.0.0.1
routeur_pzinurov / # vtysh -c "show daemons"
routeur_pzinurov / # vtysh -c "show running-config"   router bgp 65001, ospf, isis
```

The router-ids (`1.1.1.254`, the IS-IS NET) are not addresses: they only
name the router inside each protocol, so `ip addr` still shows no IPv4 —
*"No IP address should be configured by default"* holds.

To see it done: *File → Open project* → `P1`.

## Save it

■ *Stop all nodes* → *File → Export portable project* →
`/badass/P1/P1.gns3project`.
