# BADASS targeted review plan

Start with the packet and state boundaries that repeatedly caused wrong predictions. Use the existing GNS3 lab and make each prediction before looking at output. Keep one topology sketch, a small set of matched observations, and a short explanation of any mismatch. The verification prompts below are for self-check during study.

## Sequence

| Order | Session | Estimated time | Output |
| --- | --- | --- | --- |
| 1 | P1 · Separate runtime layers and their evidence | 30 min | State-to-command map for one live router |
| 2 | P2 · Trace ARP, FDB learning, and encapsulation | 45 min | Annotated request and reply across access and underlay |
| 3 | P3 · Trace discovery, advertisement, and installation | 45 min | Type 3 baseline and one MAC tracked through Type 2 and FDB |
| 4 | P3 · Route the outer packet in both directions | 30 min | Forward and reverse header and next-hop worksheet |
| 5 | Integrated · Explain the architectural progression | 25 min | A short topology-backed explanation of P1 → P2 → P3 |
| 6 | P1 · Diagnose startup and image discrepancies | 30 min | Evidence tree for failed start and unexpected file contents |
| 7 | P2/P3 · Localize forwarding faults and size limits | 40 min | Prediction-to-observation matrix for independent faults |
| 8 | Integrated · Demonstrate and defend one flow | 35 min | Matched control-plane, kernel, and capture evidence |

Plan for about 4 hours 40 minutes, excluding initial lab startup. If changing a live topology is inconvenient, use a separately disposable lab or work from the supplied hypothetical observations. Instances of practical evidence below are tasks to perform.

## P1 — Environment and Architecture

### Session 1 · Runtime boundaries

- **Related questions** — P1-01–07, P1-09–12, P1-14–26, P1-30.
- **Original misunderstanding** — Router ID was treated as an interface IP or a shared state mechanism, local AS as a PID, and link output as evidence of running FRR configuration. The role of the GNS3 server and Docker engine was also mixed up.
- **Technical model** — The GUI requests a topology action from the GNS3 server, which uses Docker to run the node. Separate containers can use the same interface name in independent network namespaces. Linux provides interface, address, and process state. FRR provides its running protocol configuration. An AS number identifies an AS and a router ID identifies a routing speaker. A BGP peer can receive the BGP identifier in OPEN even if that identifier has not been assigned to a local interface.
- **Why the reasoning failed** — Answers treated labels and identifiers as interchangeable, then consulted an observation from the wrong component. Rediscovering the distinction when two outputs were supplied did not reliably transfer to choosing the outputs independently.
- **Prerequisites** — Image and container, namespace, process and configuration, link state and address, BGP identifier and local AS.
- **Practical task** — Trace GUI → server → Docker → container. Check the live node with `docker ps` and hostname inspection on the VM. In the node, gather `ip link show`, `ip -4 addr show`, `pidof bgpd`, and `vtysh -c 'show running-config'`. Compare the observed running config with the node file. Record what P1's lack of links means for adjacency evidence.
- **Completion criterion** — For each output, identify its owner, the fact it proves, and one fact it cannot establish. Explain how P1 and P3 can share the image but have different local AS values.
- **Self-check** — If the PID changes and `router bgp 65001` remains present, which fact changed and which evidence supports the unchanged AS?

### Session 6 · Startup and configuration discrepancies

