# BADASS — P2/P3 Fault Injection & Troubleshooting Interview

> Goal: go beyond explaining normal operation. Predict how far a fault reaches, test hypotheses with the CLI and packet captures, and isolate the cause.
> Assumed environment: GNS3, Linux Bridge, VXLAN, FRRouting. Interfaces, AS numbers, IPs, VNIs, and UDP ports match this repository's P2/P3 configuration and the FRR 10.5.5 image (see the topology table in section 2). If you changed the configuration, compare again before running anything.

## 1. Interview Instructions for the AI Agent

An agent reading this document plays the role of a strict Senior Network/Infrastructure Engineer. The user can explain the overall BADASS architecture but struggles to be specific about packet paths and verification methods when something fails.

- Present only one question at a time. Wait for the answer, then give technical feedback immediately. No scores, praise, or personal attacks.
- When first presenting a question, do not reveal the answer, the cause, the commands, or the fault injection method. Treat the lab titles and explanations below as the examiner's answer key.
- When the user is doing the lab hands-on, provide the fault injection commands on request, but reveal the result only after the user has predicted it.
- Abstract answers such as `I check BGP` or `it's a Leaf 2 problem` are not enough. Ask exactly which device, interface, table, command, and output field.
- In each answer, separate factual errors, unsupported assumptions, missing causal links, and unverified conclusions. State the correct parts as facts, but do not overstate the assessment.
- On the first wrong answer, point out the error and ask one follow-up question that lets the user correct it themselves. If the user keeps getting stuck or asks for an explanation, explain by comparing normal and faulty behavior, then re-test with a similar question.
- If one symptom can have several causes, do not settle on a single cause. Ask for evidence that distinguishes the competing hypotheses.
- If there is no real CLI output, state explicitly that the output is hypothetical. Do not claim to have inspected the user's environment or run commands. If the actual project is accessible, first check the topology, scripts, and FRR configuration in read-only mode.
- Rather than command memorization, evaluate the packet life cycle, the link between Control Plane and Data Plane, the path in both directions, Cold/Warm Cache, and convergence time.
- Question order: P2 basics → P2 combined → P3 Control Plane → P3 Data Plane → Blind Troubleshooting. Revisit weak concepts through different symptoms. Continue the Q&A until the user stops it.
- Do not change real configuration, modify files, stop services, or commit without explicit permission. Inject faults only in a cloned, isolated lab environment.

### Answer Criteria

1. What symptom was observed, and what has been confirmed as working?
2. What is the current hypothesis, and why?
3. Which interface/table on which device do you check, and with which command?
4. What do the normal and abnormal outputs each look like?
5. What is the next action for each result, and how do you verify after recovery?

Starting prompt: **Start with P2. Present only the first question and wait for my answer. Keep repeating immediate technical feedback and follow-up questions, without scores.**

## 2. Common Lab Procedure

Confirm the normal state → predict the result → inject one fault → collect evidence → revise the hypothesis → recover → re-verify the normal state.

- Clone the GNS3 project and back up the configuration. Never run this in production.
- Before each fault, record the actual port names, IPs, MTUs, bridge membership, FDB, and FRR configuration.
- Inject only one fault at a time. Compare with the baseline after recovery. Dynamic state may differ after a restart.
- If the ARP cache is empty, ARP happens before ICMP. Trace both the request and the reply, and distinguish cold from warm cache.
- Run the commands below inside the relevant node with the required privileges. Replace `<...>` with real values. On a VPCS node, use its own console commands instead of the Linux commands.

```mermaid
flowchart TD
 H1[Host 1] -->|1 Access: Ethernet / ARP / ICMP| L1[Leaf 1: Bridge + VXLAN encapsulation]
 L1 -->|2 Outer IP / UDP / VXLAN| S[Spine: Underlay forwarding]
 S -->|3 Outer IP / UDP / VXLAN| L2[Leaf 2: Decapsulation + Bridge]
 L2 -->|4 Access: Inner Ethernet frame| H2[Host 2]
```

