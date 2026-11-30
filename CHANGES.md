# Changes on `slim` (from `main`)

`main` worked but had grown heavy: a second, headless copy of every topology
(`lab/`), six provisioning scripts, a self-built FRR image and five overlapping
documents. `slim` keeps what the subject and the evaluation need and drops
the rest. The node files are still the single source of truth.

## Layout

| `main` | `slim` |
|---|---|
| `provision/00..50-*.sh` (6 files) | `provision.sh` (1 file) |
| `P1/images/router/` (alpine + `apk add frr`, own `daemons`, `frr-start`) | `P1/router/Dockerfile`: official `quay.io/frrouting/frr:10.5.5` |
| `P1/images/host/` | `P1/host/Dockerfile`: plain `alpine:3.22` |
| GNS3 projects drawn by hand, `.gns3project` committed | `scripts/ready.py` builds P1, P2, P2-multicast and P3 through the GNS3 API at every `make up`; nodes configure themselves from their file |
| `lab/` (veth topologies + checks) | `scripts/check.sh`: checks run in the **GNS3** nodes |
| `tools/pack-images.sh` | removed |
| `TEAM-UPDATE.md`, `badass.pdf` tracked | removed / untracked (`badass.pdf` stays on disk, ignored) |
| `make up / gui / ssh / p1 / p2 / p2m / p3 / pack ...` | `make up / halt / destroy / test` |

Tracked files: 42 → 29.

## Node files

- **P1** — new `P1/routeur_pzinurov`: BGP AS 65001, OSPF and IS-IS
  (`49.0001`), each with only a router-id, no address. The subject wants the
  daemons "active **and configured**"; the lighter layout had them running on
  an empty config.
- **P2** — unchanged in substance (VNI 10, `remote` for `_s`, `group 239.1.1.1`
  for `_g`); `set -e` added.
- **P3**
  - routers renamed `_pzinurov-N` → `routeur_pzinurov-N` (files, `ready.py`,
    README), matching P2 and the GNS3 template's name format;
  - `ip ospf network point-to-point` on every router-to-router link: no
    designated-router election, so OSPF is up in seconds instead of ~40 s;
  - `set -e` added. The RR still accepts leaves with `bgp listen range`.

## Fixes

- `P1/host/Dockerfile` ended with a stray `<<<gh` line: the image did not build.
- First `make up`: the desktop was installed during provisioning but never
  started, so opening GNS3 waited 120 s and failed ("the VM's desktop did not
  come up"). `provision.sh` now starts `lightdm` at the end.
- `scripts/gns3-open.sh` waits for the desktop session to be 20 s old before
  starting GNS3 (it hung or died when started right after login).
- `provision.sh`: the VM screen follows the window size (`badass-autoresize`)
  instead of staying at 800×600; clipboard is left to the Guest Additions.

The last three come from a newer copy of the lighter layout ("badass (1)").

## Tests: `make test`

Open a project in GNS3, then on the host:

```sh
make test          # part guessed from the running nodes
make test P=p3     # or named; refuses at once if that part is not open
```

`scripts/check.sh` only reads: it runs commands in the node containers
(`docker exec`) and never configures anything, so what passes is what the
evaluator sees. Every check retries for up to 30–60 s (nodes start one by one,
OSPF/BGP converge), then reports `ok` / `FAIL`; exit code is non-zero on any
failure.

| part | checks |
|---|---|
| P1 (9) | zebra, bgpd, ospfd, isisd running; BGP/OSPF/IS-IS in the running config; no IPv4 on either node |
| P2 (8) | mode read from `vxlan10`; VNI 10 and the right `remote`/`group` on both routers; `vxlan10` + `eth1` in `br0`; ping both ways; each router learned the far host's MAC on `vxlan10` |
| P3 (14) | RR: 3 OSPF Full, 3 BGP Established; each leaf: type 3 routes of the 3 VTEPs; all 6 host pairs ping; RR: type 2 route for each host's MAC |

Not automated on purpose: packet captures and the step-by-step EVPN demo
(host up without address → MAC-only type 2). Both stay manual, see `P3/README.md`.

## Verified in the VM (2026-11-30)

| part | result |
|---|---|
| P3 | 14/14 (twice). A first run started right as GNS3 opened gave 11/14, all on `host_pzinurov-3` not being up yet; every check now waits, re-run pending |
| P2 static | 8/8 |
| P1 | not run yet |
| P2-multicast | not run yet |

## To do

1. Run `make test` on P1, P2-multicast and P3 with the current `check.sh`.
2. Export the portable projects again (*Stop all nodes* → *File → Export
   portable project*) to `P1/P1.gns3project`, `P2/P2.gns3project`,
   `P3/P3.gns3project` and commit them: the ones on `main` were built from
   the old images.
