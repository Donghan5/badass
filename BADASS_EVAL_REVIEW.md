# BADASS — Adversarial evaluation-sheet review

Date: 2026-12-17 · Reviewer stance: hostile senior / strict peer evaluator
Cross-checked with: **Codex** (`codex exec -s read-only`) and **agy** (`agy -p --sandbox`), both read-only.

## Method and limits

- Static review of every node file, Dockerfile, README, `scripts/*` and the three `.gns3project` archives.
- The configs embedded in the archives (`project-files/docker/<id>/config/*`) were extracted and diffed against the repo files: **all identical**.
- Things actually run here (podman, no VM, no GNS3):
  - `quay.io/frrouting/frr:10.5.5` pulled: `bgpd/ospfd/isisd=no` lines exist, so the Dockerfile `sed` works. It is Alpine 3.22.5, with iproute2 6.15, `bridge` and `brctl` present.
  - **`set -e` pasted into an interactive busybox `sh`**: the first `ip addr add` on an address that is already there kills the shell (`STILL_ALIVE` was never printed).
  - **vxlan MTU**: without `dev`, the MTU is **1500** (P3 leaves). With `dev`, it is **1450** (P2).
- **Not run**: the GNS3 runtime (the VM was not created). Claims that depend on it are marked **UNVERIFIED**.

Legend: **PASS** = supported by config · **RISK** = can break at eval time · **FAIL** = conflicts with the sheet as written.

---

## Verdict

| Part | Claude | Codex | agy | Consensus |
|---|---|---|---|---|
| P1 | PASS (minor risks) | Conditional PASS | PASS (risks) | **PASS** |
| P2 static | PASS | Conditional PASS | PASS | **PASS** |
| P2 group (multicast) | RISK | RISK | RISK | **RISK**: only the demo procedure is the problem |
| P3 architecture (OSPF/RR/EVPN/VNI 10) | PASS | Conditional PASS | PASS | **PASS** |
| P3 sheet sequence (hosts off → 1 host without IP → all hosts) | **FAIL** | **FAIL** | **FAIL** | **FAIL as delivered** |

All three reviewers agree: the network design is correct. However, the shipped P3 project cannot run the evaluator's mandatory sequence as written, so the evaluation would stop at Part 3.

---

## Top blockers (consensus, ranked)

### 1. CRITICAL — A P3 host gets an IP the moment it starts (3/3 reviewers)
- `scripts/ready.py:104` sets each host's start command to `sh /config/host_pzinurov-N; exec sh`. `P3/host_pzinurov-*:10` runs `ip addr add 20.1.1.N/24`. `ready.py:157` sets `auto_start: true`. The same is embedded in `P3/P3.gns3project`.
- Sheet: *"A single host machine should be started … **No IP address must be configured on this freshly activated host.** A type 2 route must be visible."*
- `P3/README.md:74` ("Start host_pzinurov-1 **and paste its file**. A type 2 route appears") teaches the wrong order: it implies the IP causes the type 2 route.
- **Fix:** in P3, give hosts a bare start command (`sh`), keep the IP file in `/config`, and run it only when asked (`sh /config/host_pzinurov-1`). Rewrite README step 3.

### 2. CRITICAL — Stale type 2 routes after "disable all hosts" (3/3, UNVERIFIED at runtime)
- P3 auto-starts every node (`auto_start: true`, and `make up` opens P3 directly). So type 2 routes exist from the first seconds.
- When a GNS3 Docker host is stopped, the router-side veth stays up behind uBridge's UDP tunnel. Carrier likely does not drop, so the host's MAC remains in `br0`'s FDB until the default **300 s** ageing time, and zebra keeps advertising it.
- The evaluator wants *"No type 2 roads should exist. Only type 3."* They will see `[2]` entries for up to 5 minutes.
- **Fix (pick one, and rehearse it):**
  - On each leaf, after stopping the hosts: `ip link set <host-port> down; ip link set <host-port> up`. Taking the port down flushes its dynamic FDB entries, and zebra withdraws the type 2 routes.
  - Or `bridge fdb flush dev <host-port>`.
  - Or lower ageing: `ip link set br0 type bridge ageing_time 1000` (10 s) in the leaf files.
  - Or open P3 with hosts not auto-started.

