# BADASS — 평가 대비 복습 노트

## 1. 전체 설명 흐름

- Part 1: Host, Router, FRRouting을 이용한 네트워크 실험 환경 구축.
- Part 2: VXLAN으로 L3 Underlay 위에 논리적인 L2 Overlay 구성. Static Unicast와 Multicast 방식 비교.
- Part 3: BGP EVPN으로 원격 MAC/IP 및 VTEP 도달 정보를 교환하여 Overlay의 확장성과 관리 효율 개선.

핵심은 기술의 나열이 아니라 **문제 → 해결책 → 실제 동작 → 한계 → 다음 기술**의 연결이다.

## 2. Part 1 — Host와 Router

- Host: 실제 트래픽을 생성하고 수신하는 Endpoint.
- Router: 패킷 전달 및 VTEP 역할을 수행하는 네트워크 장비.
- FRRouting: BGP 등의 라우팅 프로토콜을 구현하는 소프트웨어.

## 3. Part 2 — VXLAN

VXLAN은 원본 Ethernet Frame을 UDP/IP로 캡슐화하여 L3 네트워크 위에서 L2 통신을 가능하게 한다.

| 개념 | 역할 |
|---|---|
| Underlay | VTEP 사이의 실제 IP 전달 네트워크 |
| Overlay | 논리적인 L2 네트워크 |
| VTEP | 캡슐화 및 역캡슐화 수행 |
| VNI | 논리적 VXLAN 네트워크 식별자 |
| FDB | 목적지 MAC에 대한 전달 정보 관리 |
| BUM | Broadcast, Unknown Unicast, Multicast |

### Static Unicast vs Multicast

| 항목 | Static Unicast | Multicast |
|---|---|---|
| Linux 설정 | `remote <VTEP_IP>` | `group <MULTICAST_IP>` |
| BUM 전달 시 Outer Destination IP | 지정된 원격 VTEP IP | Multicast Group IP |
| 원격 VTEP 지정 | 수동 | 그룹 참여 및 데이터 기반 학습 |
| 한계 | VTEP 증가 시 설정 부담 | Underlay Multicast 및 Flooding 의존 |

Multicast VXLAN이라고 모든 패킷이 Multicast인 것은 아니다. MAC/VTEP 관계를 학습하면 Known Unicast는 원격 VTEP로 직접 전달될 수 있다. 따라서 Unicast 패킷 하나만으로 Static 설정이라고 확정할 수 없다.

## 4. Data Plane과 Control Plane

- **Data Plane:** 전달 테이블을 참조하여 실제 프레임과 패킷을 처리하고 전달하는 영역. VXLAN 캡슐화/역캡슐화도 포함된다.
- **Control Plane:** 전달에 필요한 도달 정보와 경로를 학습·교환·선택하고 전달 테이블 구성에 필요한 정보를 제공하는 영역.

Part 2에서도 Data Plane 기반 MAC Learning이 존재한다. Part 3는 BGP EVPN이라는 명시적인 분산 Control Plane을 도입하는 단계다.

## 5. Part 3 — BGP EVPN

Part 2의 수동 VTEP 설정 및 Flood-and-Learn 방식은 규모가 커질수록 관리 부담이 증가한다. BGP EVPN은 원격 MAC/IP 및 VTEP 정보를 제어 평면에서 교환한다.

```text
BGP EVPN  → Control Plane: 전달 정보 교환
VXLAN     → Data Plane: 실제 사용자 데이터 전달
```

BGP가 사용자 데이터를 직접 운반하는 것은 아니다. EVPN을 사용해도 BUM 트래픽이 완전히 사라지는 것은 아니다.

## 6. GNS3 / Wireshark 시연

### 실행 환경 구분

`make up`은 환경을 올리는 단계이며, 실제 트래픽 발생과는 별개다.

