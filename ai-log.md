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

> **작성 가이드:** 아래 표는 예시 형식입니다. 실제로 세팅하고 실행하면서 겪은 오류 2건 이상을 본인 경험에 맞게 수정하거나 추가해 기록하세요!

### 사례 1: (실제 겪은 오류 제목 작성 예: Windows 경로 바인드 마운트 / Terraform 문법 오류 등)
- **AI의 잘못된 제안:** (예: 로컬 상대 경로를 Docker 볼륨 마운트로 직접 지정했으나 Windows Docker Desktop에서 경로 인식 실패)
- **발견 방법:** `terraform apply` 실행 시 에러 로그 확인
- **수정 내용:** `docker_container`의 `upload` 블록과 `templatefile()` 함수로 변경하여 OS 독립적으로 설정 파일을 주입하도록 개선

### 사례 2: (실제 겪은 오류 제목 작성 예: Trivy 정적 분석 경고 또는 Nginx 업스트림 연결 오류 등)
- **AI의 잘못된 제안:** (예: Dockerfile에 `HEALTHCHECK`나 비루트 사용자 설정을 누락하여 Trivy 검사에서 HIGH/MEDIUM 경고 발생)
- **발견 방법:** `trivy config .` 정적 분석 실행 결과 확인
- **수정 내용:** `Dockerfile`에 `appuser` 생성 및 `HEALTHCHECK` 지시어를 추가하고 재스캔하여 경고 해소 확인
