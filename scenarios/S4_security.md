# 시나리오 2 (S4 보안 사고): 더미 시크릿 유출 및 비정상 API 폭주 탐지

## 1. 상황 설정 및 대응 목표
- **상황:** 개발자 실수로 가짜(더미) API 키가 코드에 포함되었고, 특정 클라이언트에서 `/reserve` 엔드포인트로 초당 수백 회의 비정상 요청이 폭주함. *(안전 규칙 준수: 실제 키 및 실제 공격 도구 미사용)*
- **대응 목표:** 10분 이내 비정상 요청 90% 이상 차단(HTTP 429) 및 유출된 더미 시크릿 제거/CI 차단 파이프라인 구축.

## 2. 분 단위 타임라인
| 시각 | 관찰 내용 (모니터링/로그) | 수행한 조치 |
| :--- | :--- | :--- |
| T+00:00 | 테스트 파일에 더미 키 삽입 후 `gitleaks detect` 실행 → 시크릿 유출 탐지 | 유출 파일 즉시 확인 |
| T+01:00 | `k6 run tests/s4_attack_sim.js` 실행 → `/reserve`로 비정상 요청 폭주, Nginx 로그에 201 응답 폭증 확인 | Rate Limiting 미적용 확인 |
| T+03:00 | 더미 시크릿 제거 및 `terraform.tfvars`에서 `enable_rate_limit = true` 설정 | `terraform apply` 실행 |
| T+05:00 | 동일한 `s4_attack_sim.js` 재실행 → 초과 요청이 `HTTP 429 Too Many Requests`로 차단됨 확인 | 방어 효과 검증 완료 |

## 3. 조치 내용 및 Terraform 변경 내역
- `terraform.tfvars`: `enable_rate_limit = true` 활성화 후 `terraform apply`
- `config/nginx.conf.tftpl`: `limit_req_zone $binary_remote_addr zone=reserve_limit:10m rate=10r/s;` 및 `limit_req_status 429;` 적용
- `.github/workflows/ci.yml`: `gitleaks/gitleaks-action` 단계로 시크릿 커밋 원천 차단

## 4. 대응 전후 수치 비교
| 측정 항목 | 대응 전 | 대응 후 (Rate Limit 적용) | 개선 효과 |
| :--- | :--- | :--- | :--- |
| 비정상 요청 허용 비율 (HTTP 201) | 100% | 0.07 % | DB 쓰기 부하 차단 |
| 비정상 요청 차단 비율 (HTTP 429) | 0% | 99.93 % | 자동 방어 동작 |
| Gitleaks 시크릿 탐지 건수 | 1건 (더미 키) | 0건 | 유출 원천 차단 |

![api유출테스트](../evidence/api%20유출%20테스트.png)

![비정상요청](../evidence/비정상%20요청%20방어%20전.png)

![비정상요청방어](../evidence/비정상%20요청%20방어%20후.png)

## 5. 포스트모템 (Postmortem)
- **근본 원인:** API 엔드포인트별 요청 속도 제한(Rate Limiting) 부재 및 커밋 전 시크릿 스캔 자동화 미적용.
- **재발 방지책:** Nginx 진입점에 Rate Limiting을 기본 적용하고, GitHub Actions CI에서 `gitleaks` 통과 없이는 병합할 수 없도록 정책화.