P2 has no Spine. In the Spine position of the diagram above there is an L2 switch, `Switch_pzinurov`.

### Actual Topology

| Part | Role | Node | Underlay | Access | Attached Host |
|---|---|---|---|---|---|
| P2 | Leaf 1 | `routeur_pzinurov-1` | `eth0` (10.1.1.1) | `eth1` | `host_pzinurov-1` `eth1` (30.1.1.1) |
| P2 | Leaf 2 | `routeur_pzinurov-2` | `eth0` (10.1.1.2) | `eth1` | `host_pzinurov-2` `eth1` (30.1.1.2) |
| P3 | Spine / RR | `routeur_pzinurov-1` | `eth0`, `eth1`, `eth2` (lo 1.1.1.1) | — | — |
| P3 | Leaf 1 | `routeur_pzinurov-2` | `eth0` (lo 1.1.1.2) | `eth1` | `host_pzinurov-1` `eth1` (20.1.1.1) |
| P3 | Leaf 2 | `routeur_pzinurov-3` | `eth1` (lo 1.1.1.3) | `eth0` | `host_pzinurov-2` `eth0` (20.1.1.2) |
| P3 | Leaf 3 | `routeur_pzinurov-4` | `eth2` (lo 1.1.1.4) | `eth0` | `host_pzinurov-3` `eth0` (20.1.1.3) |

P3 values: `<LOCAL_AS>` = 1 (iBGP), `<SPINE_IP>` = 1.1.1.1, `<REMOTE_VTEP_IP>` = the loopback of the other Leaf. VNI 10, UDP 4789.

**Warning: on P3 Leaves 2 and 3 the access port is `eth0`. On Leaf 2, `eth1` is the underlay.**

Observation points inside a leaf: underlay port → `vxlan10` → forwarding in `br0` → access port.
A capture on the bridge interface itself does not necessarily show every transit frame. Check captures on the VXLAN and access ports together with the bridge configuration.

### Tool Limits per Node

- Hosts (Alpine) only have BusyBox. `ip -br`, `ip neigh replace`, `ping -M do`, `bridge`, and `tcpdump` are unavailable. Use `ip addr`, `ip link`, `ip neigh show`, and `arp`, and capture on the Leaf access port or the GNS3 link.
- Routers (FRR image) do not have `iptables` (needed for P3-12).
- To add tools, put `RUN apk add --no-cache iputils-ping` in `P1/host/Dockerfile` and add `iptables` to the `apk add` line in `P1/router/Dockerfile`, then rebuild the images. If the node has internet access, running `apk add` inside it also works.

### Baseline Commands (Routers)

```bash
ip -br link
ip -br addr
ip route
ip -d link show type vxlan
bridge link show
bridge -d link show
bridge fdb show
ip neigh show
```

P3 FRR (inside `vtysh`):

```text
show running-config
show ip route
show bgp summary
show bgp l2vpn evpn summary
show bgp l2vpn evpn route
show bgp l2vpn evpn route type 2
show bgp l2vpn evpn route type 3
show evpn vni
show evpn mac vni 10
```

Use `?` to check for syntax differences between FRR versions.

Router captures (look up `<...>` in the topology table above; in P2 the underlay is `eth0` and access is `eth1`):

```bash
tcpdump -eni <UNDERLAY_IF> udp port 4789
tcpdump -eni vxlan10
tcpdump -eni <ACCESS_IF>
```

| Wireshark filter | What it shows |
|---|---|
| `arp` | ARP Request/Reply |
| `icmp` | Echo Request/Reply |
| `vxlan` | Encapsulation |
| `vxlan.vni == 10` | VNI |
| `udp.port == 4789` | VXLAN UDP (check the actual port) |
| `bgp` / `tcp.port == 179` | BGP |
| `ospf` | When OSPF is used |
| `ip.addr == 10.1.1.1` | A specific IP |
| `eth.addr == aa:bb:cc:dd:ee:ff` | A specific MAC |

