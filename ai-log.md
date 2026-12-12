# AI 활용 기록 (AI Usage Log)

## 1. 사전 설계 및 작업 지침
AI에게 코드를 바로 생성해 달라고 요청하지 않고, 아래와 같은 아키텍처 스펙과 통과 기준을 먼저 정의한 뒤 작업을 진행했습니다.
- **환경 제약:** Solid Cloud 대신 로컬 PC Docker 환경에서 `kreuzwerker/docker` Terraform Provider만 사용하여 모든 리소스를 코드로 관리(`docker compose` 금지).
- **보안 지침:** Public/Private(`internal = true`) 네트워크 분리, 앱 컨테이너 비루트(`USER appuser`) 실행, 실제 비밀번호 하드코딩 금지(`sensitive = true` + `terraform.tfvars.example`).
- **통과 기준:** `terraform fmt -check`, `terraform validate`, `trivy config .`, `gitleaks detect` 통과 및 `destroy -> apply` 재현성 확인.

## 2. AI 결과물 검증 방법
- **IaC 코드 검증:** `terraform validate` 및 `terraform plan`으로 문법과 리소스 변경 내역을 직접 확인하고, `trivy config .` 정적 분석을 실행해 보안 취약점을 점검했습니다.
- **성능 및 장애 검증:** AI가 작성한 `k6` 스크립트와 Nginx 설정을 로컬 환경에서 직접 실행해 실제 RPS, p95 지연시간, HTTP 상태 코드(200/429/502)를 측정했습니다.

## 3. AI가 틀렸던 사례 및 수정 과정 (2건 이상)

1. **Terraform `kreuzwerker/docker` 구버전 문법 및 마운트 오류 수정**
   - **AI의 잘못된 제안:** 컨테이너 간 통신 설정을 보조받을 때 구버전 `links` 속성과 로컬 상대 경로 바인드 마운트를 제안함.
   - **직접 확인 및 수정:** `terraform validate` 및 `apply` 과정에서 Windows 환경 경로 인식 오류와 deprecated 경고가 발생하는 것을 확인하고, 공식 Provider 문서를 참고해 `networks_advanced`와 OS 독립적인 `upload` 블록(`templatefile`) 방식으로 직접 수정함.

2. **Nginx 업스트림 주소 오기재(502 에러) 해결**
   - **AI의 잘못된 제안:** Nginx 리버스 프록시 설정 초안에서 백엔드 업스트림 주소를 Docker 내부 컨테이너명이 아닌 `127.0.0.1:8000`으로 작성함.
   - **직접 확인 및 수정:** 배포 후 `curl` 테스트 시 `502 Bad Gateway`가 발생하여 `docker logs unislot-lb`를 직접 분석했고, 컨테이너 간 통신은 Docker 내장 DNS를 써야 함을 확인해 `unislot-app-N:8000`으로 고치고 `max_fails=2 fail_timeout=5s` 페일오버 옵션을 추가함.

3. **Dockerfile 보안 설정 누락 (Trivy 정적 분석으로 발견)**
   - **AI의 잘못된 제안:** 경량 FastAPI 이미지용 `Dockerfile` 초안을 작성할 때 기본 `root` 유저 실행 상태와 `HEALTHCHECK` 지시어 누락 상태로 제안함.
   - **직접 확인 및 수정:** 배포 전 `trivy config` 정적 보안 분석을 직접 실행한 결과 비루트 실행 권고 및 헬스체크 누락 경고가 탐지되어, `appuser` 전용 계정을 생성해 `USER appuser`로 전환하고 `HEALTHCHECK`를 추가한 뒤 재스캔하여 경고를 해소함.


## 여담
작성된 대부분의 MD 파일은 제가 직접 구현과 테스트를 진행하고, 그 결과를 기록·검증한 뒤 초안과 요구사항을 AI에게 전달하여 작성했습니다. 이후 AI가 작성한 MD 파일을 검토하며 제가 진행한 결과가 왜곡 없이 반영되었는지, 요구사항이 원하는 형식대로 적용되었는지, 그리고 일반적인 GitHub의 MD 파일 구조를 따르고 있는지를 직접 확인한 후 최종 반영했습니다.