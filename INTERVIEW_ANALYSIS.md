# BADASS interview analysis

The most persistent gap was tracing which device reads which field or table at each hop. It appeared in P1 as confusion between process and configuration state, in P2 as confusion between ARP, bridge forwarding, and tunnel headers, and in P3 as confusion between EVPN advertisements, kernel forwarding state, and underlay reachability.

## Scope and classification

This analysis covers all 108 logged prompts, including follow-ups, original responses, and the associated feedback. The log preserves the answers verbatim and summarizes most questions and feedback. The ledger links to each complete recorded exchange and evaluates the original answer only. A correct answer after coaching demonstrates that the immediate model was understood in that example. The later transfer questions show whether it held in a changed scenario.

| Label | Interpretation |
| --- | --- |
| A | Correct and justified to the level asked. For a narrow lookup or selection, the precise command, field, or value can fully answer the prompt. |
| B | Correct central point with an omitted mechanism, qualifier, or requested evidence. |
| C | A follow-up exposed a failed inference or failed transfer from a closely related earlier question. Applied to the follow-up answer itself. |
| D | Incorrect or missing answer without enough evidence of a specific failed transfer to use C. |
| E | An asserted live result that requires practical verification. No logged answer reports an observed lab result, so E is unused. Predictions about hypothetical outputs are assessed on their logic. |

Each answer has one label. A correct fragment does not override a material causal error. Hesitation, brief phrasing, and minor spelling are treated as communication issues where the technical meaning is clear.

## What the follow-ups exposed

| Area | Evidence and interpretation |
| --- | --- |
| State and ownership | P1-04, P1-15–16, and P1-30 repeatedly use evidence from the wrong layer. P1-06 and P1-24 show that, with two concrete observations in front of you, you can separate process state from configuration and desired state from applied state. This is a retrieval and transfer issue as well as a vocabulary issue. |
| Layer 2 reasoning | P2-08 learned from the destination. P2-09–10 then correctly used the source for learning and the destination for a lookup. P2-11–13 still failed when a specific cache or table changed. That recurrence is stronger evidence of a causal gap than the original MAC/IP mix-up alone. |
| Header and address scope | P2-19–20 repeated the VXLAN header prediction on host-facing links. P3-20–21 and INT-13–15 tested direction, next hop, and encapsulation boundaries. P3-28–29 show that you can distinguish the destination VTEP IP from the next-hop IP when the route is explicit. |
| Control and data planes | P3-04 and P3-07 confused a reachability route with an EVPN advertisement. P3-08, P3-11, and P3-23 correctly reasoned about a failed BGP session, absent kernel installation, and a mismatched FDB. INT-04 and INT-17 show that the specific Type 3 mechanism still needed prompting. |
| Diagnostic reasoning | P1-08 and P1-13 jump from symptom to cause or outcome. P3-24 and INT-02 improve on that by narrowing the stage and limiting what a table proves. The recurring weakness is choosing an observation that separates hypotheses, especially when P1-28 repeats an inspection or P3-25 looks at the tunnel instead of the candidate local port. |
| Architecture and communication | INT-06–07 and INT-18 name topology and technologies but under-specify responsibility. Compare the vague answers with P3-23, where a short answer is technically decisive. There is evidence to practice explaining the configured design, but insufficient evidence to judge broader technology trade-offs or production architecture. |

## One packet traced through the evidence

For P3 traffic from `host_pzinurov-1` to `host_pzinurov-2`, the first ARP is an inner Ethernet broadcast. Type 3 identifies the remote VTEPs to which the leaf can replicate it. The hosts resolve IP-to-MAC through ARP. When Type 2 has advertised the destination MAC and Linux has installed its FDB entry, subsequent known-unicast traffic can use the mapping to VTEP `1.1.1.3`. OSPF supplies underlay reachability to that loopback. The spine forwards on the outer IP and writes a new outer Ethernet header for its next hop. The receiving leaf decapsulates and looks up the inner destination MAC on its bridge.

A successful ping alone leaves the mechanism ambiguous. Match one MAC across the EVPN table, the kernel FDB, and an underlay capture. Match an ICMP identifier and sequence across the underlay and receiving access captures to correlate delivery, then check the corresponding Reply at the originator for round-trip evidence.

