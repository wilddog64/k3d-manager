#!/usr/bin/env bash

_keychain_write() {
  local _trace=0 _service _account _value _hex _rc=0 _stored
  if [[ $- == *x* ]]; then _trace=1; set +x; fi
  _service="${1:-}" _account="${2:-}" _value="${3:-}"
  if [[ -z "${_service}" || -z "${_account}" || ${#_service} -gt 128 || ${#_account} -gt 128 || "${_service}" == -* || "${_account}" == -* || ! "${_service}" =~ ^[A-Za-z0-9._:/@+-]+$ || ! "${_account}" =~ ^[A-Za-z0-9._:/@+-]+$ || -z "${_value}" || ${#_value} -gt 1800 ]]; then
    printf '%s\n' 'keychain write: invalid service, account, or value' >&2
    if [[ ${_trace} -eq 1 ]]; then set -x; fi
    return 2
  fi
  local LC_ALL=C
  if [[ ! "${_value}" =~ ^[[:print:]]+$ ]]; then
    printf '%s\n' 'keychain write: invalid service, account, or value' >&2
    if [[ ${_trace} -eq 1 ]]; then set -x; fi
    return 2
  fi
  _hex="$(printf '%s' "${_value}" | xxd -p | tr -d '\n')"
  if [[ -z "${_hex}" ]]; then
    if [[ ${_trace} -eq 1 ]]; then set -x; fi
    return 1
  fi
  printf 'add-generic-password -U -s %s -a %s -X %s\n' "${_service}" "${_account}" "${_hex}" | security -i >/dev/null 2>&1 || _rc=$?
  _stored="$(security find-generic-password -s "${_service}" -a "${_account}" -w 2>/dev/null || true)"
  local _result=1
  if [[ ${_rc} -eq 0 && "${_stored}" == "${_value}" ]]; then _result=0; fi
  if [[ ${_trace} -eq 1 ]]; then set -x; fi
  return "${_result}"
}
