# [최종 과제 리포트] UniSlot 교내 행사 예약 서비스 인프라 설계 및 구축

- **학과 / 학번 / 이름:** 컴퓨터공학과 / 32251332 / 김효중
- **과목:** 인프라 설계 및 구축 

---

## 1. 기획 및 요구사항 

### 1.1 문제 정의 및 타깃 사용자
- **서비스명:** UniSlot (교내 특강·축제·동아리 행사 선착순 예약 서비스)
- **타깃 사용자:** 대학교 재학생 및 교직원 (잠재 사용자 5,000명)
- **해결하려는 문제:** 행사 예약 오픈 정각에 동시 접속이 폭주하여 단일 서버 환경에서 DB 병목 및 서버 다운이 발생하는 문제 해결.

### 1.2 우선순위 및 트레이드오프
| 순위 | 항목 | 설계 중심 | 양보한 것 (트레이드오프) |
| :--- | :--- | :--- | :--- |
| **1순위** | 성능·확장 | Nginx 로드밸런싱, Redis 캐싱, 앱 수평 확장 | 멀티 리전 글로벌 배포 제외 |
| **2순위** | 가용성 | 앱 서버 이중화(SPOF 제거), 헬스체크, 백업·복구 | 금융급 규제(S3) 및 완전 무중단 Active-Active DB는 비용/환경상 제외 |

### 1.3 규모 가정 및 수치 목표 (SLI / SLO)
- **규모 가정:** 전체 5,000명 중 오픈 1분간 10%(500명) 동시 접속 × 1인당 0.5 req/s = **피크 250 RPS**
- **SLO 목표:** 가용성 99.9%(월 43.2분 이내 중단), 조회 p95 < 150ms, 예약 p95 < 300ms, 에러율 < 0.5%, 페일오버 < 10초, RPO < 5분, RTO < 10분.

---

## 2. 인프라 아키텍처 설계 

### 2.1 전체 아키텍처 구성도
```mermaid
flowchart LR
    User[사용자 / k6] -->|HTTP :8080| LB[Nginx LB]
    Admin[운영자] -->|HTTP :3000| Grafana[Grafana]
    subgraph Public_Net [unislot_public_net]
        LB
        Grafana
    end
    subgraph Private_Net [unislot_private_net / internal=true]
        LB --> App1[unislot-app-1]
        LB --> App2[unislot-app-2]
        App1 & App2 --> Redis[(unislot-redis)]
        App1 & App2 --> DB[(unislot-postgres)]
        Prom[unislot-prometheus] --> App1 & App2
        Grafana --> Prom
    end
```

### 2.2 워크플로우 도식 3종
#### (1) 요청 처리 흐름
```mermaid
sequenceDiagram
    participant U as 사용자
    participant N as Nginx LB
    participant A as FastAPI App (1/2)
    participant R as Redis
    participant D as PostgreSQL
    U->>N: GET /events
    N->>A: 라운드로빈 전달
    A->>R: 캐시 조회
    alt Cache HIT
        R-->>A: 캐시 데이터 반환
    else Cache MISS
        A->>D: SELECT events
        D-->>A: 결과 반환
        A->>R: 캐시 저장 (TTL 30s)
    end
    A-->>U: 200 OK (X-Cache 헤더 포함)
```

#### (2) CI/CD 배포 흐름
```mermaid
flowchart LR
    Dev[로컬 코드 수정] --> Push[git push]
    Push --> CI[GitHub Actions]
    CI --> Fmt[terraform fmt & validate]
    Fmt --> Trivy[Trivy IaC/Dockerfile 스캔]
    Trivy --> Gitleaks[Gitleaks 시크릿 스캔]
    Gitleaks --> Apply[로컬 terraform plan & apply]
```

#### (3) 시나리오 대응 흐름
```mermaid
flowchart LR
    Detect[이상 탐지<br/>Prometheus / 로그 / Gitleaks] --> Analyze[원인 분석]
    Analyze --> Mitigate[임시 조치 및 Terraform 코드 수정]
    Mitigate --> Apply[terraform apply 반영]
    Apply --> Verify[k6 재측정 및 포스트모템 작성]
```

