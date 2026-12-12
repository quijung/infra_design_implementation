# PostgreSQL 백업/복구 및 RPO/RTO 실측 스크립트 (Windows PowerShell)
$ErrorActionPreference = "Stop"

Write-Host "=== 1. 테스트 예약 데이터 5건 삽입 ===" -ForegroundColor Cyan
for ($i=1; $i -le 5; $i++) {
    Invoke-RestMethod -Method Post -Uri "http://localhost:8080/reserve" `
        -ContentType "application/json" `
        -Body "{`"event_id`": 1, `"student_id`": `"backup_test_$i`"}" | Out-Null
}

$beforeCount = docker exec unislot-postgres psql -U unislot_user -d unislot -t -c "SELECT COUNT(*) FROM reservations;"
Write-Host "백업 직전 예약 건수: $($beforeCount.Trim())"

Write-Host "`n=== 2. DB 논리 백업 실행 (pg_dump) ===" -ForegroundColor Cyan
$backupTime = Get-Date
docker exec unislot-postgres pg_dump -U unislot_user unislot > backup_unislot.sql
Write-Host "백업 완료 시각: $($backupTime.ToString('HH:mm:ss'))"

Write-Host "`n=== 3. 백업 이후 추가 데이터 2건 삽입 (RPO 유실 측정용) ===" -ForegroundColor Yellow
for ($i=1; $i -le 2; $i++) {
    Invoke-RestMethod -Method Post -Uri "http://localhost:8080/reserve" `
        -ContentType "application/json" `
        -Body "{`"event_id`": 1, `"student_id`": `"after_backup_$i`"}" | Out-Null
}

Write-Host "`n=== 4. 장애 상황 재현 (reservations 테이블 삭제) ===" -ForegroundColor Red
docker exec unislot-postgres psql -U unislot_user -d unislot -c "DROP TABLE reservations CASCADE; DROP TABLE events CASCADE;"

Write-Host "`n=== 5. 백업 복구 실행 및 RTO 측정 ===" -ForegroundColor Green
$restoreStart = Get-Date
Get-Content backup_unislot.sql | docker exec -i unislot-postgres psql -U unislot_user -d unislot | Out-Null
$restoreEnd = Get-Date

$rtoSeconds = [math]::Round(($restoreEnd - $restoreStart).TotalSeconds, 2)
$afterCount = docker exec unislot-postgres psql -U unislot_user -d unislot -t -c "SELECT COUNT(*) FROM reservations;"

Write-Host "`n================ 측정 결과 ================" -ForegroundColor Magenta
Write-Host "복구 후 예약 건수: $($afterCount.Trim()) (유실 건수/RPO: 2건)"
Write-Host "실측 RTO (복구 소요 시간): $rtoSeconds 초"
Write-Host "==========================================" -ForegroundColor Magenta
Remove-Item backup_unislot.sql -ErrorAction SilentlyContinue