- **Related questions** — P1-07–08, P1-13–14, P1-25–30.
- **Original misunderstanding** — A GUI timeout was treated as a failed start. A neighbor count of zero in a connected topology was attributed to daemon or configuration failure alone. Repeating image inspection was proposed for a disagreement in file contents, and successful `sed` execution was explained as if it had never run.
- **Technical model** — A timeout leaves the action's outcome ambiguous. Query the component that owns the state. Compare the container's image ID with the tag's current image ID, check relevant mounts, then compare the running container's file with the same file from a controlled disposable container created from the same image. An anchored substitution can exit successfully with no match. A daemon toggle, a live process, and a protocol adjacency are separate observations.
- **Why the reasoning failed** — Several plausible causes were treated as diagnoses. The proposed repeat query would return the same evidence without separating hypotheses.
- **Prerequisites** — Tag versus image ID, mounted files versus image content, exit status, process and adjacency state.
- **Practical task** — Inspect the image IDs and mount list of a running node. In an isolated comparison, read `/etc/frr/daemons` with the normal startup path bypassed. Test the Dockerfile's substitution on a sample line with leading whitespace using a scratch input. For a hypothetical connected IS-IS lab, order checks for link, daemon, and effective settings.
- **Completion criterion** — Given one GUI timeout and one file discrepancy, name at least two plausible explanations for each and identify observations that distinguish them.
- **Self-check** — Both image IDs match. What comparison can establish that `bgpd=no` was already present in the image?

## P2 — VXLAN

### Session 2 · Forward a request, reply, and known unicast

- **Related questions** — P2-01–20, P2-24, P2-26–28, P3-17.
- **Original misunderstanding** — Bridge egress was confused with underlay egress, the outer VTEP address with the ARP target, and the source MAC used for learning with the destination MAC used for forwarding. A host ARP cache was assumed to cover a bridge FDB miss.
- **Technical model** — The host resolves IP → MAC. The bridge learns source MAC → ingress port and forwards by destination MAC. A broadcast or unknown unicast can be flooded to the VXLAN bridge port. The VXLAN device then chooses an outer destination, using the configured static remote or multicast group when applicable. At the receiver, decapsulation restores the Ethernet frame. ARP response depends on the target IP, and same-subnet membership alone does not provide a Layer 2 path.
- **Why the reasoning failed** — Knowing that two devices communicate did not identify which device reads which address. Correct answers for a known MAC did not transfer to the case where just one table entry expired.
- **Prerequisites** — Same-subnet neighbor resolution, Ethernet broadcast and unicast, source learning, encapsulation, inner versus outer headers.
- **Practical task** — In the static project, capture one ARP Request, its Reply, and the first ICMP exchange on access and underlay. Record the request path `eth1 → br0 → vxlan10 → eth0`, then reverse the observation at the receiving VTEP. Check `ip neigh` on the host and `bridge fdb show br br0` on the router. Repeat the first ARP observation in the multicast project and compare outer destinations `10.1.1.2` and `239.1.1.1`.
- **Completion criterion** — Correctly predict all three packets' relevant headers at both capture points and explain the two asymmetric cases where only one of the neighbor or FDB entries is absent.
- **Self-check** — The host knows the destination MAC, the bridge FDB has no entry for it, and `remote 10.1.1.2` is set. What does the bridge do and what outer destination does VXLAN use?

### Session 7 · VNI, ports, and effective MTU

- **Related questions** — P2-21–31, P3-21–24, INT-02.
- **Original misunderstanding** — Interface names were used as an explanation for underlay connectivity, and `eth0` was treated as a bridge member. The effective MTU idea was recognized but the answer suggested an already formed packet shrinks automatically.
- **Technical model** — Underlay ICMP can work independently of tunnel VNI or bridge membership. Look at `vxlan id` rather than the device name. A received and decapsulated frame still needs a bridge path to the host port. With the exercise's IPv4 underlay MTU of 1500 and 50 bytes of overhead including inner Ethernet, 1450 bytes remain for the inner IP packet. An appropriately set sender MTU constrains packet formation. Merely lowering another interface's MTU does not resize packets.
- **Why the reasoning failed** — Evidence about one link was generalized to a different layer, and constraints were treated as transformations instead of limits.
- **Prerequisites** — Session 2, bridge membership, VNI lookup, IP packet length and encapsulation overhead.
- **Practical task** — Compare `ip -d link show dev vxlan10` and `ip link show master br0` on both nodes. Predict the access and underlay captures for healthy operation, VNI mismatch, and missing host-facing port. Use a disposable topology to validate faults if practical. Compare small and large packets under controlled MTU and fragmentation assumptions. Extend the same method to the P3 example where Type 2 and FDB disagree.
- **Completion criterion** — Given a passing underlay ping and a failing host ping, select observations that distinguish VNI mismatch, missing membership, and size-related loss, and specify the first point at which the expected trace changes.
- **Self-check** — You see a VNI 10 ARP packet on receiving `eth0` but no ARP on the access link. Which two configuration observations separate a receive-VNI mismatch from a missing bridge port?

