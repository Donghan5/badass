# BADASS — P2/P3 Fault Injection & Troubleshooting Interview

> 목적: 정상 동작을 설명하는 수준에서 벗어나 장애의 영향 범위를 예측하고, CLI 및 패킷 캡처로 가설을 검증하고, 원인을 격리한다.
> 환경 가정: GNS3, Linux Bridge, VXLAN, FRRouting. 인터페이스, AS, IP, VNI, UDP 포트는 이 저장소의 P2/P3 설정과 FRR 10.5.5 이미지에 맞췄다(2장 토폴로지 표 참고). 설정을 바꿨다면 실행 전에 다시 대조한다.

## 1. AI Agent 인터뷰 지침

이 문서를 읽은 에이전트는 엄격한 Senior Network/Infrastructure Engineer 역할을 수행한다. 사용자는 BADASS의 전체 구조를 설명할 수 있지만 장애 상황에서 패킷 경로와 검증 방법을 구체화하는 데 어려움을 겪고 있다.

- 한 번에 한 문제만 제시한다. 답변을 기다린 후 즉시 기술적 피드백을 준다. 점수, 칭찬, 인신공격은 하지 않는다.
- 최초 문제에는 정답, 원인, 명령어, 장애 주입 방법을 노출하지 않는다. 아래 실습의 제목과 해설은 출제자용 정답 자료로 취급한다.
- 사용자가 직접 실습할 때는 요청에 따라 장애 주입 명령을 제공하되, 결과는 예측한 뒤 공개한다.
- `BGP를 확인한다`, `Leaf 2 문제다` 같은 추상적인 답변은 충분하지 않다. 정확히 어느 장비, 인터페이스, 테이블, 명령, 출력 필드인지 질문한다.
- 답변에서 사실 오류, 근거 없는 가정, 빠진 인과관계, 검증되지 않은 결론을 분리한다. 맞는 부분은 사실로 명시하되 평가를 과장하지 않는다.
- 첫 오답에는 해당 오류를 짚고 사용자가 스스로 수정할 수 있는 꼬리 질문을 하나 제시한다. 반복해서 막히거나 사용자가 해설을 요청하면 정상 동작과 장애 동작을 비교하여 설명하고 유사 문제로 재검증한다.
- 한 가지 증상에 여러 원인이 가능하면 단일 원인을 확정하지 않는다. 서로 다른 가설을 구분할 증거를 요구한다.
- 실제 CLI 출력이 없으면 가상 출력이라고 명시한다. 사용자 환경을 검사하거나 명령을 실행했다고 주장하지 않는다. 실제 프로젝트 접근이 가능하면 먼저 읽기 전용으로 토폴로지, 스크립트, FRR 설정을 확인한다.
- 명령어 암기보다 패킷의 생명주기, Control Plane과 Data Plane의 연결, 양방향 경로, Cold/Warm Cache, 수렴 시간을 평가한다.
- 문제 순서는 P2 기본 → P2 복합 → P3 Control Plane → P3 Data Plane → Blind Troubleshooting. 취약한 개념을 다른 증상으로 반복 출제한다. 사용자가 중단할 때까지 질의응답을 지속한다.
- 명시적인 허락 없이 실제 설정 변경, 파일 수정, 서비스 중단, 커밋을 수행하지 않는다. 장애 주입은 복제한 격리 실습 환경에서만 한다.

### 답변 기준

1. 관찰된 증상과 정상이라고 확인된 범위는?
2. 현재 가설은 무엇인가? 왜 그런가?
3. 어느 장비의 어느 인터페이스/테이블을 어떤 명령어로 확인하는가?
4. 정상/비정상 출력은 각각 무엇인가?
5. 결과별 다음 행동과 복구 후 검증 방법은?

시작 프롬프트: **P2부터 시작하라. 첫 문제를 하나만 제시하고 내 답변을 기다려라. 점수 없이 즉각적인 기술적 피드백과 꼬리 질문을 반복하라.**

## 2. 공통 실습 절차

정상 상태 확인 → 결과 예측 → 장애 하나 주입 → 증거 수집 → 가설 수정 → 복구 → 정상 상태 재검증.