### 3. HIGH — Does a host with no IP send anything at all? (3/3, UNVERIFIED)
- Type 2 is created from the source MAC of a frame entering `br0` on the access port. With no IP, the only frames come from IPv6 (DAD neighbor solicitation, router solicitation, MLD) on link-up, and only if IPv6 is enabled in the container's namespace.
- GNS3's `init.sh` brings `ethX` up, so this most likely works. But it was not observed here. If IPv6 is disabled in the container, **no type 2 appears and the eval stops**.
- **Rehearse on the real VM:** start one host with no IP. Then on its leaf run `bridge fdb show br br0`, `vtysh -c 'show evpn mac vni 10'` and `vtysh -c 'show bgp l2vpn evpn route type macip'`. Fallback if nothing is learned: `ip link set eth1 down; ip link set eth1 up` on the host (it still has no IPv4).
- Remember the port asymmetry: `host_pzinurov-1` uses **eth1**, while hosts 2 and 3 use **eth0** (it matches the links, but it is an easy fumble).
- Be ready to answer: *"the route is `[2]:[0]:[48]:[mac]` — MAC-only, because `br0` has no SVI / ARP-ND suppression, so there is no MAC+IP binding."*

### 4. HIGH — `set -e` + pasting into the console kills the node (Claude verified; Codex and agy agree)
- Every node file starts with `set -e`. The README tells you to **paste** files into the GNS3 console. That console shell is the container's main process (`exec sh`; the comment in `P1/router/Dockerfile` says so).
- Any failing line, such as `RTNETLINK: File exists` on a second paste or a typo, makes the shell exit. The container stops and the node turns red in front of the evaluator. **Reproduced** with busybox `sh -i`.
- A concrete trap: `P2/README.md:63-64` says to stop/start the nodes and paste `_g`. In the shipped `P2` project, that restart re-runs `_s` automatically, so pasting `_g` hits "File exists" and kills the router.
- **Fix:** drop `set -e` from the node files (or run them with `sh /config/x` instead of pasting). For P2 multicast, use the `P2-multicast` project or `ip link del vxlan10; ip link del br0; ip addr flush dev eth0` first.

### 5. MEDIUM — P2 "group" is not in the portable submission
- `P2/P2.gns3project` contains only `_s`. `P2-multicast` exists only when `ready.py` builds it inside the VM (`ready.py:86`).
- If the evaluator says "import project 2 and show group mode", you must reconfigure live, which runs into blocker 4.
- **Fix:** export `P2-multicast` as a second `.gns3project`, or rehearse a clean switch-over.

### 6. MEDIUM — `scripts/check.sh` passes while the sheet fails
- `check.sh:123-141` pings **before** checking type 2, and never checks:
  - (a) zero type 2 routes with the hosts off
  - (b) one host up with no IPv4
  - (c) type 2 routes seen on every **remote leaf** (it only checks the RR)
  - (d) captures
- A green `make test` proves nothing about the decisive steps.
- `check.sh:103` also detects multicast mode without `await`, so it can misread P2-multicast as static during boot (agy; minor).

### 7. LOW — MTU (all three; Claude verified the defaults)
- P2: `vxlan10` has `dev eth0` → MTU 1450. The hosts use 1500, so `ping -s 1472` is **silently dropped** at the bridge.
- P3: `vxlan10` has no `dev` → MTU 1500. Large frames become ~1550 B outer packets and are **fragmented** on the underlay.
- A simple ping is fine. Know the 50-byte overhead (inner Ethernet 14 + VXLAN 8 + UDP 8 + outer IP 20) and the fix (underlay MTU ≥ 1550, or host MTU 1450).