## 3. P2 — Static VXLAN

A static unicast or multicast VXLAN environment. The two Leaves share one underlay subnet (10.1.1.0/24) through an L2 switch. The switch forwards on the outer Ethernet destination MAC and does not look at the VNI.

### P2-01 — Access Interface Down
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev eth1 down`
- Check: `ip -br link`, `bridge link show`, `tcpdump -eni vxlan10`, capture on the access link.
- Question: How far does the ARP Request get? Can Host 2 generate a Reply?
- Explanation: Underlay/VXLAN reception may be normal, but because the access port is down, nothing is delivered to Host 2.
- Recovery: `ip link set dev eth1 up`

### P2-02 — Missing Access Port Bridge Membership
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev eth1 nomaster`
- Check: `ip -br link`, `bridge link show`, `ip link show master br0`, `bridge fdb show`.
- Question: eth1 is UP, so why does it fail? How do you distinguish this from P2-01 and from a VNI mismatch?
- Explanation: Decapsulation is possible, but eth1 is not a bridge port, so the frame is not delivered. Distinguish membership from link state.
- Recovery: `ip link set dev eth1 master br0`; `ip link set dev eth1 up`; also restore the original VLAN/port attributes.

### P2-03 — VXLAN Interface Down
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev vxlan10 down`
- Check: `ip -d link show vxlan10`, `bridge link show`, `tcpdump -eni eth0 udp port 4789`.
- Question: Can the underlay ping and the eth0 capture still look normal?
- Explanation: Underlay and overlay state are separate. The outer UDP can arrive, but the VXLAN interface is disabled, so normal overlay forwarding fails.
- Recovery: `ip link set dev vxlan10 up`

### P2-04 — Missing VXLAN Bridge Membership
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev vxlan10 nomaster`
- Check: `ip -d link show vxlan10`, `bridge link show`, `tcpdump -eni vxlan10`, `tcpdump -eni eth1`.
- Question: Does successful decapsulation guarantee delivery to the Host?
- Explanation: Even if the inner Ethernet frame is recovered at the VXLAN interface, there is no bridge forwarding path. The missing port is not the same one as in P2-02.
- Recovery: `ip link set dev vxlan10 master br0`; `ip link set dev vxlan10 up`; restore the original port attributes.

### P2-05 — VNI Mismatch
- [ ] Lab completed
- Injection: in Leaf 2's VXLAN creation script, change `id 10` → `id 20`. An existing interface with a fixed VNI normally has to be deleted and recreated. Keep the rest of the configuration.
- Check: `ip -d link show type vxlan`, `tcpdump -eni eth0 udp port 4789`, `tcpdump -eni vxlan10`; Wireshark `vxlan.vni == 10`.
- Question: Does the switch in the middle know about the VNI mismatch? Up to which link is the packet visible?
- Explanation: Provided that, with a static tunnel, the sending leaf keeps sending with VNI 10 and underlay forwarding is normal, the packet is visible on ①②③ and not on ④. Leaf 2 has no matching VNI, so normal decapsulation fails.
- Recovery: restore the original VNI in the script and reconfigure.

### P2-06 — Wrong Remote VTEP IP / Multicast Group
- [ ] Lab completed
- Injection: with static unicast, change `remote` on the sending Leaf to a wrong IP. With multicast, change the group on the receiving Leaf to a different address. Recreate the interface to match the existing configuration method.
- Check: `ip -d link show type vxlan`, `ip route`, `bridge fdb show dev vxlan10`, outer destination IP. With multicast, also check `ip maddr show` and the multicast forwarding state.
- Question: What is the difference between having and not having a route to the wrong destination?
- Explanation: Packets are sent to the wrong destination, or the transmission itself fails. A multicast group mismatch affects the reception/replication path, and where it is actually visible depends on the multicast configuration.
- Recovery: restore the original remote/group and FDB configuration.

