#!/usr/bin/env bats

setup_file() {
  ROOT="$(pwd)"
  export ROOT
  [ -f "${ROOT}/scripts/etc/argocd/applicationsets/feature-flags.yaml" ]
  [ -f "${ROOT}/scripts/etc/argocd/projects/platform.yaml.tmpl" ]
  [ -f "${ROOT}/services/shopping-cart-basket/kustomization.yaml" ]
  RENDERED="${BATS_FILE_TMPDIR}/feature-flags-rendered.yaml"
  kubectl kustomize "${ROOT}/scripts/etc/feature-flags" > "${RENDERED}"
  [ -s "${RENDERED}" ]
  export RENDERED
  PROJECT="${BATS_FILE_TMPDIR}/platform.yaml"
  # envsubst must receive the variable name literally.
  # shellcheck disable=SC2016
  ARGOCD_NAMESPACE=cicd envsubst '$ARGOCD_NAMESPACE' < "${ROOT}/scripts/etc/argocd/projects/platform.yaml.tmpl" > "${PROJECT}"
  export PROJECT
}

@test "T1 feature-flags appset targets only the k3s-aws app clusters" {
  local file="${ROOT}/scripts/etc/argocd/applicationsets/feature-flags.yaml"
  [ "$(yq -r '.spec.generators[0].clusters.selector.matchLabels["k3d-manager/role"]' "$file")" = "app-cluster" ]
  [ "$(yq -o=json '.spec.generators[0].clusters.selector.matchExpressions' "$file" | jq -cS .)" = '[{"key":"k3d-manager/provider","operator":"In","values":["k3s-aws"]}]' ]
  grep -q '^    k3dm\.k3d\.io/rollout-stage: app-cluster$' "$file"
  [ "$(yq -r '.spec.goTemplate' "$file")" = "true" ]
  [ "$(yq -r '.spec.goTemplateOptions[0]' "$file")" = "missingkey=error" ]
  [ "$(yq -r '.spec.template.spec.source.path' "$file")" = "scripts/etc/feature-flags" ]
  [ "$(yq -r '.spec.template.spec.project' "$file")" = "platform" ]
  [ "$(yq -r '.spec.syncPolicy.preserveResourcesOnDeletion' "$file")" = "true" ]
  [ "$(yq -r '.spec.template.spec.syncPolicy.preserveResourcesOnDeletion' "$file")" = "null" ]
  [ "$(yq -r '.spec.template.spec.syncPolicy.automated.prune' "$file")" = "true" ]
  [ "$(yq -r '.spec.template.spec.syncPolicy.automated.selfHeal' "$file")" = "true" ]
  yq -r '.spec.template.spec.syncPolicy.syncOptions[]' "$file" | grep -qx 'ServerSideApply=true'
  yq -r '.spec.template.spec.syncPolicy.syncOptions[]' "$file" | grep -qx 'PruneLast=true'
  if yq -r '.spec.template.spec.syncPolicy.syncOptions[]' "$file" | grep -q 'CreateNamespace=true'; then return 1; fi
  [ "$(yq -r '.spec.template.spec.syncPolicy.retry.limit' "$file")" = "5" ]
  if grep -Fq ubuntu-k3s "$file"; then return 1; fi
}

@test "T2 stage 1 never reaches Hostinger or the hub" {
  local setfile="${ROOT}/scripts/etc/argocd/applicationsets/feature-flags.yaml"
  local basket="${ROOT}/services/shopping-cart-basket/kustomization.yaml"
  grep -q k3s-aws "$setfile"
  grep -q basket-feature-flags "$basket"
  yq -e '.spec.destinations[] | select(.namespace == "feature-flags" and .name == "ubuntu-k3s")' "$PROJECT" >/dev/null
  local offender
  offender="$(rg -l 'flagd|feature-flags' "${ROOT}/services" -g '*' | while IFS= read -r f; do [ "$f" = "$basket" ] || printf '%s\n' "$f"; done)"
  [ -z "$offender" ]
  [ "$(grep -c 'basket-feature-flags' "$basket")" -eq 1 ]
  if grep -q flagd "$basket"; then return 1; fi
  if grep -q k3s-hostinger "$setfile"; then return 1; fi
  if yq -e '.spec.destinations[] | select(.namespace == "feature-flags" and (.name == "ubuntu-hostinger" or .server == "https://kubernetes.default.svc"))' "$PROJECT" >/dev/null; then return 1; fi
}

