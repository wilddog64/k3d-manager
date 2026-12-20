#!/usr/bin/env bats

setup() {
  bats_require_minimum_version 1.5.0
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${SCRIPT_DIR}/lib/foundation/scripts/lib/system.sh"
  eval "$(declare -f _run_command | sed '1s/_run_command/_real_run_command/')"
  eval "$(declare -f _helm | sed '1s/_helm/_real_helm/')"
  stub_run_command
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  eval "$(declare -f _argocd_ensure_servicemonitors | sed '1s/_argocd_ensure_servicemonitors/_real_argocd_ensure_servicemonitors/')"
  export K3DM_STATE_DIR="$BATS_TEST_TMPDIR/state"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  export CALLS="$BATS_TEST_TMPDIR/calls"
  : >"$CALLS"
  export APP_COUNT_FILE="$BATS_TEST_TMPDIR/app-count"
  printf '0\n' >"$APP_COUNT_FILE"
  export SLEEP_LOG="$BATS_TEST_TMPDIR/sleeps"
  : >"$SLEEP_LOG"
  _stub_helm_list() {
    printf '[{"app_version":"v3.5.5","chart":"%s","name":"argocd","namespace":"cicd","revision":"7","status":"deployed","updated":"fixture"}]' "${STUB_CHART-argo-cd-10.10.4}"
  }
  _stub_failed_image() {
    if [[ "${READ_IMAGES:-}" == unreadable ]]; then return 1; fi
    local image_number=0
    [[ ! -f "$BATS_TEST_TMPDIR/image-read-count" ]] || IFS= read -r image_number <"$BATS_TEST_TMPDIR/image-read-count"
    image_number=$((image_number + 1))
    printf '%s\n' "$image_number" >"$BATS_TEST_TMPDIR/image-read-count"
    if ((image_number <= ${FAIL_IMAGE_COUNT:-5})); then printf 'quay.io/argoproj/argocd:v3.5.13'; else printf 'quay.io/argoproj/argocd:v3.5.5'; fi
  }
  _stub_read_helm_values() {
    local values_path="$1" copy_path="$2"
    if [[ ! -f "$values_path" || ! -s "$values_path" ]]; then
      printf 'Error: open %s: no such file or directory\n' "$values_path" >&2
      return 1
    fi
    cat "$values_path" >"$copy_path"
  }
  _kubectl() {
    printf 'kubectl %s\n' "$*" >>"$CALLS"
    case "$*" in
      *config\ current-context*) printf '%s\n' "${STUB_CONTEXT:-k3d-k3d-cluster}" ;;
      *get\ --raw=/readyz*) return 0 ;;
      *get\ crd\ servicemonitors.monitoring.coreos.com*) [[ "${STUB_SM_CRD:-0}" == 1 ]] ;;
      *apply\ --server-side\ --dry-run=server*)
        printf '%s\n' "$@" >"$BATS_TEST_TMPDIR/trial-apply-args"
        if [[ "$*" == *"-f -"* ]]; then
          cat >"$BATS_TEST_TMPDIR/applied-document.yaml"
          printf '%s\n' 'kubectl command failed' >&2
          if [[ "${TRIAL_FAIL:-}" == connection ]]; then
            printf '%s\n' 'The connection to the server 127.0.0.1:9 was refused - did you specify the right host or port?' >&2
          elif grep -q 'name: argocd-rbac-cm' "$BATS_TEST_TMPDIR/applied-document.yaml"; then
            printf '%s\n' 'error: Apply failed with 1 conflict: conflict with "kubectl-client-side-apply" using v1: .data.policy.csv' >&2
          else
            printf '%s\n' 'error: Apply failed with 2 conflicts: conflicts with "externalsecrets.external-secrets.io/argocd-oidc-secret":' '- .metadata.labels.app.kubernetes.io/component' '- .metadata.labels.app.kubernetes.io/instance' >&2
          fi
          printf '%s\n' 'Please review the fields above--they currently have other managers. Here' '* If you intend to manage all of these fields, please re-run the apply' '  command with the `--force-conflicts` flag.' >&2
          return 1
        fi
        if [[ "${TRIAL_FAIL:-}" == conflict ]]; then
          printf '%s\n' 'kubectl command failed' 'error: Apply failed with 2 conflicts: conflicts with "externalsecrets.external-secrets.io/argocd-oidc-secret":' '- .metadata.labels.app.kubernetes.io/component' '- .metadata.labels.app.kubernetes.io/instance' 'error: Apply failed with 1 conflict: conflict with "kubectl-client-side-apply" using v1: .data.policy.csv' 'Please review the fields above--they currently have other managers. Here' '* If you intend to manage all of these fields, please re-run the apply' '  command with the `--force-conflicts` flag.' >&2
          return 1
        elif [[ "${TRIAL_FAIL:-}" == connection ]]; then
          printf '%s\n' 'kubectl command failed' 'The connection to the server 127.0.0.1:9 was refused - did you specify the right host or port?' >&2
          return 1
        fi
        printf 'trial apply\n' >>"$CALLS" ;;
      *get\ deployment/argocd-server*)
        if [[ "${FAIL_HELM:-0}" != 1 ]]; then
          if [[ "${OLD_WORKLOAD:-}" == argocd-server ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_SERVER_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi
          return 0
        fi
        _stub_failed_image ;;
      *get\ deployment\ argocd-server*) printf '%s' "${RUNNING_IMAGE-quay.io/argoproj/argocd:v3.5.5}" ;;
      *get\ deployment/argocd-repo-server*)
        if [[ "${FAIL_HELM:-0}" == 1 ]]; then _stub_failed_image; return $?; fi
        if [[ "${OLD_WORKLOAD:-}" == argocd-repo-server ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_REPO_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment/argocd-applicationset-controller*)
        if [[ "${FAIL_HELM:-0}" == 1 ]]; then _stub_failed_image; return $?; fi
        if [[ "${OLD_WORKLOAD:-}" == argocd-applicationset-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_APPSET_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment/argocd-notifications-controller*)
        if [[ "${FAIL_HELM:-0}" == 1 ]]; then _stub_failed_image; return $?; fi
        if [[ "${OLD_WORKLOAD:-}" == argocd-notifications-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_NOTIFICATIONS_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ statefulset/argocd-application-controller*)
        if [[ "${FAIL_HELM:-0}" == 1 ]]; then _stub_failed_image; return $?; fi
        if [[ "${OLD_WORKLOAD:-}" == argocd-application-controller ]]; then printf 'quay.io/argoproj/argocd:v3.5.5'; else printf '%s' "${VERIFY_CONTROLLER_IMAGE-${VERIFY_IMAGE-quay.io/argoproj/argocd:v3.5.13}}"; fi ;;
      *get\ deployment\ argocd-dex-server*) [[ "${DEX_EXISTS:-0}" == 1 ]] && printf 'deployment/argocd-dex-server'; return 0 ;;
      *rollout\ status\ deployment/argocd-dex-server*) [[ "${DEX_EXISTS:-0}" == 1 && "${DEX_NOT_READY:-0}" != 1 ]] ;;
      *get\ applications.argoproj.io*)
        printf 'app-get\n' >>"$CALLS"
        local app_count
        IFS= read -r app_count <"$APP_COUNT_FILE"
        app_count=$((app_count + 1))
        printf '%s\n' "$app_count" >"$APP_COUNT_FILE"
        if [[ -n "${RECOVER_AFTER_READ:-}" && "$app_count" -gt 1 && "$app_count" -lt "$RECOVER_AFTER_READ" ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"OutOfSync"},"health":{"status":"Degraded"}}}]}'
        elif [[ -n "${RECOVER_AFTER_READ:-}" && "$app_count" -ge "$RECOVER_AFTER_READ" ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"Synced"},"health":{"status":"Healthy"}}}]}'
        elif [[ "${DROP_APPS:-0}" == 1 && "$app_count" -gt 1 ]]; then
          printf '{"items":[]}'
        elif [[ "${DEGRADE_APPS:-0}" == 1 && "$app_count" -gt 1 ]]; then
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"OutOfSync"},"health":{"status":"Degraded"}}}]}'
        else
          printf '{"items":[{"metadata":{"name":"demo"},"status":{"sync":{"status":"Synced"},"health":{"status":"Healthy"}}}]}'
        fi ;;
      *rollout\ status*) return 0 ;;
      *) return 0 ;;
    esac
  }
  # Helm v4.3.3 list shape captured read only on m4, 2026-12-19.
  _helm() {
    printf 'helm' >>"$CALLS"
    printf ' %q' "$@" >>"$CALLS"
    printf '\n' >>"$CALLS"
    case "$*" in
      status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}' ;;
      history*) [[ "${HISTORY_FAIL:-0}" != 1 ]] || return 1; if [[ -n "${HISTORY_JSON:-}" ]]; then printf '%s' "$HISTORY_JSON"; else printf '[{"revision":7,"status":"deployed","chart":"argo-cd-10.10.4"}]'; fi ;;
      list*)
        [[ "${LIST_FAIL:-0}" != 1 ]] || return 1
        if [[ "${STUB_LIST_JSON+x}" ]]; then printf '%s' "$STUB_LIST_JSON"; else _stub_helm_list; fi ;;
      show\ chart*) printf 'apiVersion: v2\nappVersion: "%s"\n' "${APP_VERSION-v3.5.13}" ;;
      template*)
        printf '%s\n' "$@" >"$BATS_TEST_TMPDIR/template-args"
        local arg_index arg values_path=""
        local -a template_argv=("$@")
        for ((arg_index = 0; arg_index < ${#template_argv[@]}; arg_index++)); do
          arg="${template_argv[$arg_index]}"
          if [[ "$arg" == --values && $((arg_index + 1)) -lt ${#template_argv[@]} ]]; then
            values_path="${template_argv[$((arg_index + 1))]}"
            if [[ -n "${TEMPLATE_VALUES_COPY:-}" ]]; then
              _stub_read_helm_values "$values_path" "$TEMPLATE_VALUES_COPY" || return 1
            else
              _stub_read_helm_values "$values_path" "$BATS_TEST_TMPDIR/template-values-text" || return 1
            fi
          fi
        done
        [[ "${TEMPLATE_MODE:-normal}" != empty ]] || return 0
        cat <<'YAML'
apiVersion: v1
kind: Secret
metadata:
  name: argocd-secret
data:
  canary: c2VjcmV0
---
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-rbac-cm
data:
  canary: hidden
YAML
        [[ "${TEMPLATE_MODE:-normal}" != fail ]] || return 1
        ;;
      get\ manifest*)
        [[ "${MANIFEST_UNREADABLE:-0}" != 1 ]] || return 1
        cat <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: argocd-server
spec:
  template:
    spec:
      containers:
        - name: argocd-server
          image: quay.io/argoproj/argocd:${MANIFEST_IMAGE:-v3.5.5}
YAML
        ;;
      repo\ update*) return 0 ;;
      upgrade*)
        local previous_arg="" upgrade_arg
        for upgrade_arg in "$@"; do
          if [[ "$previous_arg" == --values ]]; then
            printf '%s\n' "$upgrade_arg" >"$BATS_TEST_TMPDIR/upgrade-values-path"
            _stub_read_helm_values "$upgrade_arg" "$BATS_TEST_TMPDIR/upgrade-values-text" || return 1
          fi
          previous_arg="$upgrade_arg"
        done
        [[ "${FAIL_HELM:-0}" != 1 ]] ;;
    esac
  }
  _argocd_ensure_servicemonitors() { :; }
  export ARGOCD_HELM_CHART_VERSION=10.10.5 ARGOCD_IMAGE_TAG=v3.5.13 ARGOCD_UPGRADE_SETTLE_SECONDS=0
}

@test "pin is nonempty and deploy path pins chart" {
  run grep -F 'ARGOCD_HELM_CHART_VERSION="10.10.5"' "${BATS_TEST_DIRNAME}/../../etc/argocd/vars.sh"
  [ "$status" -eq 0 ]
}

@test "dry run snapshots baseline and trial-applies without upgrade" {
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"helm upgrade --install"* ]]
  run grep -E '^helm upgrade' "$CALLS"
  [ "$status" -eq 1 ]
  run grep -F -- '--dry-run=server' "$CALLS"
  [ "$status" -eq 0 ]
  run grep -c 'apply --server-side --dry-run=server' "$CALLS"
  [ "$output" -eq 1 ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
  [ -n "$(find "$K3DM_STATE_DIR" -name before.json -type f -print -quit)" ]
}

