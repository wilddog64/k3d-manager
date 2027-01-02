#!/usr/bin/env bats

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  TEMPLATE="${ROOT}/scripts/etc/prometheus/alertmanager.yaml.tmpl"
}

@test "urgent route has its own fast timing and leaves default critical routes unchanged" {
  run yq -r '.route.routes[] | select(.receiver == "urgent") | .group_wait + " " + .group_interval + " " + .repeat_interval' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "30s 5m 4h" ]
  run yq -r '.route.routes[] | select(.receiver == "urgent") | .matchers[0]' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "delivery = urgent" ]
  run yq -r '.route.group_wait + " " + .route.group_interval + " " + .route.repeat_interval' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "5m 2h 24h" ]
  run yq -r '.route.routes[] | select(.receiver == "sms-critical") | .group_interval' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "5m" ]
  run yq -r '.route.routes[] | select(.receiver == "sms-critical") | has("group_wait")' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
  run yq -r '.route.routes[] | select(.receiver == "sms-critical") | has("repeat_interval")' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
  run yq -r '.route.routes[] | select(.receiver == "platform-warning" and (.matchers | length) == 2) | has("group_interval")' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "false" ]
  run yq -r '.route.routes[] | select(.matchers[0] == "severity = warning") | .group_wait + " " + .group_interval + " " + .repeat_interval' "${TEMPLATE}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "10m 6h 72h" ]
}

@test "critical and urgent receivers keep SMS, add resolved mail and leave two optional Slack placeholders" {
  local receiver
  for receiver in sms-critical urgent; do
    run yq -r ".receivers[] | select(.name == \"${receiver}\") | [.email_configs[].to] | join(\" \")" "${TEMPLATE}"
    [ "${status}" -eq 0 ]
    [ "${output}" = '${ALERTMANAGER_SMS_GATEWAY} ${ALERTMANAGER_GMAIL_FROM}' ]
    run yq -r ".receivers[] | select(.name == \"${receiver}\") | .email_configs[].send_resolved" "${TEMPLATE}"
    [ "${status}" -eq 0 ]
    [ "${output}" = $'true\ntrue' ]
  done
  [ "$(grep -Fc '# slack for urgent alerts' "${TEMPLATE}")" -eq 2 ]
  run grep -F 'slack_configs:' "${TEMPLATE}"
  [ "${status}" -eq 1 ]
}

@test "optional Slack fragment is a valid isolated receiver block" {
  local fragment="${ROOT}/scripts/etc/prometheus/alertmanager-urgent-slack.yaml.tmpl"
  run yq -r '.slack_configs[0].send_resolved' "${fragment}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "true" ]
  run grep -E 'alertname|Status|summary|description' "${fragment}"
  [ "${status}" -eq 0 ]
}

@test "Make exposes the separate Slack secret writer" {
  run make -n -s -C "${ROOT}" alertmanager-slack-secret
  [ "${status}" -eq 0 ]
  [[ "${output}" != "make: *** No rule to make target"* ]]
}

@test "Slack secret writer rejects invalid pipe input before any external write" {
  local stub_dir="${BATS_TEST_TMPDIR}/writer-bin" calls="${BATS_TEST_TMPDIR}/writer-calls"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<SH
#!/bin/sh
printf called >> "${calls}-kubectl"
printf dG9rZW4=
SH
  cat > "${stub_dir}/curl" <<SH
#!/bin/sh
printf called >> "${calls}"
SH
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  local good='https://hooks.' bad_http="http://hooks." other_host='https://elsewhere.invalid/services/ABC' prefix='https://hooks.' quoted='https://hooks.'
  good+="slack.com/services/ABC/DEF/GHI"
  bad_http+="slack.com/services/ABC"
  prefix+="slack.com/services"
  quoted+="slack.com/services/A'B"
  bad=("" "${bad_http}" "${other_host}" "${prefix}" "${quoted}" "${good}"$'\nextra')
  local value
  for value in "${bad[@]}"; do
    run bash -c 'printf %s "$1" | PATH="$2:$PATH" make -s -C "$3" alertmanager-slack-secret' _ "${value}" "${stub_dir}" "${ROOT}"
    [ "${status}" -ne 0 ]
    if [ -n "${value}" ]; then [[ "${output}" != *"${value}"* ]]; fi
  done
  [ ! -e "${calls}" ]
  [ ! -e "${calls}-kubectl" ]
}

@test "Slack secret writer accepts a pipe without printing or passing the URL in arguments" {
  local stub_dir="${BATS_TEST_TMPDIR}/writer-good-bin" calls="${BATS_TEST_TMPDIR}/writer-good-calls"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${WRITER_ARG_LOG}"
printf dG9rZW4=
SH
  cat > "${stub_dir}/curl" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >> "${WRITER_ARG_LOG}"
printf x >> "${WRITER_CALLS}"
SH
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  local good='https://hooks.'
  good+="slack.com/services/ABC/DEF/GHI"
  run bash -c 'printf %s "$1" | PATH="$2:$PATH" WRITER_ARG_LOG="$3" WRITER_CALLS="$4" make -s -C "$5" alertmanager-slack-secret' _ "${good}" "${stub_dir}" "${BATS_TEST_TMPDIR}/args" "${calls}" "${ROOT}"
  [ "${status}" -eq 0 ]
  [ "$(wc -c < "${calls}" | tr -d ' ')" -eq 1 ]
  [[ "${output}" != *"${good}"* ]]
  run grep -F "${good}" "${BATS_TEST_TMPDIR}/args"
  [ "${status}" -eq 1 ]
}

