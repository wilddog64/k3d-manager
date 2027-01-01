#!/usr/bin/env bats

setup() {
  ETC_DIR="${BATS_TEST_DIRNAME}/../../etc"
  OBSERVABILITY_PLUGIN="${OBSERVABILITY_PLUGIN:-${BATS_TEST_DIRNAME}/../../plugins/observability.sh}"
}

@test "kube-prometheus-stack values point Alertmanager at the SMTP secret" {
  local values
  for values in \
    "${ETC_DIR}/helm/observability/kube-prometheus-stack-values.yaml" \
    "${ETC_DIR}/helm/observability/kube-prometheus-stack-acg-values.yaml"; do
    run yq -r '.alertmanager.alertmanagerSpec.configSecret' "${values}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "alertmanager-smtp-secret" ]

    run yq -r '.alertmanager.alertmanagerSpec.useExistingSecret' "${values}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "true" ]

    run yq -r '.alertmanager.configSecret' "${values}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "null" ]
  done
}

@test "Grafana ServiceMonitors carry the release label Prometheus selects" {
  local values expected
  for values in \
    "${ETC_DIR}/helm/observability/kube-prometheus-stack-values.yaml" \
    "${ETC_DIR}/helm/observability/kube-prometheus-stack-acg-values.yaml"; do
    expected="$(basename "${values}" | sed 's/-values.yaml//' | sed 's/^kube-prometheus-stack$/kube-prometheus-stack/' | sed 's/^kube-prometheus-stack-acg$/acg-kube-prometheus-stack/')"
    run yq -r '.grafana.serviceMonitor.labels.release' "${values}"
    [ "${status}" -eq 0 ]
    [ "${output}" = "${expected}" ]
  done
}

@test "Alertmanager routes Trivy critical CVE alerts to null before SMS" {
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"

  run yq -r '.route.routes[0].matchers[0]' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "alertname = TrivyCriticalVulnerabilityDetected" ]

  run yq -r '.route.routes[0].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "null" ]

  run yq -r '.route.routes[3].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "sms-critical" ]
}

@test "Alertmanager sends ACG sandbox criticals to email, not SMS" {
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"

  run yq -r '.route.routes[2].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "platform-warning" ]

  run yq -r '.route.routes[2].matchers[]' "${tmpl}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"severity = critical"* ]]
  [[ "${output}" == *'cluster =~ "acg|ubuntu-k3s"'* ]]

  run yq -r '.route.routes[3].matchers[0]' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "severity = critical" ]

  run yq -r '.route.routes[3].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "sms-critical" ]
}

@test "Alertmanager amtool routes ACG sandbox criticals to email" {
  command -v amtool >/dev/null 2>&1 || skip "amtool is not installed"

  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"
  local rendered="${BATS_TEST_TMPDIR}/alertmanager.yaml"
  env ALERTMANAGER_GMAIL_FROM=a@example.com \
    ALERTMANAGER_GMAIL_APP_PW=x \
    ALERTMANAGER_SMS_GATEWAY=1234567890@example.com \
    envsubst < "${tmpl}" > "${rendered}"

  run amtool config routes test --config.file="${rendered}" severity=critical cluster=ubuntu-k3s
  [ "${status}" -eq 0 ]
  [ "${output}" = "platform-warning" ]

  run amtool config routes test --config.file="${rendered}" severity=critical cluster=acg
  [ "${status}" -eq 0 ]
  [ "${output}" = "platform-warning" ]

  run amtool config routes test --config.file="${rendered}" severity=critical cluster=hub
  [ "${status}" -eq 0 ]
  [ "${output}" = "sms-critical" ]

  run amtool config routes test --config.file="${rendered}" delivery=urgent severity=critical cluster=hub
  [ "${status}" -eq 0 ]
  [ "${output}" = "urgent" ]

  run amtool config routes test --config.file="${rendered}" delivery=urgent severity=critical cluster=acg
  [ "${status}" -eq 0 ]
  [ "${output}" = "urgent" ]

  run amtool config routes test --config.file="${rendered}" alertname=TrivyCriticalVulnerabilityDetected severity=critical cluster=hub
  [ "${status}" -eq 0 ]
  [ "${output}" = "null" ]
}

