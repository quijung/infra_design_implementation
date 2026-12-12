package main

# 규칙 1: 모든 컨테이너는 메모리 제한(memory)을 반드시 설정해야 함
deny[msg] {
  resource := input.resource_changes[_]
  resource.type == "docker_container"
  not resource.change.after.memory
  msg := sprintf("보안/자원 정책 위반: 컨테이너 '%s'에 memory 제한이 설정되지 않았습니다.", [resource.address])
}

# 규칙 2: Private 네트워크는 반드시 internal = true 여야 함
deny[msg] {
  resource := input.resource_changes[_]
  resource.type == "docker_network"
  contains(resource.change.after.name, "private")
  resource.change.after.internal != true
  msg := sprintf("네트워크 정책 위반: Private 네트워크 '%s'는 internal = true 여야 합니다.", [resource.address])
}

# 규칙 3: DB 및 Redis 컨테이너는 호스트 포트를 직접 노출할 수 없음
deny[msg] {
  resource := input.resource_changes[_]
  resource.type == "docker_container"
  contains(resource.change.after.name, "postgres")
  count(resource.change.after.ports) > 0
  msg := sprintf("보안 정책 위반: DB 컨테이너 '%s'는 호스트 포트를 노출할 수 없습니다.", [resource.address])
}
