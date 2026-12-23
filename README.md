# BADASS

*BGP At Doors of Autonomous Systems is Simple* — three network labs in GNS3,
all built from the same two Docker images, inside a VM that builds itself.

## Overview

| Part | Content | Protocols and tools |
|---|---|---|
| P1 | Base host and router Docker images | Alpine, FRRouting (bgpd, ospfd, isisd) |
| P2 | VXLAN between two routers, static then multicast | VXLAN VNI 10, Linux bridge |
| P3 | Spine and three leaves with a route reflector | OSPF underlay, BGP EVPN overlay (type 2 and type 3 routes) |

```mermaid
flowchart TD
    RR["Spine: route reflector (lo 1.1.1.1)"]
    RR ---|"OSPF + iBGP EVPN"| L1["Leaf 1.1.1.2 (VTEP)"]
    RR --- L2["Leaf 1.1.1.3 (VTEP)"]
    RR --- L3["Leaf 1.1.1.4 (VTEP)"]
    L1 --- H1["Host 20.1.1.1"]
    L2 --- H2["Host 20.1.1.2"]
    L3 --- H3["Host 20.1.1.3"]
```

## Start here

Run these in this folder, on your machine:

| | |
|---|---|
| `make up` | starts the VM and opens GNS3 on P3, already made and stopped, ready for the evaluation's step-by-step order (`P3/README.md`) |
| `make rebuild` | rebuilds P1, P2, P2-multicast and P3 from the node files, then opens GNS3 — after you edit a node file |
| `make destroy` | shuts the VM down cleanly, then deletes it |
| `make test` | checks the part open in GNS3 — see *Checking a part* |

To go to another part: *File → Open project* → `P1`, `P2` or `P2-multicast`
(P2 with the multicast files) → its `.gns3` file.

The first `make up` builds the VM: about 20 minutes. When you are done, close
the VM's window; it shuts down cleanly. After `make destroy`, the next
`make up` builds a new VM. Everything in this folder stays, including
`share/`; what was only inside the VM is gone.

Each node carries a copy of its own file from `P1/`, `P2/` or `P3/` and runs it when
it starts — the very file you would paste by hand. P3 is the exception:
it opens with every node stopped, and its hosts keep their file in
`/config` without running it, so a host can be started with no address, as
the evaluation asks (`P3/README.md`). The projects are built
from those files once, when the VM is made; after that `make up` opens them
as they are: it builds only a project that is missing, and leaves the
others untouched. After you edit a node
file, quit GNS3 (*File → Quit*) and run `make rebuild` to see the edit. A
rebuild keeps the old projects until the new ones are all built: if it
fails, the old ones are put back.

## How the three parts fit together

```
P1  build two images: a host and a router ──► every node of P2 and P3 is one of them
P2  a VXLAN between two routers          ─┐
P3  the same VXLAN, driven by BGP EVPN   ◄┘   same VNI 10, vxlan10, br0
```

- **P1 is the foundation.** It produces the images — *"your images will be
  used throughout this project"*. P1's only file, `routeur_pzinurov`, gives
  bgpd, ospfd and isisd a minimal configuration — no address.
- **P2 and P3 are separate GNS3 projects**, not edits of each other. Each has
  its own topology (P2: two routers and a switch, P3: a spine and three
  leaves), so you build a new project for each.
- **P3 builds on P2's idea.** It is the same tunnel: VNI 10, `vxlan10`,
  `br0`. What changes is how a router finds the others. In P2 you write the
  peer by hand (static) or flood through a multicast group. In P3, BGP EVPN
  tells each router which MAC address is behind which router. The routing
  daemons the router image must run in P1 (bgpd, ospfd) sit idle in P2 and
  are only put to work in P3.

## Building a part yourself

1. **Open a new project**: in GNS3, *File → New blank project*, named e.g.
   `my-P2`. Not `P1`, `P2` or `P3`: those are the made ones, rebuilt — and
   your changes in them lost — at every `make rebuild`.
