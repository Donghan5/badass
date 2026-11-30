# BADASS changes

The two images built in P1 (host, router) are shared by every part. Device configs are no longer baked into the images: each node boots clean (the router starts FRR with an empty config) and the committed file is applied from its GNS3 console. Each part ships one ZIP.

## Per part

### Shared
- Images: no `COPY` of P1/P2/P3 configs, each built from its own directory. The router image's `CMD` starts FRR, then a shell.
- Removed the GNS3 project generator (`tools/gns3gen.py`, `tools/portable.py`). Topologies are drawn in the GNS3 GUI; `make pack` (`tools/pack-images.sh`) adds `docker-images/images.tar` and `load-images.sh` to a GUI-exported ZIP.
- Lab checks: fixed false positives (empty output from a failed command, PID `0` counted as running, failed EVPN query read as "no type 2").

### P1
- Router config reduced to minimal BGP AS 65001, OSPF and IS-IS blocks (no EVPN, no `ip forwarding`).
- Trimmed `daemons` file and removed `ethtool` from both images.
- Checks: "no IPv4 by default" now runs on a fresh container of each image, before any config; the post-config check stays.

### P2
- One project, `P2/P2.gns3project`: `_s` for static, `_g` for multicast. `P2-multicast.gns3project` deleted.
- Configs rewritten with literal ports, addresses and VNI 10 (no `lab/env.sh`, no status output, no re-apply cleanup): 353 → 122 lines. `Switch_pzinurov` (comment-only) deleted.
- Checks: each VTEP must point at the *other* one as `remote`; MAC learning is checked on both routers.

### P3
- RR, VTEP and host configs simplified the same way: 530 → 260 lines. Kept: OSPF loopbacks, `LEAFS` peer-group with `route-reflector-client`, `advertise-all-vni`, `nolearning`.
- VTEPs create `br0`/`vxlan10` before applying FRR, so the loopback wait loop is gone.
- Checks: "no type 2 before host activation" now runs on the RR and all three VTEPs.
- README: demo order is routers only (type 3) → one host up without an address (MAC-only type 2, `arping -D` if no frame appears) → all hosts configured (ping, VXLAN/ICMP/OSPF capture).

## Verification

| Part | Result |
| --- | --- |
| P1 | 20/20 with the rebuilt images; the 2 new default-address checks have not run yet |
| P2 | static 12/12, multicast 13/13 |
| P3 | staged 25/25; VTEP config also verified with FRR already running (the GNS3 order) |
| ZIPs | integrity and node start commands checked for P1, P2, P3 |

Checks ran under rootless Podman. On the dev host, AppArmor's `tcpdump` profile blocks the capture's stop signal; worked around by running `tcpdump` from `/usr/local/bin` inside the test containers. The submission VM (Docker) is not affected.

## Still to check in the submission VM (GNS3)
- Restore the images, import the ZIPs, open consoles.
- P2: stop/start resets addresses, `br0` and `vxlan10` before switching `_s` → `_g`.
- P3: starting a host alone produces a type 2 route.