### 8. LOW — Misc
- OSPF hellos are sent every 10 s. Capture for ≥ 10 s on a **spine–leaf** link (never a host link), with the filter `vxlan || ospf`.
- `P3/README.md:97-99` claims loopback VTEPs "survive an interface going down". This topology has no second path, so it cannot be demonstrated. Say "in general".
- `P1/README.md` build-by-hand flow (empty start command) never applies `P1/routeur_pzinurov`. A freshly dragged router shows an empty `show running-config`. Only the shipped P1 project is configured.
- Leaves have no `ip forwarding`: correct for pure L2 VTEPs (they originate and terminate VXLAN themselves). Be ready to explain why only the spine needs it.
- `P2/P2.gns3project` carries ~2 MB of stray `dynamips/ilt_*` files (the built-in Ethernet switch). Harmless.
- `scripts/gns3-open.sh:30` force-removes **every** `GNS3.*` container, not only BADASS ones (Codex).

### Rejected or downgraded cross-check claims
- agy: "`brctl` may be missing in frr:10.5.5" → **false**, `/usr/sbin/brctl` exists.
- Codex: "zebra depends on upstream defaults / sed may match nothing" → **false**, verified in the image.
- agy/Codex: "FRR startup race (`frrinit.sh start` → immediate `vtysh`)" → low risk. `daemon_start` uses `-d`, which returns after the daemon is up. Keep it UNVERIFIED, but it has not shown up in practice.
- Codex: "vxlan10 bridge port learning not disabled (FRR guide recommends `bridge link set dev vxlan10 learning off`)" → valid hardening, not an eval blocker.

---

## Part-by-part checklist against the sheet

| Sheet item | Status | Note |
|---|---|---|
| P1 two images explained | PASS | host = Alpine (busybox); router = FRR 10.5.5 + tcpdump |
| P1 import / start / console | PASS | templates come from `provision/gns3_controller.json`; `badass/*:latest` must already be built |
| P1 services active (zebra, bgpd, ospfd, isisd) | PASS | `ps`, `vtysh -c 'show daemons'`, `show running-config` |
| P1 no IP by default | PASS | router-ids are not interface addresses: say so |
| P2 static: configs, import, run, VNI 10, ping, capture | PASS | capture R1↔Switch; ICMP inside VXLAN (UDP 4789, VNI 10) |
| P2 group: configs, VNI 10, ping, capture | RISK | blockers 4 and 5; show the first ARP going to 239.1.1.1, not a warm FDB (`ip neigh flush all` on the hosts first) |
| P2 static vs group, advantages | PASS | static = a peer list written by hand; group = membership, scales without touching the existing VTEPs, but needs multicast in the underlay; then P3 = control plane |
| P3 theory (EVPN, RR, VTEP, VNI, type 2 vs type 3) | PASS | README content is correct |
| P3 import / run / configure | PASS | |
| P3 disable all hosts → only type 3 | **FAIL/RISK** | blocker 2 |
| P3 one host, **no IP**, type 2 appears | **FAIL** | blockers 1 and 3 |
| P3 all hosts + IPs, ping, capture | PASS | blocker 4 if re-pasting |
| P3 VNI 10, OSPF visible in capture | PASS | capture ≥ 10 s on a spine–leaf link |

## Minimal fix list before the defense

1. P3 hosts: start command `sh` only. Configure the IP later with `sh /config/host_pzinurov-N`. Update `P3/README.md` step 3 to "start host, **no IP**, show type 2, then configure IP".
2. Rehearse "stop all hosts → no type 2" on the real VM; add a port bounce / FDB flush or a short `ageing_time` if needed.
3. Rehearse "1 host, no IP → type 2" on the real VM; have the link bounce ready as a fallback.
4. Remove `set -e` from the node files (or never paste; always `sh /config/<file>`).
5. Export `P2-multicast.gns3project`.
6. Extend `check.sh` P3 with the three-state sequence (no type 2 → one host without IP → all hosts).