2. **Build the topology** — `P1/README.md` covers the GNS3 basics,
   `P2/` and `P3/README.md` list the nodes and every link.
3. **Start it**: ▶ *Start/Resume all nodes*.
4. **Configure the nodes**: every node has a file named after it in `P2/` or
   `P3/` with the exact commands for that node. Double-click the node for its
   console, **type `sh` and Enter first**, then paste its file (see below).
5. **Check**: the commands under *What to show* in the part's README.
6. **Save**: ■ *Stop all nodes*, then *File → Export portable project* into
   `/badass/P2/P2.gns3project` (and so on) — that is the subject's deliverable.

A node's file is meant for a freshly started node: to start over, stop and
start the nodes — that wipes their network setup. In a *made* project
(`P1`, `P2`, `P2-multicast`, and P3's routers) a restart also runs the
node's file again by itself, so the node comes back configured, not blank.
P3's hosts come back blank.

**Why `sh` first.** Every node file begins with `set -e`: stop at the first
command that fails. The console you paste into is the container's main
shell, so if any line fails — a typo, or a second paste that hits
`RTNETLINK answers: File exists` — that shell exits, the container stops and
the node turns red. Typing `sh` first opens a child shell: a failing line
then only closes the child, and you are back at the prompt. In a made
project the file is also inside the node, so `sh /config/<node-name>` runs it
the same safe way.

## Checking a part

Open the part in GNS3, then on your machine:

```
make test            # the part is guessed from the running nodes
make test P=p2       # or named: p1, p2, p3
```

`scripts/check.sh` runs commands inside the nodes and compares the answers
with what the part must show: daemons and no address (P1); VNI 10, the peer or
group, ping both ways and remote MACs learned (P2, static or multicast); OSPF
and BGP up, type 3 and type 2 routes, ping between every two hosts, both ways
(P3). It only looks — it never configures anything — so what passes is what
the evaluator sees. It waits up to a minute for OSPF and BGP; it exits
non-zero on any failure. Packet captures stay manual.

For P3 the check follows the evaluation's steps, from which hosts are
running. With no host running, it checks that no router has a type 2 route.
With a host running but no IPv4 on it, it checks that the host's MAC is in a
type 2 route on the RR and on every leaf. With hosts addressed, it checks
those routes and the pings. Run it after each step of `P3/README.md`. The
captures stay manual.

## What's where

| | |
|---|---|
| `Vagrantfile`, `provision.sh` | the VM: Ubuntu, XFCE, Docker, GNS3 — `vagrant destroy` deletes it, the next `make` builds it again |
| `P1/host/`, `P1/router/` | the two Dockerfiles |
| `P2/`, `P3/` | one file per node, named after it, and a README with the manual steps |
| `scripts/gns3-open.sh` | opens GNS3, building only the missing projects — what `make up` runs (`--rebuild`: `make rebuild`) |
| `scripts/ready.py` | builds the fully made projects from the node files |
| `scripts/check.sh` | the checks — what `make test` runs |
| `share/` | `/share` in the VM: a drop box for exports, captures, screenshots |

Inside the VM this repository is `/badass`, and edits on either side show up
on the other at once. In the VM, the *Applications* menu's GNS3 does the
same as `make up`. Copy-paste between your machine and the VM is
switched on; if it ever misbehaves, copy from inside the VM instead.

## When something goes wrong

- **"GNS3 did not start"** — `make` waits until GNS3 is really up, and
  retries once if it dies while starting. If it still fails, the reason is in
  `~/.cache/gns3-open.log` in the VM: run the command again, and keep that
  file if it happens twice.
- **The export is a 0-byte file** — stop the nodes first. GNS3 creates the
  file, *then* refuses to export a running project.
- **A console does not open** — *Edit → Preferences → General → Console
  applications* must use xfce4-terminal. GNS3 never picks it by itself.
- **P3 does not work right after configuring** — wait a few seconds: BGP
  can only start once OSPF has found the loopbacks. The links between
  routers are OSPF point-to-point, so there is no 40 s DR election.