## Answer ledger

IDs follow the order within each part. INT denotes integrated defense. The source link contains the recorded prompt and feedback.

### P1

| Question | Original answer | Class | Rationale |
| --- | --- | --- | --- |
| [P1-01](BADASS_INTERVIEW_LOG.md#L3) | 각각의 host와 router가 격리된 환경에서 잘 작동하는지를 확인하는 것. | B | Sees isolated startup but omits observable acceptance criteria and image reuse. |
| [P1-02](BADASS_INTERVIEW_LOG.md#L22) | p1에서 라우터 ip를 설정을 했는데, 그걸로 상태를 공유할 수 있어서인가? | D | Treats router ID and shared state as the reason separate containers can use separate IPs. |
| [P1-03](BADASS_INTERVIEW_LOG.md#L34) | 표시하지 않을 것 같음. 1.1.1.254는 인터페이스 ip가 아니기 때문에 외부로 공유되지 않고, 내부 통신에서만 사용됨 | C | Gets the local address-list result right but infers that a router ID stays internal after Q02. |
| [P1-04](BADASS_INTERVIEW_LOG.md#L46) | 어느 range에 걸쳐서 배분이 되었는지 확인할 수 있을 것 같음. 커널에서의 명령어 입력을 통해서 확인하나? | D | Interprets a PID as a range and gives no configuration check. |
| [P1-05](BADASS_INTERVIEW_LOG.md#L58) | 아 모르겠다. | C | Cannot apply the process versus configuration distinction from Q04 to OSPF. |
| [P1-06](BADASS_INTERVIEW_LOG.md#L70) | 프로세스가 실행 중이고, 설정이 적용이 되었다라는 의미인가? | A | Correctly maps the two supplied observations to live process and applied configuration. |
| [P1-07](BADASS_INTERVIEW_LOG.md#L82) | 상태를 판단하지 못할 것 같은데? | B | Correctly limits an adjacency health claim but misses the expected result for an unlinked lab. |
| [P1-08](BADASS_INTERVIEW_LOG.md#L94) | isisd가 실행 중이지 않거나, 설정이 적용되지 않았다라고 판단할 것 같음. | C | Treats two plausible causes as the diagnosis when the topology changes from Q07. |
| [P1-09](BADASS_INTERVIEW_LOG.md#L106) | router isis ? | D | Names FRR configuration help instead of a Linux link-state query. |
| [P1-10](BADASS_INTERVIEW_LOG.md#L118) | 그냥 노드만 활성화 되어있다고 판단할 것 같음. 하위링크 생성 없이. | C | Conflates admin state, node state, and link existence after the flag explanation in Q09. |
| [P1-11](BADASS_INTERVIEW_LOG.md#L130) | ip link show dev eth0 이랑 LOWER_UP ? | A | Supplies the requested command and carrier flag for the peer interface. |
| [P1-12](BADASS_INTERVIEW_LOG.md#L142) | GNS3 server는 토폴로지를 생성, 사람이 볼 수 있게 정렬해주고, docker engine을 서버를 구동시킴. | D | Assigns presentation to the server and makes the server the Docker workload. |
| [P1-13](BADASS_INTERVIEW_LOG.md#L154) | 시작되지 않을 것 같음. gns3에서 시작버튼을 눌러서 실행을 시킨다고 가정을 한다면 server를 통해서 통신할 것 같은데, server 요청에 응답이 없다면 끊겼다고 판단하고 중지할 것 같음. | B | Gets the request path but treats a lost reply as proof the action never ran. |
| [P1-14](BADASS_INTERVIEW_LOG.md#L166) | docker ps로 간단하게 확인할 것 같음 | A | Selects the running-container listing to check the Docker-side outcome. |
| [P1-15](BADASS_INTERVIEW_LOG.md#L178) | ip link show ? | D | Uses link status to inspect applied FRR configuration. |
| [P1-16](BADASS_INTERVIEW_LOG.md#L190) | 이게 ip link show 인건가 | C | Reuses the link-status query for IPv4 addresses after Q15 distinguished the state sources. |
| [P1-17](BADASS_INTERVIEW_LOG.md#L202) | 링크의 ipv4 연결이 설정 되지 않았거나, 불량상태? | B | Recognizes missing IPv4 but leaves link fault as an inference despite the supplied flags. |
| [P1-18](BADASS_INTERVIEW_LOG.md#L214) | 우리가 따로 설정한 ip는 아니기 때문에 ipv4 검사는 통과함. 127.0.0.1은기본적으로 localhost이므로, 설정하지 않아도 할당됨. | B | Correct pass prediction but attributes it to who configured the address rather than the filter. |
| [P1-19](BADASS_INTERVIEW_LOG.md#L226) | ip addr로 ip 주소를 추가함. | B | Correct action without the node-specific interface and value that rebut the claim. |
| [P1-20](BADASS_INTERVIEW_LOG.md#L238) | bgpd를 활성화 하는 것과, pid를 배정하는건가? | D | Knows the startup toggle but interprets the local AS as a PID. |
| [P1-21](BADASS_INTERVIEW_LOG.md#L250) | pidof는 pid숫자를 반환하므로, 프로세스가 재시작될 때마다 새로운 값을 배정받음. 그러나 한번 배정된 AS는 파기하기 전까지는 바뀌지 않음. | B | Correct independence of AS and PID, with an imprecise account of their lifecycle. |
| [P1-22](BADASS_INTERVIEW_LOG.md#L262) | 이게 VXLAN과 eBGP의 여부인 것 같은데??? | D | Attributes per-node AS configuration to VXLAN or eBGP. |
| [P1-23](BADASS_INTERVIEW_LOG.md#L274) | 흠... 이건 깔끔하게 모르겠다. | C | Cannot select running configuration as evidence when Q22's configuration difference is turned into a live check. |
| [P1-24](BADASS_INTERVIEW_LOG.md#L286) | 뭘 묻는건지 감이 안잡히는데? 그냥 같은 as로 판단할 것 같은데 | A | Correctly trusts the running values when the files disagree. |
| [P1-25](BADASS_INTERVIEW_LOG.md#L298) | 컨테이너는 실행 중일수도 있지만 bgpd는 실행 중이지 않음. | B | Correctly separates bgpd from the container but hedges the live shell evidence. |
| [P1-26](BADASS_INTERVIEW_LOG.md#L310) | etc/frr/daemon 파일을 확인하면 되나? | B | Identifies the right configuration file by intent, with an incorrect literal path. |
| [P1-27](BADASS_INTERVIEW_LOG.md#L322) | 이거 history나 log를 보는 명령어가 있나?? | D | Suggests history or logs without identifying the immutable image IDs to compare. |
| [P1-28](BADASS_INTERVIEW_LOG.md#L334) | 다시 한 번더 inspect해본다? | C | Repeats inspection without proposing a comparison that isolates image contents from runtime changes. |
| [P1-29](BADASS_INTERVIEW_LOG.md#L346) | bgpd를 적용하기 전 스텝에서 오류가 있어서 적용을 하지 못한 것 같다고 판단할 것 같음. | D | Explains why sed might not run, despite the prompt establishing successful execution. |
| [P1-30](BADASS_INTERVIEW_LOG.md#L358) | etc/frr/daemaons 파일과 docker image inspect로 보여줄 것 같음. | C | Identifies the startup file but uses image metadata again for a live-process claim. |

### P2

| Question | Original answer | Class | Rationale |
| --- | --- | --- | --- |
| [P2-01](BADASS_INTERVIEW_LOG.md#L370) | 가상 네트워크를 연결하는 역할을 한다. | B | Identifies connectivity but leaves out port selection and the bridge-to-VXLAN handoff. |
| [P2-02](BADASS_INTERVIEW_LOG.md#L382) | eth0으로 내보냄. | D | Names the physical egress interface rather than the bridge egress and omits the broadcast MAC. |
| [P2-03](BADASS_INTERVIEW_LOG.md#L394) | ㄹㅇ 모르겠음. | D | Cannot supply outer addresses from the static tunnel configuration. |
| [P2-04](BADASS_INTERVIEW_LOG.md#L406) | 바깥쪽 목적지를 보고 결정. | C | Chooses the outer VTEP destination for the host's decision after Q03 distinguished the fields. |
| [P2-05](BADASS_INTERVIEW_LOG.md#L418) | 답장하지 않음. 그 효용성 때문에 요청을 보내기만 하는걸로 알고 잇음. | B | Predicts no reply but gives no local-address ownership test. |
| [P2-06](BADASS_INTERVIEW_LOG.md#L430) | 10.0.0.2인가? 이 쪽 파트 재앙적으로 모르겠네 썅 | D | Offers an IPv4 value where an Ethernet MAC and its source field are required. |
| [P2-07](BADASS_INTERVIEW_LOG.md#L442) | 같은 주소일 것 같음. | A | Correctly reuses the supplied sender MAC in the specific reply example. |
| [P2-08](BADASS_INTERVIEW_LOG.md#L454) | 목적지를 eth1이랑 연결하나? | D | Learns the destination instead of the source MAC. |
| [P2-09](BADASS_INTERVIEW_LOG.md#L466) | eth1? | A | Selects the correct port given the learned destination mapping. |
| [P2-10](BADASS_INTERVIEW_LOG.md#L478) | 출발지 mac과 현재 포트 매핑. | A | States the source-MAC-to-ingress-port learning rule. |
| [P2-11](BADASS_INTERVIEW_LOG.md#L490) | 이건 플러딩할 것 같음. | C | Predicts flooding in the known-unicast case after Q09–Q10 established the mapping. |
| [P2-12](BADASS_INTERVIEW_LOG.md#L502) | 캐시를 기반으로 바로 전달할 것 같음. | C | Uses the host cache as the forwarding decision after Q11 separated host and bridge tables. |
| [P2-13](BADASS_INTERVIEW_LOG.md#L514) | 현재 ethernet 프레임을 보낼 것 같음. 학습시켜야 하니? | C | Does not identify ARP broadcast when the missing table is flipped from Q12. |
| [P2-14](BADASS_INTERVIEW_LOG.md#L526) | ip show bridge? | D | Supplies no valid lookup for either table. |
| [P2-15](BADASS_INTERVIEW_LOG.md#L538) | 호스트는 확인 라우터는 빠진상태 | B | Locates the missing state by device but does not state the mapping keys and values. |
| [P2-16](BADASS_INTERVIEW_LOG.md#L550) | 결정하지 못할 것 같음. | C | Treats a bridge FDB miss as loss of the VXLAN destination despite the given remote setting. |
| [P2-17](BADASS_INTERVIEW_LOG.md#L562) | 10.1.1.2로 설정해서 진행을 하나? | C | Reuses the static destination when the prompt switches to multicast. |
| [P2-18](BADASS_INTERVIEW_LOG.md#L574) | 10.1.1.2 / 239.1.1.1 이렇게? | A | Provides both exact addresses requested in the paired capture prediction. |
| [P2-19](BADASS_INTERVIEW_LOG.md#L586) | vxlan으로 가는거니 식별자인 vni는 필요함. 그래서 보일 듯. | D | Assumes a tunnel identifier is visible before encapsulation. |
| [P2-20](BADASS_INTERVIEW_LOG.md#L598) | vxlan 헤더가 보이나? | C | Predicts a VXLAN header again on an access link after Q19's capture-location correction. |
| [P2-21](BADASS_INTERVIEW_LOG.md#L610) | 요청을 reject할 것 같아서 안나타날듯. | B | Correctly predicts absence on egress, with ambiguous reject terminology and no matching-VNI explanation. |
| [P2-22](BADASS_INTERVIEW_LOG.md#L622) | 이건 진심으로 모르겠다. | D | Cannot name the VNI inspection or comparison. |
| [P2-23](BADASS_INTERVIEW_LOG.md#L634) | 인터페이스 이름이 동일해서 그런건가? | C | Explains underlay reachability with the interface name after Q22 separated name and VNI. |
| [P2-24](BADASS_INTERVIEW_LOG.md#L646) | ARP Request가 보일 것 같음. 캐시가 없는 상태이고, 송신을 받는 쪽이기 때문에 | B | Predicts the request and cites the empty cache but omits the failed decapsulation-to-reply chain. |
| [P2-25](BADASS_INTERVIEW_LOG.md#L658) | ip show br ? | D | Supplies no valid bridge-membership query. |
| [P2-26](BADASS_INTERVIEW_LOG.md#L670) | vxlan으로 arp까지 교환이 안되었다는 소리인건가? 같은 ip 주소 상에 있으면, 연결이 안되어도 교환은 가능하니 | C | Assumes subnet membership can replace the missing Layer 2 path in the follow-up. |
| [P2-27](BADASS_INTERVIEW_LOG.md#L688) | eth0와 eth1? | C | Includes the underlay interface as a bridge port after Q25–Q26 identified the bridge members. |
| [P2-28](BADASS_INTERVIEW_LOG.md#L700) | bro0에서 빠져 있어서 공유를 하지 않는다는 문제 때문인건가? | B | Correctly identifies the missing membership but leaves the flooding mechanism implicit. |
| [P2-29](BADASS_INTERVIEW_LOG.md#L712) | 크기까지 제한을 해버리는 건가? | B | Recognizes a size limit without explaining added bytes and the effective inner MTU. |
| [P2-30](BADASS_INTERVIEW_LOG.md#L724) | underlay에서 전송해야할 ip 패킷 자체를 줄여버리도록 하는거니까? | B | Gets the headroom direction but suggests the transmitted packet is directly shrunk. |
| [P2-31](BADASS_INTERVIEW_LOG.md#L736) | 1450 정도 되려나? | A | Correctly calculates the requested inner IP limit under the supplied assumptions. |

### P3

| Question | Original answer | Class | Rationale |
| --- | --- | --- | --- |
| [P3-01](BADASS_INTERVIEW_LOG.md#L748) | vxlan10을 통해서 유츄하나? | D | Attributes remote VTEP discovery to the VXLAN interface. |
| [P3-02](BADASS_INTERVIEW_LOG.md#L760) | 다른 주소를 알 수 있음. 원격 VTEP 주소를 BGP EVPN으로 알려주기 때문에 각 leaf 경로 교환이 정상이라면 (BGP EVPN이), 주소를 알 수 있음. | A | Explains why EVPN exchange provides remote VTEP information before hosts start. |
| [P3-03](BADASS_INTERVIEW_LOG.md#L772) | type 2? | A | Correctly names Type 2 for the specific route described in the prompt. |
| [P3-04](BADASS_INTERVIEW_LOG.md#L784) | 전달이 될 것 같음. 경로를 학습할 것 같은데 자세하게는 모르겠다. | D | Assumes an EVPN mapping supplies underlay reachability. |
| [P3-05](BADASS_INTERVIEW_LOG.md#L796) | VTEP까지의 도달 가능성 아닌가? | A | Selects the underlay reachability fact from the available evidence. |
| [P3-06](BADASS_INTERVIEW_LOG.md#L808) | routeur_pzinurov-3을 기준으로 전달하나? | B | Identifies the destination leaf without naming the outer IP lookup key. |
| [P3-07](BADASS_INTERVIEW_LOG.md#L820) | OSPF ? | D | Assigns EVPN route reflection to OSPF. |
| [P3-08](BADASS_INTERVIEW_LOG.md#L832) | 광고할 수 없음. 세션이 내려가 있기 때문에 다른 leaf로의 전파가 되지 않을 것 같음. | A | Correctly ties absent BGP session to absent propagation of a new MAC. |
| [P3-09](BADASS_INTERVIEW_LOG.md#L844) | routeur에서 vtep? | B | Points to the receiving VTEP but omits the EVPN table, command, and route fields. |
| [P3-10](BADASS_INTERVIEW_LOG.md#L856) | Reflector? | D | Offers the reflector rather than the receiving Linux FDB. |
| [P3-11](BADASS_INTERVIEW_LOG.md#L868) | 경로 수신 까지 완료된 것 같음. | A | Correctly identifies the furthest established stage from the given observations. |
| [P3-12](BADASS_INTERVIEW_LOG.md#L880) | 음... 라우터와 스위치 링크려나? | D | Imports the P2 switch link into P3 and omits what to capture. |
| [P3-13](BADASS_INTERVIEW_LOG.md#L892) | 20.1.1.1과 overlay헤더? | C | Gives a partial inner IP and an ambiguous header after the access-underlay distinction was taught. |
| [P3-14](BADASS_INTERVIEW_LOG.md#L904) | 호스트 쪽 헤더? | B | Looks on the correct side but provides no way to match the observed request. |
| [P3-15](BADASS_INTERVIEW_LOG.md#L923) | 음. 우선 답은 라우터와 그 스위치 부분까지인 것 같다. | C | Stops at a router or switch despite the stipulated matching host-link capture. |
| [P3-16](BADASS_INTERVIEW_LOG.md#L935) | 20.1.1.1 ? | D | Gives the source host address instead of the queried destination host address. |
| [P3-17](BADASS_INTERVIEW_LOG.md#L947) | 보낼 것 같음. 일단 같은 서브넷 안에 있으니? | C | Uses subnet membership as a sufficient condition for reply after the host-address check in Q16. |
| [P3-18](BADASS_INTERVIEW_LOG.md#L959) | 직접 받은거를 확인해야 ping이 성공했다고 할 것 같음. | A | Correctly requires the originator to receive the corresponding reply. |
| [P3-19](BADASS_INTERVIEW_LOG.md#L971) | leaf 쪽 링크? | B | Identifies the leaf side but not the concrete underlay link. |
| [P3-20](BADASS_INTERVIEW_LOG.md#L983) | 20.1.1.2이고 라우터 쪽 vtep? | C | Gives the inner source address for the outer destination when the direction reverses. |
| [P3-21](BADASS_INTERVIEW_LOG.md#L995) | 그 다시 보냈던 leaf로 전달할 것 같음. | C | Assumes a previous-hop or sender association determines forwarding instead of the new outer destination. |
| [P3-22](BADASS_INTERVIEW_LOG.md#L1007) | 모르겠음. | D | Cannot name the FDB check or expected remote destination. |
| [P3-23](BADASS_INTERVIEW_LOG.md#L1019) | 커널에 설치된 전달 항목이 잘못되었음 | A | Correctly locates the mismatch in the kernel FDB given the two values. |
| [P3-24](BADASS_INTERVIEW_LOG.md#L1031) | 그 전 단계부터 의심할 것 같음. | B | Correctly moves upstream when both agree but names no discriminating observation. |
| [P3-25](BADASS_INTERVIEW_LOG.md#L1043) | vxlan10기록? | D | Selects the tunnel record instead of comparing local host-facing MAC learning. |
| [P3-26](BADASS_INTERVIEW_LOG.md#L1055) | mac? | B | Recognizes the shared lookup key but does not explain the two different values and meanings. |
| [P3-27](BADASS_INTERVIEW_LOG.md#L1067) | 10.1.1.2나 1.1.1.2 를 사용하나? | B | Includes the correct loopback but leaves the underlay neighbor as an equally plausible endpoint. |
| [P3-28](BADASS_INTERVIEW_LOG.md#L1079) | 1.1.1.2 ? | A | Correctly preserves the outer destination IP through routing. |
| [P3-29](BADASS_INTERVIEW_LOG.md#L1091) | 10.1.1.2 확인? | A | Correctly identifies the next-hop IP for the Ethernet neighbor lookup. |

### INT

| Question | Original answer | Class | Rationale |
| --- | --- | --- | --- |
| [INT-01](BADASS_INTERVIEW_LOG.md#L1103) | vni, vtep 이렇게? | B | Names useful packet fields without linking receipt, installation, and forwarding for one MAC. |
| [INT-02](BADASS_INTERVIEW_LOG.md#L1115) | 매핑 단계 까지만 입증이 되었다? | A | Correctly limits the conclusion to the mapping evidence. |
| [INT-03](BADASS_INTERVIEW_LOG.md#L1127) | vxlan10의 추가 유무? | D | Treats presence of the shared VXLAN interface as the mode discriminator. |
| [INT-04](BADASS_INTERVIEW_LOG.md#L1139) | evpn 루트 타입? | C | Cannot name Type 3 in the host-off follow-up after the earlier discovery discussion. |
| [INT-05](BADASS_INTERVIEW_LOG.md#L1151) | Type 2 ? | B | Names Type 2 but omits the MAC and remote VTEP information explicitly requested. |
| [INT-06](BADASS_INTERVIEW_LOG.md#L1163) | 스위치의 유무가 바뀜. 모든 노드는 RR을 통해서 관리됨. 그대로인 점은 vxlan을 통해서 전달? | B | Identifies topology and VXLAN continuity but overstates the reflector's role and omits the configuration change. |
| [INT-07](BADASS_INTERVIEW_LOG.md#L1175) | BGP 같은 경우는 목적지만 딱 전달을 하는거고 vxlan은 정보까지 다 전달하는 점. | B | Distinguishes information from traffic in broad terms without identifying the actual forwarding key. |
| [INT-08](BADASS_INTERVIEW_LOG.md#L1187) | BGP EVPN이 광고를 할 수 있음. | B | Correctly says an advertisement is possible but omits the initiating MAC-learning event. |
| [INT-09](BADASS_INTERVIEW_LOG.md#L1199) | 아직 실질적인 프레임을 보내지 않았기 때문에 경로가 마스킹되지 않았음. | B | Identifies the missing frame, with masking used for MAC learning and advertisement. |
| [INT-10](BADASS_INTERVIEW_LOG.md#L1211) | 학습이 가능함. 이게 routeur 쪽 인터페이스에 저장이 되었기 때문 | B | Correct result without identifying vxlan10 as the option scope. |
| [INT-11](BADASS_INTERVIEW_LOG.md#L1223) | 그 사실만으로는 다시 학습하지 않을 것 같음. 아직 nolearning이 적용이 되었기 때문에 학습을 위해서는 이 플래그를 바꿔야 함. | B | Correctly predicts no data-driven relearning but omits EVPN reinstallation as the intended recovery. |
| [INT-12](BADASS_INTERVIEW_LOG.md#L1235) | vxlan10 show? | D | Names the device but gives no valid FDB query or field. |
| [INT-13](BADASS_INTERVIEW_LOG.md#L1247) | 10.1.1.1 / 1.1.1.3 ? | C | Gets outer destination IP right but again substitutes an IP for inner destination MAC. |
| [INT-14](BADASS_INTERVIEW_LOG.md#L1259) | 내부 이더넷 목적지 mac | C | Swaps which Ethernet header changes while traversing the spine. |
| [INT-15](BADASS_INTERVIEW_LOG.md#L1271) | 이게 내부 목적지인가? | A | Correctly selects the inner destination MAC after decapsulation. |
| [INT-16](BADASS_INTERVIEW_LOG.md#L1283) | bgp evpn은 경로를 학습해놓고 vxlan은 실제 패킷을 전달 ospf의 경우, 경로를 기록함? | B | Gives the broad role split but leaves OSPF's route target and initial replication unexplained. |
| [INT-17](BADASS_INTERVIEW_LOG.md#L1303) | BGP EVPN에서 정보가 있기 때문에 첫 request를 원격 leaf들로 보낼 수 있음. | B | Identifies EVPN generically and omits Type 3 and broadcast replication. |
| [INT-18](BADASS_INTERVIEW_LOG.md#L1315) | p1은 앞으로 p2, p3에서 사용할 호스트와 라우터를 만들었음. p2에는 이걸 기반으로 vxlan으로 패킷을 다른 네트워크 범위의  두 라우터들 간에 어떻게 전달하는지를 구현을 하였고. 마지막으로 p3에서는 스위치 없이 route reflector 만으로 어떻게 경로를 구성해서 mac을 학습시켜서 다른 host간에 통신이 가능한지를 만듬. 이 증거는 vni, vtep등으로 확인 시킬 것 같음. | B | Gets reuse and VXLAN continuity but misstates the underlay and reflector scope, and gives only capture field names as proof. |

## Evidence limits

The interview used hypothetical observations and repository configurations. It includes no live GNS3 output or packet captures. Official subject and evaluation sheets were unavailable during the interview. The analysis does not infer a deficiency from topics the log did not test. [Interview log](BADASS_INTERVIEW_LOG.md)
