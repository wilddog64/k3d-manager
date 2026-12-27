#!/usr/bin/env bats
# shellcheck disable=SC2016

setup() {
  REAL_MAKE="$(command -v make)"
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/bin/*}" && pwd)"
  TEST_ROOT="${BATS_TEST_TMPDIR}/rotate"
  STUB_BIN="${TEST_ROOT}/bin"
  mkdir -p "${STUB_BIN}" "${TEST_ROOT}/home/.config/k3d-manager" "${TEST_ROOT}/wrangler"
  cp "${BATS_TEST_DIRNAME}/../../../workers/slack-relay/package.json" "${BATS_TEST_DIRNAME}/../../../workers/slack-relay/package-lock.json" "${TEST_ROOT}/wrangler/"
  export K3DM_WRANGLER_DIR="${TEST_ROOT}/wrangler"
  export HOME="${TEST_ROOT}/home" TEST_ROOT STUB_BIN REAL_MAKE
  unset INFRA_CONTEXT GH_REPO
  export SECURITY_STORE="${TEST_ROOT}/keychain" STUB_LOG="${TEST_ROOT}/calls" GH_UPDATED_AT=2026-12-25T12:00:00Z GH_AFTER_UPDATED_AT=2030-01-01T00:00:00Z
  export TOKEN_FILE="${TEST_ROOT}/token" CLUSTER_FILE="${TEST_ROOT}/cluster" GH_FILE="${TEST_ROOT}/github"
  printf 'cf-api-secret-sentinel' >"${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  printf 'old-webhook-token' >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  : >"${STUB_LOG}"
  [[ "${HOME}" == "${TEST_ROOT}"/* ]] || return 1

  cat >"${STUB_BIN}/openssl" <<'STUB'
#!/usr/bin/env bash
printf 'new-webhook-token'
STUB
  cat >"${STUB_BIN}/security" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' security "$@" >>"${STUB_LOG}"
if [[ "${1:-}" == show-keychain-info ]]; then [[ "${SECURITY_LOCKED:-0}" == 1 ]] && echo 'User interaction is not allowed'; exit 0; fi
[[ "${SECURITY_LOCKED:-0}" != 1 ]] || exit 1
if [[ "${1:-}" == -i ]]; then
  IFS= read -r line
  service="${line#*-s }"; service="${service%% *}"
  account="${line#*-a }"; account="${account%% *}"
  hex="${line##* -X }"
  [[ "${SECURITY_FAIL_WRITE:-0}" != 1 ]] || exit 1
  printf '%s' "${hex}" | xxd -r -p >"${SECURITY_STORE}.${service}.${account}"
  exit 0
fi
service=''; account=''; previous=''
for arg in "$@"; do [[ "$previous" != -s ]] || service="$arg"; [[ "$previous" != -a ]] || account="$arg"; previous="$arg"; done
file="${SECURITY_STORE}.${service}.${account}"
[[ -r "$file" ]] || exit 1
[[ "${*: -1}" != -w ]] || cat "$file"
STUB
  cat >"${STUB_BIN}/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' gh "$@" >>"${STUB_LOG}"
if [[ "${1:-}" == repo ]]; then echo wilddog64/k3d-manager; exit 0; fi
[[ " $* " == *" --repo ${WANT_REPO:-wilddog64/k3d-manager} "* ]] || exit 1
case "${1:-}" in
  secret)
    case "${2:-}" in
      list) [[ "${GH_LIST_FAIL:-0}" != 1 ]] || exit 1; 
        if [[ " $* " == *" .[].name "* ]]; then printf '%s\n' CLOUDFLARE_API_TOKEN K3DM_WEBHOOK_TOKEN SLACK_SIGNING_SECRET
        elif [[ " $* " != *" --json name,updatedAt --jq "*K3DM_WEBHOOK_TOKEN*updatedAt* ]]; then exit 1
        elif [[ -f "${GH_FILE}.set" ]]; then printf '%s\n' "${GH_AFTER_UPDATED_AT}"
        elif [[ -f "${GH_FILE}" ]]; then printf '%s\n' "${GH_UPDATED_AT}"; fi;;
      set) cat >"${GH_FILE}"; : >"${GH_FILE}.set"; [[ "${GH_SET_FAIL:-0}" != 1 ]];;
    esac;;
esac
STUB
  cat >"${STUB_BIN}/kubectl" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' kubectl "$@" >>"${STUB_LOG}"
[[ "${1:-} ${2:-}" == "--context ${WANT_CONTEXT:-k3d-k3d-cluster}" ]] || { : >"${TEST_ROOT}/wrong-context"; exit 1; }
case " $* " in
  *' get secret k3dm-webhook-token '*'-o jsonpath='*) [[ -r "${CLUSTER_FILE}" ]] || exit 1; if [[ -n "${CLUSTER_OVERRIDE:-}" ]]; then printf '%s' "${CLUSTER_OVERRIDE}" | base64 | tr -d '\n'; else base64 <"${CLUSTER_FILE}" | tr -d '\n'; fi;;
  *' get secret k3dm-webhook-token '*) [[ "${CLUSTER_MISSING:-0}" != 1 ]];;
  *' create secret generic k3dm-webhook-token '*) cat >"${CLUSTER_FILE}"; cat "${CLUSTER_FILE}";;
  *' apply -f - '*) cat >/dev/null; if [[ "${KUBECTL_APPLY_FAIL:-0}" == 1 ]]; then printf 'old-webhook-token' >"${CLUSTER_FILE}"; exit 1; fi;;
  *) cat >/dev/null;;
esac
STUB
  cat >"${STUB_BIN}/npm" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' npm "$@" >>"${STUB_LOG}"
[[ "${CLOUDFLARE_API_TOKEN+x}" != x ]]
mkdir -p "${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin"
: >"${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin/wrangler.js"
STUB
  cat >"${STUB_BIN}/node" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' npx "$@" >>"${STUB_LOG}"
cat >"${TOKEN_FILE}"
[[ "${WORKER_FAIL:-0}" != 1 ]]
STUB
  cat >"${STUB_BIN}/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' curl "$@" >>"${STUB_LOG}"
count=$(($(cat "${TEST_ROOT}/asked" 2>/dev/null || echo 0) + 1)); echo "$count" >"${TEST_ROOT}/asked"
[[ " $* " != *k3dm-slack-relay* ]] || { printf '200'; exit 0; }
for arg in "$@"; do [[ "$arg" != @* ]] || got="$(cat "${arg#@}")"; done
printf '%s\n' "${got:-}" >>"${TEST_ROOT}/headers"
if [[ "$count" -gt "${WEBHOOK_SLOW:-0}" && "${got:-}" == "Authorization: Bearer $(cat "${SECURITY_STORE}.k3dm-webhook-token.k3dm")" ]]; then printf '200'; else printf '401'; fi
STUB
  cat >"${STUB_BIN}/make" <<'STUB'
#!/usr/bin/env bash
printf '%s\0' make "$@" >>"${STUB_LOG}"
exit "${RESTART_FAIL:-0}"
STUB
  cat >"${STUB_BIN}/base64" <<'STUB'
#!/usr/bin/env bash
exec /usr/bin/base64 "$@"
STUB
  cat >"${STUB_BIN}/xxd" <<'STUB'
#!/usr/bin/env bash
exec /usr/bin/xxd "$@"
STUB
  cat >"${STUB_BIN}/tr" <<'STUB'
#!/usr/bin/env bash
exec /usr/bin/tr "$@"
STUB
  cat >"${STUB_BIN}/sleep" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
  chmod +x "${STUB_BIN}"/*
  export PATH="${STUB_BIN}:${PATH}"
  for program in openssl security npm node gh kubectl make curl base64 xxd tr; do
    [[ "$(command -v "$program")" == "${STUB_BIN}/${program}" ]] || return 1
  done
}

@test "rotation changes nothing when the pinned wrangler cannot be installed" {
  run env K3DM_ALLOW_LOCAL_HUB=1 K3DM_WRANGLER_DIR="${TEST_ROOT}/missing-wrangler" "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'pinned wrangler could not be installed'* ]]
  [ ! -e "${TOKEN_FILE}" ]
  [ ! -e "${CLUSTER_FILE}" ]
  [ ! -e "${GH_FILE}" ]
  run grep -Fx security < <(tr '\0' '\n' <"${STUB_LOG}")
  [ "${status}" -ne 0 ]
}

@test "rotation gives the same token to all four places" {
  printf 'old-secret' >"${GH_FILE}"
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 0 ]
  [ "$(cat "${TOKEN_FILE}")" = new-webhook-token ]
  [ "$(cat "${SECURITY_STORE}.k3dm-webhook-token.k3dm")" = new-webhook-token ]
  [ "$(cat "${CLUSTER_FILE}")" = new-webhook-token ]
  [ "$(cat "${GH_FILE}")" = new-webhook-token ]
  [[ "${output}" == *'Cloudflare Worker: renewed'* && "${output}" == *'GitHub secret: renewed'* ]]
  [ "$(grep -cFx 'Authorization: Bearer new-webhook-token' "${TEST_ROOT}/headers")" -eq 2 ]
}

@test "rotation changes nothing when a place cannot be reached" {
  local missing_cloudflare missing_webhook
  rm -f "${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'k3dm-cloudflare-api-token missing'* && "${output}" == *'nothing was changed'* ]]
  missing_cloudflare="${output}"
  printf 'cloudflare-api-token' >"${SECURITY_STORE}.k3dm-cloudflare-api-token.k3dm"
  rm -f "${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'k3dm-webhook-token missing'* && "${output}" == *'nothing was changed'* ]]
  missing_webhook="${output}"
  printf 'old-webhook-token' >"${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  run env K3DM_ALLOW_LOCAL_HUB=1 SECURITY_LOCKED=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'security unlock-keychain'* && "${output}" == *'nothing was changed'* ]]
  run env K3DM_ALLOW_LOCAL_HUB=0 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'hub role check failed'* && "${output}" == *'nothing was changed'* ]]
  run env K3DM_ALLOW_LOCAL_HUB=1 GH_LIST_FAIL=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'GitHub secret list failed'* && "${output}" == *'nothing was changed'* ]]
  run env K3DM_ALLOW_LOCAL_HUB=1 CLUSTER_MISSING=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ] && [[ "${output}" == *'cluster Secret cicd/k3dm-webhook-token'* && "${output}" == *'nothing was changed'* ]]
  [[ "$missing_cloudflare" == *bin/k3dm-worker-setup* && "$missing_webhook" == *bin/k3dm-webhook-setup* ]]
  if tr '\0' '\n' <"${STUB_LOG}" | grep -Fx npx >/dev/null || tr '\0' '\n' <"${STUB_LOG}" | grep -Fx make >/dev/null; then return 1; fi
  if tr '\0' '\n' <"${STUB_LOG}" | grep -Fx -e -i -e apply >/dev/null; then return 1; fi
  [ ! -e "${TOKEN_FILE}" ] && [ ! -e "${GH_FILE}" ] && [ ! -e "${CLUSTER_FILE}" ]
}

@test "rotation names a failed place and does the others" {
  export GH_SET_FAIL=1
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'GitHub secret: FAILED'* ]]
  [ "$(cat "${TOKEN_FILE}")" = old-webhook-token ]
  [ "$(cat "${CLUSTER_FILE}")" = old-webhook-token ]
  unset GH_SET_FAIL
  rm -f "${GH_FILE}" "${GH_FILE}.set"
  unset GH_UPDATED_AT GH_AFTER_UPDATED_AT
  export GH_UPDATED_AT=2026-12-20T12:00:00Z GH_AFTER_UPDATED_AT=2030-01-01T00:00:00Z
  export KUBECTL_APPLY_FAIL=1
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'cluster Secret: FAILED'* && "${output}" == *'GitHub secret: renewed'* ]]
  unset KUBECTL_APPLY_FAIL
  rm -f "${GH_FILE}" "${GH_FILE}.set"
  export WORKER_FAIL=1
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'Cloudflare Worker: FAILED'* && "${output}" == *'cluster Secret: renewed'* && "${output}" == *'GitHub secret: renewed'* ]]
  unset WORKER_FAIL
  printf 'old-secret' >"${GH_FILE}"
  rm -f "${GH_FILE}.set"
  export GH_UPDATED_AT=2026-12-20T12:00:00Z GH_AFTER_UPDATED_AT=2026-12-20T12:00:00Z
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'GitHub secret: FAILED'* ]]
}

@test "rotation asks with the value that the cluster holds" {
  export CLUSTER_OVERRIDE=old-stale-token
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  grep -Fx 'Authorization: Bearer old-stale-token' "${TEST_ROOT}/headers" >/dev/null
  [[ "${output}" == *'cluster Secret: FAILED'* ]]
}

@test "rotation never uses the current context" {
  export INFRA_CONTEXT=other WANT_CONTEXT=other
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 0 ]
  [ ! -e "${TEST_ROOT}/wrong-context" ]
  [[ "${output}" == *'cluster Secret: renewed'* ]]
}

@test "make carries the selected context and repository" {
  export WANT_CONTEXT=other WANT_REPO=example/repo
  run env K3DM_ALLOW_LOCAL_HUB=1 "${REAL_MAKE}" -C "${ROOT}" rotate-webhook-token INFRA_CONTEXT=other GH_REPO=example/repo
  [ "${status}" -eq 0 ]
  tr '\0' '\n' <"${STUB_LOG}" | grep -Fx other >/dev/null
  tr '\0' '\n' <"${STUB_LOG}" | grep -Fx example/repo >/dev/null
}

@test "resync takes the token of the Keychain and makes no new one" {
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 0 ]
  [ "$(cat "${TOKEN_FILE}")" = old-webhook-token ]
  [ "$(cat "${CLUSTER_FILE}")" = old-webhook-token ]
  [ "$(cat "${GH_FILE}")" = old-webhook-token ]
  if tr '\0' '\n' <"${STUB_LOG}" | grep -Fx -e -i >/dev/null; then return 1; fi
  [[ "${output}" == *'Keychain: source, not changed'* ]]
  if tr '\0' '\n' <"${STUB_LOG}" | grep -Fx make >/dev/null; then return 1; fi
}

@test "the token is in no argument and in no output" {
  local cloudflare_token=cf-api-secret-sentinel webhook_token=new-webhook-token
  run env K3DM_ALLOW_LOCAL_HUB=1 bash -x "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"${cloudflare_token}"* && "${output}" != *"${webhook_token}"* ]]
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F -e "${cloudflare_token}" -e "${webhook_token}" >/dev/null; then return 1; fi
}

@test "a stop in the middle does not say that nothing was changed" {
  run env K3DM_ALLOW_LOCAL_HUB=1 WORKER_FAIL=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'Failed to push WEBHOOK_TOKEN to Cloudflare'* && "${output}" == *'--resync'* && "${output}" != *'nothing was changed'* ]]
  [ "$(cat "${SECURITY_STORE}.k3dm-webhook-token.k3dm")" = old-webhook-token ]
  run env K3DM_ALLOW_LOCAL_HUB=1 SECURITY_FAIL_WRITE=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'Cloudflare already has new token'* && "${output}" != *'nothing was changed'* ]]
  [ ! -e "${CLUSTER_FILE}" ] && [ ! -e "${GH_FILE}" ]
}

@test "a slow webhook is asked again and a dead one is named" {
  run env K3DM_ALLOW_LOCAL_HUB=1 WEBHOOK_SLOW=3 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 0 ]
  run env K3DM_ALLOW_LOCAL_HUB=1 WEBHOOK_SLOW=99 "${ROOT}/bin/rotate-webhook-token" --resync
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'Webhook check: FAILED'* ]]
}

@test "a failed restart is named" {
  run env K3DM_ALLOW_LOCAL_HUB=1 RESTART_FAIL=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'Webhook restart: FAILED'* && "${output}" == *'GitHub secret: renewed'* ]]
}

@test "rotation works from another folder" {
  cd "${TEST_ROOT}"
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/rotate-webhook-token"
  [ "${status}" -eq 0 ]
}

@test "webhook setup --rotate renews all four places" {
  export K3DM_PYTHON3_PATH=/nonexistent
  run env K3DM_ALLOW_LOCAL_HUB=1 "${ROOT}/bin/k3dm-webhook-setup" --rotate
  [ "${status}" -eq 0 ]
  [ "$(cat "${TOKEN_FILE}")" = new-webhook-token ]
  [ "$(cat "${CLUSTER_FILE}")" = new-webhook-token ]
  [ "$(cat "${GH_FILE}")" = new-webhook-token ]
}

@test "worker setup without --rotate renews the GitHub secret that exists" {
  printf 'signing-secret-sentinel' >"${SECURITY_STORE}.k3dm-slack-signing-secret.k3dm"
  printf 'old-secret' >"${GH_FILE}"
  run "${ROOT}/bin/k3dm-worker-setup" </dev/null
  [ "${status}" -eq 0 ]
  [ "$(cat "${GH_FILE}")" = old-webhook-token ]
}

@test "worker setup without a webhook token changes nothing" {
  printf 'signing-secret-sentinel' >"${SECURITY_STORE}.k3dm-slack-signing-secret.k3dm"
  printf 'old-secret' >"${GH_FILE}"
  rm -f "${SECURITY_STORE}.k3dm-webhook-token.k3dm"
  run "${ROOT}/bin/k3dm-worker-setup" </dev/null
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'WEBHOOK_TOKEN not found in Keychain'* ]]
  [ "$(cat "${GH_FILE}")" = old-secret ] && [ ! -e "${TOKEN_FILE}" ]
}