### P2-07 — Underlay Failure
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev eth0 down`.
- Check: `ip route`, `ip -br link`; on the sending Leaf, `ping -c 3 <REMOTE_VTEP_IP>`, `ip route get <REMOTE_VTEP_IP>`; also check `ip neigh show` on Leaf 1.
- Question: Leaf 1 still has its connected route, so why does it fail? How would the result change in a design with an alternate path?
- Explanation: Even if the overlay configuration is healthy, communication fails without an underlay forwarding path. `eth0` on Leaf 1 is UP, so the 10.1.1.0/24 route remains, but the remote VTEP is unreachable. P2 has no alternate path.
- Recovery: `ip link set dev eth0 up`; confirm with a VTEP ping.

### P2-08 — UDP Destination Port Mismatch
- [ ] Lab completed
- Injection: in Leaf 2's creation configuration, change `dstport 4789` → `dstport 4790`, then reconfigure.
- Check: `ip -d link show type vxlan`, `tcpdump -eni eth0 udp port 4789`, `tcpdump -eni eth0 udp port 4790`.
- Question: Can decapsulation fail even though the VNI is correct? How do you distinguish this from a VNI error?
- Explanation: The receiving UDP port does not match the outer UDP destination. The VNI and the UDP port are independent items to verify.
- Recovery: restore the original UDP port.

### P2-09 — FDB / Flooding Failure
- [ ] Lab completed
- Injection (sending Leaf): `bridge link set dev vxlan10 flood off`; `bridge link set dev vxlan10 bcast_flood off`. Test each one alone first, then combine them.
- Check: `bridge fdb show`, `bridge fdb show dev vxlan10`, `bridge -d link show`, ARP/unknown unicast captures.
- Question: Are the Cold Cache and Warm Cache results the same?
- Explanation: Known unicast may keep working, but traffic that needs broadcast ARP or unknown unicast flooding can fail. Multicast flooding is a separate attribute.
- Recovery: `bridge link set dev vxlan10 flood on`; `bridge link set dev vxlan10 bcast_flood on` (restore the original values).

### P2-10 — MTU Mismatch
- [ ] Lab completed
- Injection (Leaf 1): `ip link set dev eth0 mtu 1300`.
- Host 1 (needs `iputils-ping`; BusyBox `ping` does not support `-M`): `ping -c 3 -M do -s 100 <HOST2_IP>`, `ping -c 3 -M do -s 1200 <HOST2_IP>`, `ping -c 3 -M do -s 1400 <HOST2_IP>`.
- Question: Why might only small packets succeed? Are the inner DF and the outer DF the same?
- Explanation: VXLAN over IPv4 normally needs about 50B of extra room relative to the inner IP MTU (outer IPv4 20 + UDP 8 + VXLAN 8 + inner Ethernet 14). With an underlay MTU of 1300, the inner IP limit is 1250: `-s 1200` (1228B) succeeds and `-s 1400` (1428B) fails with `Frag needed and DF set (mtu = 1250)`. The result varies with VLAN, IPv6, fragmentation, outer DF, and PMTUD, so verify with an actual capture.
- Recovery (Leaf 1): `ip link set dev eth0 mtu 1500`. The Host may keep a cached PMTU.

### P2-11 — Wrong Host IP / Subnet
- [ ] Lab completed
- Injection: change Host 2's IP so that it differs from the address being contacted, or change the subnet so that Host 1 considers the destination off-link.
- Check (Host): `ip addr`, `ip route`, `ip neigh show`; capture ARP on `eth1` of the Leaf.
- Question: Does the Host look up the destination's MAC directly, or the gateway's MAC?
- Explanation: A wrong routing decision on the Host is not fixed by a healthy L2 overlay.
- Recovery: restore the original IP/subnet/gateway.

### P2-12 — Wrong ARP Cache Entry
- [ ] Lab completed
- Injection (Host 1): `arp -s <HOST2_IP> 02:00:00:00:00:99`.
- Check: `ip neigh show` on Host 1 (`PERMANENT`), `tcpdump -eni eth1` on Leaf 1, destination MAC.
- Question: Is an ARP Request generated? How does a healthy overlay handle the wrong destination MAC?
- Explanation: Because of the permanent neighbor entry, the Host can send to the wrong MAC without resolving ARP again. Even if the frame is flooded, the correct destination Host does not process it as its own.
- Recovery: `arp -d <HOST2_IP>` (if there was an original static entry, restore it).

## 4. P3 — BGP EVPN

```mermaid
flowchart TD
 A[Local MAC learning] --> B[Zebra / Kernel Netlink]
 B --> C[BGP EVPN advertisement]
 C --> D[Spine: route propagation]
 D --> E[Remote Leaf: EVPN RIB / RT import]
 E --> F[Zebra: Kernel FDB / remote VTEP installation]