- GNS3 프로젝트 복제 및 설정 백업. 운영 환경에서 실행 금지.
- 각 장애 전에 실제 포트 이름, IP, MTU, bridge membership, FDB, FRR 설정 기록.
- 장애를 한 번에 하나만 주입한다. 복구 후 baseline과 비교한다. 재시작 시 동적 상태가 달라질 수 있다.
- ARP 캐시가 비어 있다면 ICMP 이전에 ARP가 발생한다. 요청과 응답을 모두 추적하고 cold/warm cache를 구별한다.
- 아래 명령은 해당 노드 내부에서 필요한 권한으로 실행한다. `<...>`는 실제 값으로 치환한다. VPCS라면 Linux 명령 대신 해당 콘솔 명령을 사용한다.

```mermaid
flowchart TD
 H1[Host 1] -->|1 Access: Ethernet / ARP / ICMP| L1[Leaf 1: Bridge + VXLAN encapsulation]
 L1 -->|2 Outer IP / UDP / VXLAN| S[Spine: Underlay forwarding]
 S -->|3 Outer IP / UDP / VXLAN| L2[Leaf 2: Decapsulation + Bridge]
 L2 -->|4 Access: Inner Ethernet frame| H2[Host 2]
```

P2에는 Spine이 없다. 위 그림의 Spine 자리에는 L2 스위치 `Switch_pzinurov`가 있다.

### 실제 토폴로지

| 파트 | 역할 | 노드 | Underlay | Access | 연결된 Host |
|---|---|---|---|---|---|
| P2 | Leaf 1 | `routeur_pzinurov-1` | `eth0` (10.1.1.1) | `eth1` | `host_pzinurov-1` `eth1` (30.1.1.1) |
| P2 | Leaf 2 | `routeur_pzinurov-2` | `eth0` (10.1.1.2) | `eth1` | `host_pzinurov-2` `eth1` (30.1.1.2) |
| P3 | Spine / RR | `routeur_pzinurov-1` | `eth0`, `eth1`, `eth2` (lo 1.1.1.1) | — | — |
| P3 | Leaf 1 | `routeur_pzinurov-2` | `eth0` (lo 1.1.1.2) | `eth1` | `host_pzinurov-1` `eth1` (20.1.1.1) |
| P3 | Leaf 2 | `routeur_pzinurov-3` | `eth1` (lo 1.1.1.3) | `eth0` | `host_pzinurov-2` `eth0` (20.1.1.2) |
| P3 | Leaf 3 | `routeur_pzinurov-4` | `eth2` (lo 1.1.1.4) | `eth0` | `host_pzinurov-3` `eth0` (20.1.1.3) |

P3 값: `<LOCAL_AS>` = 1 (iBGP), `<SPINE_IP>` = 1.1.1.1, `<REMOTE_VTEP_IP>` = 상대 Leaf의 loopback. VNI 10, UDP 4789.

**주의: P3의 Leaf 2, 3은 access가 `eth0`이다. Leaf 2의 `eth1`은 underlay다.**

Leaf 내부 관찰 지점: underlay 포트 → `vxlan10` → `br0`의 forwarding → access 포트.
브리지 인터페이스 자체의 캡처는 모든 transit frame을 반드시 보여주는 것은 아니다. VXLAN 및 access 포트 캡처와 bridge 설정을 함께 확인한다.

### 노드별 도구 제한

- Host(Alpine)는 BusyBox만 있다. `ip -br`, `ip neigh replace`, `ping -M do`, `bridge`, `tcpdump`를 쓸 수 없다. `ip addr`, `ip link`, `ip neigh show`, `arp`를 사용하고, 캡처는 Leaf의 access 포트나 GNS3 링크에서 한다.
- Router(FRR 이미지)에는 `iptables`가 없다(P3-12에 필요).
- 추가 도구는 `P1/host/Dockerfile`에 `RUN apk add --no-cache iputils-ping`, `P1/router/Dockerfile`의 `apk add`에 `iptables`를 넣고 이미지를 다시 빌드한다. 노드에 인터넷이 된다면 노드 안에서 `apk add`해도 된다.

### Baseline 명령어 (Router)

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

P3 FRR (`vtysh` 내부):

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

FRR 버전별 문법 차이는 `?`로 확인한다.

Router 캡처 (`<...>`는 위 토폴로지 표에서 확인. P2는 underlay `eth0`, access `eth1`):

```bash
tcpdump -eni <UNDERLAY_IF> udp port 4789
tcpdump -eni vxlan10
tcpdump -eni <ACCESS_IF>
```

