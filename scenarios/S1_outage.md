# 시나리오 1 (S1 장애): 새벽 시간대 앱 서버 1대 중단 및 트래픽 지연

## 1. 상황 설정 및 대응 목표
- **상황:** 인기 행사 사전 오픈 중 앱 컨테이너 1대(`unislot-app-1`)가 메모리 부족(OOM) 등으로 갑자기 중단됨.
- **대응 목표:** 5분 이내 서비스 정상화, 페일오버 시 HTTP 5xx 에러율 1% 미만 유지 및 재발 방지.

## 2. 분 단위 타임라인
| 시각 | 관찰 내용 (모니터링/로그) | 수행한 조치 |
| :--- | :--- | :--- |
| T+00:00 | k6 정상 부하 진행 중 `docker kill unislot-app-1`로 장애 주입 | 장애 발생 인지 |
| T+00:05 | k6 출력 및 Nginx 로그에서 502 Bad Gateway 및 응답 지연 발생 확인 | `docker ps -a`로 `unislot-app-1` 종료 상태 확인 |
| T+01:30 | 남은 `unislot-app-2`로 트래픽이 몰리며 응답시간 상승 확인 | 원인 분석: Nginx 헬스체크 타임아웃 기본값 과다 및 자동 재시작 정책(`restart = "no"`) 미설정 |
| T+02:30 | `terraform.tfvars` 수정 (`app_replicas=3`, `fast_failover=true`, `app_restart_policy="unless-stopped"`) | `terraform apply` 실행 |
| T+03:30 | 3개 앱 인스턴스 정상 기동 및 동일 장애 재주입 테스트 통과 | 서비스 정상화 확인 및 포스트모템 작성 |

## 3. 조치 내용 및 Terraform 변경 내역
- `terraform.tfvars`: `fast_failover = true`, `app_restart_policy = "unless-stopped"`, `app_replicas = 3`
- `config/nginx.conf.tftpl`: `max_fails=2 fail_timeout=5s`, `proxy_connect_timeout 2s`, `proxy_next_upstream` 적용

## 4. 대응 전후 수치 비교
| 측정 항목 | 대응 전 (Baseline) | 대응 후 (튜닝 적용) | 개선 효과 |
| :--- | :--- | :--- | :--- |
| 장애 주입 시 에러 건수 (HTTP 5xx) | 23 건 | 0 건 | 100 % 감소 |
| p95 응답시간 (장애 구간) | 27.62 ms | 4.42 ms | 84 % 단축 |
| 컨테이너 자동 복구 여부 | 불가 (`restart=no`) | 자동 복구 (`unless-stopped`) | 무중단 복구 확보 |

![페일오버측정](../evidence/페일오버%20측정.png)

![앱중단대응](../evidence/앱%20중단%20대응(자동%20서버%20재시작).png)

## 5. 포스트모템 (Postmortem)
- **근본 원인:** 앱 컨테이너의 자동 재시작 정책 부재 및 Nginx 업스트림 장애 감지/재시도(`proxy_next_upstream`) 설정 미흡.
- **재발 방지책:** 모든 워크로드에 `restart = "unless-stopped"`와 `memory` 제한을 Terraform 표준으로 강제하고, OPA 정책(`docker_policy.rego`)으로 CI 단계에서 검증.
