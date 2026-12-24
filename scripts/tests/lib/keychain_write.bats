#!/usr/bin/env bats
# shellcheck disable=SC1091,SC2317,SC2329

setup() {
  REAL_BASH="$(command -v bash)" REAL_XXD="$(command -v xxd)" REAL_TR="$(command -v tr)"
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/lib/*}" && pwd)"
  TEST_ROOT="${BATS_TEST_TMPDIR}/kc" STUB_BIN="${BATS_TEST_TMPDIR}/kc/bin"
  mkdir -p "${STUB_BIN}" "${TEST_ROOT}/home" "${TEST_ROOT}/tmp"
  export HOME="${TEST_ROOT}/home" TMPDIR="${TEST_ROOT}/tmp"
  export TEST_ROOT STUB_BIN REAL_BASH REAL_XXD REAL_TR KEYCHAIN_STORE="${TEST_ROOT}/store"
  export STUB_LOG="${TEST_ROOT}/argv.log" SECURITY_INPUT="${TEST_ROOT}/security.stdin"
  : >"${STUB_LOG}"
  [[ "${HOME}" == "${BATS_TEST_TMPDIR}"/* && "${TMPDIR}" == "${BATS_TEST_TMPDIR}"/* ]] || return 1

  for tool in xxd tr; do
    case "${tool}" in xxd) real="${REAL_XXD}";; tr) real="${REAL_TR}";; esac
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
  IFS= read -r command <"${SECURITY_INPUT}"
  [[ "${command}" == add-generic-password* ]] || exit 2
  hex="${command##* -X }"
  if [[ "${SECURITY_MODE:-ok}" == ignored ]]; then exit 0; fi
  if [[ "${SECURITY_MODE:-ok}" == refuse ]]; then exit 45; fi
  printf '%s' "${hex}" | "${REAL_XXD}" -r -p >"${KEYCHAIN_STORE}"
  exit 0
fi
if [[ "${1:-}" == add-generic-password ]]; then exit 2; fi
if [[ "${1:-}" == find-generic-password ]]; then
  [[ -f "${KEYCHAIN_STORE}" ]] || exit 44
  cat "${KEYCHAIN_STORE}"
  exit 0
fi
exit 2
STUB
  chmod +x "${STUB_BIN}/security"
  export PATH="${STUB_BIN}:${PATH}"
  [ "$(command -v security)" = "${STUB_BIN}/security" ] || return 1
  [ "$(command -v xxd)" = "${STUB_BIN}/xxd" ] || return 1
  [ "$(command -v tr)" = "${STUB_BIN}/tr" ] || return 1
  # shellcheck source=/dev/null
  source "${ROOT}/scripts/lib/keychain_write.sh"
}

assert_secret_absent_from_argv() {
  local value="$1" hex b64
  hex="$(printf '%s' "${value}" | "${REAL_XXD}" -p | "${REAL_TR}" -d '\n')"
  b64="$(printf '%s' "${value}" | base64 | "${REAL_TR}" -d '\n')"
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F -e "${value}" -e "${hex}" -e "${b64}" >/dev/null; then return 1; fi
  return 0
}

@test "keychain write sends the value as hex on stdin" {
  value='quote" slash\ %d @ $HOME'
  hex="$(printf '%s' "${value}" | "${REAL_XXD}" -p | "${REAL_TR}" -d '\n')"
  _keychain_write service account "${value}" || return 1
  [ "$(cat "${KEYCHAIN_STORE}")" = "${value}" ] || return 1
  [ "$(cat "${SECURITY_INPUT}")" = "add-generic-password -U -s service -a account -X ${hex}" ] || return 1
  if tr '\0' '\n' <"${STUB_LOG}" | grep -F -e "${value}" -e "${hex}" >/dev/null; then return 1; fi
  if grep -F -e "${value}" -e "${hex}" "${STUB_LOG}" >/dev/null; then return 1; fi
  assert_secret_absent_from_argv "${value}"
}

@test "keychain write refuses a bad value and writes nothing" {
  local long128 long129 value
  printf -v long128 '%128s' ''; long128="${long128// /a}"
  printf -v long129 '%129s' ''; long129="${long129// /a}"
  printf -v long1801 '%1801s' ''; long1801="${long1801// /x}"
  : >"${STUB_LOG}"
  for value in empty long line nonascii badservice dashservice longservice longaccount; do
    : >"${STUB_LOG}"
    case "${value}" in
      empty) run _keychain_write service account '';;
      long) run _keychain_write service account "${long1801}";;
      line) run _keychain_write service account $'line\nbreak';;
      nonascii) run _keychain_write service account 'café';;
      badservice) run _keychain_write 'bad!service' account value;;
      dashservice) run _keychain_write -service account value;;
      longservice) run _keychain_write "${long129}" account value;;
      longaccount) run _keychain_write service "${long129}" value;;
    esac
    [ "${status}" -eq 2 ] || return 1
    [ ! -s "${STUB_LOG}" ] || return 1
    [ ! -e "${SECURITY_INPUT}" ] || return 1
  done
  : >"${STUB_LOG}"
  value="$(printf '%1800s' x | tr ' ' x)"
  _keychain_write "${long128}" "${long128}" "${value}" || return 1
  [ "$(cat "${KEYCHAIN_STORE}")" = "${value}" ] || return 1
  assert_secret_absent_from_argv "${value}"
}

@test "keychain write fails when the write fails" {
  local value='same-value'
  printf 'other-value' >"${KEYCHAIN_STORE}"
  SECURITY_MODE=ignored run _keychain_write service account "${value}"
  [ "${status}" -eq 1 ] || return 1
  printf '%s' "${value}" >"${KEYCHAIN_STORE}"
  SECURITY_MODE=refuse run _keychain_write service account "${value}"
  [ "${status}" -eq 1 ] || return 1
  if SECURITY_MODE=ignored "${REAL_BASH}" -c 'set -euo pipefail; source "$1"; _keychain_write service account wanted' _ "${ROOT}/scripts/lib/keychain_write.sh" >/dev/null 2>&1; then return 1; fi
  if SECURITY_MODE=refuse "${REAL_BASH}" -c 'set -euo pipefail; source "$1"; _keychain_write service account same-value' _ "${ROOT}/scripts/lib/keychain_write.sh" >/dev/null 2>&1; then return 1; fi
}

@test "keychain write stays out of the trace" {
  local value='trace-sentinel' hex
  hex="$(printf '%s' "${value}" | "${REAL_XXD}" -p | "${REAL_TR}" -d '\n')"
  "${REAL_BASH}" -c '
    source "$1"
    set -x
    _keychain_write service account "$2"
    [[ $- == *x* ]] || exit 10
    export SECURITY_MODE=refuse
    if _keychain_write service account "$2"; then exit 11; fi
    [[ $- == *x* ]] || exit 12
    unset SECURITY_MODE
    if _keychain_write service account ""; then exit 13; fi
    [[ $- == *x* ]] || exit 14
    exit 0
  ' _ "${ROOT}/scripts/lib/keychain_write.sh" "${value}" 2>"${TEST_ROOT}/trace.log"
  [ "$?" -eq 0 ] || return 1
  [ "$(grep -c '^+ _keychain_write service account' "${TEST_ROOT}/trace.log")" -eq 3 ] || return 1
  if grep -F "${hex}" "${TEST_ROOT}/trace.log" >/dev/null; then return 1; fi
  [ "$(grep -F -c "${value}" "${TEST_ROOT}/trace.log")" -eq 2 ] || return 1
  grep -F "${value}" "${TEST_ROOT}/trace.log" >"${TEST_ROOT}/value-trace-lines" || return 1
  while IFS= read -r line; do
    [ "$line" = "+ _keychain_write service account ${value}" ] || return 1
  done <"${TEST_ROOT}/value-trace-lines"
  return 0
}