| Wireshark 필터 | 관찰 대상 |
|---|---|
| `arp` | ARP Request/Reply |
| `icmp` | Echo Request/Reply |
| `vxlan` | 캡슐화 |
| `vxlan.vni == 10` | VNI |
| `udp.port == 4789` | VXLAN UDP (실제 포트 확인) |
| `bgp` / `tcp.port == 179` | BGP |
| `ospf` | OSPF 사용 시 |
| `ip.addr == 10.1.1.1` | 특정 IP |
| `eth.addr == aa:bb:cc:dd:ee:ff` | 특정 MAC |

## 3. P2 — Static VXLAN

정적 unicast 또는 multicast VXLAN 환경. 두 Leaf는 같은 underlay 서브넷(10.1.1.0/24)에서 L2 스위치로 연결된다. 스위치는 outer Ethernet 목적지 MAC으로 전달하며 VNI를 보지 않는다.

### P2-01 — Access Interface Down
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev eth1 down`
- 확인: `ip -br link`, `bridge link show`, `tcpdump -eni vxlan10`, access 링크 캡처.
- 질문: ARP Request는 어디까지 도달하는가? Host 2가 Reply를 생성할 수 있는가?
- 해설: Underlay/VXLAN 수신은 정상일 수 있지만 access 포트가 down이라 Host 2에 전달되지 않는다.
- 복구: `ip link set dev eth1 up`

### P2-02 — Access Port Bridge Membership 누락
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev eth1 nomaster`
- 확인: `ip -br link`, `bridge link show`, `ip link show master br0`, `bridge fdb show`.
- 질문: eth1이 UP인데 왜 실패하는가? P2-01 및 VNI 불일치와 어떻게 구분하는가?
- 해설: 역캡슐화는 가능하나 eth1이 bridge port가 아니어서 전달되지 않는다. Membership과 link state를 구분한다.
- 복구: `ip link set dev eth1 master br0`; `ip link set dev eth1 up`; 원래 VLAN/port 속성도 복원.

### P2-03 — VXLAN Interface Down
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev vxlan10 down`
- 확인: `ip -d link show vxlan10`, `bridge link show`, `tcpdump -eni eth0 udp port 4789`.
- 질문: underlay ping과 eth0 캡처는 정상일 수 있는가?
- 해설: Underlay와 overlay 상태는 별개. 외부 UDP는 도달할 수 있으나 VXLAN 인터페이스가 비활성화되어 정상 overlay 전달이 실패한다.
- 복구: `ip link set dev vxlan10 up`

### P2-04 — VXLAN Bridge Membership 누락
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev vxlan10 nomaster`
- 확인: `ip -d link show vxlan10`, `bridge link show`, `tcpdump -eni vxlan10`, `tcpdump -eni eth1`.
- 질문: Decapsulation 성공이 Host 전달을 보장하는가?
- 해설: 내부 Ethernet frame이 VXLAN에서 복원되어도 bridge forwarding 경로가 없다. P2-02와 빠진 포트가 다르다.
- 복구: `ip link set dev vxlan10 master br0`; `ip link set dev vxlan10 up`; 원래 포트 속성 복원.

### P2-05 — VNI 불일치
- [ ] 실습 완료
- 주입: Leaf 2의 VXLAN 생성 스크립트에서 `id 10` → `id 20`. 기존 고정 VNI 인터페이스는 일반적으로 삭제 후 재생성 필요. 나머지 설정은 유지.
- 확인: `ip -d link show type vxlan`, `tcpdump -eni eth0 udp port 4789`, `tcpdump -eni vxlan10`; Wireshark `vxlan.vni == 10`.
- 질문: 중간 스위치는 VNI 불일치를 아는가? 어느 링크까지 보이는가?
- 해설: 정적 터널에서 송신 leaf가 계속 VNI 10으로 보내고 underlay 전달이 정상이라는 조건이면 ①②③에서 패킷이 보이고 ④에서는 보이지 않는다. Leaf 2에서 일치하는 VNI가 없어 정상 역캡슐화가 실패한다.
- 복구: 원래 VNI로 스크립트 복원 및 재구성.