@test "T3 flagd kustomization builds offline with a hashed flags ConfigMap" {
  local names cm
  names="$(yq -N -r 'select(.kind != null) | .kind + "/" + .metadata.name' "$RENDERED" | sort)"
  [ "$(printf '%s\n' "$names" | wc -l | tr -d ' ')" = "9" ]
  printf '%s\n' "$names" | grep -qx 'ConfigMap/basket-feature-flags'
  printf '%s\n' "$names" | grep -qx 'ConfigMap/flag-rollout-health-dashboard'
  printf '%s\n' "$names" | grep -qx 'ServiceMonitor/basket-flags-metrics'
  printf '%s\n' "$names" | grep -Eq '^ConfigMap/flagd-flags-[a-z0-9]{10}$'
  printf '%s\n' "$names" | grep -qx 'Deployment/flagd'
  printf '%s\n' "$names" | grep -qx 'Namespace/feature-flags'
  printf '%s\n' "$names" | grep -qx 'NetworkPolicy/flagd-ingress'
  printf '%s\n' "$names" | grep -qx 'Service/flagd'
  printf '%s\n' "$names" | grep -qx 'ServiceMonitor/flagd'
  cm="$(yq -N -r 'select(.kind == "ConfigMap") | .metadata.name | select(. != "basket-feature-flags" and . != "flag-rollout-health-dashboard")' "$RENDERED")"
  [[ "$cm" =~ ^flagd-flags-[a-z0-9]{10}$ ]]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.volumes[0].configMap.name' "$RENDERED")" = "$cm" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .metadata.namespace' "$RENDERED")" = "feature-flags" ]
  [ "$(yq -r 'select(.kind == "Service") | .metadata.namespace' "$RENDERED")" = "feature-flags" ]
  [ "$(yq -N -r 'select(.metadata.namespace != null and .metadata.name != "basket-feature-flags" and .metadata.name != "flag-rollout-health-dashboard" and .metadata.name != "basket-flags-metrics") | .metadata.namespace' "$RENDERED" | sort -u)" = "feature-flags" ]
  [ "$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "basket-feature-flags") | .metadata.namespace' "$RENDERED")" = "shopping-cart-apps" ]
}

