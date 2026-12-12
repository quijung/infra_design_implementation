variable "app_replicas" {
  description = "실행할 FastAPI 앱 컨테이너 개수 (Baseline=1, Optimized=2, S1 대응=3)"
  type        = number
  default     = 2
}

variable "use_cache" {
  description = "Redis 캐시 활성화 여부 (Baseline=false, Optimized=true)"
  type        = bool
  default     = true
}

variable "fast_failover" {
  description = "Nginx 빠른 페일오버 튜닝 활성화 여부 (S1 대응 시 true)"
  type        = bool
  default     = false
}

variable "enable_rate_limit" {
  description = "Nginx Rate Limiting 활성화 여부 (S4 보안 대응 시 true)"
  type        = bool
  default     = false
}

variable "app_restart_policy" {
  description = "앱 컨테이너 재시작 정책 (기본 no, S1 대응 시 unless-stopped)"
  type        = string
  default     = "no"
}

variable "nginx_port" {
  description = "호스트에 노출할 Nginx 로드밸런서 포트"
  type        = number
  default     = 8080
}

variable "grafana_port" {
  description = "호스트에 노출할 Grafana 대시보드 포트"
  type        = number
  default     = 3000
}

variable "db_name" {
  description = "PostgreSQL 데이터베이스 이름"
  type        = string
  default     = "unislot"
}

variable "db_user" {
  description = "PostgreSQL 사용자 이름"
  type        = string
  default     = "unislot_user"
}

variable "db_password" {
  description = "PostgreSQL 비밀번호 (terraform.tfvars에 설정, Git 커밋 금지)"
  type        = string
  sensitive   = true
}

variable "grafana_admin_password" {
  description = "Grafana 관리자 비밀번호 (terraform.tfvars에 설정, Git 커밋 금지)"
  type        = string
  sensitive   = true
}