### P2-06 — Remote VTEP IP / Multicast Group 오류
- [ ] 실습 완료
- 주입: 정적 unicast라면 송신 Leaf의 `remote`를 잘못된 IP로 변경. Multicast 방식이라면 수신 Leaf의 group을 다른 주소로 변경. 기존 설정 방식에 맞게 재생성.
- 확인: `ip -d link show type vxlan`, `ip route`, `bridge fdb show dev vxlan10`, outer destination IP. Multicast라면 `ip maddr show`와 multicast forwarding 상태도 확인.
- 질문: 잘못된 목적지에 경로가 있는 경우와 없는 경우는 어떻게 다른가?
- 해설: 잘못된 목적지로 전송되거나 송신 자체가 실패한다. Multicast group 불일치는 수신/복제 경로에 영향을 주며 실제 관찰 위치는 multicast 설정에 의존한다.
- 복구: 기존 remote/group 및 FDB 설정 복원.

### P2-07 — Underlay 장애
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev eth0 down`.
- 확인: `ip route`, `ip -br link`; 송신 Leaf에서 `ping -c 3 <REMOTE_VTEP_IP>`, `ip route get <REMOTE_VTEP_IP>`; Leaf 1의 `ip neigh show`도 확인.
- 질문: Leaf 1에 connected route가 남아 있는데 왜 실패하는가? 대체 경로가 있는 구조라면 결과가 어떻게 달라지는가?
- 해설: Overlay 설정이 정상이어도 underlay 전달 경로가 없으면 통신 실패. Leaf 1의 `eth0`은 UP이라 10.1.1.0/24 route가 남지만 상대 VTEP에는 도달하지 못한다. P2에는 대체 경로가 없다.
- 복구: `ip link set dev eth0 up`; VTEP ping 확인.

### P2-08 — UDP Destination Port 불일치
- [ ] 실습 완료
- 주입: Leaf 2 생성 설정 `dstport 4789` → `dstport 4790` 후 재구성.
- 확인: `ip -d link show type vxlan`, `tcpdump -eni eth0 udp port 4789`, `tcpdump -eni eth0 udp port 4790`.
- 질문: VNI가 맞는데 역캡슐화가 실패할 수 있는가? VNI 오류와 어떻게 구분하는가?
- 해설: 수신 UDP 포트와 outer UDP destination이 맞지 않는다. VNI와 UDP 포트는 독립 검증 항목이다.
- 복구: 기존 UDP 포트로 복원.

### P2-09 — FDB / Flooding 장애
- [ ] 실습 완료
- 주입 (송신 Leaf): `bridge link set dev vxlan10 flood off`; `bridge link set dev vxlan10 bcast_flood off`. 먼저 각각 단독 실험 후 조합한다.
- 확인: `bridge fdb show`, `bridge fdb show dev vxlan10`, `bridge -d link show`, ARP/unknown unicast 캡처.
- 질문: Cold Cache와 Warm Cache 결과가 같은가?
- 해설: Known unicast는 유지될 수 있으나 broadcast ARP 또는 unknown unicast flooding이 필요한 경우 실패할 수 있다. Multicast flooding은 별도 속성이다.
- 복구: `bridge link set dev vxlan10 flood on`; `bridge link set dev vxlan10 bcast_flood on` (원래 값으로 복원).

### P2-10 — MTU 불일치
- [ ] 실습 완료
- 주입 (Leaf 1): `ip link set dev eth0 mtu 1300`.
- Host 1 (`iputils-ping` 필요. BusyBox `ping`은 `-M` 미지원): `ping -c 3 -M do -s 100 <HOST2_IP>`, `ping -c 3 -M do -s 1200 <HOST2_IP>`, `ping -c 3 -M do -s 1400 <HOST2_IP>`.
- 질문: 왜 작은 패킷만 성공할 수 있는가? Inner DF와 outer DF가 같은가?
- 해설: IPv4 VXLAN은 일반적으로 inner IP MTU 기준 약 50B 추가 공간(outer IPv4 20 + UDP 8 + VXLAN 8 + inner Ethernet 14)이 필요하다. underlay MTU 1300이면 inner IP 한계는 1250이다. `-s 1200`(1228B)은 성공하고 `-s 1400`(1428B)은 `Frag needed and DF set (mtu = 1250)`로 실패한다. VLAN, IPv6, fragmentation, outer DF, PMTUD에 따라 결과가 다르므로 실제 캡처로 검증한다.
- 복구 (Leaf 1): `ip link set dev eth0 mtu 1500`. Host에 PMTU 캐시가 남을 수 있다.

### P2-11 — Host IP / Subnet 오류
- [ ] 실습 완료
- 주입: Host 2 IP를 통신 대상과 다르게 변경하거나 Host 1이 목적지를 off-link로 판단하도록 subnet 변경.
- 확인 (Host): `ip addr`, `ip route`, `ip neigh show`; ARP 캡처는 Leaf의 `eth1`에서 한다.
- 질문: Host가 목적지 MAC을 직접 찾는가, gateway MAC을 찾는가?
- 해설: Host routing 판단의 오류는 정상 L2 overlay로 해결되지 않는다.
- 복구: 기존 IP/subnet/gateway 복원.

### P2-12 — ARP Cache 오류
- [ ] 실습 완료
- 주입 (Host 1): `arp -s <HOST2_IP> 02:00:00:00:00:99`.
- 확인: Host 1에서 `ip neigh show`(`PERMANENT`), Leaf 1에서 `tcpdump -eni eth1`, 목적지 MAC.
- 질문: ARP Request가 생성되는가? 정상 overlay에서 잘못된 목적지 MAC은 어떻게 처리되는가?
- 해설: permanent neighbor 때문에 ARP 재해결 없이 잘못된 MAC으로 송신할 수 있다. Flooding이 되더라도 정상 목적지 Host가 자신의 frame으로 처리하지 않는다.
- 복구: `arp -d <HOST2_IP>` (원래 정적 항목이 있었다면 복원).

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

| Route Type | 역할 |
|---|---|
| 1 | Ethernet Auto-Discovery (multihoming) |
| 2 | MAC/IP Advertisement (MAC 및 선택적 IP) |
| 3 | IMET (BUM replication 참여 VTEP 정보) |
| 4 | Ethernet Segment (multihoming) |
| 5 | IP Prefix (L3 EVPN) |

일반적인 L2 BADASS에서는 Type 2/3 우선. Established는 EVPN route exchange/import/kernel installation 및 실제 데이터 전달 성공을 보장하지 않는다.

### P3-01 — BGP Neighbor Shutdown
- [ ] 실습 완료
- 주입 (Leaf 2, vtysh): `configure terminal` → `router bgp <LOCAL_AS>` → `neighbor <SPINE_IP> shutdown` → `end`.
- 확인: `show bgp summary`, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, Linux `bridge fdb show`.
- 질문: 기존 통신이 즉시 끊어지는가? Underlay ping은 가능한가?
- 해설: 독립 underlay는 유지 가능. EVPN route 및 FDB 제거 여부와 시간은 graceful restart, 대체 경로, 정적 FDB 및 수렴 상태에 의존한다.
- 복구: 동일 BGP 설정 모드에서 `no neighbor <SPINE_IP> shutdown`.

### P3-02 — Remote AS 불일치
- [ ] 실습 완료
- 주입: BGP router 설정에서 `neighbor <SPINE_IP> remote-as <WRONG_AS>` (기존 neighbor/peer-group 구성에 따라 변경 방법 확인).
- 확인: `show bgp summary`, `show bgp neighbors <SPINE_IP>`, Wireshark `bgp || tcp.port == 179`.
- 질문: TCP 연결 성공이 BGP Established를 보장하는가?
- 해설: BGP OPEN의 AS 검증에서 실패할 수 있다. OPEN/NOTIFICATION 및 양쪽 설정 확인.
- 복구: 기존 remote AS와 neighbor 속성 복원.

### P3-03 — EVPN Address Family 비활성화
- [ ] 실습 완료
- 주입 (Leaf 2, vtysh):
  ```text
  configure terminal
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    no neighbor <SPINE_IP> activate
   exit-address-family
  end
  ```
- 확인: `show bgp summary`, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show running-config`.
- 질문: IPv4 unicast 세션은 정상인데 EVPN만 실패하는가?
- 해설: EVPN AF 비활성화로 해당 NLRI 교환이 중단된다. 다른 공통 AF가 없다면 세션 자체에도 영향 가능.
- 복구: 해당 AF에서 `neighbor <SPINE_IP> activate`.

