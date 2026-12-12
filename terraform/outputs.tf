output "service_url" {
  description = "UniSlot 서비스 진입점 URL (Nginx 로드밸런서)"
  value       = "http://localhost:${var.nginx_port}"
}

output "grafana_url" {
  description = "Grafana 모니터링 대시보드 URL"
  value       = "http://localhost:${var.grafana_port}"
}

output "app_containers" {
  description = "배포된 앱 컨테이너 목록"
  value       = docker_container.app[*].name
}

output "private_network_internal" {
  description = "Private 네트워크 외부 차단 여부"
  value       = docker_network.private_net.internal
}
