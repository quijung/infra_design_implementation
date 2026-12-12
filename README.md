# UniSlot: 교내 행사 선착순 예약 서비스 인프라 설계 및 구축

- **과목:** 인프라 설계 및 구축 (2026학년도 2학기 최종 과제)
- **공개 GitHub 저장소:** `https://github.com/quijung/infra_design_implementation`

## 1. 서비스 개요
인기 교내 행사 오픈 시점에 트래픽이 폭발적으로 몰리는 환경에서 **성능·확장(1순위)**과 **가용성(2순위)**을 보장하도록 설계한 컨테이너 기반 인프라 프로젝트입니다. 모든 리소스는 Terraform(`kreuzwerker/docker`)으로 100% 코드화(IaC)되어 있습니다.

## 2. 아키텍처 구성도
```mermaid
flowchart LR
    User[사용자 / k6] -->|HTTP :8080| LB[Nginx LB<br/>Public + Private Net]
    Admin[운영자] -->|HTTP :3000| Grafana[Grafana<br/>Public + Private Net]

    subgraph Private_Net [Private Network - internal=true]
        LB --> App1[FastAPI App 1]
        LB --> App2[FastAPI App 2]
        App1 --> Redis[(Redis Cache)]
        App2 --> Redis
        App1 --> DB[(PostgreSQL)]
        App2 --> DB
        Prom[Prometheus] -->|scrape /metrics| App1
        Prom -->|scrape /metrics| App2
        Grafana -->|PromQL| Prom
    end
```

## 3. 주요 측정 수치 (실측 후 업데이트)
| 항목 | 개선 전 (Baseline) | 개선 후 (Optimized) | 목표 (SLO) | 개선률 |
| :--- | :--- | :--- | :--- | :--- |
| 피크 RPS | 304.74 req/s | 332.52 req/s | >= 250 RPS | +9.12% |
| p95 응답시간 (`/events`) | 337.68 ms | 290.88 ms | < 150 ms | -13.86% 단축 |
| HTTP 5xx 에러율 | 22.34% % | 22.00% % | < 0.5% | -0.34%p |
| 복구 시간 (RTO) | - | 0.18 초 | < 10분 |

## 4. 실행 및 재현 방법
```powershell
# 1. 변수 파일 생성 (비밀번호 입력)
Copy-Item terraform/terraform.tfvars.example terraform/terraform.tfvars

# 2. Terraform 초기화 및 배포
cd terraform
terraform init
terraform fmt -check
terraform validate
terraform apply -auto-approve

# 3. 동작 확인
curl http://localhost:8080/health
curl http://localhost:8080/events

# 4. 자원 완전 삭제
terraform destroy -auto-approve
```

## 구체적인 md는 docs폴더의 REPORT.md를 확인