### 2.3 대안 비교 및 SPOF 분석
- **VM vs Docker 컨테이너:** 로컬 환경 자원 효율성과 `destroy -> apply` 재현 속도를 위해 Docker 컨테이너 채택.
- **이중화 및 잔여 SPOF:** 앱 서버를 2대 이상으로 이중화하여 앱 계층 SPOF를 제거함. 단일 호스트 및 단일 PostgreSQL 인스턴스는 로컬 환경의 한계로 잔여 SPOF이며, 상용화 단계에서 AWS RDS Multi-AZ로 전환 필요.

---

## 3. Terraform 구축 및 DevSecOps 

### 3.1 Terraform 코드 구성 및 재현성 검증
- `versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `terraform.tfvars.example`로 모듈화.
![문법검사통과](../evidence/포맷%20및%20문법%20검사.png)

![terraform파괴](../evidence/재생성검증1.png)
![terraform복구](../evidence/재생성검증2.png)

![서버정상작동확인](../evidence/서비스%20정상%20동작%20확인.png)

### 3.2 정적 분석(Trivy) 및 보안 조치
- `trivy config .` 실행 결과 및 조치 내역:
![trivy보안분석](../evidence/Trivy%20정적%20보안%20분석.png)

### 3.3 CI 파이프라인 및 Policy as Code
- GitHub Actions(`.github/workflows/ci.yml`) 실행 통과 캡처 삽입.
- OPA Rego 정책(`terraform/policy/docker_policy.rego`)으로 메모리 제한, Private 네트워크 `internal=true`, DB 포트 비노출 규칙 정의.
![CItest성공](../evidence/CItest성공.png)
---

## 4. 정량 검증 및 수치 측정 

### 4.1 부하 테스트 및 병목 개선 (Baseline vs Optimized)
| 측정 항목 | 개선 전 (`replicas=1, cache=false`) | 개선 후 (`replicas=2, cache=true`) | 개선율 |
| :--- | :--- | :--- | :--- |
| 피크/평균 RPS | 304 | 332 | +9.12% |
| p95 응답시간 | 337 ms | 290 ms | -13.86% |
| 에러율 | 22.00 % | 22.34 % | -0.34%p |

![개선전](../evidence/부하%20테스트%20개선%20전.png)

![개선후](../evidence/부하%20테스트%20개선%20후.png)

### 4.2 장애 주입 및 페일오버 측정
- `k6 run tests/failover_test.js` 실행 중 `docker kill unislot-app-1` 수행.
![페일오버측정](../evidence/페일오버%20측정.png)

### 4.3 백업·복구 및 RPO/RTO 측정
- `tests/backup_restore.ps1` 실행 결과:
  - **실측 RTO:** 0.18 초 (목표 10분 이내 달성)
  - **실측 RPO:** 2건 (5분 주기 백업 정책 기준 목표 달성)

  ![백업복구측정](../evidence/백업%20복구%20측정.png)

---

## 5. 시나리오 대응 기록 

기본 인프라 검증 완료 후 필수 포함 대상인 **S1(장애)**과 **S4(보안 사고)** 2개 시나리오를 로컬 환경에서 직접 재현하고 대응했습니다. 분 단위 상세 로그, 변경된 코드 전문 및 포스트모템은 `scenarios/` 폴더에 별도 정리했습니다.

### 5.1 [S1 장애] 앱 서버 1대 중단 및 트래픽 지연 대응
- **상황 및 목표:** 행사 오픈 부하 중 앱 컨테이너 1대(`unislot-app-1`)가 중단된 상황을 가정하여, **5분 이내 서비스 정상화 및 페일오버 에러율 1% 미만** 달성을 목표로 설정했습니다.
- **대응 타임라인 요약:**
  - `T+00:00` k6 부하 중 `docker kill unislot-app-1`로 장애 주입 → 실패율 `2.64%`(23건) 및 최대 `1분 0초` 지연 확인
  - `T+01:30` Nginx 업스트림 타임아웃 과다 및 컨테이너 자동 재시작 정책(`restart=no`) 부재 파악
  - `T+02:30` `terraform.tfvars` 수정(`app_replicas=3`, `fast_failover=true`, `app_restart_policy="unless-stopped"`) 후 `terraform apply` 반영
  - `T+03:30` 장애 재주입 및 내부 프로세스 종료(`SIGTERM`) 테스트로 에러 `0%` 및 자동 복구 확인
- **핵심 개선 결과:** 실패 건수 **23건(2.64%) → 0건(0.00%)**, p95 응답시간 **27.62ms → 4.42ms(84.0% 단축)**, 최대 지연 **60s → 24.17ms** 개선.
- **상세 기록:** `scenarios/S1_outage.md` 참고

![S1대응전후페일오버비교](../evidence/앱%20중단%20대응(자동%20서버%20재시작).png)

### 5.2 [S4 보안 사고] 더미 시크릿 유출 및 비정상 API 폭주 대응
- **상황 및 목표:** 테스트용 가짜(더미) AWS 키가 파일에 노출되고 `/reserve` 엔드포인트로 비정상 요청이 폭주하는 상황을 재현하여, **10분 이내 비정상 요청 90% 이상 차단(HTTP 429) 및 시크릿 탐지 자동화**를 목표로 설정했습니다.
- **대응 타임라인 요약:**
  - `T+00:00` 더미 키 삽입 후 `gitleaks detect` 실행 → `aws-access-token` 1건 유출 탐지
  - `T+01:00` `s4_attack_sim.js` 실행 → 7,460건 전부 HTTP 201로 통과하며 방어 부재 확인
  - `T+03:00` 더미 파일 삭제 및 `enable_rate_limit=true`(초당 10회 제한) 설정 후 `terraform apply` 반영
  - `T+05:00` 동일 부하 재실행 시 초과 요청 `99.93%` HTTP 429 차단 및 `gitleaks` 0건 재확인
- **핵심 개선 결과:** 비정상 요청 차단율 **0% → 99.93%**(233,748 / 233,903건 차단), Gitleaks 탐지 **1건 → 0건** 및 CI 파이프라인 자동 차단 적용.
- **상세 기록:** `scenarios/S4_security.md` 참고

![S4비정상요청방어후결과](../evidence/비정상%20요청%20방어%20후.png)

---

## 6. AI 활용 기록

### 6.1 활용 범위 및 사전 지침
전체 아키텍처 설계, 네트워크 분리 구조, 시나리오 선정 및 수치 검증은 직접 주도하고, AI는 **반복적인 보일러플레이트 초안 작성, 문법 확인, 에러 로그 교차 검증을 돕는 보조 도구**로만 제한적으로 활용했습니다. 작업 전 다음 기준을 먼저 정해 두고 AI의 제안을 필터링했습니다.
- **기술 제약:** 로컬 Docker 환경에서 `kreuzwerker/docker` Provider만 사용하며, `docker compose`나 수동 콘솔 조작을 배제함.
- **보안 원칙:** API 키·비밀번호 등 실제 민감 값은 AI 프롬프트에 일절 입력하지 않으며, 모든 생성 코드는 `terraform validate`, `trivy config`, `gitleaks`를 통과해야만 반영함.

### 6.2 결과 검증 방법
AI가 제안한 설정이나 스크립트는 그대로 적용하지 않고, ① 공식 문서(Terraform Registry, Nginx Docs)와 대조하여 문법을 확인한 뒤, ② `terraform plan`과 `trivy config` 정적 분석으로 보안·구문 오류를 점검하고, ③ `k6` 부하 테스트와 컨테이너 로그(`docker logs`)로 실제 동작을 직접 검증했습니다.

### 6.3 AI 오류 탐지 및 직접 수정 사례 (3건)

1. **Terraform `kreuzwerker/docker` 구버전 문법 및 마운트 오류 수정**
   - **AI의 잘못된 제안:** 컨테이너 간 통신 설정을 보조받을 때 구버전 `links` 속성과 로컬 상대 경로 바인드 마운트를 제안함.
   - **직접 확인 및 수정:** `terraform validate` 및 `apply` 과정에서 Windows 환경 경로 인식 오류와 deprecated 경고가 발생하는 것을 확인하고, 공식 Provider 문서를 참고해 `networks_advanced`와 OS 독립적인 `upload` 블록(`templatefile`) 방식으로 직접 수정함.

2. **Nginx 업스트림 주소 오기재(502 에러) 해결**
   - **AI의 잘못된 제안:** Nginx 리버스 프록시 설정 초안에서 백엔드 업스트림 주소를 Docker 내부 컨테이너명이 아닌 `127.0.0.1:8000`으로 작성함.
   - **직접 확인 및 수정:** 배포 후 `curl` 테스트 시 `502 Bad Gateway`가 발생하여 `docker logs unislot-lb`를 직접 분석했고, 컨테이너 간 통신은 Docker 내장 DNS를 써야 함을 확인해 `unislot-app-N:8000`으로 고치고 `max_fails=2 fail_timeout=5s` 페일오버 옵션을 추가함.

3. **Dockerfile 보안 설정 누락 (Trivy 정적 분석으로 발견)**
   - **AI의 잘못된 제안:** 경량 FastAPI 이미지용 `Dockerfile` 초안을 작성할 때 기본 `root` 유저 실행 상태와 `HEALTHCHECK` 지시어 누락 상태로 제안함.
   - **직접 확인 및 수정:** 배포 전 `trivy config` 정적 보안 분석을 직접 실행한 결과 비루트 실행 권고 및 헬스체크 누락 경고가 탐지되어, `appuser` 전용 계정을 생성해 `USER appuser`로 전환하고 `HEALTHCHECK`를 추가한 뒤 재스캔하여 경고를 해소함.
---

## 7. 비용·상용화 검토 및 회고

### 7.1 클라우드 전환 시 예상 월 비용 (AWS 서울 리전 기준)
| 리소스 | 사양 | 예상 월 비용 (USD) |
| :--- | :--- | :--- |
| ALB (Application Load Balancer) | 1대 + LCU | ~$22 |
| ECS Fargate (App 2 tasks) | 0.5 vCPU, 1GB RAM × 2 | ~$36 |
| ElastiCache Redis | cache.t4g.micro (1노드) | ~$15 |
| RDS PostgreSQL | db.t4g.micro (Single-AZ) | ~$20 |
| **합계** | **MAU 5,000명 기준** | **약 $93 / 월 (사용자당 약 $0.019 ≈ 26원)** |

### 7.2 트래픽 10배 성장 시 변경점 및 위험 요소
- **DB 병목:** 단일 RDS → Multi-AZ + Read Replica 추가 및 PgBouncer 커넥션 풀링 도입.
- **오토스케일링:** 고정 컨테이너 수 → Kubernetes(EKS) + HPA(CPU/RPS 기반 자동 확장).
- **위험 요소:** 선착순 예약 시 동시성 Race Condition 발생 가능 → Redis 분산 락(Lua Script) 또는 Kafka 대기열(Queue) 도입 필요.

### 7.3 회고
이번 과제를 통해 단순히 애플리케이션을 띄우는 것을 넘어, Terraform을 이용해 네트워크 분리(`internal = true`), 이중화, 로드밸런싱, 캐싱, 모니터링까지 전체 인프라를 코드(IaC)로 관리하고 재현하는 흐름을 직접 체득할 수 있었습니다. 특히 부하 테스트와 장애·보안 시나리오를 직접 재현해 보면서, 이론으로만 알던 `proxy_next_upstream` 튜닝이나 Nginx `limit_req` 설정이 실제 에러율(2.64% → 0%)과 비정상 요청 차단율(99.93%)에 얼마나 즉각적인 영향을 미치는지 수치로 확인할 수 있었습니다. 로컬 단일 호스트 환경의 자원 한계로 150 VUs 동시 부하 시 일부 타임아웃이 발생한 점은 아쉬웠지만, 이를 통해 단일 노드의 한계와 클라우드 오토스케일링(EKS + HPA, RDS Multi-AZ) 전환의 필요성을 명확히 이해하는 계기가 되었습니다.