@test "T4 flagd image is pinned by tag and digest" {
  local image
  image="$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].image' "$RENDERED")"
  [ -n "$image" ] && [ "$image" != null ]
  [ "$image" = "ghcr.io/open-feature/flagd:v0.19.0@sha256:ff8a3331927805db001af431d27580a404e3dbcdcc1b94426984c46f7564d808" ]
  if grep -q ':latest' "${ROOT}/scripts/etc/feature-flags"/*.yaml; then return 1; fi
  if yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[].image' "$RENDERED" | grep -v '@sha256:'; then return 1; fi
}

@test "T5 flagd is reachable only from shopping-cart-apps on 8013 and monitoring on 8014" {
  [ "$(yq -r 'select(.kind == "NetworkPolicy") | .spec.ingress | length' "$RENDERED")" = "2" ]
  [ "$(yq -r 'select(.kind == "NetworkPolicy") | .spec.ingress[] | ((.from | length) == 1 and (.ports | length) == 1 and .ports[0].protocol == "TCP" and (.from[0].namespaceSelector.matchLabels | keys | length) == 1 and ((.from[0].namespaceSelector.matchExpressions // []) | length == 0) and (.from[0].podSelector == null))' "$RENDERED" | grep -c '^true$')" = "2" ]
  local pairs
  pairs="$(yq -N -r 'select(.kind == "NetworkPolicy") | .spec.ingress[] | [.from[0].namespaceSelector.matchLabels["kubernetes.io/metadata.name"], (.ports[0].port | tostring)] | join(":")' "$RENDERED" | sed '/^$/d' | sort)"
  [ "$pairs" = "monitoring:8014
shopping-cart-apps:8013" ]
  [ "$(yq -r 'select(.kind == "NetworkPolicy") | .spec.policyTypes | join(",")' "$RENDERED")" = "Ingress" ]
  [ "$(yq -o=json 'select(.kind == "NetworkPolicy") | .spec.podSelector.matchLabels' "$RENDERED" | jq -cS .)" = '{"app.kubernetes.io/name":"flagd"}' ]
  [ "$(yq -o=json 'select(.kind == "Deployment") | .spec.template.metadata.labels' "$RENDERED" | jq -cS .)" = '{"app.kubernetes.io/name":"flagd"}' ]
  [ "$(yq -r 'select(.kind == "Service") | .spec.type' "$RENDERED")" = "ClusterIP" ]
  [ "$(yq -o=json 'select(.kind == "Service") | .spec.selector' "$RENDERED" | jq -cS .)" = '{"app.kubernetes.io/name":"flagd"}' ]
  [ "$(yq -r 'select(.kind == "Service") | .spec.ports[].port' "$RENDERED" | sort | tr '\n' ' ')" = "8013 8014 " ]
}

@test "T6 ServiceMonitor release label matches the ACG Prometheus release" {
  local expected actual
  expected="$(yq -r '.spec.generators[0].matrix.generators[1].list.elements[] | select(.chart == "kube-prometheus-stack") | .app' "${ROOT}/scripts/etc/argocd/applicationsets/observability-acg.yaml")"
  [ -n "$expected" ] && [ "$expected" != null ]
  actual="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .metadata.labels.release' "$RENDERED")"
  [ -n "$actual" ] && [ "$actual" != null ]
  [ "$expected" = "$actual" ]
  [ "$(yq -r 'select(.kind == "Service") | .metadata.labels["app.kubernetes.io/name"]' "$RENDERED")" = "flagd" ]
  [ "$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .spec.selector.matchLabels["app.kubernetes.io/name"]' "$RENDERED")" = "flagd" ]
  [ "$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .spec.endpoints[0].port' "$RENDERED")" = "metrics" ]
  [ "$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .spec.endpoints[0].path' "$RENDERED")" = "/metrics" ]
  [ "$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .spec.endpoints[0].interval' "$RENDERED")" = "30s" ]
}

@test "T7 flag file is valid v0 and defaults off" {
  local flags="${ROOT}/scripts/etc/feature-flags/flags.flagd.json"
  jq -e . "$flags" >/dev/null
  [ "$(jq '.flags | length' "$flags")" = "1" ]
  [ "$(jq -r '.flags | keys[0]' "$flags")" = "basket-cart-summary" ]
  [ "$(jq -r '.flags["basket-cart-summary"].state' "$flags")" = "ENABLED" ]
  [ "$(jq -cS '.flags["basket-cart-summary"].variants' "$flags")" = '{"off":false,"on":true}' ]
  [ "$(jq -r '.flags["basket-cart-summary"].defaultVariant' "$flags")" = "off" ]
}

@test "T8 basket overlay adds exactly one optional envFrom and nothing else" {
  local overlay="${ROOT}/services/shopping-cart-basket/kustomization.yaml"
  [ "$(yq -o=json 'keys | sort' "$overlay" | jq -c .)" = '["apiVersion","kind","patches","resources"]' ]
  [ "$(yq -o=json '.resources' "$overlay" | jq -c .)" = '["https://github.com/wilddog64/shopping-cart-basket//k8s/base?ref=main"]' ]
  [ "$(yq '.patches | length' "$overlay")" = "3" ]
  # Captured from m4-air, 2026-12-06.
  [ "$(yq -r '.patches[0].patch' "$overlay")" = "apiVersion: v1
kind: ServiceAccount
metadata:
  name: basket-service
imagePullSecrets:
  - name: ghcr-pull-secret" ]
  [ "$(yq -r '.patches[1].patch' "$overlay")" = "apiVersion: apps/v1
kind: Deployment
metadata:
  name: basket-service
spec:
  strategy:
    rollingUpdate:
      maxSurge: 0
      maxUnavailable: 1" ]
  [ "$(yq -o=json '.patches[2].target' "$overlay" | jq -cS .)" = '{"kind":"Deployment","name":"basket-service"}' ]
  local patch
  patch="$(yq -r '.patches[2].patch' "$overlay" | yq -o=json '.' | jq -cS .)"
  [ "$patch" = '{"apiVersion":"apps/v1","kind":"Deployment","metadata":{"name":"basket-service"},"spec":{"template":{"spec":{"containers":[{"envFrom":[{"configMapRef":{"name":"basket-feature-flags","optional":true}}],"name":"basket-service"}]}}}}' ]
  if grep -q FLAGD_ "$overlay"; then return 1; fi
}

@test "T9 platform AppProject allows feature-flags on the sandbox only" {
  [ "$(yq '[.spec.destinations[] | select(.namespace == "feature-flags")] | length' "$PROJECT")" = "1" ]
  [ "$(yq -r '.spec.destinations[] | select(.namespace == "feature-flags") | .name' "$PROJECT")" = "ubuntu-k3s" ]
  [ "$(yq -r '.spec.destinations[] | select(.namespace == "feature-flags") | .server' "$PROJECT")" = "null" ]
  if yq -e '.spec.destinations[] | select(.namespace == "feature-flags" and (.name == "ubuntu-hostinger" or .name == "ubuntu-gcp" or .name == "ubuntu-azure" or .server == "https://kubernetes.default.svc"))' "$PROJECT" >/dev/null; then return 1; fi
  yq -e '.spec.destinations[] | select(.namespace == "shopping-cart-apps" and .name == "ubuntu-k3s")' "$PROJECT" >/dev/null
  yq -e '.spec.destinations[] | select(.namespace == "monitoring" and .name == "ubuntu-k3s")' "$PROJECT" >/dev/null
}

@test "T10 basket-feature-flags ConfigMap points at flagd in shopping-cart-apps" {
  [ "$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "basket-feature-flags") | .metadata.namespace' "$RENDERED")" = "shopping-cart-apps" ]
  [ "$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "basket-feature-flags") | .data.FLAGD_HOST' "$RENDERED")" = "flagd.feature-flags.svc.cluster.local" ]
  [ "$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "basket-feature-flags") | .data.FLAGD_PORT' "$RENDERED")" = "8013" ]
  [ "$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "basket-feature-flags") | .data.FLAGD_PORT | tag' "$RENDERED")" = "!!str" ]
}

@test "T11 flagd runs non-root with a read-only root and management probes" {
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.securityContext.runAsNonRoot' "$RENDERED")" = "true" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.securityContext.runAsUser' "$RENDERED")" = "65532" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.securityContext.seccompProfile.type' "$RENDERED")" = "RuntimeDefault" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].securityContext.allowPrivilegeEscalation' "$RENDERED")" = "false" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].securityContext.readOnlyRootFilesystem' "$RENDERED")" = "true" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].securityContext.capabilities.drop[0]' "$RENDERED")" = "ALL" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].readinessProbe.httpGet.path' "$RENDERED")" = "/readyz" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].readinessProbe.httpGet.port' "$RENDERED")" = "8014" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].livenessProbe.httpGet.path' "$RENDERED")" = "/healthz" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].livenessProbe.httpGet.port' "$RENDERED")" = "8014" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].args | join(" ")' "$RENDERED")" = "start --uri file:/etc/flagd/flags.flagd.json" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].volumeMounts[0].mountPath' "$RENDERED")" = "/etc/flagd" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].volumeMounts[0].readOnly' "$RENDERED")" = "true" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].resources.requests.cpu' "$RENDERED")" = "10m" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].resources.requests.memory' "$RENDERED")" = "32Mi" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].resources.limits.cpu' "$RENDERED")" = "200m" ]
  [ "$(yq -r 'select(.kind == "Deployment") | .spec.template.spec.containers[0].resources.limits.memory' "$RENDERED")" = "128Mi" ]
}

@test "T12 rollout-health dashboard renders into monitoring with the sidecar label" {
  local name namespace label dashboard
  name="$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "flag-rollout-health-dashboard") | .metadata.name' "$RENDERED")"
  [ -n "$name" ] && [ "$name" != null ]
  [ "$name" = "flag-rollout-health-dashboard" ]
  [[ ! "$name" =~ -[a-z0-9]{10}$ ]] || false
  namespace="$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "flag-rollout-health-dashboard") | .metadata.namespace' "$RENDERED")"
  [ "$namespace" = "monitoring" ]
  label="$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "flag-rollout-health-dashboard") | .metadata.labels.grafana_dashboard' "$RENDERED")"
  [ -n "$label" ] && [ "$label" != null ]
  [ "$label" = "1" ]
  dashboard="$(yq -r 'select(.kind == "ConfigMap" and .metadata.name == "flag-rollout-health-dashboard") | .data["flag-rollout-health.json"]' "$RENDERED")"
  [ -n "$dashboard" ] && [ "$dashboard" != null ]
  printf '%s\n' "$dashboard" | jq -e '.uid == "flag-rollout-health"' >/dev/null
}

@test "T13 basket ServiceMonitor renders into shopping-cart-apps and selects the basket Service" {
  local namespace release flagd_release selector port flagd_namespace
  namespace="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "basket-flags-metrics") | .metadata.namespace' "$RENDERED")"
  [ "$namespace" = "shopping-cart-apps" ]
  release="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "basket-flags-metrics") | .metadata.labels.release' "$RENDERED")"
  [ -n "$release" ] && [ "$release" != null ]
  flagd_release="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .metadata.labels.release' "$RENDERED")"
  [ -n "$flagd_release" ] && [ "$flagd_release" != null ]
  [ "$release" = "$flagd_release" ]
  selector="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "basket-flags-metrics") | .spec.selector.matchLabels["app.kubernetes.io/name"]' "$RENDERED")"
  [ "$selector" = "basket-service" ]
  port="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "basket-flags-metrics") | .spec.endpoints[0].port' "$RENDERED")"
  [ "$port" = "http" ]
  flagd_namespace="$(yq -r 'select(.kind == "ServiceMonitor" and .metadata.name == "flagd") | .metadata.namespace' "$RENDERED")"
  [ "$flagd_namespace" = "feature-flags" ]
}
