# ==========================================
# 1. 네트워크 분리 (Public vs Private Internal)
# ==========================================
resource "docker_network" "public_net" {
  name   = "unislot_public_net"
  driver = "bridge"
}

resource "docker_network" "private_net" {
  name     = "unislot_private_net"
  driver   = "bridge"
  internal = true # 외부 인터넷 및 호스트 직접 접근 차단
}

# ==========================================
# 2. 영구 스토리지 (PostgreSQL 데이터 보존)
# ==========================================
resource "docker_volume" "postgres_data" {
  name = "unislot_postgres_data"
}

# ==========================================
# 3. 컨테이너 이미지 정의 및 빌드
# ==========================================
resource "docker_image" "app" {
  name = "unislot-app:1.0"
  build {
    context = "${path.module}/../app"
    tag     = ["unislot-app:1.0"]
  }
}

resource "docker_image" "nginx" {
  name         = "nginx:1.27-alpine"
  keep_locally = true
}

resource "docker_image" "redis" {
  name         = "redis:7.4-alpine"
  keep_locally = true
}

resource "docker_image" "postgres" {
  name         = "postgres:16-alpine"
  keep_locally = true
}

resource "docker_image" "prometheus" {
  name         = "prom/prometheus:v2.54.1"
  keep_locally = true
}

resource "docker_image" "grafana" {
  name         = "grafana/grafana:11.2.0"
  keep_locally = true
}

# ==========================================
# 4. Private 계층: PostgreSQL & Redis
# ==========================================
resource "docker_container" "postgres" {
  name    = "unislot-postgres"
  image   = docker_image.postgres.image_id
  restart = "unless-stopped"
  memory  = 512

  env = [
    "POSTGRES_DB=${var.db_name}",
    "POSTGRES_USER=${var.db_user}",
    "POSTGRES_PASSWORD=${var.db_password}"
  ]

  networks_advanced {
    name = docker_network.private_net.name
  }

  volumes {
    volume_name    = docker_volume.postgres_data.name
    container_path = "/var/lib/postgresql/data"
  }
}

resource "docker_container" "redis" {
  name    = "unislot-redis"
  image   = docker_image.redis.image_id
  restart = "unless-stopped"
  memory  = 256

  networks_advanced {
    name = docker_network.private_net.name
  }
}

# ==========================================
# 5. Private 계층: FastAPI 앱 서버 (이중화)
# ==========================================
resource "docker_container" "app" {
  count   = var.app_replicas
  name    = "unislot-app-${count.index + 1}"
  image   = docker_image.app.image_id
  restart = var.app_restart_policy
  memory  = 512

  env = [
    "DB_HOST=unislot-postgres",
    "DB_PORT=5432",
    "DB_NAME=${var.db_name}",
    "DB_USER=${var.db_user}",
    "DB_PASSWORD=${var.db_password}",
    "REDIS_HOST=unislot-redis",
    "REDIS_PORT=6379",
    "USE_CACHE=${tostring(var.use_cache)}"
  ]

  networks_advanced {
    name = docker_network.private_net.name
  }

  depends_on = [
    docker_container.postgres,
    docker_container.redis
  ]
}

# ==========================================
# 6. Public 진입점: Nginx 로드밸런서
# ==========================================
resource "docker_container" "nginx" {
  name    = "unislot-lb"
  image   = docker_image.nginx.image_id
  restart = "unless-stopped"
  memory  = 256

  ports {
    internal = 80
    external = var.nginx_port
  }

  networks_advanced {
    name = docker_network.public_net.name
  }

  networks_advanced {
    name = docker_network.private_net.name
  }

  upload {
    content = templatefile("${path.module}/../config/nginx.conf.tftpl", {
      app_replicas      = var.app_replicas
      fast_failover     = var.fast_failover
      enable_rate_limit = var.enable_rate_limit
    })
    file = "/etc/nginx/nginx.conf"
  }

  depends_on = [
    docker_container.app
  ]
}

# ==========================================
# 7. 모니터링 계층: Prometheus & Grafana
# ==========================================
resource "docker_container" "prometheus" {
  name    = "unislot-prometheus"
  image   = docker_image.prometheus.image_id
  restart = "unless-stopped"
  memory  = 512

  networks_advanced {
    name = docker_network.private_net.name
  }

  upload {
    content = templatefile("${path.module}/../config/prometheus.yml.tftpl", {
      app_replicas = var.app_replicas
    })
    file = "/etc/prometheus/prometheus.yml"
  }

  depends_on = [
    docker_container.app
  ]
}

resource "docker_container" "grafana" {
  name    = "unislot-grafana"
  image   = docker_image.grafana.image_id
  restart = "unless-stopped"
  memory  = 512

  env = [
    "GF_SECURITY_ADMIN_USER=admin",
    "GF_SECURITY_ADMIN_PASSWORD=${var.grafana_admin_password}"
  ]

  ports {
    internal = 3000
    external = var.grafana_port
  }

  networks_advanced {
    name = docker_network.public_net.name
  }

  networks_advanced {
    name = docker_network.private_net.name
  }

  upload {
    content = file("${path.module}/../config/grafana_datasource.yml")
    file    = "/etc/grafana/provisioning/datasources/prometheus.yml"
  }

  depends_on = [
    docker_container.prometheus
  ]
}