@test "Alertmanager amtool routes HubKineCompactionStalled to email" {
  command -v amtool >/dev/null 2>&1 || skip "amtool is not installed"
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"
  local rendered="${BATS_TEST_TMPDIR}/alertmanager.yaml"
  env ALERTMANAGER_GMAIL_FROM=a@example.com \
    ALERTMANAGER_GMAIL_APP_PW=x \
    ALERTMANAGER_SMS_GATEWAY=1234567890@example.com \
    envsubst < "${tmpl}" > "${rendered}"
  run amtool config routes test --config.file="${rendered}" alertname=HubKineCompactionStalled group=hermes severity=warning cluster=hub
  [ "${status}" -eq 0 ]
  [ "${output}" = "platform-warning" ]
}

@test "Alertmanager routes KubeJobFailed to platform-warning" {
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"

  run yq -r '.route.routes[4].matchers[0]' "${tmpl}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"KubeJobFailed"* ]]

  run yq -r '.route.routes[4].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "platform-warning" ]
}

@test "Alertmanager platform-warning has a non-empty recipient after envsubst" {
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"
  local rendered="${BATS_TEST_TMPDIR}/alertmanager.yaml"

  run env ALERTMANAGER_GMAIL_FROM=operator@example.com envsubst < "${tmpl}"
  [ "${status}" -eq 0 ]
  printf '%s\n' "${output}" > "${rendered}"

  run yq -r '.receivers[] | select(.name == "platform-warning") | .email_configs[0].to' "${rendered}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "operator@example.com" ]
}

@test "Alertmanager keeps the critical route before platform-warning" {
  local tmpl="${ETC_DIR}/prometheus/alertmanager.yaml.tmpl"

  run yq -r '.route.routes[3].receiver + " " + .route.routes[4].receiver' "${tmpl}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "sms-critical platform-warning" ]
}

@test "make alertmanager-secret rejects empty input without calling Vault" {
  local stub_dir="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_dir}"
  printf '#!/bin/sh\nprintf dG9rZW4=\n' > "${stub_dir}/kubectl"
  printf '#!/bin/sh\nexit 1\n' > "${stub_dir}/security"
  printf '#!/bin/sh\ntouch "%s/curl-called"\n' "${BATS_TEST_TMPDIR}" > "${stub_dir}/curl"
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/security" "${stub_dir}/curl"

  run env PATH="${stub_dir}:${PATH}" make -s -C "${BATS_TEST_DIRNAME}/../../.." alertmanager-secret < /dev/null
  [ "${status}" -ne 0 ]
  [[ "${output}" == *"unresolved:"* ]]
  [[ "${output}" == *"gmail_from"* ]]
  [[ "${output}" == *"gmail_app_pw"* ]]
  [[ "${output}" == *"sms_gateway"* ]]
  [ ! -e "${BATS_TEST_TMPDIR}/curl-called" ]
}

@test "observability treats empty Alertmanager Vault values as absent" {
  run grep -c 'all(v) or sys.exit(1)' "${BATS_TEST_DIRNAME}/../../plugins/observability.sh"
  [ "${status}" -eq 0 ]
  [ "${output}" = "1" ]
}

@test "Alertmanager config helper applies the secret without exposing the password" {
  local stub_dir="${BATS_TEST_TMPDIR}/bin" log="${BATS_TEST_TMPDIR}/kubectl.log"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${KUBECTL_LOG}"
if [[ "$*" == *"get secret vault-root"* ]]; then
  printf 'dG9rZW4='
elif [[ "$*" == *"apply"* ]]; then
  cat >/dev/null
fi
EOF
  cat > "${stub_dir}/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s' '{"data":{"data":{"gmail_from":"a@example.invalid","gmail_app_pw":"SENTINEL-PW","sms_gateway":"s@example.invalid"}}}'
EOF
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  run env PATH="${stub_dir}:${PATH}" KUBECTL_LOG="${log}" OBSERVABILITY_PLUGIN="${OBSERVABILITY_PLUGIN}" \
    bash -c '
      _info() { :; }
      _warn() { :; }
      _kubectl() { kubectl "$@"; }
      export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1/scripts"
      source "${OBSERVABILITY_PLUGIN}"
      _observability_apply_alertmanager_config ctx-x
    ' _ "${BATS_TEST_DIRNAME}/../../.."
  [ "${status}" -eq 0 ]
  [[ "$(cat "${log}")" == *"create secret generic alertmanager-smtp-secret --context ctx-x"* ]]
  [[ "${output}" != *"SENTINEL-PW"* ]]
}