@test "trial apply conflict stops before helm upgrade and reports the owner" {
  export TRIAL_FAIL=conflict
  run argocd_upgrade
  [ "$status" -eq 1 ]
  [[ "$output" == *"argocd-oidc-secret"* ]]
  [[ "$output" == *"Apply failed with 2 conflicts"* ]]
  [[ "$output" != *"error: Apply failed with"* ]]
  [[ "$output" == *"metadata.labels.app.kubernetes.io/instance"* ]]
  [[ "$output" != *"--force-conflicts"* ]]
  [[ "$output" == *"Secret/argocd-secret:"* ]]
  [[ "$output" == *"ConfigMap/argocd-rbac-cm:"* ]]
  [[ "$output" == *"nothing was changed; give both writers the same value, then run the command again"* ]]
  [[ "$output" != *"kubectl command failed"* ]]
  [[ "$output" != *"Please review"* ]]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 1 ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "dry run trial conflict stops before printing the upgrade command" {
  export TRIAL_FAIL=conflict
  run argocd_upgrade --dry-run
  [ "$status" -eq 1 ]
  [[ "$output" == *"argocd-oidc-secret"* ]]
  [[ "$output" != *"helm upgrade --install"* ]]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 1 ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "template and trial apply failures do not leak rendered chart or temp files" {
  local mode
  for mode in fail empty; do
    export TEMPLATE_MODE="$mode"
    run argocd_upgrade
    [ "$status" -eq 1 ]
    [[ "$output" != *"canary"* ]]
    run grep '^helm upgrade' "$CALLS"
    [ "$status" -eq 1 ]
    run grep -E 'apply --server-side' "$CALLS"
    [ "$status" -eq 1 ]
    [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
    : >"$CALLS"
    rm -rf "$K3DM_STATE_DIR"
  done
  unset TEMPLATE_MODE
  export TRIAL_FAIL=connection
  run argocd_upgrade
  [ "$status" -eq 1 ]
  [[ "$output" == *"connection to the server 127.0.0.1:9 was refused"* ]]
  [[ "$output" != *"kubectl command failed"* ]]
  [[ "$output" != *"canary"* ]]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 1 ]
  run grep -E 'apply --server-side' "$CALLS"
  [ "$status" -eq 0 ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "trial template and apply arguments match for every CRD and image-tag combination" {
  local crd tag values_copy="$BATS_TEST_TMPDIR/rendered-values-copy" values_file values_path apply_path
  local -a expected_template expected_apply
  for crd in 0 1; do
    for tag in unset set; do
      export STUB_SM_CRD="$crd" TEMPLATE_VALUES_COPY="$values_copy"
      if [[ "$tag" == unset ]]; then export ARGOCD_IMAGE_TAG=''; else export ARGOCD_IMAGE_TAG=v3.5.13; fi
      : >"$CALLS"
      values_file=""
      _argocd_render_values values_file || false
      _argocd_upgrade_trial_apply argocd cicd 10.10.5 "$values_file" || false
      rm -f "$values_file"
      values_path="$(awk 'last == "--values" { print; exit } { last=$0 }' "$BATS_TEST_TMPDIR/template-args")"
      apply_path="$(tail -n 1 "$BATS_TEST_TMPDIR/trial-apply-args")"
      expected_template=(template argocd argo/argo-cd -n cicd --version 10.10.5 --is-upgrade --no-hooks --set-string "configs.cm.url=${ARGOCD_PUBLIC_URL:-}" --set-string 'redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false')
      if [[ "$tag" == set ]]; then expected_template+=(--set-string global.image.tag=v3.5.13); fi
      expected_template+=(--values "$values_path")
      if [[ "$crd" == 1 ]]; then expected_template+=(--api-versions monitoring.coreos.com/v1); fi
      printf '%s\n' "${expected_template[@]}" >"$BATS_TEST_TMPDIR/expected-template-args"
      expected_apply=(--no-exit -n cicd apply --server-side --dry-run=server --field-manager=helm -f "$apply_path")
      printf '%s\n' "${expected_apply[@]}" >"$BATS_TEST_TMPDIR/expected-apply-args"
      cmp "$BATS_TEST_TMPDIR/expected-template-args" "$BATS_TEST_TMPDIR/template-args"
      cmp "$BATS_TEST_TMPDIR/expected-apply-args" "$BATS_TEST_TMPDIR/trial-apply-args"
      grep -Fq '$oidc.keycloak.clientSecret' "$values_copy"
      [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
    done
  done
}

@test "failed release can be retried using its last deployed history revision" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.5"},{"revision":5,"status":"failed","chart":"argo-cd-10.10.5"}]'
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13 STUB_CHART=argo-cd-10.10.5
  run argocd_upgrade
  [[ "$output" != *"could not read deployed revision"* ]] || { printf '%s\n' "$output"; false; }
  [ "$status" -eq 0 ] || { printf 'status=%s output=%s\n' "$status" "$output"; false; }
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
  run grep -E '"revision"[[:space:]]*:[[:space:]]*4' "$K3DM_STATE_DIR"/argocd-upgrade/*/metadata.json
  [ "$status" -eq 0 ]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 0 ]
  local template_values upgrade_values
  template_values="$(awk 'last == "--values" { print; exit } { last=$0 }' "$BATS_TEST_TMPDIR/template-args")"
  IFS= read -r upgrade_values <"$BATS_TEST_TMPDIR/upgrade-values-path"
  [ "$template_values" = "$upgrade_values" ]
  cmp "$BATS_TEST_TMPDIR/template-values-text" "$BATS_TEST_TMPDIR/upgrade-values-text"
}

@test "failed release without an earlier deployed revision is refused" {
  export HISTORY_JSON='[{"revision":5,"status":"failed","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing release state 'failed'"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "pending-upgrade release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"pending-upgrade","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending revision"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "pending-install release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"pending-install","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending revision"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "pending-rollback release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"pending-rollback","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending revision"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "uninstalling release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"uninstalling","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending revision"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "uninstalled release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"uninstalled","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing release state 'uninstalled'"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "superseded release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"superseded","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing release state 'superseded'"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "unknown release state is refused" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"unknown","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing release state 'unknown'"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "pending history entry is refused even when newest is deployed" {
  export HISTORY_JSON='[{"revision":4,"status":"pending-upgrade","chart":"argo-cd-10.10.4"},{"revision":5,"status":"deployed","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending revision"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "helm history command failure is refused" {
  export HISTORY_FAIL=1
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm history failed"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "equal target exits without helm upgrade" {
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13
  export STUB_CHART=argo-cd-10.10.5
  _helm() {
    case "$*" in status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":8}' ;; history*) printf '[{"revision":8,"status":"deployed","chart":"argo-cd-10.10.5"}]' ;; list*) _stub_helm_list ;; show\ chart*) printf 'appVersion: "v3.5.13"\n' ;; repo\ update*) return 0 ;; esac
  }
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at 10.10.5"* ]]
}

@test "unknown version and unreachable context stop before upgrade" {
  _helm() { case "$*" in status*) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}' ;; history*) printf '[{"revision":7,"status":"deployed"}]' ;; list*) _stub_helm_list ;; repo\ update*) return 0 ;; show\ chart*) return 1 ;; esac; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
  _kubectl() { return 1; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
}

@test "older target is refused without downgrade flag" {
  export HISTORY_JSON='[{"revision":7,"status":"deployed","chart":"argo-cd-10.10.6"}]'
  run argocd_upgrade --to 10.10.5
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing downgrade 10.10.6 -> 10.10.5"* ]]
  run grep -E 'helm upgrade|kubectl .*apply' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "upgrade writes after snapshot and invokes chart deploy helper" {
  run argocd_upgrade
  [ "$status" -eq 0 ]
  grep -q '^helm upgrade' "$CALLS"
  [ -n "$(find "$K3DM_STATE_DIR" -name after.json -type f -print -quit)" ]
  [ -n "$(find "$K3DM_STATE_DIR" -name metadata.json -type f -print -quit)" ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "degraded baseline Application fails postcheck and prints rollback hint" {
  export DEGRADE_APPS=1
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
  [[ "$output" == *"demo"* ]]
  [ -n "$(find "$K3DM_STATE_DIR" -name after.json -type f -print -quit)" ]
}

@test "a context other than the hub stops before any helm call" {
  STUB_CONTEXT=sandbox-acg run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"is not the hub"* ]]
  run grep -E '^helm ' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "an Application missing after the upgrade fails the postcheck" {
  DROP_APPS=1 run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *'"name": "demo"'* ]]
  [[ "$output" == *"Missing"* ]]
  [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
}

@test "same chart with a newer image upgrades and passes the image flag" {
  export STUB_CHART=argo-cd-10.10.5 RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5
  export HISTORY_JSON='[{"revision":8,"status":"deployed","chart":"argo-cd-10.10.5"}]'
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
  run grep '^helm upgrade' "$CALLS"
  [[ "$output" == *"global.image.tag=v3.5.13"* ]]
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at"* ]]
  run ! grep '^helm upgrade' "$CALLS"
}

@test "failed history uses deployed revision and chart for metadata and downgrade checks" {
  export HISTORY_JSON='[{"revision":4,"status":"deployed","chart":"argo-cd-10.10.4"},{"revision":5,"status":"failed","chart":"argo-cd-10.10.6"}]'
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep '^helm upgrade' "$CALLS"
  [ "$status" -eq 0 ]
  local metadata_file
  metadata_file="$(find "$K3DM_STATE_DIR" -name metadata.json -type f -print -quit)"
  [ "$(jq -r '.revision' "$metadata_file")" = 4 ]
  [ "$(jq -r '.chart_version' "$metadata_file")" = 10.10.4 ]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "helm errors report five, two, zero and unreadable images with the real rollback image last" {
  local count last_line
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.13
  for count in 5 2 0; do
    export FAIL_HELM=1 FAIL_IMAGE_COUNT="$count" MANIFEST_IMAGE=v3.5.5
    rm -f "$BATS_TEST_TMPDIR/image-read-count"
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"${count} of 5 parts already run v3.5.13"* ]] || { printf 'expected count=%q, output=%q\n' "$count" "$output"; false; }
    [[ "$output" == *"fix the cause and run the command again"* ]]
    last_line="$(tail -n 1 <<<"$output")"
    [[ "$last_line" == *"restores chart 10.10.4 and v3.5.5; this brings back the older version"* ]]
    [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
    : >"$CALLS"
    rm -rf "$K3DM_STATE_DIR"
  done
  export READ_IMAGES=unreadable
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"images could not be read"* ]]
  last_line="$(tail -n 1 <<<"$output")"
  [[ "$last_line" == *"restores chart 10.10.4 and v3.5.5; this brings back the older version"* ]]
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "no override uses the chart's own version" {
  export ARGOCD_IMAGE_TAG='' APP_VERSION=v3.5.5 STUB_CHART=argo-cd-10.10.5
  export HISTORY_JSON='[{"revision":8,"status":"deployed","chart":"argo-cd-10.10.5"}]'
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at"* ]]
  export APP_VERSION=v3.5.7 VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.7
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
  run grep '^helm upgrade' "$CALLS"
  [[ "$output" != *"global.image.tag"* ]]
}

@test "an older image is refused without --allow-downgrade" {
  export STUB_CHART=argo-cd-10.10.5 RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.14
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing image downgrade"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  : >"$CALLS"
  run argocd_upgrade --allow-downgrade
  [ "$status" -eq 0 ]
  run grep -c '^helm upgrade' "$CALLS"
  [ "$output" -eq 1 ]
}

@test "an override older than the target chart is refused" {
  export APP_VERSION=v3.6.6
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"older than target chart appVersion"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  export APP_VERSION=v3.5.7
  : >"$CALLS"
  run argocd_upgrade
  [ "$status" -eq 0 ]
}

@test "an invalid or unreadable version stops before helm upgrade" {
  local bad_tag
  for bad_tag in latest v3.5 'v3.5.13;x' 'v3.5.13@sha256:abc'; do
    export ARGOCD_IMAGE_TAG="$bad_tag"
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"invalid ARGOCD_IMAGE_TAG"* ]]
    run ! grep '^helm upgrade' "$CALLS"
    : >"$CALLS"
  done
  export ARGOCD_IMAGE_TAG=v3.5.13 RUNNING_IMAGE=
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"valid running Argo CD image tag"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  : >"$CALLS"
  export RUNNING_IMAGE=quay.io/argoproj/argocd:v3.5.5 APP_VERSION=
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"valid chart appVersion"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  export ARGOCD_IMAGE_TAG=latest
  : >"$CALLS"
  run _argocd_helm_deploy_release 0 1
  [ "$status" -ne 0 ]
  run ! grep '^helm upgrade' "$CALLS"
  run _real_argocd_ensure_servicemonitors
  [ "$status" -ne 0 ]
  run ! grep '^helm ' "$CALLS"
}

@test "the final check fails when a workload still runs the old image" {
  local workload
  for workload in argocd-server argocd-repo-server argocd-applicationset-controller argocd-notifications-controller argocd-application-controller; do
    export OLD_WORKLOAD="$workload" VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.13
    run argocd_upgrade
    [ "$status" -ne 0 ]
    [[ "$output" == *"postcheck failed"* ]]
    [[ "$output" == *"helm rollback argocd 7 -n cicd"* ]]
    : >"$CALLS"
    rm -rf "$K3DM_STATE_DIR"
  done
  unset OLD_WORKLOAD
  export VERIFY_IMAGE=quay.io/argoproj/argocd:v3.5.13
  run argocd_upgrade
  [ "$status" -eq 0 ]
}

@test "dry run shows the image flag and changes nothing" {
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"global.image.tag=v3.5.13"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
  export ARGOCD_IMAGE_TAG=
  : >"$CALLS"
  run argocd_upgrade --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"global.image.tag"* ]]
  run ! grep '^helm upgrade' "$CALLS"
  [[ -z "$(find "$TMPDIR" -mindepth 1 -print -quit)" ]]
}

@test "an upgrade without Dex completes" {
  export DEX_EXISTS=0 ARGOCD_UPGRADE_SETTLE_SECONDS=2
  run argocd_upgrade
  [ "$status" -eq 0 ]
  export DEX_EXISTS=1 DEX_NOT_READY=0
  : >"$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  export DEX_NOT_READY=1
  : >"$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm rollback"* ]]
}

@test "a failed helm upgrade is reported with the way back" {
  local fake_bin="$BATS_TEST_TMPDIR/fake-bin"
  mkdir -p "$fake_bin"
  cat >"$fake_bin/helm" <<'EOF'
#!/bin/sh
case "$1" in
  version) printf 'v3.14.0\n' ;;
  status) printf '{"name":"argocd","namespace":"cicd","info":{"status":"deployed"},"version":7}\n' ;;
  history) printf '[{"revision":7,"status":"deployed","chart":"argo-cd-10.10.4"}]\n' ;;
  list) printf '[{"app_version":"v3.5.5","chart":"argo-cd-10.10.4","name":"argocd","namespace":"cicd","revision":"7","status":"deployed","updated":"fixture"}]\n' ;;
  repo) exit 0 ;;
  show) printf 'apiVersion: v2\nappVersion: "v3.5.13"\n' ;;
  template)
    values_path=''
    previous=''
    for arg in "$@"; do
      if [ "$previous" = --values ]; then values_path="$arg"; fi
      previous="$arg"
    done
    [ -n "$values_path" ] && [ -s "$values_path" ] || { printf 'Error: open %s: no such file or directory\n' "$values_path" >&2; exit 1; }
    printf 'kind: ConfigMap\n' ;;
  upgrade)
    values_path=''
    previous=''
    for arg in "$@"; do
      if [ "$previous" = --values ]; then values_path="$arg"; fi
      previous="$arg"
    done
    [ -n "$values_path" ] && [ -s "$values_path" ] || { printf 'Error: open %s: no such file or directory\n' "$values_path" >&2; exit 1; }
    exit 1 ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$fake_bin/helm"
  export PATH="$fake_bin:$PATH"
  _helm() { _real_helm "$@"; }
  _run_command() { _real_run_command "$@"; }
  _argocd_ensure_servicemonitors() { : >"$BATS_TEST_TMPDIR/servicemonitors-called"; }
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"rollback argocd 7 -n cicd"* ]]
  [[ "$output" != *"completed"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/servicemonitors-called" ]
}

@test "the ServiceMonitor step still gets the values file" {
  local info_file="$BATS_TEST_TMPDIR/service-monitor-input"
  _argocd_ensure_servicemonitors() {
    [[ -s "$1" ]] || return 1
    printf '%s\n' "$1" >"$info_file"
  }
  run _argocd_helm_deploy_release 1 1
  [ "$status" -eq 0 ]
  local values_file
  IFS= read -r values_file <"$info_file"
  [ -s "$info_file" ]
  [ ! -e "$values_file" ]
  _argocd_ensure_servicemonitors() { exit 1; }
  run _argocd_helm_deploy_release 1 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"ServiceMonitor ensure failed; continuing"* ]]
}

@test "empty helm history is refused before any trial apply" {
  export HISTORY_JSON='[]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm history is empty"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "non-JSON helm history is refused before any trial apply" {
  export HISTORY_JSON='not-json'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"helm history is empty"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "history without a readable deployed chart is refused before any trial apply" {
  export HISTORY_JSON='[{"revision":1,"status":"deployed","chart":"other-1.2.3"}]'
  run argocd_upgrade
  [ "$status" -ne 0 ]
  [[ "$output" == *"could not read deployed chart version"* ]]
  run grep -E '^helm upgrade|apply --server-side' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "a healthy upgrade does not wait for the settle time" {
  export ARGOCD_UPGRADE_SETTLE_SECONDS=60
  sleep() {
    printf '%s\n' "$*" >>"$SLEEP_LOG"
    SECONDS=$((SECONDS + ${1:-0}))
  }
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" != *"jq: error"* ]]
  [ ! -s "$SLEEP_LOG" ]

  export RECOVER_AFTER_READ=4
  printf '0\n' >"$APP_COUNT_FILE"
  : >"$SLEEP_LOG" "$CALLS"
  rm -rf "$K3DM_STATE_DIR"
  run argocd_upgrade
  [ "$status" -eq 0 ]
  [[ "$output" != *"jq: error"* ]]
  [ -s "$SLEEP_LOG" ]
  local app_reads
  IFS= read -r app_reads <"$APP_COUNT_FILE"
  [ "$app_reads" -eq 4 ]
}