## P3 — BGP EVPN

### Session 3 · Discovery, advertisement, and installation

- **Related questions** — P3-01–11, P3-22–26, INT-01–05, INT-08–12, INT-17.
- **Original misunderstanding** — Remote VTEP discovery was attributed to `vxlan10`, route reflection to OSPF, and kernel forwarding checks to the reflector. Type 3 recall was inconsistent. The `nolearning` flag was also treated as the only way to recover automatic forwarding state.
- **Technical model** — Type 3 identifies VTEPs participating in the VNI and supports replication of broadcast, unknown unicast, and multicast traffic. Type 2 advertises host MAC reachability and can carry IP information. The reflector distributes EVPN advertisements. The receiving leaf imports the route and FRR can install Linux forwarding state. `nolearning` on the VXLAN device suppresses automatic remote MAC-to-VTEP learning from received tunnel frames. Local bridge learning and control-plane installation still work.
- **Why the reasoning failed** — The same words, “learn” and “route,” were applied to discovery, advertisement, and kernel installation. A valid observation at one stage was taken as evidence for another.
- **Prerequisites** — Session 2, OSPF IP reachability, BGP sessions and next hop, local versus remote FDB entries.
- **Practical task** — In P3, observe Type 3 with routers running and hosts off. Bring up one host and generate ARP. Compare the host-facing FDB on its leaf, its Type 2 route on the reflector and remote leaf, and `bridge fdb show dev vxlan10` on the remote leaf. Use `show bgp l2vpn evpn route type multicast` and `show bgp l2vpn evpn route type macip` in `vtysh`.
- **Completion criterion** — Trace one real MAC from local ingress through Type 2 next hop to remote FDB `dst`, and explain which reachability information is already available before that MAC exists.
- **Self-check** — The remote leaf receives a VXLAN frame while its Type 2 and remote FDB entries are missing. What can local bridge learning, VXLAN data-plane learning, and EVPN installation each do?

### Session 4 · Route the outer packet and check the return path

- **Related questions** — P2-03–06, P2-19–20, P3-04–06, P3-12–21, P3-27–29, INT-13–16.
- **Original misunderstanding** — Host IPs were supplied as outer endpoints or Ethernet MACs. The spine was expected to return a packet according to its prior direction. The inner MAC was expected to change when the spine forwards.
- **Technical model** — Leaf loopbacks are tunnel endpoints. The spine routes the outer IP destination and resolves the outgoing neighbor MAC on the next link. It replaces the outer Ethernet header while the inner Ethernet destination survives until decapsulation. A reply reverses host and VTEP endpoints, and each routed hop still resolves its own outgoing neighbor.
- **Why the reasoning failed** — Labels such as “destination” were used without specifying header, direction, or lookup device. A remembered address was reused when the fields changed.
- **Prerequisites** — Session 2, next-hop routes, neighbor table, Type 2 next hop as a VTEP address.
- **Practical task** — Draw the two access links and the two leaf–spine links for hosts `20.1.1.1` and `20.1.1.2`. For one Echo Request and Reply, write outer IP endpoints, outgoing next-hop IP, outer Ethernet destination, and inner endpoints. Compare the P3 route `1.1.1.2/32 via 10.1.1.2 dev eth0` case with `ip neigh` and a matching capture.
- **Completion criterion** — Reverse the flow without reversing the wrong header, and explain precisely what a capture at the receiving access link establishes about delivery and what remains unknown.
- **Self-check** — With destination VTEP `1.1.1.2` via neighbor `10.1.1.2`, which IP is in the packet, which is looked up for the next-hop MAC, and which MAC remains in the tunnel payload?