@test "missing Alertmanager Vault secret fails the helper and public command" {
  local stub_dir="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"get secret vault-root"* ]]; then printf 'dG9rZW4='; fi
EOF
  cat > "${stub_dir}/curl" <<'EOF'
#!/usr/bin/env bash
exit 22
EOF
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  run env PATH="${stub_dir}:${PATH}" OBSERVABILITY_PLUGIN="${OBSERVABILITY_PLUGIN}" \
    bash -c '
      _info() { :; }
      _warn() { :; }
      _kubectl() { kubectl "$@"; }
      export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1/scripts"
      source "${OBSERVABILITY_PLUGIN}"
      _observability_apply_alertmanager_config ctx-x && exit 1
      observability_alertmanager_config && exit 1
      true
    ' _ "${BATS_TEST_DIRNAME}/../../.."
  [ "${status}" -eq 0 ]
}

@test "Alertmanager config helper does not leak credentials into the calling shell" {
  local stub_dir="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"get secret vault-root"* ]]; then printf 'dG9rZW4='; fi
EOF
  cat > "${stub_dir}/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s' '{"data":{"data":{"gmail_from":"a@example.invalid","gmail_app_pw":"SENTINEL-PW","sms_gateway":"s@example.invalid"}}}'
EOF
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  run env PATH="${stub_dir}:${PATH}" OBSERVABILITY_PLUGIN="${OBSERVABILITY_PLUGIN}" \
    bash -c '
      unset ALERTMANAGER_GMAIL_APP_PW
      _info() { :; }
      _warn() { :; }
      _kubectl() { kubectl "$@"; }
      export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1/scripts"
      source "${OBSERVABILITY_PLUGIN}"
      declare -F _observability_apply_alertmanager_config >/dev/null || exit 1
      _observability_apply_alertmanager_config ctx-x >/dev/null
      [[ -z "${ALERTMANAGER_GMAIL_APP_PW+x}" ]]
    ' _ "${BATS_TEST_DIRNAME}/../../.."
  [ "${status}" -eq 0 ]
}

@test "Alertmanager template has one render site" {
  run grep -c 'alertmanager.yaml.tmpl' "${OBSERVABILITY_PLUGIN}"
  [ "${status}" -eq 0 ]
  [ "${output}" -eq 1 ]
}

@test "make alertmanager-config invokes the public command" {
  run make -n -s -C "${BATS_TEST_DIRNAME}/../../.." alertmanager-config
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"observability_alertmanager_config"* ]]
}

@test "public Alertmanager config command accepts only hub and Hostinger contexts" {
  run bash -c '
    _info() { :; }
    _warn() { :; }
    _err() { printf "%s\\n" "$*" >&2; }
    source "$1"
    _observability_apply_alertmanager_config() { printf "APPLY:%s:%s\\n" "$1" "${2:-}"; }
    observability_alertmanager_config
    observability_alertmanager_config ""
    observability_alertmanager_config k3d-k3d-cluster
    observability_alertmanager_config ubuntu-hostinger || exit 30
    if observability_alertmanager_config other; then exit 11; fi
    if observability_alertmanager_config k3d-k3d-cluster extra; then exit 12; fi
  ' _ "${OBSERVABILITY_PLUGIN}"
  [ "${status}" -eq 0 ]
  [ "$(grep -c '^APPLY:k3d-k3d-cluster:' <<<"${output}")" -eq 3 ]
  [[ "${output}" == *"APPLY:ubuntu-hostinger: on Hostinger"* ]]
  [[ "${output}" == *"must be k3d-k3d-cluster or ubuntu-hostinger"* ]]
}