@test "Hub renderer keeps Slack optional and ACG never reads it, with tracing restored" {
  local stub_dir="${BATS_TEST_TMPDIR}/render-bin" hub_config="${BATS_TEST_TMPDIR}/hub.yaml" acg_config="${BATS_TEST_TMPDIR}/acg.yaml" curl_args="${BATS_TEST_TMPDIR}/curl-args" kube_args="${BATS_TEST_TMPDIR}/kube-args" warnings="${BATS_TEST_TMPDIR}/warnings"
  mkdir -p "${stub_dir}"
  cat > "${stub_dir}/kubectl" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *"get secret vault-root"*) printf dG9rZW4= ;;
  *"create secret generic alertmanager-smtp-secret"*)
    for arg in "$@"; do case "$arg" in --from-file=alertmanager.yaml=*) cp "${arg#--from-file=alertmanager.yaml=}" "${CONFIG_CAPTURE}" ;; esac; done
    printf 'apiVersion: v1\n'
    ;;
  *"apply"*) cat >/dev/null ;;
esac
SH
  cat > "${stub_dir}/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CURL_ARGS}"
case "$*" in
  *alertmanager-slack*) printf '%s' "${SLACK_JSON}" ;;
  *k3d-manager/alertmanager*) printf '%s' '{"data":{"data":{"gmail_from":"alerts@example.invalid","gmail_app_pw":"MAIL-SENTINEL","sms_gateway":"1234567890@example.invalid"}}}' ;;
esac
SH
  chmod +x "${stub_dir}/kubectl" "${stub_dir}/curl"
  local good='https://hooks.'
  good+="slack.com/services/ABC/DEF/GHI"
  local slack_json
  slack_json="{\"data\":{\"data\":{\"url\":\"${good}\"}}}"
  run env PATH="${stub_dir}:${PATH}" OBSERVABILITY_PLUGIN="${ROOT}/scripts/plugins/observability.sh" \
    SLACK_JSON="${slack_json}" CURL_ARGS="${curl_args}" HUB_CAPTURE="${hub_config}" ACG_CAPTURE="${acg_config}" KUBE_ARGS="${kube_args}" WARN_LOG="${warnings}" \
    bash -c '
      _info() { :; }; _warn() { printf "%s\\n" "$*" >> "${WARN_LOG}"; }
      _kubectl() {
        printf "%s\n" "$*" >> "${KUBE_ARGS}"
        case "$*" in
          *"get secret vault-root"*) printf dG9rZW4= ;;
          *"create secret generic alertmanager-smtp-secret"*)
            local capture="${HUB_CAPTURE}"
            [[ "$*" == *"--context k3d-k3d-cluster"* ]] || capture="${ACG_CAPTURE}"
            for arg in "$@"; do case "$arg" in --from-file=alertmanager.yaml=*) cp "${arg#--from-file=alertmanager.yaml=}" "$capture" ;; esac; done
            printf manifest ;;
          *"apply"*) cat >/dev/null ;;
        esac
      }
      export PLUGINS_DIR=/nonexistent SCRIPT_DIR="${1}"
      source "${OBSERVABILITY_PLUGIN}"
      set -x
      _observability_apply_alertmanager_config k3d-k3d-cluster >/dev/null
      cp "${HUB_CAPTURE}" "${HUB_CAPTURE}.good"
      [[ $- == *x* ]]
      _observability_apply_alertmanager_config ubuntu-hostinger >/dev/null
      [[ $- == *x* ]]
      _observability_apply_alertmanager_config ubuntu-k3s >/dev/null
      [[ $- == *x* ]]
      no_entry='{"data":{"data":{}}}'
      empty='{"data":{"data":{"url":""}}}'
      http='http://hooks.'; http+="slack.com/services/ABC"
      other='https://other.invalid/services/ABC'
      prefix='https://hooks.'; prefix+="slack.com/services"
      quoted="https://hooks."; quoted+="slack.com/services/A$(printf "\\x27")B"
      newline="https://hooks."; newline+="slack.com/services/ABC\\nmore"
      case_index=0
      for bad in "$no_entry" "$empty" "$http" "$other" "$prefix" "$quoted" "$newline"; do
        case_index=$((case_index + 1))
        if [[ "$bad" == *'"data"'* ]]; then SLACK_JSON="$bad"
        else SLACK_JSON="{\"data\":{\"data\":{\"url\":\"${bad}\"}}}"
        fi
        _observability_apply_alertmanager_config k3d-k3d-cluster >/dev/null
        if grep -q slack_configs "${HUB_CAPTURE}"; then printf "invalid case accepted\n" >&2; exit 1; fi
        [[ $- == *x* ]]
      done
    ' _ "${ROOT}/scripts"
  [ "${status}" -eq 0 ] || { printf '%s\\n' "${output}"; false; }
  [[ "${output}" != *"${good}"* ]]
  [[ "${output}" != *"MAIL-SENTINEL"* ]]
  [[ "${output}" != *"token"* ]]
  run grep -F "${good}" "${curl_args}"
  [ "${status}" -eq 1 ]
  run grep -F "${good}" "${kube_args}"
  [ "${status}" -eq 1 ]
  grep -F "${good}" "${hub_config}.good" >/dev/null
  [ "$(grep -c 'slack_configs:' "${hub_config}.good")" -eq 2 ]
  run grep -F 'slack_configs:' "${hub_config}"
  [ "${status}" -eq 1 ]
  run grep -F 'slack_configs:' "${acg_config}"
  [ "${status}" -eq 1 ]
  [ "$(grep -c 'alertmanager-slack' "${curl_args}")" -eq 8 ]
  [ "$(wc -l < "${warnings}" | tr -d ' ')" -eq 7 ]
  [ "$(grep -c 'critical and urgent alerts will use mail and text message only' "${warnings}")" -eq 7 ]
  yq '.' "${hub_config}" >/dev/null
  yq '.' "${acg_config}" >/dev/null
}