## Integrated Architecture and Technical Defense

### Session 5 · Explain design choices through dependencies

- **Related questions** — P1-01–02, P1-19, P2-16–18, P3-01–08, INT-03, INT-06–07, INT-16–18.
- **Original misunderstanding** — The change from P2 to P3 was described mainly by removing a switch and placing all nodes under the reflector. The final defense also described the P2 routers as being in different network ranges.
- **Technical model** — P1 provides reusable host and router images. P2 shares an L2 segment across an IPv4 underlay, using a fixed remote or a multicast group for tunnel delivery. Both P2 router underlay links are in `10.1.1.0/24`. P3 keeps VXLAN, separates VTEP loopback reachability via OSPF from endpoint advertisements via EVPN, and uses an iBGP reflector to distribute those advertisements through the spine.
- **Why the reasoning failed** — Device names and topology changes replaced the causal design explanation. The log supports this weakness in explaining the implemented design. It does not show whether you can evaluate unrelated production alternatives.
- **Prerequisites** — Sessions 1–4, configured P2 and P3 topology, iBGP route reflector role.
- **Practical task** — Point to one relevant node directive per transition in the repository. Explain what happens if the P2 fixed remote is missing, if the P3 EVPN exchange is missing, and if P3 has EVPN information but has no underlay route to the VTEP.
- **Completion criterion** — Give a compact P1 → P2 → P3 explanation covering reuse, what determines the remote VTEP, and what actually moves traffic. Mention the reflector's precise role and one consequence of a missing dependency.
- **Self-check** — What explicit configuration does P3 eliminate from each tunnel, and what reachability requirement still exists?

### Session 8 · Build the evidence chain and present it

- **Related questions** — P1-13–14, P1-27–30, P3-09–15, P3-18–25, INT-01–02, INT-12–18.
- **Original misunderstanding** — The final defense listed VNI and VTEP without linking a control-plane advertisement to a programmed entry and observed traffic. Terms such as “masking,” “header,” and “leaf link” sometimes left the claimed mechanism or observation unclear.
- **Technical model** — Identify the node, interface, table or header field, expected value, and conclusion. For one P3 flow, tie Type 2 next hop to FDB `dst` and the outgoing capture. Correlate request and reply with ICMP identifiers and sequence numbers and note capture location. Distinguish a live check from a prediction.
- **Why the reasoning failed** — Useful keywords were provided without the relation between them. The log also shows this can be a communication problem rather than a knowledge gap. In INT-02 you correctly limited the conclusion to the mapping, and in P3-23 you correctly localized the mismatch.
- **Prerequisites** — Sessions 1–7, known packet direction, baseline topology, commands run in the correct node.
- **Practical task** — Open the prepared P3 project. Record the relevant OSPF route, EVPN Type 2, Linux FDB, and both underlay and access observations for one ping. Run the existing verification in the appropriate lab if available and keep its output alongside the capture. Repeat the verbal defense from those artifacts, then explain one hypothetical missing artifact and what remains proven.
- **Completion criterion** — Present one traceable flow from control-plane receipt through kernel installation and actual transmission to the request's delivery and corresponding reply. If an artifact is missing, accurately state the last stage verified. Record one clean-start run if the lab supports it, or mark reproducibility as pending.
- **Self-check** — If BGP and FDB entries agree but no matching outbound VXLAN packet is captured, what can you claim now, and what evidence would extend that claim?

[Per-question analysis and original answers](INTERVIEW_ANALYSIS.md)