@test "Hostinger Alertmanager config has email and SMS but never Slack; hub keeps Slack" {
  local capture="${BATS_TEST_TMPDIR}/rendered.yaml" calls="${BATS_TEST_TMPDIR}/calls.log"
  [ "${capture}" = "${BATS_TEST_TMPDIR}/rendered.yaml" ] || false
  run bash -c '
    _info() { :; }
    _warn() { :; }
    _err() { :; }
    _kubectl() {
      printf "kubectl:%s\\n" "$*" >> "$CALLS"
      if [[ "$*" == *"get secret vault-root"* ]]; then printf dG9rZW4=; return; fi
      if [[ "$*" == *"--from-file=alertmanager.yaml="* ]]; then
        local _arg _file
        for _arg in "$@"; do [[ "$_arg" == --from-file=alertmanager.yaml=* ]] && _file="${_arg##*=}"; done
        cat "$_file" > "$CAPTURE"
      fi
      if [[ "$*" == *"apply"* ]]; then cat >/dev/null; fi
    }
    curl() {
      printf "curl:%s\\n" "$*" >> "$CALLS"
      if [[ "$*" == *alertmanager-slack* ]]; then
        printf "%s" '\''{"data":{"data":{"url":"https://hooks.slack.com/services/T000/B000/secret"}}}'\''
      else
        printf "%s" '\''{"data":{"data":{"gmail_from":"operator@example.invalid","gmail_app_pw":"SENTINEL-PW","sms_gateway":"555@example.invalid"}}}'\''
      fi
    }
    export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1/scripts" CAPTURE="$2" CALLS="$3"
    source "$4"
    observability_alertmanager_config ubuntu-hostinger || { cat "$CALLS" >&2; exit 30; }
    [[ "$(grep -c "^kubectl:apply " "$CALLS")" == 1 ]] || exit 24
    grep -q "^kubectl:apply .*--context ubuntu-hostinger " "$CALLS" || exit 25
    if grep -q "^curl:.*alertmanager-slack" "$CALLS"; then exit 26; fi
    critical="$(awk "/^  - name:/ { inside = (\$3 == \"sms-critical\") } inside" "$CAPTURE")"
    grep -q "to: .*operator@example.invalid" <<<"$critical" || exit 20
    grep -q "to: .*555@example.invalid" <<<"$critical" || exit 21
    if grep -q "slack_configs:\|hooks.slack.com" "$CAPTURE"; then exit 22; fi
    observability_alertmanager_config || { cat "$CALLS" >&2; exit 31; }
    grep -q "hooks.slack.com/services/T000/B000/secret" "$CAPTURE" || exit 23
    grep -q "^curl:.*alertmanager-slack" "$CALLS" || exit 27
    [[ "$(grep -c "^kubectl:apply .*--context k3d-k3d-cluster " "$CALLS")" == 1 ]] || exit 28
  ' _ "${BATS_TEST_DIRNAME}/../../.." "${capture}" "${calls}" "${OBSERVABILITY_PLUGIN}"
  [ "${status}" -eq 0 ]
  grep -q -- "--context ubuntu-hostinger" "${calls}"
  grep -q -- "--context k3d-k3d-cluster" "${calls}"
  [[ "${output}" != *"SENTINEL-PW"* ]]
  [[ "${output}" != *"operator@example.invalid"* ]]
  [[ "${output}" != *"555@example.invalid"* ]]
  if grep -Eq "SENTINEL-PW|dG9rZW4|operator@example.invalid|555@example.invalid" "${calls}"; then false; fi
}

@test "invalid context and extra arguments reach neither Vault nor a cluster" {
  local calls="${BATS_TEST_TMPDIR}/calls.log"
  run bash -c '
    _info() { :; }; _warn() { :; }; _err() { :; }
    _kubectl() { printf called >> "$CALLS"; }
    curl() { printf called >> "$CALLS"; }
    export PLUGINS_DIR=/nonexistent SCRIPT_DIR="$1/scripts" CALLS="$2"
    source "$3"
    for wrong in "x; touch marker" ubuntu-k3s ubuntu-hostinger-2 k3d-other k3d-k3d-cluster-2 " ubuntu-hostinger"; do
      observability_alertmanager_config "$wrong" && exit 10
    done
    observability_alertmanager_config ubuntu-hostinger extra && exit 11
    [[ ! -e "$CALLS" ]]
  ' _ "${BATS_TEST_DIRNAME}/../../.." "${calls}" "${OBSERVABILITY_PLUGIN}"
  [ "${status}" -eq 0 ]
  [ ! -e "${calls}" ]
}

@test "make forwards CONTEXT as one quoted argument and hostile values cannot execute" {
  local root="${BATS_TEST_DIRNAME}/../../.." scratch="${BATS_TEST_TMPDIR}/make-standin" marker="${BATS_TEST_TMPDIR}/marker" expected
  [ -d "${root}/scripts" ] || false
  run make -n -s -C "${root}" alertmanager-config
  [ "${status}" -eq 0 ]
  [ "${output}" = './scripts/k3d-manager observability_alertmanager_config' ]
  [[ "${output}" != *"observability_alertmanager_config \"\$CONTEXT\""* ]]
  run make -n -s -C "${root}" alertmanager-config CONTEXT=ubuntu-hostinger
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"observability_alertmanager_config \"\$CONTEXT\""* ]]

  mkdir -p "${scratch}/scripts"
  cp "${root}/Makefile" "${scratch}/Makefile"
  cat > "${scratch}/scripts/k3d-manager" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$#" > "$ARGUMENTS_FILE"
