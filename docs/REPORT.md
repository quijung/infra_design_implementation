# [최종 과제 리포트] UniSlot 교내 행사 예약 서비스 인프라 설계 및 구축

- **학과 / 학번 / 이름:** 컴퓨터공학과 / (학번 입력) / (이름 입력)
- **과목:** 인프라 설계 및 구축 (2026학년도 2학기)

---

## 1. 기획 및 요구사항 (8점)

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

## 2. 인프라 아키텍처 설계 (20점)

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

## 3. Terraform 구축 및 DevSecOps (22점)

### 3.1 Terraform 코드 구성 및 재현성 검증
- `versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `terraform.tfvars.example`로 모듈화.
- *(여기에 `terraform fmt -check`, `terraform validate`, `terraform destroy` 후 `terraform apply` 성공 캡처 삽입)*

### 3.2 정적 분석(Trivy) 및 보안 조치
- `trivy config .` 실행 결과 및 조치 내역:
  *(여기에 Trivy 실행 캡처 및 조치 전/후 비교 작성)*

### 3.3 CI 파이프라인 및 Policy as Code
- GitHub Actions(`.github/workflows/ci.yml`) 실행 통과 캡처 삽입.
- OPA Rego 정책(`terraform/policy/docker_policy.rego`)으로 메모리 제한, Private 네트워크 `internal=true`, DB 포트 비노출 규칙 정의.

---

## 4. 정량 검증 및 수치 측정 (15점)

### 4.1 부하 테스트 및 병목 개선 (Baseline vs Optimized)
| 측정 항목 | 개선 전 (`replicas=1, cache=false`) | 개선 후 (`replicas=2, cache=true`) | 개선율 |
| :--- | :--- | :--- | :--- |
| 피크/평균 RPS | 304 | 332 | +% |
| p95 응답시간 | 337 ms | 290 ms | -% |
| 에러율 | 22.00 % | 22.34 % | - |

*(여기에 k6 결과 터미널 캡처 및 Grafana 그래프 캡처 삽입)*

### 4.2 장애 주입 및 페일오버 측정
- `k6 run tests/failover_test.js` 실행 중 `docker kill unislot-app-1` 수행.
- 페일오버 소요 시간 및 에러율 기록 *(캡처 삽입)*.

### 4.3 백업·복구 및 RPO/RTO 측정
- `tests/backup_restore.ps1` 실행 결과:
  - **실측 RTO:** 0.18 초 (목표 10분 이내 달성)
  - **실측 RPO:** 2건 (5분 주기 백업 정책 기준 목표 달성)

---

## 5. 시나리오 대응 기록 (20점)
- `scenarios/S1_outage.md` 및 `scenarios/S4_security.md`의 상세 타임라인, Terraform 변경 내역, 전후 수치 비교, 포스트모템 내용을 본 섹션에 통합하여 기술합니다.

---

## 6. AI 활용 기록 (8점)
- `ai-log.md`의 사전 설계 지침, 검증 방법, AI 오류 사례 2건 이상을 요약하여 기술합니다.

---

## 7. 비용·상용화 검토 및 회고 (7점)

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
- (과제를 수행하며 배운 점과 아쉬운 점을 5~10줄 내외로 작성)