- `vagrant@badass:~$`: Vagrant VM의 Shell. Router 컨테이너의 VXLAN 인터페이스가 보이지 않을 수 있다.
- GNS3 Router 우클릭 → Console: Router 내부 Shell에서 아래 명령 실행.
- FRRouting `vtysh` 내부에서는 `show` 계열 명령을 사용한다.

```bash
ip addr
ip -d link show type vxlan
bridge fdb show
ip neigh show
```

### 캡처 위치

```text
Host 1 -- Router 1 -- Switch -- Router 2 -- Host 2
         (eth1)    (eth0)    (eth0)    (eth1)
                    ^          ^
                 Underlay 캡처 위치
```

Router와 Switch 사이 링크 우클릭 → Start capture. GNS3가 Wireshark를 실행한다. Host–Router 링크는 원본 프레임 비교용으로 사용한다.

### 트래픽 발생 및 필터

Host 2에서 `ip addr`로 주소 확인 후 Host 1에서 실행:

```bash
ping -c 3 <HOST2_IP>
```

필요하면 Host의 ARP 캐시를 초기화하고 다시 ping한다 (`ip neigh flush all`, 권한 필요).

Wireshark Display Filter:

```text
vxlan
vxlan && arp
vxlan && icmp
udp.port == 4789
```

필터 적용 후 Enter. 패킷이 없으면 필터를 제거하고 캡처 위치, ping 성공 여부, 실제 UDP 포트를 확인한다. 설정에 따라 8472 등 다른 포트일 수도 있다. 필요하면 Decode As로 VXLAN을 지정한다.

## 7. 오늘 직접 확인한 패킷

```text
14  147.459291  fe80::42:53ff:fe08:9401  ff02::2  ICMPv6  120
Router Solicitation from 02:42:53:08:94:01
```

- Source: IPv6 Link-local 주소.
- Destination: IPv6 All-Routers Multicast 주소.
- Router Solicitation: 호스트가 라우터를 찾기 위한 제어 메시지.
- Protocol 열이 ICMPv6여도 내부에 VXLAN 헤더가 존재할 수 있다.
- 사용자가 Packet Details에서 아래 캡슐화 구조를 확인함.

```text
Outer Ethernet
Outer IP
UDP
VXLAN (VNI)
Inner Ethernet
Inner IPv6
ICMPv6
```

VXLAN 헤더와 Inner Ethernet Frame의 존재가 캡슐화의 직접적인 증거다. `ff02::2`는 내부 IPv6 목적지이며, VXLAN Underlay의 Multicast Group과 구분해야 한다.

## 8. 다음 시연 체크리스트

- [x] GNS3 실행 및 Wireshark 연동 확인
- [x] Router–Switch Underlay 링크 캡처
- [x] VXLAN 캡슐화 헤더 구조 확인 (사용자 확인)
- [ ] Outer Source IP, Outer Destination IP, VNI 확인
- [ ] Static / Multicast 설정의 `remote` / `group` 비교
- [ ] ARP Request의 Outer Destination IP 비교
- [ ] ARP Reply 이후 FDB 및 Known Unicast ICMP 확인
- [ ] Host–Router 링크와 Underlay 링크의 캡슐화 전후 비교

## 9. 평가 핵심 질문

1. 왜 Host와 Router를 별도로 구성하는가?
2. VXLAN은 어떤 문제를 해결하는가?
3. VTEP와 VNI는 각각 무엇인가?
4. Static Unicast와 Multicast를 패킷에서 어떻게 구분하는가?
5. Data Plane과 Control Plane의 차이는 무엇인가?
6. 왜 Part 3에서 BGP EVPN을 도입하는가?

---
작성 범위: 이번 대화의 BADASS 관련 설명과 시연 내용만 정리했다. 실제 과제 명세 및 저장소 설정 파일은 재검증하지 않았으므로 IP, 포트, 설정 방식은 실제 환경에서 확인해야 한다. Part 3 시연은 아직 확인되지 않았다.