### P3-04 — Underlay VTEP Reachability 장애
- [ ] 실습 완료
- 주입: BGP peer 주소와 VTEP 주소가 다른 구성에서 송신 Leaf에 `ip route add blackhole <REMOTE_VTEP_IP>/32`. 기존 /32가 있다면 충돌할 수 있으므로 백업 후 환경에 맞게 격리한다.
- 확인: `ip route get <REMOTE_VTEP_IP>`, source를 지정한 VTEP ping, `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show ip route`.
- 질문: EVPN RIB에 경로가 있어도 전송에 실패할 수 있는가?
- 해설: 실제 underlay 전달과 route 존재는 별개. BGP next-hop resolution도 실패하면 route 유효성 및 FDB 설치에 영향을 줄 수 있다.
- 복구: 추가한 경로만 `ip route del blackhole <REMOTE_VTEP_IP>/32`로 제거.

### P3-05 — advertise-all-vni 제거
- [ ] 실습 완료
- 주입: `router bgp <LOCAL_AS>` → `address-family l2vpn evpn` → `no advertise-all-vni`.
- 확인: `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show evpn vni`, Type 2/3 전후 비교.
- 질문: Linux VXLAN 인터페이스 존재만으로 EVPN 광고가 이루어지는가?
- 해설: 일반적인 FRR 설정에서는 VNI 광고 설정이 필요하다. 제거 시 로컬 VNI 광고 및 연동 상태가 달라질 수 있다.
- 복구: 해당 AF에서 `advertise-all-vni`.

