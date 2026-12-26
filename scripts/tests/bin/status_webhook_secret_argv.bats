#!/usr/bin/env bats
# shellcheck disable=SC1091,SC2016,SC2034,SC2317,SC2329

setup() {
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/bin/*}" && pwd)"
  REAL_BASH="$(command -v bash)" REAL_XXD="$(command -v xxd)" REAL_TR="$(command -v tr)"
  REAL_BASE64="$(command -v base64)" REAL_PYTHON3="$(command -v python3)" REAL_OPENSSL="$(command -v openssl)" REAL_MAKE="$(command -v make)" REAL_NODE="$(command -v node)"
  TEST_ROOT="${BATS_TEST_TMPDIR}/secret-argv" STUB_BIN="${BATS_TEST_TMPDIR}/secret-argv/bin"
  mkdir -p "${STUB_BIN}" "${TEST_ROOT}/wrangler" "${TEST_ROOT}/home" "${TEST_ROOT}/tmp" "${TEST_ROOT}/home/Library/LaunchAgents"
  export HOME="${TEST_ROOT}/home" TMPDIR="${TEST_ROOT}/tmp" TEST_ROOT STUB_BIN ROOT
  cp "${BATS_TEST_DIRNAME}/../../../workers/slack-relay/package.json" "${BATS_TEST_DIRNAME}/../../../workers/slack-relay/package-lock.json" "${TEST_ROOT}/wrangler/"
  export K3DM_WRANGLER_DIR="${TEST_ROOT}/wrangler"
  export REAL_NODE
  export REAL_BASH REAL_XXD REAL_TR REAL_BASE64 REAL_PYTHON3 REAL_OPENSSL REAL_MAKE
  export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 all_proxy=http://127.0.0.1:9 no_proxy='' NO_PROXY=''
  export HTTP_PROXY="${http_proxy}" HTTPS_PROXY="${https_proxy}" ALL_PROXY="${all_proxy}" ARGOCD_HOST=argocd.invalid
  export STUB_LOG="${TEST_ROOT}/argv.log" SECURITY_STORE="${TEST_ROOT}/keychain" SECURITY_INPUT="${TEST_ROOT}/security.stdin"
  export CURL_LOG="${TEST_ROOT}/curl.log" CURL_HEADERS="${TEST_ROOT}/headers" Npx_INPUT="${TEST_ROOT}/npx.stdin"
  : >"${STUB_LOG}"; : >"${CURL_LOG}"; : >"${CURL_HEADERS}"
  [[ "${HOME}" == "${TEST_ROOT}"/* && "${TMPDIR}" == "${TEST_ROOT}"/* ]] || return 1
  [[ "${K3DM_AGENT_LOAD:-1}" != 0 || "${HOME}" == "${TEST_ROOT}"/* ]] || return 1

  for tool in xxd tr base64 openssl python3; do
    case "${tool}" in xxd) real="${REAL_XXD}";; tr) real="${REAL_TR}";; base64) real="${REAL_BASE64}";; openssl) real="${REAL_OPENSSL}";; python3) real="${REAL_PYTHON3}";; esac
    cat >"${STUB_BIN}/${tool}" <<EOF
#!/usr/bin/env bash
printf '%s\\0' '${tool}' "\$@" >>"\${STUB_LOG}"
exec '${real}' "\$@"
EOF
    chmod +x "${STUB_BIN}/${tool}"
  done
  cat >"${STUB_BIN}/security" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' security "$@" >>"${STUB_LOG}"
if [[ "${1:-}" == -i ]]; then
  cat >"${SECURITY_INPUT}"
  IFS= read -r line <"${SECURITY_INPUT}"
  count=0; [[ ! -f "${SECURITY_STORE}.write-count" ]] || count="$(cat "${SECURITY_STORE}.write-count")"; count=$((count+1)); printf %s "$count" >"${SECURITY_STORE}.write-count"
  [[ "${SECURITY_MODE:-ok}" != refuse && "${SECURITY_FAIL_INDEX:-0}" != "$count" ]] || exit 45
  [[ "${SECURITY_MODE:-ok}" != ignore ]] || exit 0
  hex="${line##* -X }"
  service="${line#*-s }"; service="${service%% *}"
  account="${line#*-a }"; account="${account%% *}"
  printf '%s' "${hex}" | "${REAL_XXD}" -r -p >"${SECURITY_STORE}.${service}.${account}"
  exit 0
fi
if [[ "$*" == *' -w '* && "$1" == add-generic-password ]]; then exit 2; fi
if [[ "$1" == add-generic-password ]]; then exit 2; fi
if [[ "$1" == find-generic-password ]]; then
  service=''; account=''; prev=''
  for arg in "$@"; do
    [[ "$prev" != -s ]] || service="$arg"
    [[ "$prev" != -a ]] || account="$arg"
    prev="$arg"
  done
  file="${SECURITY_STORE}.${service}.${account}"
  [[ -f "$file" ]] || exit 44
  if [[ "${*: -1}" == -w ]]; then cat "$file"; fi
  exit 0
fi
exit 0
STUB
  cat >"${STUB_BIN}/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' curl "$@" >>"${STUB_LOG}"
printf '%s\0' "$@" >"${CURL_LOG}.last"
n=0; while IFS= read -r _ < /dev/null; do :; done
for file in "${CURL_HEADERS}".*; do [[ -e "$file" ]] && n=$((n+1)); done
n=$((n+1)); header=''; code=200; out=''; prev=''; want_code=0
for arg in "$@"; do
  [[ "$prev" != -H ]] || { case "$arg" in @*) header="${arg#@}";; esac; }
  [[ "$prev" != -w ]] || { [[ "$arg" != '%{http_code}' ]] || want_code=1; }
  [[ "$prev" != -o ]] || out="$arg"
  prev="$arg"
done
if [[ -n "$header" && -r "$header" ]]; then cat "$header" >"${CURL_HEADERS}.${n}"; else : >"${CURL_HEADERS}.${n}"; fi
if [[ "${CURL_MODE:-ok}" == codes ]]; then case "$n" in 1|2) code=404;; *) code=200;; esac; fi
if [[ "${CURL_MODE:-ok}" == reject-first && "$n" == 1 ]]; then exit 22; fi
[[ -z "$out" || "$out" == /dev/null ]] || printf '%s\n' '{"services":[{"name":"Worker","ok":true,"detail":"HTTP 200"}]}' >"$out"
if [[ $want_code -eq 1 ]]; then printf '%s' "$code"; elif [[ "$out" != /dev/null ]]; then printf '%s\n' '{"services":[{"name":"Worker","ok":true,"detail":"HTTP 200"}]}'; fi
exit 0
STUB
  cat >"${STUB_BIN}/python3" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' python3 "$@" >>"${STUB_LOG}"
code="${2:-}"
case "$code" in
  *api/v1/account/hermes/token*) printf 'argocd-hermes-token-sentinel\n';;
  *api/v1/applications*) printf '{\"items\":[]}';;
  *k3d-manager/alertmanager*) exit 0;;
  *) exec "${REAL_PYTHON3}" "$@";;
esac
STUB
  chmod +x "${STUB_BIN}/python3"
  for tool in gh launchctl make npm node sleep; do
    cat >"${STUB_BIN}/${tool}" <<EOF
#!/usr/bin/env bash
printf '%s\\0' '${tool}' "\$@" >>"\${STUB_LOG}"
EOF
    case "${tool}" in
      gh) printf 'exit 1\n' >>"${STUB_BIN}/${tool}";;
      launchctl) cat >>"${STUB_BIN}/${tool}" <<'STUB'
[[ "${1:-}" != print ]]
STUB
      ;;
      make) printf 'exit 0\n' >>"${STUB_BIN}/${tool}";;
      sleep) printf 'exit 0\n' >>"${STUB_BIN}/${tool}";;
      npm) cat >>"${STUB_BIN}/${tool}" <<'STUB'
[[ "${CLOUDFLARE_API_TOKEN+x}" != x ]] || exit 1
mkdir -p "${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin"
: >"${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin/wrangler.js"
STUB
      ;;
      node) cat >>"${STUB_BIN}/${tool}" <<'STUB'
printf '%s\0' npx "$@" >>"${STUB_LOG}"
n=0; for f in "${Npx_INPUT}."*; do [[ -e "$f" ]] && n=$((n+1)); done
n=$((n+1)); cat >"${Npx_INPUT}.${n}"
exit 0
STUB
      ;;
    esac
    chmod +x "${STUB_BIN}/${tool}"
  done
  cat >"${STUB_BIN}/argocd" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' argocd "$@" >>"${STUB_LOG}"
exit 2
STUB
  cat >"${STUB_BIN}/kubectl" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' kubectl "$@" >>"${STUB_LOG}"
printf 'ZmFrZS12YXVsdC10b2tlbg=='
STUB
  chmod +x "${STUB_BIN}/kubectl" "${STUB_BIN}/security" "${STUB_BIN}/curl" "${STUB_BIN}/argocd"
  export PATH="${STUB_BIN}:${PATH}"
  for tool in security curl npm node gh launchctl argocd; do [ "$(command -v "$tool")" = "${STUB_BIN}/${tool}" ] || return 1; done
  [ "$(command -v make)" = "${STUB_BIN}/make" ] || return 1

}

assert_argv_clean() {
  local secret="$1" hex b64
  hex="$(printf '%s' "${secret}" | "${REAL_XXD}" -p | "${REAL_TR}" -d '\n')"
  b64="$(printf '%s' "${secret}" | "${REAL_BASE64}" | "${REAL_TR}" -d '\n')"
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F -e "${secret}" -e "${hex}" -e "${b64}" >/dev/null; then return 1; fi
  return 0
}

extract_fn() {
  local name="$1" file="$2"
  sed -n "/^function ${name}()/,/^}/p" "${file}"
}

setup_rotation_readers() {
  cat >"${STUB_BIN}/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' gh "$@" >>"${STUB_LOG}"
if [[ "${2:-}" == list ]]; then
  [[ ! -f "${TEST_ROOT}/rotation-gh-set" ]] || echo 2030-01-01T00:00:00Z
elif [[ "${2:-}" == set ]]; then
  cat >/dev/null
  : >"${TEST_ROOT}/rotation-gh-set"
fi
STUB
  cat >"${STUB_BIN}/kubectl" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' kubectl "$@" >>"${STUB_LOG}"
case " $* " in
  *' create secret generic k3dm-webhook-token '*) cat >"${TEST_ROOT}/rotation-cluster"; cat "${TEST_ROOT}/rotation-cluster";;
  *' get secret k3dm-webhook-token '*'-o jsonpath='*) "${REAL_BASE64}" <"${TEST_ROOT}/rotation-cluster" | "${REAL_TR}" -d '\n';;
  *) cat >/dev/null;;
esac
STUB
  chmod +x "${STUB_BIN}/gh" "${STUB_BIN}/kubectl"
  rm -f "${TEST_ROOT}/rotation-gh-set" "${TEST_ROOT}/rotation-cluster"
}

@test "alertmanager check sends the login in a header file" {
  local fn value expected n
  fn="$(extract_fn _cluster_status_alertmanager_http_code "${ROOT}/bin/cluster-status")"
  [ -n "${fn}" ] || return 1
  _cluster_status_resolve_ipv4() { printf '203.0.113.7'; }
  eval "${fn}"
  export CURL_MODE=codes
  value='user:password'
  expected="Basic $(printf '%s' "${value}" | "${REAL_BASE64}" | "${REAL_TR}" -d '\n')"
  code="$(_cluster_status_alertmanager_http_code https://alertmanager.3ai-talk.org/api/v2/status user password)"
  [ "${code}" = 200 ] || return 1
  n=0; for f in "${CURL_HEADERS}".*; do [ -f "$f" ] || continue; n=$((n+1)); [ "$(cat "$f")" = "Authorization: ${expected}" ] || return 1; done
  [ "$n" -eq 3 ] || return 1
  assert_argv_clean "${value}"
}

@test "status asks the webhook with a header file" {
  local token fn
  token='keychain-webhook-sentinel'
  fn="$(extract_fn _cluster_status_webhook_health "${ROOT}/bin/cluster-status")"
  [ -n "${fn}" ] || return 1
  eval "${fn}"
  _cluster_status_webhook_health "${token}" 7443 k3d >/dev/null || return 1
  [ "$(cat "${CURL_HEADERS}.1")" = "Authorization: Bearer ${token}" ] || return 1
  assert_argv_clean "${token}"

  rm -f "${CURL_HEADERS}."*; : >"${STUB_LOG}"
  token='stored-webhook-sentinel'
  printf '%s' "${token}" >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  export K3DM_WEBHOOK_TOKEN='rejected-env-sentinel' CLUSTER_PROVIDER=k3d CURL_MODE=reject-first
  run "${ROOT}/bin/cluster-status-summary" --mode json
  [ "${status}" -eq 0 ] || { printf "summary status=%s output=%s\n" "${status}" "${output}" >&2; return 1; }
  [ "$(cat "${CURL_HEADERS}.1")" = 'Authorization: Bearer rejected-env-sentinel' ] || return 1
  [ "$(cat "${CURL_HEADERS}.2")" = "Authorization: Bearer ${token}" ] || return 1
  assert_argv_clean "${token}"
  assert_argv_clean "${K3DM_WEBHOOK_TOKEN}"
}

@test "token rotation keeps the new token out of argv" {
  export SECURITY_STORE SECURITY_MODE=ok
  printf 'cf-api-token' >"${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  printf 'old-webhook-token' >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  setup_rotation_readers
  export PATH="${STUB_BIN}:${PATH}"
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 0 ] || return 1
  token="$(cat "${Npx_INPUT}.1")"
  [ -n "${token}" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-webhook-token.k3dm")" = "${token}" ] || return 1
  [ "$(cat "${CURL_HEADERS}.1")" = "Authorization: Bearer ${token}" ] || return 1
  assert_argv_clean "${token}"
}

@test "token rotation stops when the Keychain write fails" {
  export SECURITY_MODE=refuse
  printf 'cf-api-token' >"${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  printf 'old-webhook-token' >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  setup_rotation_readers
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] || return 1
  [[ "${output}" == *'Failed to update Keychain — Cloudflare already has new token; re-run to resync'* ]] || return 1
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F 'make' >/dev/null; then return 1; fi
}

@test "webhook setup stores a token that it does not show" {
  export K3DM_AGENT_LOAD=1 K3DM_PYTHON3_PATH="${REAL_PYTHON3}"
  run "${ROOT}/bin/k3dm-webhook-setup"
  [ "${status}" -eq 0 ] || return 1
  token="$(cat "${SECURITY_STORE}.k3dm-webhook-token.k3dm")"
  [ -n "${token}" ] || return 1
  [[ "${output}" != *"${token}"* ]] || return 1
  assert_argv_clean "${token}"
  rm -f "${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  export SECURITY_MODE=refuse
  run "${ROOT}/bin/k3dm-webhook-setup"
  [ "${status}" -eq 1 ] || return 1
  [[ "${output}" == *'Keychain write was denied — unlock the login Keychain, then retry'* ]]
}

@test "worker setup stores the typed secret" {
  local set_fn smoke_fn secret='worker "typed secret'
  set_fn="$(sed -n '/^_keychain_set()/,/^}/p' "${ROOT}/bin/k3dm-worker-setup")"
  smoke_fn="$(sed -n '/^_worker_smoke_test()/,/^}/p' "${ROOT}/bin/k3dm-worker-setup")"
  [ -n "${set_fn}" ] && [ -n "${smoke_fn}" ] || return 1
  SCRIPT_DIR="${ROOT}/bin"; REPO_ROOT="${ROOT}"
  eval "${set_fn}"; eval "${smoke_fn}"
  _keychain_set k3dm-slack-signing-secret "${secret}" || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-slack-signing-secret.k3dm")" = "${secret}" ] || return 1
  assert_argv_clean "${secret}" || return 1
  _signing_secret="${secret}"
  _worker_smoke_test || return 1
  [[ "$(cat "${CURL_HEADERS}.1")" == X-Slack-Signature:* ]] || return 1
  export SECURITY_MODE=refuse
  _keychain_set k3dm-slack-signing-secret "${secret}" 2>/dev/null && return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-slack-signing-secret.k3dm")" = "${secret}" ]
}

@test "make targets keep secrets out of argv" {
  local gmail='alerts@example.test' sms='1234567890@gateway.example' password='mail-secret-sentinel'
  local token
  export USER=k3dm ALERTMANAGER_GMAIL_FROM="${gmail}" ALERTMANAGER_SMS_GATEWAY="${sms}"
  printf %s "${password}" >"${SECURITY_STORE}.k3dm-alertmanager-gmail-app-password.k3dm"
  export ALERTMANAGER_GMAIL_APP_PASSWORD="${password}"
  export PYTHON3="${STUB_BIN}/python3" SECURITY_FAIL_INDEX=1
  run "${REAL_MAKE}" --no-print-directory -C "${ROOT}" alertmanager-secret
  [ "${status}" -eq 0 ] || return 1
  [ ! -f "${SECURITY_STORE}.k3dm-alertmanager-gmail-from.k3dm" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-sms-gateway.k3dm")" = "${sms}" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-gmail-app-password.k3dm")" = "${password}" ] || return 1
  assert_argv_clean "${gmail}" || return 1
  assert_argv_clean "${sms}" || return 1
  assert_argv_clean "${password}" || return 1

  export SECURITY_FAIL_INDEX=0
  rm -f "${SECURITY_STORE}.write-count"
  run "${REAL_MAKE}" --no-print-directory -C "${ROOT}" alertmanager-secret
  [ "${status}" -eq 0 ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-gmail-from.k3dm")" = "${gmail}" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-sms-gateway.k3dm")" = "${sms}" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-gmail-app-password.k3dm")" = "${password}" ] || return 1

  export SECURITY_FAIL_INDEX=3
  rm -f "${SECURITY_STORE}.write-count"
  run "${REAL_MAKE}" --no-print-directory -C "${ROOT}" alertmanager-secret
  [ "${status}" -ne 0 ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-gmail-from.k3dm")" = "${gmail}" ] || return 1
  [ "$(cat "${SECURITY_STORE}.k3dm-alertmanager-sms-gateway.k3dm")" = "${sms}" ] || return 1
  assert_argv_clean "${password}" || return 1
  assert_argv_clean "${gmail}" || return 1
  assert_argv_clean "${sms}" || return 1

  unset SECURITY_FAIL_INDEX
  rm -f "${SECURITY_STORE}.write-count"
  export ARGOCD_ADMIN_PASSWORD='hermes-admin-password'
  rm -f "${SECURITY_STORE}.write-count" "${CURL_HEADERS}."*
  run "${REAL_PYTHON3}" -c 'import os,pty,signal,sys; signal.signal(signal.SIGALRM, lambda signum, frame: (_ for _ in ()).throw(TimeoutError())); signal.alarm(10); os.environ["PATH"]=os.environ["STUB_BIN"]+":"+os.environ["PATH"]; argv=[os.environ["REAL_MAKE"],"--no-print-directory","-C",os.environ["ROOT"],"argocd-hermes-token"]; exec("try:\n status=pty.spawn(argv, stdin_read=lambda fd: b\"\")\nexcept TimeoutError:\n print(\"PTY_RETURN_TIMEOUT\")\n sys.exit(0)\nsys.exit(os.waitstatus_to_exitcode(status))")'
  [ "${status}" -eq 0 ] || { printf "argocd target status=%s output=%s\n" "${status}" "${output}" >&2; return 1; }
  [[ "${output}" == *'stored in Keychain'* && "${output}" == *'Hermes agent is not loaded'* ]] || return 1
  token="$(cat "${SECURITY_STORE}.k3dm-hermes-argocd-token.k3dm")"
  [ "${token}" = argocd-hermes-token-sentinel ] || return 1
  assert_argv_clean "${token}" || return 1
  export SECURITY_FAIL_INDEX=1
  rm -f "${SECURITY_STORE}.write-count"
  run "${REAL_PYTHON3}" -c 'import os,pty,signal,sys; signal.signal(signal.SIGALRM, lambda signum, frame: (_ for _ in ()).throw(TimeoutError())); signal.alarm(10); os.environ["PATH"]=os.environ["STUB_BIN"]+":"+os.environ["PATH"]; argv=[os.environ["REAL_MAKE"],"--no-print-directory","-C",os.environ["ROOT"],"argocd-hermes-token"]; exec("try:\n status=pty.spawn(argv, stdin_read=lambda fd: b\"\")\nexcept TimeoutError:\n print(\"PTY_RETURN_TIMEOUT\")\n sys.exit(0)\nsys.exit(os.waitstatus_to_exitcode(status))")'
  [[ "${output}" == *'Keychain write failed'* ]] || return 1

  unset SECURITY_FAIL_INDEX
  rm -f "${SECURITY_STORE}.write-count"
  rm -f "${Npx_INPUT}."*
  printf cf-token-from-fixture >"${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  printf webhook-secret-from-fixture >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  printf slack-signing-secret-from-fixture >"${SECURITY_STORE}.k3dm-slack-signing-secret.k3dm"
  export SECURITY_STORE
  rm -f "${CURL_HEADERS}."*
  run "${REAL_MAKE}" --no-print-directory -C "${ROOT}" deploy-worker
  [ "${status}" -eq 0 ] || return 1
  grep -Eq '^X-Slack-Signature: v0=[0-9a-f]{64}$' "${CURL_HEADERS}."* || return 1
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F 'X-Slack-Signature' >/dev/null; then return 1; fi
  [ "$(cat "${Npx_INPUT}.1")" = webhook-secret-from-fixture ] || return 1
  [ "$(cat "${Npx_INPUT}.2")" = slack-signing-secret-from-fixture ] || return 1
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F -e webhook-secret-from-fixture -e slack-signing-secret-from-fixture >/dev/null; then return 1; fi
  assert_argv_clean "${password}" || return 1
  assert_argv_clean "argocd-hermes-token-sentinel" || return 1
}