```

Data Plane: Host → local bridge/FDB → VXLAN encapsulation → underlay → remote decapsulation → bridge → Host.

| Route Type | Role |
|---|---|
| 1 | Ethernet Auto-Discovery (multihoming) |
| 2 | MAC/IP Advertisement (MAC and optional IP) |
| 3 | IMET (information on VTEPs taking part in BUM replication) |
| 4 | Ethernet Segment (multihoming) |
| 5 | IP Prefix (L3 EVPN) |

For a typical L2 BADASS setup, focus on Types 2/3 first. Established does not guarantee that EVPN route exchange/import/kernel installation and actual data delivery succeed.

### P3-01 — BGP Neighbor Shutdown
- [ ] Lab completed
- Injection (Leaf 2, vtysh): `configure terminal` → `router bgp <LOCAL_AS>` → `neighbor <SPINE_IP> shutdown` → `end`.
- Check: `show bgp summary`, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, Linux `bridge fdb show`.
- Question: Does existing communication break immediately? Does the underlay ping still work?
- Explanation: An independent underlay can stay up. Whether and when the EVPN routes and FDB entries are removed depends on graceful restart, alternate paths, static FDB entries, and convergence state.
- Recovery: in the same BGP configuration mode, `no neighbor <SPINE_IP> shutdown`.

### P3-02 — Remote AS Mismatch
- [ ] Lab completed
- Injection: in BGP router configuration, `neighbor <SPINE_IP> remote-as <WRONG_AS>` (check how to change it given the existing neighbor/peer-group configuration).
- Check: `show bgp summary`, `show bgp neighbors <SPINE_IP>`, Wireshark `bgp || tcp.port == 179`.
- Question: Does a successful TCP connection guarantee BGP Established?
- Explanation: It can fail at the AS check of the BGP OPEN. Check OPEN/NOTIFICATION and the configuration on both sides.
- Recovery: restore the original remote AS and neighbor attributes.

### P3-03 — EVPN Address Family Deactivated
- [ ] Lab completed
- Injection (Leaf 2, vtysh):
  ```text
  configure terminal
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    no neighbor <SPINE_IP> activate
   exit-address-family
  end
  ```
- Check: `show bgp summary`, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show running-config`.
- Question: Is the IPv4 unicast session healthy while only EVPN fails?
- Explanation: Deactivating the EVPN AF stops the exchange of its NLRI. If there is no other common AF, the session itself may also be affected.
- Recovery: in that AF, `neighbor <SPINE_IP> activate`.