### P3-06 — Route Target 불일치
- [ ] 실습 완료
- 주입: Leaf 2에서 해당 VNI의 import RT를 원격 export RT와 불일치하게 변경. 기존 import RT 및 자동 RT 동작 확인. 예시:
  ```text
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    vni 10
     route-target import 65000:999
  ```
  예시 RT가 추가만 되어 기존 일치 RT가 남으면 장애가 발생하지 않을 수 있다.
- 확인: `show bgp l2vpn evpn route`, `show bgp vni 10` (버전별 문법 확인), `show evpn mac vni 10`, `bridge fdb show dev vxlan10`.
- 질문: Global EVPN RIB에는 있지만 per-VNI RIB에는 없는 경로가 가능한가?
- 해설: RT import 정책이 불일치하면 해당 MAC-VRF에서 경로를 사용할 수 없다. Global RIB → per-VNI RIB → kernel FDB 순으로 비교.
- 복구: 원래 import RT 및 자동 RT 설정 복원.

### P3-07 — Type 2 Route Withdrawal
- [ ] 실습 완료
- 주입 (Leaf 2 = `routeur_pzinurov-3`): `ip link set dev eth0 nomaster`. 이 노드의 `eth1`은 underlay이므로 건드리지 않는다.
- 확인 (양쪽 Leaf): `show bgp l2vpn evpn route type 2`, `show evpn mac vni 10`, `bridge fdb show`.
- 질문: Local MAC이 제거되면 remote FDB는 어떻게 변하는가? Type 3도 제거되는가?
- 해설: MAC 삭제 시 Type 2가 withdraw될 수 있다. VNI가 활성 상태라면 Type 3는 유지 가능. MAC aging과 이벤트 전파 시점도 관찰한다.
- 복구: `ip link set dev eth0 master br0`; `ip link set dev eth0 up`; 원래 속성 복원 후 Host 2 트래픽 발생.

### P3-08 — Type 3 Route Withdrawal
- [ ] 실습 완료
- 주입 (Leaf 2): `ip link set dev vxlan10 down`.
- 확인: `show evpn vni`, `show bgp l2vpn evpn route type 3`, 송신 Leaf의 `bridge fdb show dev vxlan10`.
- 질문: Ingress replication 대상이 제거되면 새로운 ARP Request는 어디로 향하는가?
- 해설: Type 3/관련 flooding 정보가 제거되면 EVPN 기반 BUM replication 대상에서 제외될 수 있다. 이 장애는 Type 3만 선택적으로 삭제하는 것이 아니라 VNI 전체에 영향을 줄 수 있다.
- 복구: `ip link set dev vxlan10 up`; route/FDB 수렴 확인.

### P3-09 — VNI 불일치
- [ ] 실습 완료
- 주입: Leaf 2의 VNI 10 → 20으로 재구성. 다른 설정은 최대한 유지한다.
- 확인: `show evpn vni`, `show bgp l2vpn evpn route type 2`, `show bgp l2vpn evpn route type 3`, per-VNI RIB, `ip -d link show type vxlan`, `bridge fdb show`.
- 질문: P2의 VNI 오류와 P3의 VNI 오류는 동일한 캡처 결과를 보이는가?
- 해설: P3에서는 RT/VNI 및 remote VTEP/FDB 설치 단계부터 실패할 수 있어 송신 VXLAN 패킷 자체가 없을 수도 있다. 자동 RT 또는 명시적 RT, 정적 flooding 설정에 따라 실제 결과 확인.
- 복구: 원래 VNI 및 EVPN 관련 설정 복원.

