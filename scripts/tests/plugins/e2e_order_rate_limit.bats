#!/usr/bin/env bats
# shellcheck disable=SC1091

setup() {
  root="${BATS_TEST_DIRNAME}/../../.."
  source "${root}/scripts/tests/python_yaml.bash"
}

@test "e2e order deployment sets string rate limit env vars 1000 and finds SERVER_PORT" {
  local root="${BATS_TEST_DIRNAME}/../../.."
  local py
  py="$(k3dm_python_yaml)"
  run "$py" - "${root}/scripts/etc/e2e/order.yaml" <<'PY'
import sys, yaml

with open(sys.argv[1], 'r', encoding='utf-8') as f:
    docs = list(yaml.safe_load_all(f))

deployment = next((d for d in docs if d and d.get('kind') == 'Deployment'), None)
assert deployment is not None, "Deployment document not found"

containers = deployment['spec']['template']['spec']['containers']
order_container = next((c for c in containers if c.get('name') == 'order'), None)
assert order_container is not None, "order container not found"

env_list = order_container.get('env', [])
env_map = {item['name']: item.get('value') for item in env_list if 'name' in item}

# Positive control in the same test: the same parser finds SERVER_PORT = "8080"
assert env_map.get('SERVER_PORT') == "8080", f"expected SERVER_PORT='8080', got {env_map.get('SERVER_PORT')!r}"

# For the order container only, assert RATE_LIMIT_PER_SECOND and RATE_LIMIT_BURST each have a value that isinstance(v, str) and equals "1000"
for key in ('RATE_LIMIT_PER_SECOND', 'RATE_LIMIT_BURST'):
    assert key in env_map, f"{key} missing from env"
    v = env_map[key]
    assert isinstance(v, str), f"{key} value must be str, got {type(v).__name__}: {v!r}"
    assert v == "1000", f"{key} value must be '1000', got {v!r}"
PY
  [ "$status" -eq 0 ]
}

@test "offline kubectl kustomize render contains rate limit env vars with value 1000 under order container" {
  local root="${BATS_TEST_DIRNAME}/../../.."
  local kc
  kc="$(type -P kubectl)" || skip "kubectl not installed"
  run "$kc" kustomize "${root}/scripts/etc/e2e"
  [ "$status" -eq 0 ]

  local py
  py="$(k3dm_python_yaml)"
  run "$py" - "$output" <<'PY'
import sys, yaml

docs = list(yaml.safe_load_all(sys.argv[1]))
order_dep = next((d for d in docs if d and d.get('kind') == 'Deployment' and d.get('metadata', {}).get('name') == 'order'), None)
assert order_dep is not None, "order deployment not found in kustomize output"

containers = order_dep['spec']['template']['spec']['containers']
order_container = next((c for c in containers if c.get('name') == 'order'), None)
assert order_container is not None, "order container not found in deployment"

env_map = {item['name']: item.get('value') for item in order_container.get('env', []) if 'name' in item}
assert env_map.get('RATE_LIMIT_PER_SECOND') == "1000", f"RATE_LIMIT_PER_SECOND was {env_map.get('RATE_LIMIT_PER_SECOND')!r}"
assert env_map.get('RATE_LIMIT_BURST') == "1000", f"RATE_LIMIT_BURST was {env_map.get('RATE_LIMIT_BURST')!r}"
PY
  [ "$status" -eq 0 ]
}

@test "scope guard: no manifest outside scripts/etc/e2e sets RATE_LIMIT_ and positive control finds order.yaml" {
  local root="${BATS_TEST_DIRNAME}/../../.."
  run grep -rln RATE_LIMIT_ "${root}/scripts/etc" "${root}/services" "${root}/services-e2e-stripe" --exclude-dir=e2e
  [ "$status" -eq 1 ]
  [ -z "$output" ]

  # Positive control: the same grep without --exclude-dir=e2e finds scripts/etc/e2e/order.yaml
  run grep -rln RATE_LIMIT_ "${root}/scripts/etc" "${root}/services" "${root}/services-e2e-stripe"
  [ "$status" -eq 0 ]
  [ "$output" = "${root}/scripts/etc/e2e/order.yaml" ]
}