### P3-04 — Underlay VTEP Reachability Failure
- [ ] Lab completed
- Injection: in a setup where the BGP peer address and the VTEP address differ, on the sending Leaf run `ip route add blackhole <REMOTE_VTEP_IP>/32`. It may conflict with an existing /32, so take a backup and isolate the route in a way that suits the environment.
- Check: `ip route get <REMOTE_VTEP_IP>`, VTEP ping with an explicit source, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show ip route`.
- Question: Can transmission fail even though the route is in the EVPN RIB?
- Explanation: Actual underlay forwarding and the existence of a route are separate things. If BGP next-hop resolution also fails, route validity and FDB installation can be affected.
- Recovery: remove only the route you added, with `ip route del blackhole <REMOTE_VTEP_IP>/32`.

### P3-05 — advertise-all-vni Removed
- [ ] Lab completed
- Injection: `router bgp <LOCAL_AS>` → `address-family l2vpn evpn` → `no advertise-all-vni`.
- Check: `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show evpn vni`, compare Types 2/3 before and after.
- Question: Is the existence of a Linux VXLAN interface enough for EVPN advertisement to happen?
- Explanation: A typical FRR configuration needs VNI advertisement to be configured. Removing it can change local VNI advertisement and the integration state.
- Recovery: in that AF, `advertise-all-vni`.

### P3-06 — Route Target Mismatch
- [ ] Lab completed
- Injection: on Leaf 2, change the import RT of the VNI so that it does not match the remote export RT. Check the existing import RT and the automatic RT behavior. Example:
  ```text
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    vni 10
     route-target import 65000:999
  ```
  If the example RT is only added and the existing matching RT remains, the fault may not occur.
- Check: `show bgp l2vpn evpn route`, `show bgp vni 10` (check the syntax for your version), `show evpn mac vni 10`, `bridge fdb show dev vxlan10`.
- Question: Can a route be in the Global EVPN RIB but not in the per-VNI RIB?
- Explanation: If the RT import policy does not match, the route cannot be used in that MAC-VRF. Compare in this order: Global RIB → per-VNI RIB → kernel FDB.
- Recovery: restore the original import RT and automatic RT configuration.

### P3-07 — Type 2 Route Withdrawal
- [ ] Lab completed
- Injection (Leaf 2 = `routeur_pzinurov-3`): `ip link set dev eth0 nomaster`. On this node `eth1` is the underlay, so leave it alone.
- Check (both Leaves): `show bgp l2vpn evpn route type 2`, `show evpn mac vni 10`, `bridge fdb show`.
- Question: When the local MAC is removed, how does the remote FDB change? Is Type 3 removed too?
- Explanation: When the MAC is deleted, its Type 2 route can be withdrawn. If the VNI is still active, Type 3 can remain. Also observe MAC aging and when the event propagates.
- Recovery: `ip link set dev eth0 master br0`; `ip link set dev eth0 up`; restore the original attributes, then generate traffic from Host 2.

### P3-08 — Type 3 Route Withdrawal
- [ ] Lab completed
- Injection (Leaf 2): `ip link set dev vxlan10 down`.
- Check: `show evpn vni`, `show bgp l2vpn evpn route type 3`, `bridge fdb show dev vxlan10` on the sending Leaf.
- Question: Once the ingress replication target is removed, where does a new ARP Request go?
- Explanation: When Type 3/related flooding information is removed, the VTEP can be dropped from the EVPN-based BUM replication targets. This fault does not selectively delete only Type 3; it can affect the whole VNI.
- Recovery: `ip link set dev vxlan10 up`; confirm route/FDB convergence.

### P3-09 — VNI Mismatch
- [ ] Lab completed
- Injection: reconfigure Leaf 2 from VNI 10 → 20. Keep the other settings as unchanged as possible.
- Check: `show evpn vni`, `show bgp l2vpn evpn route type 2`, `show bgp l2vpn evpn route type 3`, per-VNI RIB, `ip -d link show type vxlan`, `bridge fdb show`.
- Question: Do the P2 VNI error and the P3 VNI error produce the same capture?
- Explanation: In P3, it can fail as early as the RT/VNI and remote VTEP/FDB installation stage, so the sender may not emit any VXLAN packet at all. Check the actual result, which depends on automatic or explicit RTs and on any static flooding configuration.
- Recovery: restore the original VNI and EVPN-related configuration.

### P3-10 — Route Reflection Failure (iBGP RR setups only)
- [ ] Lab completed
- Injection (Spine):
  ```text
  configure terminal
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    no neighbor LEAVES route-reflector-client
   exit-address-family
  end
  ```
- Check: `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route` on the Spine/Leaves; compare advertised/received routes and policies.
- Question: All sessions are Established, so why does route exchange between Leaves fail?
- Explanation: Because of the standard iBGP split-horizon rule, in a design without an RR, routes learned over iBGP may not be re-advertised to other iBGP peers.
- This Spine uses `bgp listen range` and the peer group `LEAVES`. FRR rejects the command for an individual Leaf IP, so apply it to the peer group.
- Recovery: in that AF, `neighbor LEAVES route-reflector-client`.
- With eBGP, test an EVPN outbound policy or an AS_PATH rejection instead of an RR failure. Do not force an RR into a setup that does not have one.

### P3-11 — Kernel FDB Inconsistency
- [ ] Lab completed
- Injection: record the exact FDB entry from the baseline, then on the sending Leaf try `bridge fdb del <REMOTE_MAC> dev vxlan10 dst <REMOTE_VTEP_IP> self`. The command varies with the entry type; distinguish the bridge master entry from the VXLAN self entry.
- Check: `show bgp l2vpn evpn route type 2`, `show evpn mac vni 10`, `bridge fdb show dev vxlan10`, packet capture.
- Question: What if the route is in the BGP RIB but not in the FDB? What if FRR installs it again?
- Explanation: Linux does not forward Ethernet frames using the BGP RIB itself. A missing FDB entry can cause flooding or communication failure, and the fault may be only temporary if FRR reinstalls the entry.
- Recovery: resynchronize to the original state through FRR and compare with the baseline. If in doubt, rebuild the node from the backup.

### P3-12 — Healthy Control Plane / Data Plane Failure
- [ ] Lab completed
- Injection (isolated Leaf 2): `iptables -I INPUT 1 -p udp --dport 4789 -j DROP` (the FRR image does not include `iptables`, so install it first; see Tool Limits per Node in section 2).
- Check: `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show evpn mac vni 10`, `bridge fdb show`, `iptables -L INPUT -n -v`, captures on the underlay/VXLAN interfaces.
- Question: Can VXLAN alone fail while BGP, the EVPN RIB, the FDB, and the VTEP ping are all healthy?
- Explanation: BGP TCP 179 and VXLAN UDP are separate. The outer UDP is captured, but if it is dropped in INPUT it never reaches decapsulation. Compare the firewall counter with the capture.
- Recovery: `iptables -D INPUT -p udp --dport 4789 -j DROP`.

## 5. Troubleshooting Cheat Sheet

```mermaid
flowchart TD
 A[Host connectivity failure] --> B{Access and bridge OK?}
 B -->|No| B1[Interface / bridge / VLAN]
 B -->|Yes| C{VTEP reachability OK?}
 C -->|No| C1[Underlay routing]
 C -->|Yes| D{P3 EVPN session and routes OK?}
 D -->|No| D1[BGP / AF / advertisement]
 D -->|Yes or P2| E{Per-VNI import and FDB OK?}
 E -->|No| E1[RT / VNI / Zebra / learning / flooding]
 E -->|Yes| F{Outer VXLAN arrives?}
 F -->|No| F1[Encapsulation / routing / MTU]
 F -->|Yes| G{Inner frame appears?}
 G -->|No| G1[VNI / UDP port / firewall / tunnel]
 G -->|Yes| H[Bridge egress / destination Host / return path]