### P3-10 — Route Reflection 장애 (iBGP RR 구성만)
- [ ] 실습 완료
- 주입 (Spine):
  ```text
  configure terminal
  router bgp <LOCAL_AS>
   address-family l2vpn evpn
    no neighbor LEAVES route-reflector-client
   exit-address-family
  end
  ```
- 확인: Spine/Leaf의 `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`; 광고/수신 경로 및 정책 비교.
- 질문: 모든 세션이 Established인데 Leaf 간 경로 교환이 실패하는 이유는?
- 해설: 일반적인 iBGP split-horizon 규칙 때문에 RR 없는 구조에서는 iBGP에서 배운 경로가 다른 iBGP peer로 재광고되지 않을 수 있다.
- 이 Spine은 `bgp listen range`와 peer-group `LEAVES`를 쓴다. Leaf IP를 개별 지정하면 FRR이 명령을 거부하므로 peer-group에 적용한다.
- 복구: 해당 AF에서 `neighbor LEAVES route-reflector-client`.
- eBGP라면 RR 장애 대신 EVPN outbound policy 또는 AS_PATH 거부를 실험한다. 실제 구성에 없는 RR을 억지로 도입하지 않는다.

### P3-11 — Kernel FDB 불일치
- [ ] 실습 완료
- 주입: baseline의 정확한 FDB entry를 기록한 후 송신 Leaf에서 `bridge fdb del <REMOTE_MAC> dev vxlan10 dst <REMOTE_VTEP_IP> self`를 시도한다. Entry 유형에 따라 명령이 다르며 bridge master entry와 VXLAN self entry는 구분한다.
- 확인: `show bgp l2vpn evpn route type 2`, `show evpn mac vni 10`, `bridge fdb show dev vxlan10`, 패킷 캡처.
- 질문: BGP RIB에는 경로가 있지만 FDB에는 없다면? FRR이 다시 설치하면?
- 해설: Linux는 BGP RIB 자체로 Ethernet frame을 전달하지 않는다. FDB 누락 시 flooding 또는 통신 실패가 발생할 수 있고 FRR 재설치로 일시적 장애가 될 수 있다.
- 복구: 원래 상태를 FRR로 재동기화하고 baseline 비교. 불확실하면 백업 노드 재구성.

### P3-12 — Control Plane 정상 / Data Plane 장애
- [ ] 실습 완료
- 주입 (격리된 Leaf 2): `iptables -I INPUT 1 -p udp --dport 4789 -j DROP` (FRR 이미지에는 `iptables`가 없으므로 먼저 설치. 2장의 노드별 도구 제한 참고).
- 확인: `show bgp l2vpn evpn summary`, `show bgp l2vpn evpn route`, `show evpn mac vni 10`, `bridge fdb show`, `iptables -L INPUT -n -v`, underlay/VXLAN interface 캡처.
- 질문: BGP, EVPN RIB, FDB, VTEP ping 모두 정상인데 VXLAN만 실패할 수 있는가?
- 해설: BGP TCP 179와 VXLAN UDP는 별개. outer UDP는 캡처되지만 INPUT에서 drop되면 역캡슐화에 이르지 못한다. Firewall counter와 캡처를 함께 비교한다.
- 복구: `iptables -D INPUT -p udp --dport 4789 -j DROP`.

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

| 장애 | Underlay | BGP | EVPN 정보 | Host 통신 |
|---|---|---|---|---|
| Access down | 정상 가능 | 정상 가능 | MAC 변화 가능 | 실패 |
| Bridge 포트 누락 | 정상 가능 | 정상 가능 | MAC 변화 가능 | 실패 |
| VNI 불일치 | 정상 가능 | 정상 가능 | Import 불일치 가능 | 실패 가능 |
| Underlay 단절 | 실패 (대체 경로 없을 때) | 영향 가능 | 영향 가능 | 실패 가능 |
| Remote AS 오류 | 정상 가능 | 실패 | 교환 실패 | 실패 가능 |
| EVPN AF 비활성화 | 정상 가능 | 정상 가능 | 교환 실패 | 실패 가능 |
| RT 불일치 | 정상 가능 | 정상 가능 | Import 실패 | 실패 가능 |
| UDP 차단 | 정상 가능 | 정상 가능 | 정상 가능 | 실패 |
| MTU 불일치 | 작은 패킷 정상 가능 | 정상 가능 | 정상 가능 | 크기에 따라 실패 |
| ARP cache 오류 | 정상 가능 | 정상 가능 | 정상 가능 | 실패 가능 |