printf '%s\n' "$@" >> "$ARGUMENTS_FILE"
EOF
  chmod +x "${scratch}/scripts/k3d-manager"
  [[ "${scratch}/" == "${BATS_TEST_TMPDIR}/"* ]]
  [ "${scratch}/scripts/k3d-manager" = "${BATS_TEST_TMPDIR}/make-standin/scripts/k3d-manager" ]

  run env -u CONTEXT ARGUMENTS_FILE="${BATS_TEST_TMPDIR}/args" make -s -C "${scratch}" alertmanager-config
  [ "${status}" -eq 0 ]
  expected=$'1\nobservability_alertmanager_config'
  [ "$(cat "${BATS_TEST_TMPDIR}/args")" = "${expected}" ]
  run env ARGUMENTS_FILE="${BATS_TEST_TMPDIR}/args" make -s -C "${scratch}" alertmanager-config CONTEXT=ubuntu-hostinger
  [ "${status}" -eq 0 ]
  expected=$'2\nobservability_alertmanager_config\nubuntu-hostinger'
  [ "$(cat "${BATS_TEST_TMPDIR}/args")" = "${expected}" ]
  run env CONTEXT=ubuntu-hostinger ARGUMENTS_FILE="${BATS_TEST_TMPDIR}/args" make -s -C "${scratch}" alertmanager-config
  [ "${status}" -eq 0 ]
  [ "$(cat "${BATS_TEST_TMPDIR}/args")" = "${expected}" ]

  local hostile
  # shellcheck disable=SC2016
  for hostile in "x; touch ${marker}" '$(touch MARKER)' '`touch MARKER`' '$(shell touch MARKER)'; do
    hostile="${hostile//MARKER/${marker}}"
    run env CONTEXT="${hostile}" ARGUMENTS_FILE="${BATS_TEST_TMPDIR}/args" make -s -C "${scratch}" alertmanager-config
    [ "${status}" -eq 0 ]
    expected="2
observability_alertmanager_config
${hostile}"
    if [ "$(cat "${BATS_TEST_TMPDIR}/args")" != "${expected}" ]; then
      printf 'make argument was not preserved literally: %s\nactual arguments:\n%s\n' "${hostile}" "$(cat "${BATS_TEST_TMPDIR}/args")"
      false
    fi
    [ ! -e "${marker}" ]
    # make expands $(...) in its own arguments before any recipe; whoever types them can run anything already
    [[ "${hostile}" == *'$('* ]] && continue
    run env ARGUMENTS_FILE="${BATS_TEST_TMPDIR}/args" make -s -C "${scratch}" alertmanager-config "CONTEXT=${hostile}"
    [ "${status}" -eq 0 ]
    if [ "$(cat "${BATS_TEST_TMPDIR}/args")" != "${expected}" ]; then
      printf 'make argument was not preserved literally: %s\nactual arguments:\n%s\n' "${hostile}" "$(cat "${BATS_TEST_TMPDIR}/args")"
      false
    fi
    [ ! -e "${marker}" ]
  done
}