```

| Fault | Underlay | BGP | EVPN information | Host communication |
|---|---|---|---|---|
| Access down | May be normal | May be normal | MAC may change | Fails |
| Missing bridge port | May be normal | May be normal | MAC may change | Fails |
| VNI mismatch | May be normal | May be normal | Import may mismatch | May fail |
| Underlay outage | Fails (when there is no alternate path) | May be affected | May be affected | May fail |
| Wrong remote AS | May be normal | Fails | Exchange fails | May fail |
| EVPN AF deactivated | May be normal | May be normal | Exchange fails | May fail |
| RT mismatch | May be normal | May be normal | Import fails | May fail |
| UDP blocked | May be normal | May be normal | May be normal | Fails |
| MTU mismatch | Small packets may be normal | May be normal | May be normal | Fails depending on size |
| Wrong ARP cache entry | May be normal | May be normal | May be normal | May fail |

This table assumes basic conditions such as a single independent fault and no alternate path. Actual results vary with cache, convergence, and configuration.

## 6. Blind Troubleshooting — For the Examiner

The agent reveals only the question first and uses the explanation after the answer. When several causes are possible, do not settle on one.

1. VTEP ping succeeds and BGP is healthy. VXLAN is visible on Leaf 2's underlay, but no inner frame is visible on the VXLAN interface.
   - Explanation: hypotheses include VNI/UDP port mismatch, VXLAN down, and firewall. Configuration/counters must be checked.
2. The ARP Request is visible on Leaf 2's VXLAN interface but not on Host 2's access link.
   - Explanation: check bridge membership, access port link state (P2 `eth1`, P3 `eth0`), VLAN filtering, and bridge forwarding.
3. BGP is Established. The Spine has the Type 2 route, but Leaf 1's Global RIB does not.
   - Explanation: check advertisement, RR, outbound/inbound policy, eBGP AS_PATH, and so on.
4. Host 2's MAC route is in the Global EVPN RIB but not in the per-VNI RIB.
   - Explanation: check RT import and VNI/route validity.
5. The EVPN MAC information is correct, but the MAC is missing from the kernel FDB.
   - Explanation: check Zebra/kernel installation and synchronization state, and the FDB entry type.
6. Small pings succeed but large pings fail.
   - Explanation: check MTU/encapsulation overhead, fragmentation, and PMTUD.
7. Only ARP Requests repeat, and there is no ICMP Echo Request.
   - Explanation: ARP resolution may be failing. Trace both directions, Request and Reply.
8. BGP, FDB, and VTEP ping are healthy. The VXLAN UDP DROP counter increases with every test.
   - Explanation: strong evidence of Data Plane filtering. Confirm that the counter corresponds to those packets.

## 7. Two-Hour Lab Before Going to School (times are suggestions)

| Time | Content |
|---|---|
| 15 min | Trace the normal ARP/ICMP path |
| 40 min | As many as possible of P2-02, 04, 05, 07, 08 |
| 40 min | As many as possible of P3-01, 03, 05, 06, 09, 12 |
| 25 min | Blind questions, re-testing wrong predictions, and explaining out loud |

Gathering the evidence yourself and being able to explain it matters more than finishing all 24.

## 8. Official References

- [FRRouting EVPN](https://docs.frrouting.org/en/latest/evpn.html)
- [FRRouting BGP](https://docs.frrouting.org/en/latest/bgp.html)
- [ip-link(8)](https://man7.org/linux/man-pages/man8/ip-link.8.html)
- [bridge(8)](https://man7.org/linux/man-pages/man8/bridge.8.html)
- [RFC 7348 — VXLAN](https://datatracker.ietf.org/doc/html/rfc7348)
- [RFC 7432 — BGP EVPN](https://datatracker.ietf.org/doc/html/rfc7432)
- [RFC 8365 — EVPN Network Virtualization Overlay](https://datatracker.ietf.org/doc/html/rfc8365)

This document was restructured from a previously provided guide and adjusted to this repository's P2/P3 configuration. P2-07 and P2-10 were reproduced with network namespaces, and the P2-12 and P3-10 commands were run in containers. The full scenarios have not been run in GNS3. The agent should give priority to the actual project configuration and the official documentation for the installed versions.