이 표는 독립된 장애, 대체 경로 없음 등 기본 조건을 가정한다. 실제 결과는 cache, convergence, 구성에 따라 달라진다.

## 6. Blind Troubleshooting — 출제자용

에이전트는 문제만 먼저 공개하고 해설은 답변 후에 사용한다. 여러 원인이 가능한 경우 하나로 단정하지 않는다.

1. VTEP ping 성공, BGP 정상. Leaf 2 underlay에 VXLAN이 보이나 VXLAN interface에서 내부 frame이 보이지 않는다.
   - 해설: VNI/UDP port mismatch, VXLAN down, firewall 등의 가설. 구성/카운터 확인 필요.
2. Leaf 2 VXLAN interface에 ARP Request가 보이나 Host 2 access에는 없다.
   - 해설: bridge membership, access 포트 link state(P2 `eth1`, P3 `eth0`), VLAN filtering, bridge forwarding 확인.
3. BGP Established. Spine에는 Type 2 route가 있지만 Leaf 1 Global RIB에는 없다.
   - 해설: advertisement, RR, outbound/inbound policy, eBGP AS_PATH 등 확인.
4. Global EVPN RIB에 Host 2 MAC route가 있지만 per-VNI RIB에 없다.
   - 해설: RT import 및 VNI/route validity 확인.
5. EVPN MAC 정보 정상, kernel FDB에 해당 MAC이 없다.
   - 해설: Zebra/kernel 설치 및 동기화 상태, FDB 종류 확인.
6. 작은 ping은 성공하나 큰 ping은 실패한다.
   - 해설: MTU/encapsulation overhead, fragmentation, PMTUD 확인.
7. ARP Request만 반복되고 ICMP Echo Request가 없다.
   - 해설: ARP resolution 실패 가능. Request/Reply 양방향 추적.
8. BGP, FDB, VTEP ping 정상. VXLAN UDP DROP counter가 테스트마다 증가한다.
   - 해설: Data Plane filtering 강력한 증거. 해당 packet과 counter의 연관 확인.

## 7. 학교 가기 전 2시간 실습 (시간은 제안)

| 시간 | 내용 |
|---|---|
| 15분 | 정상 ARP/ICMP 경로 추적 |
| 40분 | P2-02, 04, 05, 07, 08 중 가능한 만큼 |
| 40분 | P3-01, 03, 05, 06, 09, 12 중 가능한 만큼 |
| 25분 | Blind 문제, 틀린 예측 재검증 및 구두 설명 |

24개를 모두 끝내는 것보다 직접 증거를 확보하고 설명할 수 있는 것이 중요하다.

## 8. 공식 레퍼런스

- [FRRouting EVPN](https://docs.frrouting.org/en/latest/evpn.html)
- [FRRouting BGP](https://docs.frrouting.org/en/latest/bgp.html)
- [ip-link(8)](https://man7.org/linux/man-pages/man8/ip-link.8.html)
- [bridge(8)](https://man7.org/linux/man-pages/man8/bridge.8.html)
- [RFC 7348 — VXLAN](https://datatracker.ietf.org/doc/html/rfc7348)
- [RFC 7432 — BGP EVPN](https://datatracker.ietf.org/doc/html/rfc7432)
- [RFC 8365 — EVPN Network Virtualization Overlay](https://datatracker.ietf.org/doc/html/rfc8365)

이 문서는 앞서 제공한 가이드를 기반으로 재구성했고 이 저장소의 P2/P3 설정에 맞춰 수정했다. P2-07과 P2-10은 네트워크 네임스페이스로 재현했고, P2-12, P3-10의 명령어는 컨테이너에서 실행했다. 전체 시나리오를 GNS3에서 실행 검증하지는 않았다. 에이전트는 실제 프로젝트 설정과 설치된 버전의 공식 문서를 우선한다.
