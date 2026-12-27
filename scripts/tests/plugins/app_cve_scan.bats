#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

TEST_SYSTEM_CURL_BIN="$(command -v curl 2>/dev/null || true)"

setup() {
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "$HOME"
  export CVE_PIN_REPO_URL="file://${BATS_TEST_TMPDIR}/origin.git" GIT_WRITE_TOKEN=fixture-token
  [[ "$CVE_PIN_REPO_URL" == "file://$BATS_TEST_TMPDIR/origin.git" ]]
  git init --bare -q "$BATS_TEST_TMPDIR/origin.git"
  local seed="$BATS_TEST_TMPDIR/seed"
  git init -qb deploy/hub "$seed"
  local kfile service
  for kfile in "$BATS_TEST_DIRNAME"/../../../services/shopping-cart-*/kustomization.yaml; do
    service="$(basename "$(dirname "$kfile")")"
    mkdir -p "$seed/services/$service"
    cp "$kfile" "$seed/services/$service/"
  done
  git -C "$seed" add services
  git -C "$seed" -c user.name=fixture -c user.email=test@localhost commit -qm bases
  git -C "$seed" push -q "$CVE_PIN_REPO_URL" HEAD:refs/heads/deploy/hub
  git -C "$seed" switch -q --orphan cve-pins/hub
  printf '%s\n' '{"v":1,"cvePins":{}}' > "$seed/pins.json"
  git -C "$seed" add pins.json
  git -C "$seed" -c user.name=fixture -c user.email=test@localhost commit -qm pins
  git -C "$seed" push -q "$CVE_PIN_REPO_URL" HEAD:refs/heads/cve-pins/hub
  pin_tip="$(git -C "$seed" rev-parse HEAD)"
  scan_env=("GIT_ALLOW_PROTOCOL=file" "HOME=$HOME" "TMPDIR=$TMPDIR" "GIT_WRITE_TOKEN=$GIT_WRITE_TOKEN" "CVE_PIN_REPO_URL=$CVE_PIN_REPO_URL")
  local key
  for key in ${!K3DM_@}; do scan_env+=("$key=${!key}"); done

  export TEST_BIN_DIR="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "${TEST_BIN_DIR}" "${BATS_TEST_TMPDIR}/scripts"
  export PATH="${TEST_BIN_DIR}:$PATH"

  export TRIVY_LOG="${BATS_TEST_TMPDIR}/trivy.log"
  export WGET_LOG="${BATS_TEST_TMPDIR}/wget.log"
  export CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
  export METRIC_LOG="${BATS_TEST_TMPDIR}/metrics.log"
  export METRIC_STATE="${BATS_TEST_TMPDIR}/metric-state.log"
  export NOTIFY_LOG="${BATS_TEST_TMPDIR}/notify.log"
  export KUBECTL_LOG="${BATS_TEST_TMPDIR}/kubectl.log"
  export APP_KUBECONFIG_TMPDIR="${BATS_TEST_TMPDIR}/kubeconfig-tmp"
  export KUBECONFIG_CAPTURE_DIR="${BATS_TEST_TMPDIR}/kubeconfig-captured"
  mkdir -p "$APP_KUBECONFIG_TMPDIR" "$KUBECONFIG_CAPTURE_DIR"
  scan_env+=("APP_KUBECONFIG_TMPDIR=$APP_KUBECONFIG_TMPDIR" "KUBECONFIG_CAPTURE_DIR=$KUBECONFIG_CAPTURE_DIR")
  : >"${TRIVY_LOG}"
  : >"${WGET_LOG}"
  : >"${CURL_LOG}"
  : >"${METRIC_LOG}"
  : >"${METRIC_STATE}"
  : >"${NOTIFY_LOG}"
  : >"${KUBECTL_LOG}"

  cat >"${TEST_BIN_DIR}/trivy" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${TRIVY_LOG}"
_last=""
for _arg in "$@"; do
  _last="${_arg}"
done
if [ "$1" = image ] && [ "${TEST_TRIVY_FULL_SCAN:-0}" = 1 ]; then
  _output=""
  while [ "$#" -gt 0 ]; do
    if [ "$1" = --output ]; then shift; _output="$1"; fi
    shift
  done
  printf '%s\n' "$TEST_TRIVY_FULL_JSON" >"${_output}"
  exit 0
fi
if [ "$1" = version ] && [ "${TEST_TRIVY_FULL_SCAN:-0}" = 1 ]; then
  printf '%s\n' "$TEST_TRIVY_VERSION_JSON"
  exit 0
fi
if [ -n "${TEST_TRIVY_AUTH_OBS_LOG:-}" ]; then
  _auth_path="${DOCKER_CONFIG:-}/config.json"
  _dir_mode="missing"
  _file_mode="missing"
  _credential_match="false"
  if [ -d "${DOCKER_CONFIG:-}" ]; then
    _dir_mode="$(stat -c '%a' "${DOCKER_CONFIG}" 2>/dev/null || stat -f '%Lp' "${DOCKER_CONFIG}" 2>/dev/null || true)"
  fi
  if [ -f "${_auth_path}" ]; then
    _file_mode="$(stat -c '%a' "${_auth_path}" 2>/dev/null || stat -f '%Lp' "${_auth_path}" 2>/dev/null || true)"
    _expected_auth="$(printf '%s:%s' "${GH_OWNER}" "${GH_TOKEN}" | base64 | tr -d '\n')"
    if grep -qF "\"auth\":\"${_expected_auth}\"" "${_auth_path}"; then _credential_match="true"; fi
  fi
  printf '%s|%s|%s|%s|%s\n' "${DOCKER_CONFIG:-}" "${_dir_mode}" "${_file_mode}" "${_credential_match}" "$*" >>"${TEST_TRIVY_AUTH_OBS_LOG}"
fi
case "${_last}" in
  *"${TEST_TRIVY_FAIL_MATCH:-}"*)
    if [ "${TEST_TRIVY_MODE:-ok}" = "failure" ]; then
      printf 'unauthorized: %s\n' "${GH_TOKEN:-secret-sentinel}" >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "execution" ]; then
      printf 'scan engine failed unexpectedly\n' >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "transport" ]; then
      printf 'lookup failed: no such host\n' >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "refused" ]; then
      printf 'dial tcp: connection refused\n' >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "timeout" ]; then
      # Captured from Trivy on the M4, 2026-11-06.
      printf '%s\n' 'FATAL\tFatal error\trun error: image scan error: scan error: scan failed: failed analysis: analyze error: pipeline error: failed to analyze layer (sha256:ac271d74ef3d9c496439d99c5e8b7979ea5dfd47a333612551f0fcecd292089b): post analysis error: post analysis error: walk dir error: walk error: context deadline exceeded' >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "redaction" ]; then
      printf 'detail %s ghp_abcdefghijklmnopqrstuvwxyz0123456789 github_pat_abcdefghijklmnopqrstuvwxyz0123456789 visible-tail\n' "${GH_TOKEN:-secret-sentinel}" >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "cut-token" ]; then
      printf '012345678901234567890123456789%s' "${TEST_CUT_TOKEN}" >&2
      _i=0
      while [ "${_i}" -lt 395 ]; do
        printf x >&2
        _i=$((_i + 1))
      done
      printf '\n' >&2
      exit 1
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "invalid" ]; then
      printf 'unexpected scanner output\n'
      exit 0
    fi
    if [ "${TEST_TRIVY_MODE:-ok}" = "empty" ]; then
      exit 0
    fi
    ;;
esac
case "${_last}" in
  *shopping-cart-basket:sha-*)
    _count="${TEST_LATEST_CVES_shopping_cart_basket:-0}"
    ;;
  *shopping-cart-frontend:sha-*)
    _count="${TEST_LATEST_CVES_shopping_cart_frontend:-0}"
    ;;
  *shopping-cart-order:sha-*)
    _count="${TEST_LATEST_CVES_shopping_cart_order:-0}"
    ;;
  *shopping-cart-payment:sha-*)
    _count="${TEST_LATEST_CVES_shopping_cart_payment:-0}"
    ;;
  *shopping-cart-product-catalog:sha-*)
    _count="${TEST_LATEST_CVES_shopping_cart_product_catalog:-0}"
    ;;
  *)
    _count=0
    ;;
esac
printf 'K3DM_SCAN_RESULT_%s\n' "${TEST_TRIVY_HEADER:-V3}"
if [ -n "${TEST_TRIVY_OUTPUT+x}" ]; then
  printf '%s' "${TEST_TRIVY_OUTPUT}"
  exit 0
fi
 _ids_set=0
case "${_last}" in
  *shopping-cart-basket:sha-*) if [ "${TEST_LATEST_IDS_shopping_cart_basket+x}" = x ]; then _svcids="${TEST_LATEST_IDS_shopping_cart_basket}"; _ids_set=1; fi ;;
  *shopping-cart-frontend:sha-*) if [ "${TEST_LATEST_IDS_shopping_cart_frontend+x}" = x ]; then _svcids="${TEST_LATEST_IDS_shopping_cart_frontend}"; _ids_set=1; fi ;;
  *shopping-cart-order:sha-*) if [ "${TEST_LATEST_IDS_shopping_cart_order+x}" = x ]; then _svcids="${TEST_LATEST_IDS_shopping_cart_order}"; _ids_set=1; fi ;;
  *shopping-cart-payment:sha-*) if [ "${TEST_LATEST_IDS_shopping_cart_payment+x}" = x ]; then _svcids="${TEST_LATEST_IDS_shopping_cart_payment}"; _ids_set=1; fi ;;
  *shopping-cart-product-catalog:sha-*) if [ "${TEST_LATEST_IDS_shopping_cart_product_catalog+x}" = x ]; then _svcids="${TEST_LATEST_IDS_shopping_cart_product_catalog}"; _ids_set=1; fi ;;
  *) _svcids= ;;
esac
if [ "${_ids_set}" -eq 1 ]; then
  for _id in ${_svcids}; do printf '%s|%s|%s \n' "${_id}" "${TEST_LATEST_SEVERITY:-HIGH}" "${TEST_LATEST_SCORE:-8.5}"; done
else
  _i=0
  while [ "${_i}" -lt "${_count}" ]; do
    printf 'CVE-STUB-%s|%s|%s \n' "${_i}" "${TEST_LATEST_SEVERITY:-HIGH}" "${TEST_LATEST_SCORE:-8.5}"
    _i=$((_i + 1))
  done
fi
EOF
  chmod +x "${TEST_BIN_DIR}/trivy"

  cat >"${TEST_BIN_DIR}/wget" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${WGET_LOG}"

_out_mode=""
_out_file=""
_post_data=""
_spider="false"
_url=""
_auth_header=""
_accept_header=""
_content_type_header=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -qO)
      _out_mode="file"
      shift
      _out_file="$1"
      ;;
    -qO-)
      _out_mode="stdout"
      ;;
    -S)
      ;;
    --spider)
      _spider="true"
      ;;
    --post-data=*)
      _post_data="${1#--post-data=}"
      ;;
    --header=Authorization:*)
      _auth_header="${1#--header=}"
      ;;
    --config=*)
      _wgetrc_file="${1#--config=}"
      if [ -f "${_wgetrc_file}" ]; then
        _auth_header="$(sed -n 's/^header = //p' "${_wgetrc_file}")"
      fi
      ;;
    --header=Accept:*)
      _accept_header="${1#--header=}"
      ;;
    --header=Content-Type:*)
      _content_type_header="${1#--header=}"
      ;;
    http*)
      _url="$1"
      ;;
  esac
  shift
done

case "${_url}" in
  https://ghcr.io/token*)
    [ "${_out_mode}" = "file" ] || exit 1
    printf '{"token":"registry-token"}' >"${_out_file}"
    exit 0
    ;;
  https://ghcr.io/v2/*/tags/list*)
    [ "${_out_mode}" = "file" ] || exit 1
    if [ "${TEST_NO_CANDIDATE:-0}" = "1" ]; then
      printf '{"name":"repo","tags":["latest"]}\n' >"${_out_file}"
      exit 0
    fi
    printf '{"name":"repo","tags":["latest","%s","sha-old"]}\n' "${TEST_SHA_TAG:-sha-new}" >"${_out_file}"
    exit 0
    ;;
  https://ghcr.io/v2/*/manifests/latest|https://ghcr.io/v2/*/manifests/sha-*)
    [ "${_spider}" = "true" ] || exit 1
    case "${_accept_header}" in
      *application/vnd.oci.image.index.v1+json*) ;;
      *) exit 1 ;;
    esac
    case "${_url}" in
      *"/manifests/latest")
        _digest="${TEST_LATEST_DIGEST:-sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef}"
        ;;
      *"/manifests/${TEST_SHA_TAG:-sha-new}")
        _digest="${TEST_LATEST_DIGEST:-sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef}"
        ;;
      *)
        _digest="sha256:olderdigest"
        ;;
    esac
    printf '  docker-content-digest: %s\r\n' "${_digest}" >&2
    printf '  HTTP/1.1 200 OK\r\n' >&2
    exit 0
    ;;
  *actions/workflows/*/dispatches)
    [ "${_out_mode}" = "stdout" ] || exit 1
    [ "${_post_data}" = '{"ref":"main"}' ] || exit 1
    [ "${_accept_header}" = 'Accept: application/vnd.github+json' ] || exit 1
    [ "${_content_type_header}" = 'Content-Type: application/json' ] || exit 1
    [ "${_auth_header}" = "Authorization: Bearer ${GH_TOKEN}" ] || exit 1
    exit 0
    ;;
esac

exit 1
EOF
  chmod +x "${TEST_BIN_DIR}/wget"

  cat >"${TEST_BIN_DIR}/curl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${CURL_LOG:-/dev/null}"
_config=""
_post_file=""
_arg_url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --config) shift; _config="$1" ;;
    --data-binary) shift; _post_file="${1#@}" ;;
    --connect-timeout|--max-time) shift ;;
    http*) _arg_url="$1" ;;
  esac
  shift
done
_url="$(sed -n 's/^url = "\(.*\)"$/\1/p' "${_config}" 2>/dev/null | head -n1)"
[ -n "${_url}" ] || _url="${_arg_url}"
_body="$(sed -n 's/^output = "\(.*\)"$/\1/p' "${_config}" 2>/dev/null | head -n1)"
_headers="$(sed -n 's/^dump-header = "\(.*\)"$/\1/p' "${_config}" 2>/dev/null | head -n1)"
if [ -n "${_url}" ]; then printf '%s\n' "${_url}" >>"${CURL_LOG:-/dev/null}"; fi
case "${_url}" in
  */metrics/job/*)
    _payload="$(cat "${_post_file}")"
    _metric_line="$(printf '%s\n' "${_payload}" | sed -n '/^k3dm_app_cve_candidate_resolution{/p')"
    printf '%s|%s\n' "${_url}" "${_metric_line}" >>"${METRIC_LOG:-/dev/null}"
    _state_tmp="${METRIC_STATE:-/dev/null}.tmp"
    if [ -f "${METRIC_STATE:-}" ]; then awk -F'|' -v url="${_url}" '$1 != url' "${METRIC_STATE}" >"${_state_tmp}"; else : >"${_state_tmp}"; fi
    printf '%s|%s\n' "${_url}" "${_metric_line}" >>"${_state_tmp}"
    mv "${_state_tmp}" "${METRIC_STATE}"
    printf 202
    ;;
  https://ghcr.io/token*)
    if [ "${TEST_TOKEN_EMPTY:-0}" = 1 ]; then : >"${_body}"; printf 401
    else printf '{"token":"registry-token"}' >"${_body}"; printf 200; fi
    ;;
  https://ghcr.io/v2/*/tags/list*)
    # Captured GHCR shape: M4 against ghcr.io, 2026-11-06; payment page 1 used a
    # Link rel=next path and page 2 held sha-d50487355de33131eb8a8744a70ab168d3ff30e9.
    if [ "${TEST_PAGINATED_TAGS:-0}" = 1 ]; then
      grep -q '^header = "Authorization: Bearer registry-token"$' "${_config}" || exit 98
      if [ -n "${TEST_LINK_MODE:-}" ]; then
        case "${TEST_LINK_MODE}" in
          host) _next='https://evil.example/v2/wilddog64/shopping-cart-payment/tags/list?last=page2&n=0' ;;
          path) _next='/v2/other/repo/tags/list?last=page2&n=0' ;;
          repeat) _next='/v2/wilddog64/shopping-cart-payment/tags/list?last=page1&n=0' ;;
        esac
        printf '{"name":"wilddog64/shopping-cart-payment","tags":["sha-old"]}' >"${_body}"
        printf 'HTTP/1.1 200 OK\r\nLink: <%s>; rel="next"\r\n\r\n' "${_next}" >"${_headers}"
        printf 200
        exit 0
      fi
      case "${_url}" in
        *'last=page1'*)
          printf '{"name":"wilddog64/shopping-cart-payment","tags":["sha-old"]}' >"${_body}"
          printf 'HTTP/1.1 200 OK\r\nLink: </v2/wilddog64/shopping-cart-payment/tags/list?last=page2&n=0>; rel="next"\r\n\r\n' >"${_headers}"
          printf 200
          ;;
        *'last=page2'*)
          if [ -n "${TEST_TAGS_PAGE2_CODE:-}" ]; then printf '%s' "${TEST_TAGS_PAGE2_CODE}"; exit 0; fi
          printf '{"name":"wilddog64/shopping-cart-payment","tags":["sha-d50487355de33131eb8a8744a70ab168d3ff30e9"]}' >"${_body}"
          printf 'HTTP/1.1 200 OK\r\n\r\n' >"${_headers}"
          printf 200
          ;;
        *)
          printf '{"name":"wilddog64/shopping-cart-payment","tags":["sha-old"]}' >"${_body}"
          printf 'HTTP/1.1 200 OK\r\nLink: </v2/wilddog64/shopping-cart-payment/tags/list?last=page2&n=0>; rel="next"\r\n\r\n' >"${_headers}"
          printf 200
          ;;
      esac
    elif [ "${TEST_TAGS_401:-0}" = 1 ]; then printf 401
    elif [ "${TEST_TAGS_503:-0}" = 1 ]; then printf 503
    elif [ "${TEST_NO_CANDIDATE:-0}" = 1 ]; then printf '{"name":"repo","tags":["latest"]}' >"${_body}"; printf 200
    else printf '{"name":"repo","tags":["latest","%s","sha-old"]}' "${TEST_SHA_TAG:-sha-new}" >"${_body}"; printf 200; fi
    ;;
  https://ghcr.io/v2/*/manifests/*)
    _tag="${_url##*/}"
    if [ "${TEST_MANIFEST_401:-0}" = 1 ]; then printf 401
    elif [ "${TEST_MANIFEST_404_WITH_DIGEST:-0}" = 1 ] && [ "${_tag}" = latest ]; then
      printf 'HTTP/1.1 404 Not Found\r\nDocker-Content-Digest: sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef\r\n\r\n' >"${_headers}"
      printf 404
    elif [ "${TEST_NO_LATEST_DIGEST:-0}" = 1 ] && [ "${_tag}" = latest ]; then printf 404
    else
      if [ "${_tag}" = latest ] || [ "${_tag}" = "${TEST_SHA_TAG:-sha-new}" ] || [ "${_tag}" = sha-d50487355de33131eb8a8744a70ab168d3ff30e9 ]; then _digest="${TEST_LATEST_DIGEST:-sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef}"; else _digest=sha256:abad1dea; fi
      printf 'HTTP/1.1 200 OK\r\nDocker-Content-Digest: %s\r\n\r\n' "${_digest}" >"${_headers}"
      printf 200
    fi
    ;;
  https://api.github.com/repos/*/actions/workflows/*/dispatches)
    grep -q '^request = "POST"$' "${_config}" || exit 1
    grep -q '^header = "Authorization: Bearer ' "${_config}" || exit 1
    printf 204
    ;;
  *)
    if [ -n "${_post_file}" ] && [ -f "${_post_file}" ]; then cat "${_post_file}" >>"${CURL_LOG:-/dev/null}"; fi
    printf 200
    ;;
esac
EOF
  chmod +x "${TEST_BIN_DIR}/curl"

  cat >"${TEST_BIN_DIR}/kubectl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${KUBECTL_LOG}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --server|--token|--certificate-authority|--kubeconfig)
      if [ "$1" = --kubeconfig ]; then cp "$2" "${KUBECONFIG_CAPTURE_DIR}/config"; fi
      shift 2
      ;;
    --insecure-skip-tls-verify=true)
      shift
      ;;
    *)
      break
      ;;
  esac
done

_test_ledger_path() {
  if [ -n "${TEST_LEDGER_DIR:-}" ]; then
    _ledger_service=""
    for _arg in "$@"; do
      case "${_arg}" in cve-ledger-*) _ledger_service="${_arg#cve-ledger-}" ;; esac
    done
    if [ -z "${_ledger_service}" ]; then
      for _arg in "$@"; do
        if [ -f "${_arg}" ]; then
          _ledger_name="$(jq -r '.metadata.name // ""' "${_arg}" 2>/dev/null || true)"
          case "${_ledger_name}" in cve-ledger-*) _ledger_service="${_ledger_name#cve-ledger-}" ;; esac
        fi
      done
    fi
    [ -n "${_ledger_service}" ] || return 1
    printf '%s/%s.json' "${TEST_LEDGER_DIR}" "${_ledger_service}"
  else
    printf '%s' "${TEST_LEDGER_STATE:-}"
  fi
}
_ledger_state_path="$(_test_ledger_path "$@" 2>/dev/null || true)"

case "$*" in
  -n\ platform-ops\ get\ configmap\ cve-ledger-*)
    [ "${TEST_LEDGER_READ_FAIL:-0}" = 0 ] || exit 1
    if [ -n "${_ledger_state_path}" ] && [ -s "${_ledger_state_path}" ]; then cat "${_ledger_state_path}"; exit 0; fi
    exit 0
    ;;
  -n\ platform-ops\ create\ -f\ *k3dm-ledger.*)
    [ -n "${_ledger_state_path}" ] || exit 1
    if [ -s "${_ledger_state_path}" ]; then printf '%s\n' 'Error from server (AlreadyExists)' >&2; exit 1; fi
    cp "$5" "${_ledger_state_path}"
    exit 0
    ;;
  -n\ platform-ops\ replace\ -f\ *k3dm-ledger.*)
    [ -n "${_ledger_state_path}" ] || exit 1
    [ "${TEST_LEDGER_WRITE_FAIL:-0}" = 0 ] || { printf '%s\n' 'replacement denied' >&2; exit 1; }
    _ledger_conflicts=0
    [ -f "${TEST_LEDGER_CONFLICT_FILE:-}" ] && _ledger_conflicts="$(cat "${TEST_LEDGER_CONFLICT_FILE}")"
    if [ "${_ledger_conflicts}" -gt 0 ]; then
      printf '%s\n' "$((_ledger_conflicts - 1))" >"${TEST_LEDGER_CONFLICT_FILE}"
      printf '%s\n' 'Error from server (Conflict): object modified' >&2
      exit 1
    fi
    cp "$5" "${_ledger_state_path}"
    exit 0
    ;;
  "-n cicd get secret cluster-ubuntu-hostinger -o jsonpath={.data.server}")
    printf '%s' "${TEST_SECRET_SERVER_B64}"
    exit 0
    ;;
  "-n cicd get secret cluster-ubuntu-hostinger -o jsonpath={.data.config}")
    printf '%s' "${TEST_SECRET_CONFIG_B64}"
    exit 0
    ;;
  -n\ platform-ops\ get\ configmaps\ *-o\ json)
    if [ -n "${TEST_RESCAN_LIST_FILE:-}" ]; then cat "${TEST_RESCAN_LIST_FILE}"; exit 0; fi
    exit 1
    ;;
  -n\ platform-ops\ get\ configmap\ *-o\ json)
    if [ -n "${TEST_RESCAN_EVENT_FILE:-}" ]; then cat "${TEST_RESCAN_EVENT_FILE}"; exit 0; fi
    exit 1
    ;;
  -n\ platform-ops\ patch\ configmap\ *)
    if [ -n "${TEST_RESCAN_PATCH_FILE:-}" ]; then printf '%s' "$9" >"${TEST_RESCAN_PATCH_FILE}"; exit 0; fi
    exit 1
    ;;
  -n\ platform-ops\ create\ -f\ *)
    [ -n "${EVENT_CREATED_FILE:-}" ] || exit 1
    cat "$5" >"${EVENT_CREATED_FILE}"
    exit 0
    ;;
  "get vulnerabilityreports.aquasecurity.github.io -A -o json")
    if [ -n "${TEST_REPORT_JSON:-}" ]; then printf '%s\n' "${TEST_REPORT_JSON}"; exit 0; fi
    printf '%s\n' "${TEST_REPORT_ROWS:-}" | jq -Rn --arg rows "${TEST_REPORT_ROWS:-}" '
      [$rows | split("\n")[] | select(length > 0) | split(" ") as $r | {
        metadata:{namespace:$r[0],name:$r[1]},
        report:{artifact:{repository:$r[2],tag:(if $r[3] == "" then null else $r[3] end),digest:"sha256:fixture"},
          vulnerabilities:([range(0;($r[4]|tonumber)) | {severity:"CRITICAL",score:9.6,vulnerabilityID:("CVE-fixture-" + tostring),fixedVersion:"1.0"}]
            + [range(0;($r[5]|tonumber)) | {severity:"HIGH",score:7.5,vulnerabilityID:("CVE-fixture-" + tostring),fixedVersion:"1.0"}])}
      }] | {items:.}'
    exit 0
    ;;
  -n\ shopping-cart-apps\ get\ vulnerabilityreport.aquasecurity.github.io\ *\ -o\ json)
    if [ -n "${TEST_REPORT_READ_FAIL_AT:-}" ]; then
      _read_count=0
      [ -f "${TEST_REPORT_READ_COUNT_FILE:-}" ] && _read_count="$(cat "${TEST_REPORT_READ_COUNT_FILE}")"
      _read_count=$((_read_count + 1))
      printf '%s\n' "${_read_count}" >"${TEST_REPORT_READ_COUNT_FILE}"
      [ "${_read_count}" -ne "${TEST_REPORT_READ_FAIL_AT}" ] || exit 1
    fi
    if [ -n "${TEST_REPORT_JSON:-}" ]; then printf '%s\n' "${TEST_REPORT_JSON}" | jq --arg name "${5:-}" '.items[] | select(.metadata.name == $name)'; exit 0; fi
    _name="${5:-}"
    case "${_name}" in
      basket-report) _details="${TEST_REPORT_DETAILS_basket_report:-}" ;;
      frontend-report) _details="${TEST_REPORT_DETAILS_frontend_report:-}" ;;
      order-report) _details="${TEST_REPORT_DETAILS_order_report:-}" ;;
      payment-report) _details="${TEST_REPORT_DETAILS_payment_report:-}" ;;
      product-catalog-report) _details="${TEST_REPORT_DETAILS_product_catalog_report:-}" ;;
      *) _details="" ;;
    esac
    printf '%s\n' "${_details}" | jq -Rn --arg details "${_details}" '
      {report:{vulnerabilities:[$details | split("\n")[] | select(length > 0) | split("|") as $f | {severity:$f[0],score:(if $f[0] == "CRITICAL" then 9.6 elif $f[0] == "HIGH" then 7.5 else 0 end),vulnerabilityID:$f[1],fixedVersion:$f[2]}]}}'
    exit 0
    ;;
  -n\ platform-ops\ get\ configmap\ app-cve-scan-rebuild-state\ *)
    [ -n "${TEST_REBUILD_LAST_DISPATCH:-}" ] || exit 1
    printf '%s' "${TEST_REBUILD_LAST_DISPATCH}"
    exit 0
    ;;
  -n\ platform-ops\ patch\ configmap\ app-cve-scan-rebuild-state\ *)
    exit 0
    ;;
  -n\ cicd\ get\ application\ *targetRevision*)
    printf '%s' deploy/hub
    exit 0
    ;;
  -n\ cicd\ patch\ application\ *\ --type\ merge\ -p\ *)
    exit 0
    ;;
  -n\ cicd\ annotate\ application\ *\ argocd.argoproj.io/refresh=hard\ --overwrite)
    exit 0
    ;;
esac

exit 1
EOF
  chmod +x "${TEST_BIN_DIR}/kubectl"

  export COSIGN_LOG="${BATS_TEST_TMPDIR}/cosign.log"
  : >"${COSIGN_LOG}"
  cat >"${TEST_BIN_DIR}/cosign" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${COSIGN_LOG}"
case "$1" in
  verify-attestation) exit "${TEST_COSIGN_ATTEST_EXIT:-${TEST_COSIGN_EXIT:-0}}" ;;
  *) exit "${TEST_COSIGN_EXIT:-0}" ;;
esac
EOF
  chmod +x "${TEST_BIN_DIR}/cosign"

  export TEST_COSIGN_PUB="${BATS_TEST_TMPDIR}/cosign.pub"
  printf -- '-----BEGIN PUBLIC KEY-----\nTESTKEY\n-----END PUBLIC KEY-----\n' >"${TEST_COSIGN_PUB}"

  cat >"${BATS_TEST_TMPDIR}/scripts/notify.sh" <<'EOF'
#!/bin/sh
printf '%s|%s|%s\n' "$1" "$2" "$3" >>"${NOTIFY_LOG}"
EOF
  chmod +x "${BATS_TEST_TMPDIR}/scripts/notify.sh"

  export TEST_SECRET_SERVER_B64
  TEST_SECRET_SERVER_B64="$(printf '%s' 'https://2.25.146.252:6443' | base64)"
  export TEST_SECRET_CONFIG_B64
  TEST_SECRET_CONFIG_B64="$(printf '%s' '{"bearerToken":"remote-token","tlsClientConfig":{"insecure":true}}' | base64)"

  export SCAN_SCRIPT="${SCAN_SCRIPT:-${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan.sh}"
  export TEST_SCAN_SCRIPT="${BATS_TEST_TMPDIR}/app-cve-scan.sh"
  sed "s|/scripts/notify.sh|${BATS_TEST_TMPDIR}/scripts/notify.sh|g" "${SCAN_SCRIPT}" >"${TEST_SCAN_SCRIPT}"
  chmod +x "${TEST_SCAN_SCRIPT}"
}

_assert_no_pin_write() {
  [ "$(git --git-dir="$BATS_TEST_TMPDIR/origin.git" rev-parse cve-pins/hub)" = "$pin_tip" ]
}

_assert_pinned() {
  git --git-dir="$BATS_TEST_TMPDIR/origin.git" show cve-pins/hub:pins.json |
    jq -e --arg svc "$1" --arg d "$2" '.cvePins[$svc].digest == $d'
  grep -q "annotate application ubuntu-hostinger-$1 argocd.argoproj.io/refresh=hard" "$KUBECTL_LOG"
}

_assert_no_candidate_promotion_or_rebuild() {
  _assert_no_pin_write
  run grep -q 'patch application' "${KUBECTL_LOG}"
  [ "${status}" -eq 1 ]
  run grep -Eq 'actions/workflows/.*/dispatches' "${CURL_LOG}"
  [ "${status}" -eq 1 ]
}

_make_report_fixture() {
  local findings="$1" tag="${2-sha-old}" digest="${3:-sha256:fixture}"
  export TEST_REPORT_JSON
  TEST_REPORT_JSON="$(jq -cn --argjson vulnerabilities "${findings}" --arg tag "${tag}" --arg digest "${digest}" '{items:[{metadata:{namespace:"shopping-cart-apps",name:"basket-report"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-basket",tag:$tag,digest:$digest},summary:{criticalCount:0,highCount:0,unknownCount:2},vulnerabilities:$vulnerabilities}}]}')"
  jq -e '.items | length == 1' <<<"${TEST_REPORT_JSON}" >/dev/null
  jq -e '.items[0].report.artifact.repository == "ghcr.io/wilddog64/shopping-cart-basket"' <<<"${TEST_REPORT_JSON}" >/dev/null
}

_run_basket_candidate_scan() {
  _mode="$1"
  _severity="$2"
  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_LOG="${TRIVY_LOG}" CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="shopping-cart-basket" GH_TOKEN="${TEST_GH_TOKEN:-test-token}" TEST_TRIVY_MODE="${_mode}" \
    TEST_GH_TOKEN="${TEST_GH_TOKEN:-test-token}" TEST_CUT_TOKEN="${TEST_CUT_TOKEN:-}" \
    TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0" \
    TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0" \
    TEST_LATEST_CVES_shopping_cart_basket=1 TEST_LATEST_SEVERITY="${_severity}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"
}

_load_rescan_functions() {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/rescan-functions.sh"
  . "$BATS_TEST_TMPDIR/rescan-functions.sh"
}

_make_rescan_event() {
  local name="$1" repo="${2:-ghcr.io/wilddog64/shopping-cart-basket}" digest="${3:-sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}"
  jq -cn --arg name "$name" --arg repo "$repo" --arg digest "$digest" \
    '{metadata:{name:$name},data:{state:"applied",service:"shopping-cart-basket",created_at:"2026-12-18T00:00:00Z",to_digest:$digest,"event.json":({image_repository:$repo}|tojson),"targets.json":"[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"1.0\"}]"}}'
}

@test "all-skipped run exits 1 with the fatal zero-match diagnostic" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_REPORT_ROWS=""

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"no VulnerabilityReport found for ghcr.io/wilddog64/shopping-cart-basket"* ]]
  [[ "${output}" == *"ZERO VulnerabilityReports matched"* ]]
  [ ! -s "${WGET_LOG}" ]
}

@test "improved candidate (subset, fewer) is promoted with a partial trigger" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  export TEST_REPORT_JSON
  TEST_REPORT_JSON="$(jq -cn '{items:[{metadata:{namespace:"shopping-cart-apps",name:"basket-report"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-basket",tag:"sha-old",digest:"sha256:old"},vulnerabilities:[{severity:"HIGH",vulnerabilityID:"CVE-A",fixedVersion:"1"},{severity:"HIGH",vulnerabilityID:"CVE-B",fixedVersion:"1"},{severity:"CRITICAL",vulnerabilityID:"CVE-C",fixedVersion:"1"}]}}]}')"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_pinned shopping-cart-basket sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef
  grep -q 'improves deployed image (3 → 1' <<<"${output}"
  grep -q 'partial: 3→1;remaining=CVE-A;' "${NOTIFY_LOG}"
  run grep -q 'actions/workflows/.*/dispatches' "${CURL_LOG}"
  [ "${status}" -eq 1 ]
}

@test "candidate with a finding the deployed image lacks is not promoted" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A CVE-Z"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-C","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=new-finding'* ]]
  grep -q 'actions/workflows/.*/dispatches' "${CURL_LOG}"
}

@test "candidate with the same finding set is not promoted" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A CVE-B"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"CRITICAL","vulnerabilityID":"CVE-B","fixedVersion":"2"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=not-fewer'* ]]
  grep -q 'actions/workflows/.*/dispatches' "${CURL_LOG}"
}

@test "candidate with the deployed tag is not promoted" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"2"}]' "sha-old"
  export TEST_SHA_TAG="sha-old"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=same-image'* ]]

  export TEST_SHA_TAG="sha-new" TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"2"}]' "" "sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=same-image'* ]]

  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"2"}]' "v1.2.3" "sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=same-image'* ]]
}

@test "unfixed deployed findings do not count toward improvement" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-X","fixedVersion":""}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=not-fewer'* ]]
  grep -q 'actions/workflows/.*/dispatches' "${CURL_LOG}"
}

@test "COSIGN_VERIFY=1 refuses an unsigned improved candidate" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  export COSIGN_VERIFY=1 COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" TEST_COSIGN_EXIT=1
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-C","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'FAILED cosign verify — refusing to promote unsigned/unverified image'* ]]
  grep -q 'warning|App CVE Promotion Blocked (unsigned): shopping-cart-basket|Improved candidate ' "${NOTIFY_LOG}"
  _assert_no_pin_write
}

@test "COSIGN_VERIFY=1 signed improved candidate is promoted" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  export COSIGN_VERIFY=1 COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" TEST_COSIGN_EXIT=0
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-C","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"SIGGATE shopping-cart-basket: candidate "*" cosign-verified"* ]]
  _assert_pinned shopping-cart-basket sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef
}

@test "COSIGN_VERIFY_ATTESTATION=1 refuses an unattested improved candidate" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  export COSIGN_VERIFY=1 COSIGN_VERIFY_ATTESTATION=1 COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}"
  export TEST_COSIGN_EXIT=0 TEST_COSIGN_ATTEST_EXIT=1
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-C","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *'FAILED vuln-attestation verify — refusing to promote unattested image'* ]]
  grep -q 'warning|App CVE Promotion Blocked (unattested): shopping-cart-basket|Improved, signed candidate ' "${NOTIFY_LOG}"
  _assert_no_pin_write
}

@test "COSIGN_VERIFY_ATTESTATION=1 signed and attested improved candidate is promoted" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A"
  export COSIGN_VERIFY=1 COSIGN_VERIFY_ATTESTATION=1 COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}"
  export TEST_COSIGN_EXIT=0 TEST_COSIGN_ATTEST_EXIT=0
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-C","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ATTESTGATE shopping-cart-basket: candidate "*" vuln-attestation verified"* ]]
  _assert_pinned shopping-cart-basket sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef
}

@test "APP_CVE_PROMOTE_IMPROVED=0 restores clean-only" {
  export APP_SERVICES="shopping-cart-basket" GH_TOKEN="test-token" TEST_SHA_TAG="sha-new"
  export TEST_LATEST_IDS_shopping_cart_basket="CVE-A" APP_CVE_PROMOTE_IMPROVED=0
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-B","fixedVersion":"1"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  _assert_no_pin_write
  [[ "${output}" == *'reason=disabled'* ]]
  grep -q 'actions/workflows/.*/dispatches' "${CURL_LOG}"
}

@test "vulnerable deployed image with vulnerable latest dispatches rebuild instead of promotion" {
  export APP_SERVICES="shopping-cart-order"
  export GH_TOKEN="test-token"
  export TEST_SHA_TAG="sha-order-new"
  export TEST_LATEST_DIGEST="sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  export TEST_REPORT_ROWS="shopping-cart-apps order-report ghcr.io/wilddog64/shopping-cart-order sha-old 1 1"
  export TEST_REPORT_DETAILS_order_report="CRITICAL|CVE-1|2.0.0"
  export TEST_LATEST_CVES_shopping_cart_order=2

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    GH_TOKEN="${GH_TOKEN}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_order_report="${TEST_REPORT_DETAILS_order_report}" \
    TEST_LATEST_CVES_shopping_cart_order="${TEST_LATEST_CVES_shopping_cart_order}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  grep -q 'shopping-cart-order/actions/workflows/ci.yml/dispatches' "${CURL_LOG}"
  run grep -qF "${GH_TOKEN}" "${CURL_LOG}" "${WGET_LOG}"
  [ "$status" -eq 1 ]
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-order' "${KUBECTL_LOG}"
  grep -q 'warning|App CVE: shopping-cart-order|' "${NOTIFY_LOG}"
}

@test "rebuild dispatched within the cooldown is skipped without notifying" {
  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="shopping-cart-order" \
    GH_TOKEN="test-token" \
    TEST_SHA_TAG="sha-order-new" \
    TEST_LATEST_DIGEST="sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef" \
    TEST_REPORT_ROWS="shopping-cart-apps order-report ghcr.io/wilddog64/shopping-cart-order sha-old 1 1" \
    TEST_REPORT_DETAILS_order_report="CRITICAL|CVE-1|2.0.0" \
    TEST_LATEST_CVES_shopping_cart_order=2 \
    TEST_REBUILD_LAST_DISPATCH="$(( $(date -u +%s) - 3600 ))" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"within cooldown"* ]]
  run grep -c 'dispatches' "${CURL_LOG}"
  [ "${output}" = "0" ]
  run grep -c 'App CVE: shopping-cart-order' "${NOTIFY_LOG}"
  [ "${output}" = "0" ]
}

@test "rebuild dispatched after the cooldown expires dispatches and records the time" {
  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="shopping-cart-order" \
    GH_TOKEN="test-token" \
    TEST_SHA_TAG="sha-order-new" \
    TEST_LATEST_DIGEST="sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef" \
    TEST_REPORT_ROWS="shopping-cart-apps order-report ghcr.io/wilddog64/shopping-cart-order sha-old 1 1" \
    TEST_REPORT_DETAILS_order_report="CRITICAL|CVE-1|2.0.0" \
    TEST_LATEST_CVES_shopping_cart_order=2 \
    TEST_REBUILD_LAST_DISPATCH="$(( $(date -u +%s) - 300000 ))" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" != *"within cooldown"* ]]
  run grep -c 'shopping-cart-order/actions/workflows/ci.yml/dispatches' "${CURL_LOG}"
  [ "${output}" -ge 1 ]
  run grep -c 'patch configmap app-cve-scan-rebuild-state' "${KUBECTL_LOG}"
  [ "${output}" -ge 1 ]
}

@test "vulnerable deployed image with clean latest promotes exact digest on the pin branch" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"PROMOTION shopping-cart-basket: pinned ghcr.io/wilddog64/shopping-cart-basket@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"* ]]
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
  grep -q 'annotate application ubuntu-hostinger-shopping-cart-basket argocd.argoproj.io/refresh=hard --overwrite' "${KUBECTL_LOG}"
  grep -q 'warning|App CVE Promotion: shopping-cart-basket|' "${NOTIFY_LOG}"
}

@test "failed Trivy execution skips promotion and rebuild and hides scanner output" {
  export APP_SERVICES="shopping-cart-basket"
  export GH_TOKEN="dedicated-test-token"
  export TEST_TRIVY_MODE="failure"
  export TEST_TRIVY_AUTH_OBS_LOG="${BATS_TEST_TMPDIR}/trivy-auth-observation.log"
  : >"${TEST_TRIVY_AUTH_OBS_LOG}"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"

  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_LOG="${TRIVY_LOG}" CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" GH_OWNER="wilddog64" GH_TOKEN="${GH_TOKEN}" TEST_TRIVY_MODE="${TEST_TRIVY_MODE}" \
    TEST_TRIVY_AUTH_OBS_LOG="${TEST_TRIVY_AUTH_OBS_LOG}" TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=registry-auth)"* ]]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new: unauthorized: <redacted>"* ]]
  [[ "${output}" == *"FATAL: 1 candidate scan(s) failed"* ]]
  [[ "${output}" != *"${GH_TOKEN}"* ]]
  _assert_no_candidate_promotion_or_rebuild
  _credential_b64="$(printf '%s:%s' 'wilddog64' "${GH_TOKEN}" | base64 | tr -d '\n')"
  [[ "${output}" != *"${_credential_b64}"* ]]
  run grep -qF -- "${GH_TOKEN}" "${TRIVY_LOG}" "${CURL_LOG}" "${NOTIFY_LOG}" "${TEST_TRIVY_AUTH_OBS_LOG}"
  [ "${status}" -eq 1 ]
  run grep -qF -- "${_credential_b64}" "${TRIVY_LOG}" "${CURL_LOG}" "${NOTIFY_LOG}" "${TEST_TRIVY_AUTH_OBS_LOG}"
  [ "${status}" -eq 1 ]
  IFS='|' read -r _auth_config_path _auth_dir_mode _auth_file_mode _auth_matches _trivy_argv <"${TEST_TRIVY_AUTH_OBS_LOG}"
  [ "${_auth_dir_mode}" = "700" ]
  [ "${_auth_file_mode}" = "600" ]
  [ "${_auth_matches}" = "true" ]
  [ -n "${_auth_config_path}" ]
  [[ "${_trivy_argv}" != *"${_auth_config_path}"* ]]
  run grep -qF -- "${_auth_config_path}" "${TRIVY_LOG}"
  [ "${status}" -eq 1 ]
  [ ! -e "${_auth_config_path}" ]
  grep -q 'App CVE Candidate Scan Failed: shopping-cart-basket' "${NOTIFY_LOG}"
}

@test "malformed Trivy result is unknown and cannot promote" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_TRIVY_MODE="invalid"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"

  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_LOG="${TRIVY_LOG}" CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" TEST_TRIVY_MODE="${TEST_TRIVY_MODE}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=invalid-output)"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "empty Trivy output is unknown and cannot promote or rebuild" {
  _run_basket_candidate_scan empty HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=invalid-output)"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "non-auth Trivy execution error is unknown and cannot promote or rebuild" {
  _run_basket_candidate_scan execution HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=execution)"* ]]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new: scan engine failed unexpectedly"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy registry transport error is unknown and cannot promote or rebuild" {
  _run_basket_candidate_scan transport HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=registry-transport)"* ]]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new: lookup failed: no such host"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy connection refused remains a registry transport failure" {
  _run_basket_candidate_scan refused HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=registry-transport)"* ]]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new: dial tcp: connection refused"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy detail is stderr only and scan failure remains on stdout" {
  export APP_SERVICES="shopping-cart-basket"
  export GH_TOKEN="stderr-control-token"
  export TEST_TRIVY_MODE="timeout"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  _stdout_file="${BATS_TEST_TMPDIR}/scan.stdout"
  _stderr_file="${BATS_TEST_TMPDIR}/scan.stderr"

  run /bin/sh -c '"$1" >"$2" 2>"$3"; exit "$?"' sh "${TEST_SCAN_SCRIPT}" "${_stdout_file}" "${_stderr_file}"
  [ "${status}" -eq 1 ]
  grep -q 'candidate scan failed (reason=timeout)' "${_stdout_file}"
  grep -q 'FATAL: 1 candidate scan(s) failed' "${_stdout_file}"
  grep -q 'trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new:.*context deadline exceeded' "${_stderr_file}"
  run grep -q 'trivy error for' "${_stdout_file}"
  [ "${status}" -eq 1 ]
  run grep -q 'candidate scan failed' "${_stderr_file}"
  [ "${status}" -eq 1 ]
  _assert_no_candidate_promotion_or_rebuild
}

@test "only the app-cve-scan CronJob deadlines and TTL change" {
  _cronjob="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  _app_values="$(awk '/name: app-cve-scan$/ { in_app=1 } in_app && /activeDeadlineSeconds:/ { deadline=$2 } in_app && /ttlSecondsAfterFinished:/ { ttl=$2; print deadline, ttl; exit }' "${_cronjob}")"
  _verify_values="$(awk '/name: cve-remediation-verify$/ { in_verify=1 } in_verify && /ttlSecondsAfterFinished:/ { ttl=$2 } in_verify && /activeDeadlineSeconds:/ { print $2, ttl; exit }' "${_cronjob}")"
  [ "${_app_values}" = "2400 90000" ]
  [ "${_verify_values}" = "120 3600" ]
}

@test "Trivy deadline exceeded is logged as timeout and remains a failed candidate" {
  _run_basket_candidate_scan timeout HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=timeout)"* ]]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new:"* ]]
  [[ "${output}" == *"context deadline exceeded"* ]]
  [[ "${output}" != *"immutable candidate ghcr.io/wilddog64/shopping-cart-basket:sha-new is clean"* ]]
  [[ "${output}" != *"candidate scan failed (reason=execution)"* ]]
  grep -q -- '--timeout 10m' "${TRIVY_LOG}"
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy detail redacts all supported token forms and keeps surrounding text" {
  _run_basket_candidate_scan redaction HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"trivy error for ghcr.io/wilddog64/shopping-cart-basket:sha-new: detail <redacted> <redacted> <redacted> visible-tail"* ]]
  [[ "${output}" != *"test-token"* ]]
  [[ "${output}" != *"ghp_abcdefghijklmnopqrstuvwxyz0123456789"* ]]
  [[ "${output}" != *"github_pat_abcdefghijklmnopqrstuvwxyz0123456789"* ]]
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy detail redacts GH_TOKEN before cutting at the 400 character boundary" {
  export TEST_CUT_TOKEN="test-token-value-that-extends-past-the-cut-boundary"
  export TEST_GH_TOKEN="${TEST_CUT_TOKEN}"
  _run_basket_candidate_scan cut-token HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" != *"${TEST_CUT_TOKEN: -20}"* ]]
  [[ "${output}" != *"${TEST_CUT_TOKEN: -5}"* ]]
  _detail="$(printf '%s\n' "${output}" | sed -n 's/^.*trivy error for .*: //p' | head -n1)"
  [ "${#_detail}" -le 400 ]
  _assert_no_candidate_promotion_or_rebuild
}

@test "Trivy detail redacts ghp_ tokens before cutting at the 400 character boundary" {
  export TEST_CUT_TOKEN="ghp_abcdefghijklmnopqrstuvwxyz1234567890QWERTYUIOPASDFGHJKLZ"
  export TEST_GH_TOKEN="different-gh-token"
  _run_basket_candidate_scan cut-token HIGH
  [ "${status}" -eq 1 ]
  [[ "${output}" != *"${TEST_CUT_TOKEN: -20}"* ]]
  [[ "${output}" != *"${TEST_CUT_TOKEN: -5}"* ]]
  _detail="$(printf '%s\n' "${output}" | sed -n 's/^.*trivy error for .*: //p' | head -n1)"
  [ "${#_detail}" -le 400 ]
  _assert_no_candidate_promotion_or_rebuild
}

@test "missing Trivy binary fails closed" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"

  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_BIN="missing-trivy-for-test" TRIVY_LOG="${TRIVY_LOG}" \
    CURL_LOG="${CURL_LOG}" NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=scanner-unavailable)"* ]]
  [ ! -s "${TRIVY_LOG}" ]
  _assert_no_candidate_promotion_or_rebuild
}

@test "valid zero candidate result retains promotion behavior" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_LOG="${TRIVY_LOG}" CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" != *"trivy error for"* ]]
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
}

@test "valid CRITICAL candidate finding retains rebuild behavior" {
  _run_basket_candidate_scan ok CRITICAL
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"immutable candidate ghcr.io/wilddog64/shopping-cart-basket:sha-new still vulnerable (1)"* ]]
  _assert_no_pin_write
  run grep -q 'patch application' "${KUBECTL_LOG}"
  [ "${status}" -eq 1 ]
  run grep -Eq 'actions/workflows/.*/dispatches' "${CURL_LOG}"
  [ "${status}" -eq 0 ]
}

@test "one unknown candidate does not authorize its promotion in a mixed-service run" {
  export APP_SERVICES="shopping-cart-basket shopping-cart-frontend"
  export TEST_TRIVY_MODE="failure"
  export TEST_TRIVY_FAIL_MATCH="shopping-cart-basket:sha-new"
  export TEST_REPORT_ROWS=$'shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0\nshopping-cart-apps frontend-report ghcr.io/wilddog64/shopping-cart-frontend sha-old 1 0'
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_REPORT_DETAILS_frontend_report="HIGH|CVE-3|1.2.0"

  run env -i "${scan_env[@]}" PATH="${PATH}" TRIVY_LOG="${TRIVY_LOG}" CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" TEST_TRIVY_MODE="${TEST_TRIVY_MODE}" \
    TEST_TRIVY_FAIL_MATCH="${TEST_TRIVY_FAIL_MATCH}" TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_REPORT_DETAILS_frontend_report="${TEST_REPORT_DETAILS_frontend_report}" /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 1 ]
  [[ "${output}" == *"candidate scan failed (reason=registry-auth)"* ]]
  run grep -q 'patch application ubuntu-hostinger-shopping-cart-basket' "${KUBECTL_LOG}"
  [ "${status}" -eq 1 ]
  run grep -Eq 'actions/workflows/.*/dispatches' "${CURL_LOG}"
  [ "${status}" -eq 1 ]
  _assert_pinned shopping-cart-frontend sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef
  git --git-dir="$BATS_TEST_TMPDIR/origin.git" show cve-pins/hub:pins.json | jq -e '.cvePins | has("shopping-cart-basket") | not'
}

@test "COSIGN_VERIFY=1: signed clean candidate is cosign-verified then promoted" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    COSIGN_LOG="${COSIGN_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    COSIGN_VERIFY=1 \
    COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" \
    TEST_COSIGN_EXIT=0 \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  grep -q 'verify --key .* --insecure-ignore-tlog=true ghcr.io/wilddog64/shopping-cart-basket@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef' "${COSIGN_LOG}"
  [[ "${output}" == *"SIGGATE shopping-cart-basket: candidate ghcr.io/wilddog64/shopping-cart-basket:sha-basket-new@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef cosign-verified"* ]]
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
}

@test "COSIGN_VERIFY=1: unsigned clean candidate is refused (no promotion)" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    COSIGN_LOG="${COSIGN_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    COSIGN_VERIFY=1 \
    COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" \
    TEST_COSIGN_EXIT=1 \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"FAILED cosign verify — refusing to promote"* ]]
  grep -q 'warning|App CVE Promotion Blocked (unsigned): shopping-cart-basket|' "${NOTIFY_LOG}"
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-basket' "${KUBECTL_LOG}"
}

@test "COSIGN_VERIFY_ATTESTATION=1: signed + attested clean candidate is promoted" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    COSIGN_LOG="${COSIGN_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    COSIGN_VERIFY=1 \
    COSIGN_VERIFY_ATTESTATION=1 \
    COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" \
    TEST_COSIGN_EXIT=0 \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  grep -q 'verify-attestation --type vuln --key .* --insecure-ignore-tlog=true ghcr.io/wilddog64/shopping-cart-basket@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef' "${COSIGN_LOG}"
  [[ "${output}" == *"ATTESTGATE shopping-cart-basket: candidate ghcr.io/wilddog64/shopping-cart-basket:sha-basket-new@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef vuln-attestation verified"* ]]
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
}

@test "COSIGN_VERIFY_ATTESTATION=1: signed but unattested candidate is refused (no promotion)" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report ghcr.io/wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    COSIGN_LOG="${COSIGN_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    COSIGN_VERIFY=1 \
    COSIGN_VERIFY_ATTESTATION=1 \
    COSIGN_PUBLIC_KEY_FILE="${TEST_COSIGN_PUB}" \
    TEST_COSIGN_EXIT=0 \
    TEST_COSIGN_ATTEST_EXIT=1 \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"FAILED vuln-attestation verify — refusing to promote unattested image"* ]]
  grep -q 'warning|App CVE Promotion Blocked (unattested): shopping-cart-basket|' "${NOTIFY_LOG}"
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-basket' "${KUBECTL_LOG}"
}

@test "registry-less trivy-operator repository form still matches and promotes" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_SHA_TAG="sha-basket-new"
  export TEST_REPORT_ROWS="shopping-cart-apps basket-report wilddog64/shopping-cart-basket sha-old 1 0"
  export TEST_REPORT_DETAILS_basket_report="HIGH|CVE-2|1.4.0"
  export TEST_LATEST_CVES_shopping_cart_basket=0
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_basket_report="${TEST_REPORT_DETAILS_basket_report}" \
    TEST_LATEST_CVES_shopping_cart_basket="${TEST_LATEST_CVES_shopping_cart_basket}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"PROMOTION shopping-cart-basket: pinned ghcr.io/wilddog64/shopping-cart-basket@sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"* ]]
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
}

@test "digest resolution reads busybox-style indented lowercase headers" {
  export APP_SERVICES="shopping-cart-basket"
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    WGET_LOG="${WGET_LOG}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    /bin/sh -c 'tmp="$(mktemp)"; awk '"'"'/^# === MAIN ===/ { exit } { print }'"'"' "$1" >"$tmp"; . "$tmp"; rm -f "$tmp"; _resolve_tag_digest ghcr.io/wilddog64/shopping-cart-basket latest' _ "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [ "${output}" = "${TEST_LATEST_DIGEST}" ]
}

@test "clean frontend image is scanned and skipped" {
  export APP_SERVICES="shopping-cart-frontend"
  export TEST_REPORT_ROWS="shopping-cart-apps frontend-report ghcr.io/wilddog64/shopping-cart-frontend sha-old 0 0"
  export TEST_REPORT_DETAILS_frontend_report=""
  export TEST_LATEST_CVES_shopping_cart_frontend=0

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_frontend_report="${TEST_REPORT_DETAILS_frontend_report}" \
    TEST_LATEST_CVES_shopping_cart_frontend="${TEST_LATEST_CVES_shopping_cart_frontend}" \
  /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"deployed image ghcr.io/wilddog64/shopping-cart-frontend:sha-old has no HIGH/CRITICAL findings"* ]]
  run ! grep -q 'actions/workflows' "${WGET_LOG}"
}

@test "clean payment image is scanned and skipped" {
  export APP_SERVICES="shopping-cart-payment"
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 0 0"
  export TEST_REPORT_DETAILS_payment_report=""
  export TEST_LATEST_CVES_shopping_cart_payment=0

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_payment_report="${TEST_REPORT_DETAILS_payment_report}" \
    TEST_LATEST_CVES_shopping_cart_payment="${TEST_LATEST_CVES_shopping_cart_payment}" \
  /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"deployed image ghcr.io/wilddog64/shopping-cart-payment:sha-old has no HIGH/CRITICAL findings"* ]]
  run ! grep -q 'actions/workflows' "${WGET_LOG}"
}

@test "UNKNOWN score 9.6 counts as CRITICAL and proceeds to candidate resolution" {
  _make_report_fixture '[{"severity":"UNKNOWN","score":9.6,"vulnerabilityID":"CVE-UNKNOWN-96","fixedVersion":"1.2.3"}]'
  export APP_SERVICES="shopping-cart-basket" TEST_NO_CANDIDATE=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"has no HIGH/CRITICAL findings"* ]]
  [[ "${output}" == *"failed to resolve immutable sha-* candidate"* ]]
  grep -q 'CRITICAL|CVE-UNKNOWN-96|1.2.3' "${NOTIFY_LOG}"
  grep -q '/v2/wilddog64/shopping-cart-basket/tags/list' "${CURL_LOG}"
}

@test "UNKNOWN scores normalize to HIGH, while low and unscored findings stay below the gate" {
  _make_report_fixture '[{"severity":"UNKNOWN","score":8.8,"vulnerabilityID":"CVE-UNKNOWN-88","fixedVersion":"2.0"}]'
  export APP_SERVICES="shopping-cart-basket" TEST_NO_CANDIDATE=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" != *"has no HIGH/CRITICAL findings"* ]]
  grep -q 'HIGH|CVE-UNKNOWN-88|2.0' "${NOTIFY_LOG}"

  _make_report_fixture '[{"severity":"UNKNOWN","score":5.0,"vulnerabilityID":"CVE-UNKNOWN-50","fixedVersion":"3.0"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"has no HIGH/CRITICAL findings"* ]]
  _make_report_fixture '[{"severity":"UNKNOWN","vulnerabilityID":"CVE-UNKNOWN-NONE","fixedVersion":"4.0"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"has no HIGH/CRITICAL findings"* ]]
}

@test "vendor severity wins over score" {
  _make_report_fixture '[{"severity":"HIGH","score":9.8,"vulnerabilityID":"CVE-VENDOR-HIGH","fixedVersion":"1.0"}]'
  export APP_SERVICES="shopping-cart-basket" TEST_NO_CANDIDATE=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  grep -q '1 HIGH/CRITICAL CVE(s)' "${NOTIFY_LOG}"
  grep -q 'HIGH|CVE-VENDOR-HIGH|1.0' "${NOTIFY_LOG}"
  run grep -q 'CRITICAL|CVE-VENDOR-HIGH' "${NOTIFY_LOG}"
  [ "${status}" -eq 1 ]

  _make_report_fixture '[{"severity":"LOW","score":9.8,"vulnerabilityID":"CVE-VENDOR-LOW","fixedVersion":"1.0"}]'
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"has no HIGH/CRITICAL findings"* ]]
}

@test "lowercase unknown severity and a string score normalize like the exporter" {
  _make_report_fixture '[{"severity":"unknown","score":9.6,"vulnerabilityID":"CVE-LOWER-UNKNOWN","fixedVersion":"1.0"},{"severity":"UNKNOWN","score":"7.5","vulnerabilityID":"CVE-STRING-SCORE","fixedVersion":"2.0"}]'
  export APP_SERVICES="shopping-cart-basket" TEST_NO_CANDIDATE=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  grep -q '2 HIGH/CRITICAL CVE(s)' "${NOTIFY_LOG}"
  grep -q 'CRITICAL|CVE-LOWER-UNKNOWN|1.0' "${NOTIFY_LOG}"
  grep -q 'HIGH|CVE-STRING-SCORE|2.0' "${NOTIFY_LOG}"
  run grep -q 'CRITICAL|CVE-STRING-SCORE' "${NOTIFY_LOG}"
  [ "${status}" -eq 1 ]
}

@test "candidate V3 parser prints count then distinct IDs and rejects V2 and bad IDs" {
  local functions="${BATS_TEST_TMPDIR}/app-cve-functions.sh"
  awk '/^# === MAIN ===/ { exit } { print }' "${TEST_SCAN_SCRIPT}" >"${functions}"
  _scan_candidate() {
    local header="$1" lines="$2"
    TEST_TRIVY_HEADER="${header}" TEST_TRIVY_OUTPUT="${lines}" TRIVY_LOG="${TRIVY_LOG}" PATH="${PATH}" \
      /bin/sh -c '. "$1"; _scan_image ghcr.io/wilddog64/shopping-cart-basket:sha-test' _ "${functions}"
  }
  run _scan_candidate V3 $'CVE-1|UNKNOWN|9.1 \nCVE-1|HIGH|7.5 \nCVE-2|UNKNOWN|6.0 8.8 \nCVE-3|MEDIUM|9.9 \n'
  [ "${status}" -eq 0 ]
  [ "${output}" = $'3\nCVE-1\nCVE-2' ]
  run _scan_candidate V3 $'CVE-1;rm|HIGH|7.5 \n'
  [ "${status}" -eq 1 ]
  [ "${output}" = "failure=invalid-output" ]
  run _scan_candidate V3 $'|HIGH|7.5 \n'
  [ "${status}" -eq 1 ]
  [ "${output}" = "failure=invalid-output" ]
  run _scan_candidate V2 $'CVE-1|HIGH|7.5 \n'
  [ "${status}" -eq 1 ]
  [ "${output}" = "failure=invalid-output" ]
  run _scan_candidate V1 $'CVE-1|HIGH|7.5 \n'
  [ "${status}" -eq 1 ]
  [ "${output}" = "failure=invalid-output" ]
  grep -q -- '--severity UNKNOWN,HIGH,CRITICAL' "${TRIVY_LOG}"
}

@test "promotion gates refuse an empty digest" {
  local functions="${BATS_TEST_TMPDIR}/app-cve-functions.sh"
  awk '/^# === MAIN ===/ { exit } { print }' "${TEST_SCAN_SCRIPT}" >"${functions}"
  [ -s "${functions}" ]
  run /bin/sh -c '. "$1"; _promotion_gates shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket:sha-new "" improved' _ "${functions}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'failed to resolve digest'* ]]
  grep -q 'warning|App CVE Digest Missing: shopping-cart-basket|' "${NOTIFY_LOG}"
  _assert_no_pin_write

  : >"${NOTIFY_LOG}"
  run /bin/sh -c '. "$1"; _promotion_gates shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket:sha-new "" clean' _ "${functions}"
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'failed to resolve digest'* ]]
  grep -q 'warning|App CVE Digest Missing: shopping-cart-basket|' "${NOTIFY_LOG}"
  _assert_no_pin_write
}

@test "scanner normalization agrees with the exporter's real severity_for" {
  _make_report_fixture '[{"severity":"HIGH","score":9.8,"vulnerabilityID":"CVE-HIGH"},{"severity":"CRITICAL","score":8.0,"vulnerabilityID":"CVE-CRIT"},{"severity":"UNKNOWN","score":9.6,"vulnerabilityID":"CVE-U96"},{"severity":"UNKNOWN","score":8.8,"vulnerabilityID":"CVE-U88"},{"severity":"UNKNOWN","score":5.0,"vulnerabilityID":"CVE-U50"},{"severity":"UNKNOWN","vulnerabilityID":"CVE-U0"}]'
  export APP_SERVICES="shopping-cart-basket" TEST_NO_CANDIDATE=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  grep -q '4 HIGH/CRITICAL CVE(s)' "${NOTIFY_LOG}"
  local report_fixture="${BATS_TEST_TMPDIR}/exporter-agreement-report.json"
  printf '%s\n' "${TEST_REPORT_JSON}" >"${report_fixture}"
  jq -e '.items[0].report.vulnerabilities | length == 6' "${report_fixture}" >/dev/null
  run env REPORT_FILE="${report_fixture}" /bin/sh -c 'awk "/^# === MAIN ===/ { exit } { print }" "$1" >"$2"; . "$2"; _app_kubectl() { cat "${REPORT_FILE}"; }; _find_report_row ghcr.io/wilddog64/shopping-cart-basket' _ "${TEST_SCAN_SCRIPT}" "${BATS_TEST_TMPDIR}/functions-only.sh"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *" 2 2" ]]
  local scanner_counts
  scanner_counts="$(awk '{print $(NF-1), $NF}' <<<"${output}")"
  local exporter_script="${BATS_TEST_TMPDIR}/extract-severity.py"
  cat >"${exporter_script}" <<'PY'
import json, pathlib, sys, textwrap
source = pathlib.Path(sys.argv[1]).read_text()
lines = source.splitlines()
start = next(i for i, line in enumerate(lines) if line.startswith("    def severity_for(finding):"))
end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("    def ")), len(lines))
block = textwrap.dedent("\n".join(lines[start:end]))
assert block.strip(), "severity_for extraction is empty"
namespace = {}
exec(block, namespace)
severity_for = namespace["severity_for"]
assert severity_for({"severity":"UNKNOWN", "score":9.6}) == "CRITICAL"
report = json.loads(sys.argv[2])["items"][0]["report"]["vulnerabilities"]
counts = {"CRITICAL":0, "HIGH":0}
for finding in report:
    severity = severity_for(finding)
    if severity in counts:
        counts[severity] += 1
print(counts["CRITICAL"], counts["HIGH"])
PY
  run python3 "${exporter_script}" "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml" "${TEST_REPORT_JSON}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "2 2" ]
  [ "${output}" = "${scanner_counts}" ]
}

@test "app-cve-scan: clean promotion records deployed fixable findings as targets" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-targets.sh"
  . "$BATS_TEST_TMPDIR/functions-targets.sh"
  REPORT_FIXTURE="$BATS_TEST_DIRNAME/../fixtures/cve-rescan/vulnerabilityreport-hostinger.json"
  _app_kubectl() { cat "$REPORT_FIXTURE"; }
  targets="$(_report_targets shopping-cart-apps fixture-report '')"
  jq -e 'type=="array" and length==1 and .[0].id=="CVE-2025-47273" and .[0].severity=="HIGH" and .[0].package=="setuptools" and .[0].installed_version=="70.3.0"' <<<"$targets"
}

@test "app-cve-scan: improved promotion subtracts candidate remaining ids" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-targets.sh"
  . "$BATS_TEST_TMPDIR/functions-targets.sh"
  REPORT_FIXTURE="$BATS_TEST_DIRNAME/../fixtures/cve-rescan/vulnerabilityreport-hostinger.json"
  _app_kubectl() { cat "$REPORT_FIXTURE"; }
  targets="$(_report_targets shopping-cart-apps fixture-report 'CVE-2025-47273')"
  [ "$(jq 'length' <<<"$targets")" -eq 0 ]
}

@test "app-cve-scan: a failed report read falls back to an empty target list" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-target-failure.sh"
  run /bin/sh -c '. "$1"; _app_kubectl() { return 1; }; _report_targets shopping-cart-apps missing-report || printf "[]"' _ "$BATS_TEST_TMPDIR/functions-target-failure.sh"
  [ "$status" -eq 0 ]
  [ "$(jq -c '.' <<<"$output")" = '[]' ]
}

@test "app-cve-scan: hostile target ids are dropped and overlong fields are blanked" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-target-hostile.sh"
  hostile_report="$BATS_TEST_TMPDIR/hostile-report.json"
  jq '.report.vulnerabilities[2].vulnerabilityID="CVE-\"inject" | .report.vulnerabilities[2].fixedVersion=("v"*65)' "$BATS_TEST_DIRNAME/../fixtures/cve-rescan/vulnerabilityreport-hostinger.json" >"$hostile_report"
  run env REPORT_FIXTURE="$hostile_report" /bin/sh -c '. "$1"; _app_kubectl() { cat "$REPORT_FIXTURE"; }; _report_targets shopping-cart-apps fixture-report' _ "$BATS_TEST_TMPDIR/functions-target-hostile.sh"
  [ "$status" -eq 0 ]
  run jq -e 'length==0' <<<"$output"
  [ "$status" -eq 0 ]
  jq '.report.vulnerabilities[2].vulnerabilityID="CVE-2026-1234"' "$hostile_report" >"$BATS_TEST_TMPDIR/hostile-version.json"
  hostile_report="$BATS_TEST_TMPDIR/hostile-version.json"
  run env REPORT_FIXTURE="$hostile_report" /bin/sh -c '. "$1"; _app_kubectl() { cat "$REPORT_FIXTURE"; }; _report_targets shopping-cart-apps fixture-report' _ "$BATS_TEST_TMPDIR/functions-target-hostile.sh"
  [ "$status" -eq 0 ]
  run jq -e '.[0].fixed_version==""' <<<"$output"
  [ "$status" -eq 0 ]
}

@test "app-cve-scan: event writer truncates target arrays and validates source digest" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-event.sh"
  . "$BATS_TEST_TMPDIR/functions-event.sh"
  event_manifest="$BATS_TEST_TMPDIR/event.yaml"
  _hub_kubectl() { cp "$5" "$event_manifest"; }
  _log() { :; }
  large_targets="$(jq -cn '[range(0;201)|{id:("CVE-"+(.|tostring)),severity:"HIGH",fixed_version:"1",published_date:"",package:"p",installed_version:"0"}]')"
  _emit_remediation_event shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa CVE-1 "$large_targets" invalid
  grep -q 'targets_truncated: "true"' "$event_manifest"
  grep -q 'from_digest: ""' "$event_manifest"
  jq -e '.[0].id=="CVE-0" and length==200' < <(sed -n '/targets.json: |/{n;s/^    //;p;}' "$event_manifest")
}

@test "app-cve-scan: remediation event carries only distinct target timeline dates" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-event-timeline.sh"
  . "$BATS_TEST_TMPDIR/functions-event-timeline.sh"
  event_manifest="$BATS_TEST_TMPDIR/event-timeline.yaml"
  timeline_file="$BATS_TEST_TMPDIR/timeline.json"
  cat >"$timeline_file" <<'JSON'
{"CVE-A":{"fix_first_seen":"2026-12-20T00:00:00Z","last_scan_without_fix":"2026-12-19T00:00:00Z","published":"2026-01-01T00:00:00Z","cycle":4},"CVE-NOT-TARGET":{"fix_first_seen":"bad"}}
JSON
  _hub_kubectl() { cp "$5" "$event_manifest"; }
  _log() { :; }
  targets='[{"id":"CVE-A","package":"one"},{"id":"CVE-A","package":"two"},{"id":"CVE-B","package":"three"}]'
  _emit_remediation_event shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa reason "$targets" "" "$timeline_file"
  event_timeline="$(sed -n '/timeline.json: |/{n;s/^    //;p;}' "$event_manifest")"
  [ "$(printf '%s' "$event_timeline" | jq -r 'keys|join(",")')" = CVE-A ]
  [ "$(printf '%s' "$event_timeline" | jq -c '."CVE-A"')" = '{"fix_first_seen":"2026-12-20T00:00:00Z","last_scan_without_fix":"2026-12-19T00:00:00Z","published":"2026-01-01T00:00:00Z"}' ]
}

@test "app-cve-scan: optional timeline file argument keeps promotion events valid" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-event-optional.sh"
  . "$BATS_TEST_TMPDIR/functions-event-optional.sh"
  event_manifest="$BATS_TEST_TMPDIR/event-optional.yaml"
  timeline_file="$BATS_TEST_TMPDIR/timeline-invalid.json"
  _git_persist_promotion() { printf sha-fixture; }
  _app_name() { printf ubuntu-hostinger-%s "$1"; }
  _hub_kubectl() { cp "$5" "$event_manifest"; }
  _notify() { :; }
  _log() { :; }
  targets='[{"id":"CVE-A","package":"one"}]'
  for timeline_arg in omitted empty missing broken array set; do
    case "$timeline_arg" in
      omitted) _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" ;;
      empty) _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" "" ;;
      missing) _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" "$BATS_TEST_TMPDIR/no-such-timeline.json" ;;
      broken) printf '{broken\n' >"$timeline_file"; _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" "$timeline_file" ;;
      array) printf '[]\n' >"$timeline_file"; _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" "$timeline_file" ;;
      set) printf '%s\n' '{"CVE-A":{"fix_first_seen":"2026-12-20T00:00:00Z","last_scan_without_fix":"2026-12-19T00:00:00Z","published":"2026-01-01T00:00:00Z"}}' >"$timeline_file"; _promote_image shopping-cart-basket repo tag digest old reason "$targets" "" "$timeline_file" ;;
    esac
    event_timeline="$(sed -n '/timeline.json: |/{n;s/^    //;p;}' "$event_manifest")"
    if [ "$timeline_arg" = set ]; then
      [ "$(printf '%s' "$event_timeline" | jq -c '."CVE-A"')" = '{"fix_first_seen":"2026-12-20T00:00:00Z","last_scan_without_fix":"2026-12-19T00:00:00Z","published":"2026-01-01T00:00:00Z"}' ]
    else
      [ "$(printf '%s' "$event_timeline" | jq -c '.')" = '{}' ]
    fi
    jq -e 'type=="object"' <<<"$event_timeline" >/dev/null
  done
}

@test "app-cve-scan rescan: full scan requests all severities on linux amd64" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-full.sh"
  . "$BATS_TEST_TMPDIR/functions-full.sh"
  cat >"$BATS_TEST_TMPDIR/trivy-full" <<'EOF_TRIVY_FULL'
#!/bin/sh
case "$1" in
  image) printf '%s\n' "$*" >"$FULL_ARGS"; while [ "$1" != --output ]; do shift; done; shift; cp "$FULL_JSON" "$1" ;;
  version) cat "$FULL_VERSION" ;;
esac
EOF_TRIVY_FULL
  chmod +x "$BATS_TEST_TMPDIR/trivy-full"
  export _TRIVY_BIN="$BATS_TEST_TMPDIR/trivy-full" FULL_ARGS="$BATS_TEST_TMPDIR/args" FULL_JSON="$BATS_TEST_DIRNAME/../fixtures/cve-rescan/trivy-image-0.63.0.json" FULL_VERSION="$BATS_TEST_TMPDIR/version.json"
  jq '._trivy_version' "$FULL_JSON" >"$FULL_VERSION"
  _scan_image_full ghcr.io/wilddog64/example@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa >"$BATS_TEST_TMPDIR/full-result"
  grep -q -- '--platform linux/amd64' "$FULL_ARGS"
  run grep -E -- '--severity|--ignore-unfixed' "$FULL_ARGS"
  [ "$status" -eq 1 ]
  jq -e '.os=="debian 13.8" and .os_pkg_results==1 and (.findings|type)=="array"' "$BATS_TEST_TMPDIR/full-result"
}

@test "app-cve-scan rescan: pending digest scan stores remaining target evidence" {
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$BATS_TEST_TMPDIR/functions-rescan.sh"
  . "$BATS_TEST_TMPDIR/functions-rescan.sh"
  digest="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  event_json="$(jq -cn --arg digest "$digest" '{metadata:{name:"event-one"},data:{state:"applied",service:"shopping-cart-basket",created_at:"2026-12-18T00:00:00Z",to_digest:$digest,"event.json":"{\"image_repository\":\"ghcr.io/wilddog64/shopping-cart-basket\"}","targets.json":"[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"1.0\"}]"}}')"
  event_list="$(jq -cn --arg digest "$digest" --arg cm "$event_json" '{items:[{metadata:{name:"event-one"},data:{state:"applied",service:"shopping-cart-basket",created_at:"2026-12-18T00:00:00Z",to_digest:$digest,"event.json":"{\"image_repository\":\"ghcr.io/wilddog64/shopping-cart-basket\"}","targets.json":"[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"1.0\"}]"}}]}')"
  rescan_log="$BATS_TEST_TMPDIR/rescan-patch.json"
  _hub_kubectl() {
    case "$*" in
      *'get configmaps '*) printf '%s\n' "$event_list";;
      *'get configmap event-one '*) printf '%s\n' "$event_json";;
      *'patch configmap event-one '*) printf '%s\n' "${*: -1}" >"$rescan_log";;
      *) return 1;;
    esac
  }
  _log() { :; }
  _scan_image_full() { jq -cn '{trivy_version:"0.63.0",db_updated_at:"2026-12-19T13:11:26Z",os:"debian 13",os_eosl:"false",os_pkg_results:1,findings:[{id:"CVE-2026-1234",pkg:"pkg",installed:"1.0"}]}'; }
  RESCAN_BUDGET_SECONDS=900 _rescan_pending_events
  jq -e '.data.rescan_status=="ok" and .data.rescan_digest=="'"$digest"'" and (.data["rescan_remaining.json"]|fromjson|.[0].why)=="listed"' "$rescan_log"
}

@test "app-cve-scan rescan: repository selection ignores foreign images" {
  _load_rescan_functions
  good="$(_make_rescan_event event-good)"
  bad="$(_make_rescan_event event-foreign ghcr.io/wilddog64/other-service)"
  event_list="$(jq -cn --argjson good "$good" --argjson bad "$bad" '{items:[$bad,$good]}')"
  patch_log="$BATS_TEST_TMPDIR/repo-selection-patches"
  scan_log="$BATS_TEST_TMPDIR/selection-scans"
  _hub_kubectl() {
    case "$*" in
      *'get configmaps '*) printf '%s\n' "$event_list";;
      *'get configmap event-good '*) printf '%s\n' "$good";;
      *'get configmap event-foreign '*) printf '%s\n' "$bad";;
      *'patch configmap '* ) printf '%s\n' "$*" >>"$patch_log";;
      *) return 1;;
    esac
  }
  _scan_image_full() { printf '%s\n' "$1" >>"$scan_log"; printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-19T13:11:26Z","os":"debian 13","os_eosl":"false","os_pkg_results":1,"findings":[]}'; }
  _log() { :; }
  run _rescan_pending_events
  [ "$status" -eq 0 ]
  [ "$(wc -l <"$scan_log" | tr -d ' ')" -eq 1 ]
  [[ "$(cat "$patch_log")" == *'event-good'* ]]
  run grep -q 'event-foreign' "$patch_log"
  [ "$status" -eq 1 ]
}

@test "app-cve-scan rescan: the per-run event cap is enforced" {
  _load_rescan_functions
  first="$(_make_rescan_event event-first)"; second="$(_make_rescan_event event-second)"
  event_list="$(jq -cn --argjson first "$first" --argjson second "$second" '{items:[$first,$second]}')"
  scan_log="$BATS_TEST_TMPDIR/cap-scans"
  _hub_kubectl() { case "$*" in *'get configmaps '*) printf '%s\n' "$event_list";; *'get configmap event-first '*) printf '%s\n' "$first";; *'get configmap event-second '*) printf '%s\n' "$second";; *'patch configmap '*) :;; *) return 1;; esac; }
  _scan_image_full() { printf '%s\n' "$1" >>"$scan_log"; printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-19T13:11:26Z","os":"debian 13","os_eosl":"false","os_pkg_results":1,"findings":[]}'; }
  _log() { :; }
  export RESCAN_MAX_EVENTS=1
  run _rescan_pending_events
  unset RESCAN_MAX_EVENTS
  [ "$status" -eq 0 ]
  [ "$(wc -l <"$scan_log" | tr -d ' ')" -eq 1 ]
}

@test "app-cve-scan rescan: a failed patch never fails the job" {
  _load_rescan_functions
  event="$(_make_rescan_event event-patch-fails)"
  event_list="$(jq -cn --argjson event "$event" '{items:[$event]}')"
  _hub_kubectl() { case "$*" in *'get configmaps '*) printf '%s\n' "$event_list";; *'get configmap event-patch-fails '*) printf '%s\n' "$event";; *'patch configmap '*) return 1;; *) return 1;; esac; }
  _scan_image_full() { printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-19T13:11:26Z","os":"debian 13","os_eosl":"false","os_pkg_results":1,"findings":[]}'; }
  _log() { :; }
  run _rescan_pending_events
  [ "$status" -eq 0 ]
}

@test "empty report tag uses repository digest in log and notice" {
  _make_report_fixture '[{"severity":"UNKNOWN","score":9.6,"vulnerabilityID":"CVE-DIGEST","fixedVersion":"1.0"}]' "" "sha256:abc123"
  export APP_SERVICES="shopping-cart-basket" TEST_LATEST_CVES_shopping_cart_basket=1
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"ghcr.io/wilddog64/shopping-cart-basket@sha256:abc123"* ]]
  [[ "${output}" != *":<none>"* ]]
  grep -q 'ghcr.io/wilddog64/shopping-cart-basket@sha256:abc123' "${NOTIFY_LOG}"
}

@test "missing immutable candidate notifies without failing the batch" {
  export APP_SERVICES="shopping-cart-payment"
  export TEST_NO_CANDIDATE=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_NO_CANDIDATE="${TEST_NO_CANDIDATE}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_payment_report="${TEST_REPORT_DETAILS_payment_report}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"failed to resolve immutable sha-* candidate for ghcr.io/wilddog64/shopping-cart-payment; reason=no-match — promotion skipped"* ]]
  grep -q 'warning|App CVE Candidate Missing: shopping-cart-payment|' "${NOTIFY_LOG}"
  run ! grep -q 'actions/workflows' "${WGET_LOG}"
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-payment' "${KUBECTL_LOG}"
}

@test "rebuild dispatch failure notifies without failing the batch" {
  export APP_SERVICES="shopping-cart-order"
  export TEST_SHA_TAG="sha-order-new"
  export TEST_LATEST_DIGEST="sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  export TEST_REPORT_ROWS="shopping-cart-apps order-report ghcr.io/wilddog64/shopping-cart-order sha-old 0 2"
  export TEST_REPORT_DETAILS_order_report="HIGH|CVE-3|3.1.4"
  export TEST_LATEST_CVES_shopping_cart_order=1

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_SHA_TAG="${TEST_SHA_TAG}" \
    TEST_LATEST_DIGEST="${TEST_LATEST_DIGEST}" \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_order_report="${TEST_REPORT_DETAILS_order_report}" \
    TEST_LATEST_CVES_shopping_cart_order="${TEST_LATEST_CVES_shopping_cart_order}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  grep -q 'warning|App CVE Rebuild Dispatch Failed: shopping-cart-order|' "${NOTIFY_LOG}"
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-order' "${KUBECTL_LOG}"
}

@test "missing immutable sha candidate notifies without retrying the batch" {
  export APP_SERVICES="shopping-cart-product-catalog"
  export TEST_SHA_TAG="sha-catalog-new"
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"
  export TEST_REPORT_ROWS="shopping-cart-apps product-catalog-report ghcr.io/wilddog64/shopping-cart-product-catalog sha-old 0 1"
  export TEST_REPORT_DETAILS_product_catalog_report="HIGH|CVE-4|9.9.9"

  cat >"${TEST_BIN_DIR}/wget" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${WGET_LOG}"

_out_mode=""
_out_file=""
_spider="false"
_url=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    -qO)
      _out_mode="file"
      shift
      _out_file="$1"
      ;;
    -S)
      ;;
    --spider)
      _spider="true"
      ;;
    http*)
      _url="$1"
      ;;
  esac
  shift
done

case "${_url}" in
  https://ghcr.io/token*)
    printf '{"token":"registry-token"}' >"${_out_file}"
    exit 0
    ;;
  https://ghcr.io/v2/*/tags/list*)
    printf '{"name":"repo","tags":["latest","sha-other"]}\n' >"${_out_file}"
    exit 0
    ;;
  https://ghcr.io/v2/*/manifests/latest)
    [ "${_spider}" = "true" ] || exit 1
    printf '  docker-content-digest: sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef\r\n' >&2
    printf '  HTTP/1.1 200 OK\r\n' >&2
    exit 0
    ;;
  https://ghcr.io/v2/*/manifests/sha-*)
    [ "${_spider}" = "true" ] || exit 1
    printf '  docker-content-digest: sha256:olderdigest\r\n' >&2
    printf '  HTTP/1.1 200 OK\r\n' >&2
    exit 0
    ;;
esac

exit 1
EOF
  chmod +x "${TEST_BIN_DIR}/wget"

  run env -i "${scan_env[@]}" \
    PATH="${PATH}" \
    TRIVY_LOG="${TRIVY_LOG}" \
    WGET_LOG="${WGET_LOG}" \
    CURL_LOG="${CURL_LOG}" \
    NOTIFY_LOG="${NOTIFY_LOG}" \
    KUBECTL_LOG="${KUBECTL_LOG}" \
    TEST_SECRET_SERVER_B64="${TEST_SECRET_SERVER_B64}" \
    TEST_SECRET_CONFIG_B64="${TEST_SECRET_CONFIG_B64}" \
    APP_SERVICES="${APP_SERVICES}" \
    TEST_NO_CANDIDATE=1 \
    TEST_REPORT_ROWS="${TEST_REPORT_ROWS}" \
    TEST_REPORT_DETAILS_product_catalog_report="${TEST_REPORT_DETAILS_product_catalog_report}" \
    /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"failed to resolve immutable sha-* candidate"* ]]
  [[ "${output}" == *"reason=no-match"* ]]
  grep -q 'warning|App CVE Candidate Missing: shopping-cart-product-catalog|' "${NOTIFY_LOG}"
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-product-catalog' "${KUBECTL_LOG}"
}

@test "GHCR credential failure is classified and reported without exposing the token" {
  export APP_SERVICES="shopping-cart-payment"
  export GH_TOKEN="sentinel-ghcr-secret-value"
  export TEST_TOKEN_EMPTY=1
  if [ "${K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL+x}" != x ]; then
    export K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL="http://127.0.0.1:9/metrics/job/test"
  fi
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"

  run /bin/sh "${TEST_SCAN_SCRIPT}"

  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=auth"* ]]
  grep -q 'platform-ops-app-rebuild' "${NOTIFY_LOG}"
  grep -q 'read:packages' "${NOTIFY_LOG}"
  grep -q 'reason=auth' "${NOTIFY_LOG}"
  if [ -n "${K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL:-}" ]; then
    grep -q 'k3dm_app_cve_candidate_resolution{service="shopping-cart-payment",reason="auth"} 1' "${METRIC_LOG}"
  fi
  run grep -qF "${GH_TOKEN}" <<<"${output}$(cat "${NOTIFY_LOG}")$(cat "${CURL_LOG}")"
  [ "$status" -eq 1 ]
  run grep -qF "${GH_TOKEN}" "${WGET_LOG}"
  [ "$status" -eq 1 ]
  _assert_no_pin_write
  run ! grep -q 'patch application ubuntu-hostinger-shopping-cart-payment' "${KUBECTL_LOG}"
}

@test "latest without a digest is classified no-latest" {
  export APP_SERVICES="shopping-cart-payment"
  export TEST_NO_LATEST_DIGEST=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=no-latest"* ]]
}

@test "unavailable tags endpoint is not classified as a genuine no-match" {
  export APP_SERVICES="shopping-cart-payment"
  export TEST_TAGS_503=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=no-latest"* ]]
  [[ "${output}" != *"reason=no-match"* ]]
}

@test "GHCR pagination resolves a matching sha tag from page two" {
  run env -i "${scan_env[@]}" PATH="${PATH}" TEST_BIN_DIR="${TEST_BIN_DIR}" CURL_LOG="${CURL_LOG}" TEST_PAGINATED_TAGS=1 \
    /bin/sh -c 'test "$(command -v curl)" = "$TEST_BIN_DIR/curl" || exit 97; tmp="$1"; awk "/^# === MAIN ===/ { exit } { print }" "$2" >"$tmp"; . "$tmp"; _resolve_candidate_image ghcr.io/wilddog64/shopping-cart-payment' \
    _ "${BATS_TEST_TMPDIR}/functions.sh" "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ] || { cat "${CURL_LOG}"; printf '%s\n' "${output}"; return 1; }
  [[ "${output}" == "sha-d50487355de33131eb8a8744a70ab168d3ff30e9|sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef" ]]
}

@test "single page GHCR tags retain existing candidate resolution (positive control)" {
  run env -i "${scan_env[@]}" PATH="${PATH}" TEST_BIN_DIR="${TEST_BIN_DIR}" \
    /bin/sh -c 'test "$(command -v curl)" = "$TEST_BIN_DIR/curl" || exit 97; tmp="$1"; awk "/^# === MAIN ===/ { exit } { print }" "$2" >"$tmp"; . "$tmp"; _resolve_candidate_image ghcr.io/wilddog64/shopping-cart-payment' \
    _ "${BATS_TEST_TMPDIR}/functions.sh" "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == "sha-new|sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef" ]]
}

@test "GHCR pagination classifies errors on any page" {
  for _code in 401 403 503; do
    export TEST_PAGINATED_TAGS=1 TEST_TAGS_PAGE2_CODE="${_code}"
    : >"${CURL_LOG}"
    run env -i "${scan_env[@]}" PATH="${PATH}" TEST_BIN_DIR="${TEST_BIN_DIR}" CURL_LOG="${CURL_LOG}" TEST_PAGINATED_TAGS=1 TEST_TAGS_PAGE2_CODE="${_code}" \
      /bin/sh -c 'test "$(command -v curl)" = "$TEST_BIN_DIR/curl" || exit 97; tmp="$1"; awk "/^# === MAIN ===/ { exit } { print }" "$2" >"$tmp"; . "$tmp"; _resolve_candidate_image ghcr.io/wilddog64/shopping-cart-payment' \
      _ "${BATS_TEST_TMPDIR}/functions.sh" "${TEST_SCAN_SCRIPT}"
    [ "${status}" -eq 1 ]
    if [ "${_code}" = 401 ] || [ "${_code}" = 403 ]; then [[ "${output}" == "reason=auth" ]] || { cat "${CURL_LOG}"; return 1; }; else [[ "${output}" == "reason=no-latest" ]] || { cat "${CURL_LOG}"; return 1; }; fi
  done
}

@test "GHCR pagination rejects foreign, out-of-repo and repeated Link targets" {
  for _mode in host path repeat; do
    run env -i "${scan_env[@]}" PATH="${PATH}" TEST_BIN_DIR="${TEST_BIN_DIR}" TEST_PAGINATED_TAGS=1 TEST_LINK_MODE="${_mode}" \
      /bin/sh -c 'test "$(command -v curl)" = "$TEST_BIN_DIR/curl" || exit 97; tmp="$1"; awk "/^# === MAIN ===/ { exit } { print }" "$2" >"$tmp"; . "$tmp"; _resolve_candidate_image ghcr.io/wilddog64/shopping-cart-payment' \
      _ "${BATS_TEST_TMPDIR}/functions.sh" "${TEST_SCAN_SCRIPT}"
    [ "${status}" -eq 1 ]
    [[ "${output}" == "reason=no-match" ]]
    [ "$(wc -l <"${CURL_LOG}")" -lt 20 ]
  done
}

@test "manifest 404 is rejected even when it includes a digest header" {
  export APP_SERVICES="shopping-cart-payment"
  export TEST_MANIFEST_404_WITH_DIGEST=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=no-latest"* ]]
  [[ "${output}" != *"immutable candidate ghcr.io/wilddog64/shopping-cart-payment:sha-new"* ]]
}

@test "manifest 401 with GH_TOKEN is classified auth instead of no-match" {
  export APP_SERVICES="shopping-cart-payment"
  export GH_TOKEN="sentinel-manifest-auth"
  export TEST_MANIFEST_401=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=auth"* ]]
  grep -q 'read:packages' "${NOTIFY_LOG}"
  run grep -qF "${GH_TOKEN}" "${CURL_LOG}"
  [ "$status" -eq 1 ]
}

@test "app cluster requests use a private kubeconfig with current context and clean up" {
  _run_basket_candidate_scan empty UNKNOWN
  [ -f "${KUBECONFIG_CAPTURE_DIR}/config" ]
  grep -q '^current-context: app-cluster-context$' "${KUBECONFIG_CAPTURE_DIR}/config"
  grep -q 'server: "https://2.25.146.252:6443"' "${KUBECONFIG_CAPTURE_DIR}/config"
  grep -q 'token: "remote-token"' "${KUBECONFIG_CAPTURE_DIR}/config"
  grep -q '^    insecure-skip-tls-verify: true$' "${KUBECONFIG_CAPTURE_DIR}/config"
  grep -q -- '--kubeconfig ' "${KUBECTL_LOG}"
  run grep -q -- '--token' "${KUBECTL_LOG}"
  [ "$status" -eq 1 ]
  run grep -q 'remote-token' "${KUBECTL_LOG}"
  [ "$status" -eq 1 ]
  [ -z "$(find "$APP_KUBECONFIG_TMPDIR" -mindepth 1 -print -quit)" ]
  find "${KUBECONFIG_CAPTURE_DIR}/config" -prune -perm 600 | grep -q .
}

@test "CA and plain app secrets retain their matching kubeconfig TLS shape" {
  local shape
  for shape in ca plain; do
    if [ "$shape" = ca ]; then
      TEST_SECRET_CONFIG_B64="$(printf '%s' '{"bearerToken":"remote-token","tlsClientConfig":{"caData":"QUJD"}}' | base64)"
    else
      TEST_SECRET_CONFIG_B64="$(printf '%s' '{"bearerToken":"remote-token","tlsClientConfig":{}}' | base64)"
    fi
    export TEST_SECRET_CONFIG_B64
    : >"$KUBECTL_LOG"
    _run_basket_candidate_scan empty UNKNOWN
    grep -q '^current-context: app-cluster-context$' "${KUBECONFIG_CAPTURE_DIR}/config"
    if [ "$shape" = ca ]; then
      grep -q 'certificate-authority-data: "QUJD"' "${KUBECONFIG_CAPTURE_DIR}/config"
      run grep -q 'insecure-skip-tls-verify' "${KUBECONFIG_CAPTURE_DIR}/config"
      [ "$status" -eq 1 ]
    else
      run grep -q 'certificate-authority-data\|insecure-skip-tls-verify' "${KUBECONFIG_CAPTURE_DIR}/config"
      [ "$status" -eq 1 ]
    fi
    run grep -q -- '--token\|remote-token' "$KUBECTL_LOG"
    [ "$status" -eq 1 ]
  done
}

_make_app_access_probe() {
  local dir="$1"
  mkdir -p "$dir/wrappers"
  sed '/^# === MAIN ===/,$d' "$SCAN_SCRIPT" >"$dir/functions.sh"
  for _cmd in base64 sed mktemp rm cp; do
    _real="$(command -v "$_cmd")"
    cat >"$dir/wrappers/$_cmd" <<EOF
#!/bin/sh
printf '%s %s\\n' '$_cmd' "\$*" >>"\$ARGV_LOG"
exec "$_real" "\$@"
EOF
    chmod +x "$dir/wrappers/$_cmd"
  done
  cat >"$dir/kubectl" <<'EOF'
#!/bin/sh
printf 'kubectl %s\n' "$*" >>"$ARGV_LOG"
case "$1" in
  --kubeconfig)
    printf '%s\n' "$2" >"$OBSERVED_FILE"
    case "${PROBE_MODE:-ok}" in
      fail) exit 7 ;;
      term) kill -TERM "$PPID"; exit 0 ;;
    esac
    ;;
esac
exit 0
EOF
  chmod +x "$dir/kubectl"
  cat >"$dir/run.sh" <<'EOF'
#!/bin/bash
set -eu
  . "$APP_FUNCTIONS"
_KUBECTL_BIN="$APP_KUBECTL_BIN"
_hub_kubectl() {
  case "$*" in
    *jsonpath*server*) printf '%s' "$TEST_SERVER_B64" ;;
    *jsonpath*config*) printf '%s' "$TEST_CONFIG_B64" ;;
    *) return 0 ;;
  esac
}
_before="$(umask)"
_load_app_cluster_access
[ "$(umask)" = "$_before" ] || exit 90
if [ -n "${_APP_KUBECONFIG_DIR:-}" ]; then
  printf '%s\n' "$_APP_KUBECONFIG_DIR" >"$OBSERVED_DIR"
  find "$_APP_KUBECONFIG_DIR" -prune -perm 700 | grep -q . || exit 91
  find "$_APP_KUBECONFIG_FILE" -prune -perm 600 | grep -q . || exit 92
fi
_app_kubectl get ns
EOF
  chmod +x "$dir/run.sh"
}

@test "access loader preserves umask and creates mode 0700/0600 files" {
  local probe="$BATS_TEST_TMPDIR/access-probe"
  _make_app_access_probe "$probe"
  run env -i TMPDIR="$TMPDIR" PATH="$probe/wrappers:$PATH" APP_FUNCTIONS="$probe/functions.sh" \
    APP_KUBECTL_BIN="$probe/kubectl" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" \
    TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.10:6443' | base64)" \
    TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"argv-token","tlsClientConfig":{"insecure":true}}' | base64)" \
    ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" \
    /bin/bash "$probe/run.sh"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
  local dir file
  dir="$(cat "$probe/dir")"
  file="$(cat "$probe/file")"
  [[ "$file" == "$dir/config" ]]
  [ ! -e "$dir" ]
}

@test "access directory is removed after kubectl failure and TERM exits 143" {
  local probe="$BATS_TEST_TMPDIR/access-cleanup"
  _make_app_access_probe "$probe"
  local mode expected
  for mode in fail term; do
    run env -i TMPDIR="$TMPDIR" PATH="$probe/wrappers:$PATH" APP_FUNCTIONS="$probe/functions.sh" \
      APP_KUBECTL_BIN="$probe/kubectl" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" \
      TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.10:6443' | base64)" \
      TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"argv-token","insecure":true}' | base64)" \
      PROBE_MODE="$mode" ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" \
      /bin/bash "$probe/run.sh"
    if [ "$mode" = fail ]; then expected=7; else expected=143; fi
    [ "$status" -eq "$expected" ] || { printf 'mode=%s status=%s output=%s\n' "$mode" "$status" "$output"; return 1; }
    [ ! -e "$(cat "$probe/dir")" ]
  done
}

@test "access loader external argv never contains the bearer token" {
  local probe="$BATS_TEST_TMPDIR/access-argv"
  _make_app_access_probe "$probe"
  run env -i TMPDIR="$TMPDIR" PATH="$probe/wrappers:$PATH" APP_FUNCTIONS="$probe/functions.sh" \
    APP_KUBECTL_BIN="$probe/kubectl" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" \
    TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.10:6443' | base64)" \
    TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"argv-token","insecure":true}' | base64)" \
    ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" \
    /bin/bash "$probe/run.sh"
  [ "$status" -eq 0 ] || { printf '%s\n' "$output"; return 1; }
  run grep -F 'argv-token' "$probe/argv.log"
  [ "$status" -eq 1 ]
}

@test "malformed server and token secrets fail before kubeconfig kubectl calls" {
  local probe="$BATS_TEST_TMPDIR/access-malformed"
  _make_app_access_probe "$probe"
  local server config failures=0
  for server in newline; do
    config="$(printf '%s' '{"bearerToken":"valid-token"}' | base64)"
    : >"$probe/argv.log"
    run env -i TMPDIR="$TMPDIR" PATH="$probe/wrappers:$PATH" APP_FUNCTIONS="$probe/functions.sh" \
      APP_KUBECTL_BIN="$probe/kubectl" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" \
      TEST_SERVER_B64="$(printf 'https://192.0.2.10:6443\n' | base64)" TEST_CONFIG_B64="$config" \
      ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" /bin/bash "$probe/run.sh"
    if [ "$status" -ne 1 ] || [[ "$output" != *malformed* ]]; then failures=1; fi
    run grep -q '^kubectl --kubeconfig ' "$probe/argv.log"
    if [ "$status" -ne 1 ] || [ -s "$probe/dir" ]; then failures=1; fi
    [ -z "$(find "$APP_KUBECONFIG_TMPDIR" -mindepth 1 -print -quit)" ] || failures=1
  done
  for config in '{"bearerToken":"bad token"}' '{"bearerToken":"bad$token"}'; do
    : >"$probe/argv.log"
    run env -i TMPDIR="$TMPDIR" PATH="$probe/wrappers:$PATH" APP_FUNCTIONS="$probe/functions.sh" \
      APP_KUBECTL_BIN="$probe/kubectl" APP_KUBECONFIG_TMPDIR="$APP_KUBECONFIG_TMPDIR" \
      TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.10:6443' | base64)" TEST_CONFIG_B64="$(printf '%s' "$config" | base64)" \
      ARGV_LOG="$probe/argv.log" OBSERVED_DIR="$probe/dir" OBSERVED_FILE="$probe/file" /bin/bash "$probe/run.sh"
    if [ "$status" -ne 1 ] || [[ "$output" != *malformed* ]]; then failures=1; fi
    run grep -q '^kubectl --kubeconfig ' "$probe/argv.log"
    if [ "$status" -ne 1 ] || [ -s "$probe/dir" ]; then failures=1; fi
    [ -z "$(find "$APP_KUBECONFIG_TMPDIR" -mindepth 1 -print -quit)" ] || failures=1
  done
  [ "$failures" -eq 0 ]
}

@test "both CVE CronJob pods mount the memory kubeconfig volume and set its temp directory" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  command -v yq >/dev/null 2>&1 || skip "yq unavailable for CronJob structure check"
  local cronjob
  for cronjob in app-cve-scan cve-remediation-verify; do
    yq -e "select(.kind == \"CronJob\" and .metadata.name == \"$cronjob\") | .spec.jobTemplate.spec.template.spec.volumes[] | select(.name == \"kubeconfig-tmp\") | .emptyDir.medium == \"Memory\"" "$manifest"
    yq -e "select(.kind == \"CronJob\" and .metadata.name == \"$cronjob\") | .spec.jobTemplate.spec.template.spec.volumes[] | select(.name == \"kubeconfig-tmp\") | .emptyDir.sizeLimit == \"1Mi\"" "$manifest"
    yq -e "select(.kind == \"CronJob\" and .metadata.name == \"$cronjob\") | .spec.jobTemplate.spec.template.spec.containers[0].volumeMounts[] | select(.name == \"kubeconfig-tmp\") | .mountPath == \"/kubeconfig-tmp\"" "$manifest"
    yq -e "select(.kind == \"CronJob\" and .metadata.name == \"$cronjob\") | .spec.jobTemplate.spec.template.spec.containers[0].env[] | select(.name == \"APP_KUBECONFIG_TMPDIR\") | .value == \"/kubeconfig-tmp\"" "$manifest"
  done
}

@test "app-cve-scan CronJob installs a checksum-pinned cosign and turns the signature gate on" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  command -v yq >/dev/null 2>&1 || skip "yq unavailable for CronJob structure check"

  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.containers[0].env[] | select(.name == "COSIGN_VERIFY") | .value == "1"' "${manifest}"
  yq ea -e '[select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.containers[0].env[] | select(.name == "COSIGN_VERIFY_ATTESTATION")] | length == 0' "${manifest}"
  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .image == "docker.io/alpine/k8s:1.33.13@sha256:e521cee1f1cb8699bc6e906b4ce6fe50e84addae97f52d5dcf05d3974002ac26"' "${manifest}"
  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .securityContext.runAsUser == 65534' "${manifest}"
  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .securityContext.runAsNonRoot == true' "${manifest}"
  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .volumeMounts[] | .name == "trivy-bin"' "${manifest}"
  yq -e 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .volumeMounts[] | .mountPath == "/tools"' "${manifest}"
  local install_script
  install_script="$(yq -r 'select(.metadata.name == "app-cve-scan") | .spec.jobTemplate.spec.template.spec.initContainers[] | select(.name == "install-cosign") | .command[2]' "${manifest}")"
  [[ "${install_script}" == *'set -eu'* ]] || false
  [[ "${install_script}" == *'https://github.com/sigstore/cosign/releases/download/v2.6.1/cosign-linux-'* ]] || false
  [[ "${install_script}" == *'56a16480bdd56ec789abaa65924402f6b92c0041f06885995853c05567b76f34'* ]] || false
  [[ "${install_script}" == *'064954c5d8c7e3b28188eee5b1727b31c411550bc5fefd41aa672d3c761d103a'* ]] || false
  [[ "${install_script}" == *'sha256sum -c -'* ]] || false
  [[ "${install_script}" == *'mv /tools/cosign.tmp /tools/cosign'* ]] || false
  [[ "${install_script}" != *'/latest/'* ]] || false

  yq -e 'select(.metadata.name == "cve-remediation-verify") | (.spec.jobTemplate.spec.template.spec.initContainers // [] | length) == 0' "${manifest}"
  yq ea -e '[select(.metadata.name == "cve-remediation-verify") | .spec.jobTemplate.spec.template.spec.containers[].env[] | select(.name | test("^COSIGN_"))] | length == 0' "${manifest}"
}

@test "tags list 401 with GH_TOKEN is classified auth instead of no-match" {
  export APP_SERVICES="shopping-cart-payment"
  export GH_TOKEN="sentinel-tags-auth"
  export TEST_TAGS_401=1
  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"reason=auth"* ]]
  run grep -qF "${GH_TOKEN}" "${CURL_LOG}"
  [ "$status" -eq 1 ]
}

@test "registry transport keeps credentials in a private curl config and scanner image contract is pinned" {
  export GH_TOKEN="sentinel-ghcr-secret-value"
  _resolved="$(awk '/^# === MAIN ===/ { exit } { print }' "${TEST_SCAN_SCRIPT}")"
  [[ "${_resolved}" == *'"${_CURL_BIN}" --connect-timeout 5 --max-time 30 --config "${_config}"'* ]]
  [[ "${_resolved}" != *'wget'* ]]
  grep -q 'chmod 600 "${_config}"' <<<"${_resolved}"
  grep -q -- '--connect-timeout 5 --max-time 30' <<<"${_resolved}"
  grep -q -- '--connect-timeout 5 --max-time 15' <<<"${_resolved}"
  run grep -qF "${GH_TOKEN}" "${CURL_LOG}"
  [ "$status" -eq 1 ]
  grep -q 'image: docker.io/alpine/k8s:1.33.13@sha256:e521cee1f1cb8699bc6e906b4ce6fe50e84addae97f52d5dcf05d3974002ac26' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'name: install-trivy' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'mountPath: /tools' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'cp /usr/local/bin/trivy /tools/trivy' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'PATH' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'runAsUser: 65534' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -q 'fsGroup: 65534' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
  grep -A6 'name: install-trivy' "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml" | grep 'runAsNonRoot: true' >/dev/null
}

@test "candidate metric groups preserve two services and replace auth with ok per service" {
  export APP_SERVICES="shopping-cart-payment shopping-cart-product-catalog"
  export GH_TOKEN="sentinel-metric-secret"
  export TEST_TOKEN_EMPTY=1
  if [ "${K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL+x}" != x ]; then
    export K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL="http://127.0.0.1:9/metrics/job/k3dm-app-cve-scan"
  fi
  [ -n "${K3DM_APP_CVE_SCAN_PUSHGATEWAY_URL:-}" ] || skip "task Pushgateway URL is empty"
  export TEST_REPORT_ROWS=$'shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0\nshopping-cart-apps product-catalog-report ghcr.io/wilddog64/shopping-cart-product-catalog sha-old 1 0'
  export TEST_REPORT_DETAILS_payment_report="CRITICAL|CVE-1|2.0.0"
  export TEST_REPORT_DETAILS_product_catalog_report="CRITICAL|CVE-2|2.0.0"

  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [ "$(wc -l <"${METRIC_STATE}" | tr -d ' ')" -eq 2 ]
  grep -q '/instance/shopping-cart-payment|k3dm_app_cve_candidate_resolution{service="shopping-cart-payment",reason="auth"} 1' "${METRIC_STATE}"
  grep -q '/instance/shopping-cart-product-catalog|k3dm_app_cve_candidate_resolution{service="shopping-cart-product-catalog",reason="auth"} 1' "${METRIC_STATE}"

  unset TEST_TOKEN_EMPTY
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [ "$(wc -l <"${METRIC_STATE}" | tr -d ' ')" -eq 2 ]
  [ "$(grep -c 'reason="ok"' "${METRIC_STATE}")" -eq 2 ]
  run grep -q 'reason="auth"' "${METRIC_STATE}"
  [ "$status" -eq 1 ]
  [ "$(wc -l <"${METRIC_LOG}" | tr -d ' ')" -eq 4 ]

  export TEST_REPORT_ROWS="shopping-cart-apps payment-report ghcr.io/wilddog64/shopping-cart-payment sha-old 1 0"
  run /bin/sh "${TEST_SCAN_SCRIPT}"
  [ "${status}" -eq 0 ]
  [ "$(wc -l <"${METRIC_STATE}" | tr -d ' ')" -eq 2 ]
  grep -q '/instance/shopping-cart-product-catalog|k3dm_app_cve_candidate_resolution{service="shopping-cart-product-catalog",reason="ok"} 1' "${METRIC_STATE}"
  [ "$(grep -c '/instance/shopping-cart-product-catalog' "${METRIC_LOG}")" -eq 2 ]
  [ "$(wc -l <"${METRIC_LOG}" | tr -d ' ')" -eq 5 ]
  run grep -qF "${GH_TOKEN}" "${CURL_LOG}" "${METRIC_LOG}" "${METRIC_STATE}"
  [ "$status" -eq 1 ]
}

@test "real curl HEAD returns only the status and writes digest headers separately" {
  [ -n "${TEST_SYSTEM_CURL_BIN}" ] || skip "curl binary unavailable"
  command -v python3 >/dev/null 2>&1 || skip "python3 unavailable for loopback HTTP fixture"
  _fixture="${BATS_TEST_TMPDIR}/head-fixture.py"
  _port_file="${BATS_TEST_TMPDIR}/head-fixture.port"
  _headers_file="${BATS_TEST_TMPDIR}/head-fixture.headers"
  cat >"${_fixture}" <<'PY'
from http.server import BaseHTTPRequestHandler, HTTPServer
import sys

class Handler(BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.send_response(200)
        self.send_header("Docker-Content-Digest", "sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef")
        self.end_headers()

    def log_message(self, *_args):
        pass

try:
    server = HTTPServer(("127.0.0.1", 0), Handler)
except OSError as exc:
    print(f"BIND_UNAVAILABLE:{exc}", flush=True)
    sys.exit(77)
print(server.server_port, flush=True)
server.timeout = 5
server.handle_request()
server.server_close()
PY
  python3 "${_fixture}" >"${_port_file}" 2>"${BATS_TEST_TMPDIR}/head-fixture.err" &
  _server_pid=$!
  for _attempt in $(seq 1 50); do
    [ -s "${_port_file}" ] && break
    sleep 0.1
  done
  if [ ! -s "${_port_file}" ]; then
    wait "${_server_pid}" || true
    fail "loopback fixture did not start: $(cat "${BATS_TEST_TMPDIR}/head-fixture.err")"
  fi
  _port="$(cat "${_port_file}")"
  case "${_port}" in
    BIND_UNAVAILABLE:*) wait "${_server_pid}" || true; skip "sandbox cannot bind loopback: ${_port#BIND_UNAVAILABLE:}" ;;
  esac

  run /bin/sh -c '
    _functions="$(mktemp)"
    awk "/^# === MAIN ===/ { exit } { print }" "$1" >"${_functions}"
    . "${_functions}"
    _CURL_BIN="$2"
    _ghcr_request "$3" "" "$4" head ""
    _rc=$?
    rm -f "${_functions}"
    exit "${_rc}"
  ' _ "${SCAN_SCRIPT}" "${TEST_SYSTEM_CURL_BIN}" "http://127.0.0.1:${_port}/manifest" "${_headers_file}"
  wait "${_server_pid}"
  [ "${status}" -eq 0 ]
  [ "${output}" = "200" ]
  grep -q '^Docker-Content-Digest: sha256:deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef' "${_headers_file}"
}

@test "credential rotators and CVE scanner pin alpine/k8s image by tag and sha256 digest" {
  local files=(
    "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/app-cve-scan-cronjob.yaml"
    "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/argocd-credential-rotator.yaml"
    "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/grafana-credential-rotator.yaml"
    "${BATS_TEST_DIRNAME}/../../etc/argocd/platform-ops/keycloak-credential-rotator.yaml"
    "${BATS_TEST_DIRNAME}/../../etc/ldap/vars.sh"
  )

  for file in "${files[@]}"; do
    [ -f "${file}" ]

    # must_not N1: no alpine/k8s reference is 1.31.4
    run ! grep -q 'alpine/k8s:1\.31\.4' "${file}"

    # must_not N1: no tag without a digest
    run ! grep -E 'alpine/k8s:[^@[:space:]"\x27]+($|[[:space:]"\x27])' "${file}"

    # must M2: every alpine/k8s reference matches tag plus sha256 digest
    run grep -E 'alpine/k8s:' "${file}"
    [ "$status" -eq 0 ]
    while IFS= read -r line; do
      [[ "${line}" =~ alpine/k8s:[0-9]+\.[0-9]+\.[0-9]+@sha256:[0-9a-f]{64} ]]
    done < <(grep 'alpine/k8s:' "${file}")
  done

  # must M1: all seven manifest and default references use the exact pinned image
  local pinned="docker.io/alpine/k8s:1.33.13@sha256:e521cee1f1cb8699bc6e906b4ce6fe50e84addae97f52d5dcf05d3974002ac26"
  [ "$(grep -c "${pinned}" "${files[0]}")" -eq 3 ]
  [ "$(grep -c "${pinned}" "${files[1]}")" -eq 1 ]
  [ "$(grep -c "${pinned}" "${files[2]}")" -eq 1 ]
  [ "$(grep -c "${pinned}" "${files[3]}")" -eq 1 ]
  [ "$(grep -c "${pinned}" "${files[4]}")" -eq 1 ]
}


@test "app-cve-scan: a target id with a trailing newline is dropped" {
  _load_rescan_functions
  _app_kubectl() { printf '%s' '{"report":{"vulnerabilities":[{"severity":"HIGH","vulnerabilityID":"CVE-1\n","fixedVersion":"1"},{"severity":"HIGH","vulnerabilityID":"CVE-2","fixedVersion":"2"}]}}'; }
  targets="$(_report_targets ns report)"
  [ "$(printf '%s' "$targets" | jq 'length')" -eq 1 ]
  [ "$(printf '%s' "$targets" | jq -r '.[0].id')" = CVE-2 ]
}

@test "app-cve-scan rescan: package_unchanged, listed and gone targets" {
  _load_rescan_functions
  event="$(_make_rescan_event event)"
  event="$(printf '%s' "$event" | jq -c '.data["targets.json"]="[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"0.9\"},{\"id\":\"CVE-2026-9999\",\"package\":\"pkg\",\"installed_version\":\"1.0\"},{\"id\":\"CVE-GONE\",\"package\":\"other\",\"installed_version\":\"1.0\"}]"')"
  _hub_kubectl() { case "$*" in *'get configmaps '*'-o json'*) printf '{"items":[%s]}\n' "$event";; *'get configmap event -o json'*) printf '%s\n' "$event";; *'patch configmap'*) printf '%s\n' "${*: -1}" >"$BATS_TEST_TMPDIR/rescan-patch";; *) return 1;; esac; }
  _scan_image_full() { printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-18T00:00:00Z","os":"debian 13","os_eosl":"false","os_pkg_results":1,"findings":[{"id":"CVE-2026-1234","pkg":"pkg","installed":"0.9"},{"id":"CVE-OTHER","pkg":"pkg","installed":"1.0"}]}'; }
  _rescan_pending_events || true
  remaining="$(jq -r '.data["rescan_remaining.json"]' "$BATS_TEST_TMPDIR/rescan-patch")"
  [ "$(printf '%s' "$remaining" | jq -c 'sort_by(.id)')" = '[{"id":"CVE-2026-1234","why":"listed"},{"id":"CVE-2026-9999","why":"package_unchanged"}]' ]
  rm -f "$BATS_TEST_TMPDIR/rescan-patch"
  _scan_image_full() { printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-18T00:00:00Z","os":"debian 13","os_eosl":"false","os_pkg_results":1,"findings":[]}'; }
  _rescan_pending_events || true
  remaining="$(jq -r '.data["rescan_remaining.json"]' "$BATS_TEST_TMPDIR/rescan-patch")"
  [ "$remaining" = '[]' ]
}

@test "app-cve-scan rescan: a failed scan is recorded as failed and never leaks the token" {
  _load_rescan_functions
  event="$(_make_rescan_event event)"
  _hub_kubectl() { case "$*" in *'get configmaps '*'-o json'*) printf '{"items":[%s]}\n' "$event";; *'get configmap event -o json'*) printf '%s\n' "$event";; *'patch configmap'*) printf '%s\n' "${*: -1}" >"$BATS_TEST_TMPDIR/rescan-patch";; *) return 1;; esac; }
  token='sensitive-rescan-token'; export GH_TOKEN="$token" GH_OWNER=wilddog64
  trivy_stub="$BATS_TEST_TMPDIR/trivy-failure"
  cat >"$trivy_stub" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$TRIVY_ARGS_LOG"
printf 'unauthorized: %s\n' "$GH_TOKEN" >"$TRIVY_STDERR_CAPTURE"
printf 'unauthorized: %s\n' "$GH_TOKEN" >&2
exit 1
SH
  chmod +x "$trivy_stub"; export TRIVY_ARGS_LOG="$BATS_TEST_TMPDIR/trivy-args" TRIVY_STDERR_CAPTURE="$BATS_TEST_TMPDIR/trivy-raw-stderr"; : >"$TRIVY_ARGS_LOG"
  _TRIVY_BIN="$trivy_stub"; export _TRIVY_BIN
  run _rescan_pending_events
  [ "$status" -eq 0 ]
  [ "$(sed 's/.* -p //' "$BATS_TEST_TMPDIR/rescan-patch" | jq -r '.data.rescan_status')" = failed ]
  [ "$(sed 's/.* -p //' "$BATS_TEST_TMPDIR/rescan-patch" | jq -r '.data.rescan_reason')" = registry-auth ]
  printf '%s' "$output" >"$BATS_TEST_TMPDIR/rescan-output"
  grep -q 'trivy error for' "$BATS_TEST_TMPDIR/rescan-output"
  run grep -qF "$token" "$TRIVY_STDERR_CAPTURE"
  [ "$status" -eq 0 ]
  run grep -qF "$token" "$BATS_TEST_TMPDIR/rescan-output"
  [ "$status" -eq 1 ]
  patch_file="$BATS_TEST_TMPDIR/rescan-patch"
  run grep -qF "$token" "$patch_file"
  [ "$status" -eq 1 ]
  run grep -qF "$token" "$BATS_TEST_TMPDIR/trivy-args"
  [ "$status" -eq 1 ]
  run grep -qF 'unauthorized' "$TRIVY_ARGS_LOG"
  [ "$status" -eq 1 ]
}

@test "app-cve-scan rescan: scanned, unapplied, truncated and empty events are skipped" {
  _load_rescan_functions
  good="$(_make_rescan_event good)"
  list="$(jq -cn --argjson good "$good" '[ $good, ($good|.metadata.name="already-ok"|.data.rescan_status="ok"), ($good|.metadata.name="unapplied"|.data.state="promotion_requested"), ($good|.metadata.name="truncated"|.data.targets_truncated="true"), ($good|.metadata.name="empty"|.data["targets.json"]="[]"), ($good|.metadata.name="terminal"|.data.security_verification_state="still_detected") ] | {items:.}')"
  _hub_kubectl() { case "$*" in *'get configmaps '*'-o json'*) printf '%s\n' "$list";; *'get configmap '*'-o json'*) printf '%s\n' "$5" >>"$read_log"; printf '%s\n' "$good";; *'patch configmap '*) :;; *) return 1;; esac; }
  scan_log="$BATS_TEST_TMPDIR/skip-scans"; : >"$scan_log"
  read_log="$BATS_TEST_TMPDIR/skip-reads"; : >"$read_log"
  _scan_image_full() { printf 'scan\n' >>"$scan_log"; printf '%s\n' '{"trivy_version":"0.63.0","db_updated_at":"2026-12-18T00:00:00Z","os":"debian","os_eosl":"false","os_pkg_results":1,"findings":[]}'; }
  RESCAN_MAX_EVENTS=10
  _rescan_pending_events || true
  [ "$(cat "$scan_log")" = scan ]
  [ "$(cat "$read_log")" = good ]
}

@test "app-cve-scan rescan: a scan with 30000 findings is recorded" {
  _load_rescan_functions
  event="$(_make_rescan_event event)"
  _hub_kubectl() { case "$*" in *'get configmaps '*'-o json'*) printf '{"items":[%s]}\n' "$event";; *'get configmap event -o json'*) printf '%s\n' "$event";; *'patch configmap'*) printf '%s\n' "${*: -1}" >"$BATS_TEST_TMPDIR/rescan-patch";; *) return 1;; esac; }
  scan="$(jq -cn '{trivy_version:"0.63.0",db_updated_at:"2026-12-18T00:00:00Z",os:"debian 13",os_eosl:"false",os_pkg_results:1,findings:[range(0;30000)|{id:("CVE-"+(.+1|tostring)),pkg:"pkg",installed:"1.0"}]}')"
  _scan_image_full() { printf '%s' "$scan"; }
  _rescan_pending_events || true
  [ "$(jq -r '.data.rescan_status+" "+.data.rescan_total_findings' "$BATS_TEST_TMPDIR/rescan-patch")" = 'ok 30000' ]
  : >"$BATS_TEST_TMPDIR/rescan-patch"
  RESCAN_BUDGET_SECONDS=0 _rescan_pending_events || true
  run test -s "$BATS_TEST_TMPDIR/rescan-patch"
  [ "$status" -eq 1 ]
}

@test "app-cve-scan rescan: the database date is read after the image scan" {
  _load_rescan_functions
  trivy_stub="$BATS_TEST_TMPDIR/trivy-version-order"
  cat >"$trivy_stub" <<'SH'
#!/bin/sh
if [ "$1" = image ]; then
  : >"$TRIVY_IMAGE_DONE"
  while [ "$#" -gt 0 ]; do
    if [ "$1" = --output ]; then shift; output_file="$1"; break; fi
    shift
  done
  printf '%s\n' '{"SchemaVersion":2,"Metadata":{"OS":{"Family":"debian","Name":"13"}},"Results":[{"Class":"os-pkgs","Vulnerabilities":[]}]}' >"$output_file"
  exit 0
fi
if [ "$1" = version ]; then
  [ -f "$TRIVY_IMAGE_DONE" ] || exit 9
  if [ "${TEST_VERSION_FAIL:-0}" = 1 ]; then exit 1; fi
  printf '%s\n' '{"Version":"0.63.0","VulnerabilityDB":{"UpdatedAt":"2026-12-18T01:02:03.456Z"}}'
  exit 0
fi
exit 1
SH
  chmod +x "$trivy_stub"
  export TRIVY_IMAGE_DONE="$BATS_TEST_TMPDIR/image-done" _TRIVY_BIN="$trivy_stub"
  result="$(_scan_image_full repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)"
  [ "$(printf '%s' "$result" | jq -r '.db_updated_at')" = '2026-12-18T01:02:03Z' ]
  [ "$(printf '%s' "$result" | jq -r '.trivy_version')" = '0.63.0' ]
  rm -f "$TRIVY_IMAGE_DONE"
  export TEST_VERSION_FAIL=1
  result="$(_scan_image_full repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)"
  [ "$(printf '%s' "$result" | jq -c '[.db_updated_at,.trivy_version,.os]')" = '["","","debian 13"]' ]
}


@test "app-cve-scan: a clean promotion writes targets and source digest into the event" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml"
  export TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1.2","publishedDate":"2026-01-01T00:00:00Z","resource":"pkg-a","installedVersion":"1.0"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [ -s "$EVENT_CREATED_FILE" ]
  grep -q 'targets_truncated: "false"' "$EVENT_CREATED_FILE"
  grep -q 'from_digest: "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"' "$EVENT_CREATED_FILE"
  grep -q '"id":"CVE-A".*"severity":"HIGH".*"fixed_version":"1.2".*"published_date":"2026-01-01T00:00:00Z".*"package":"pkg-a".*"installed_version":"1.0"' "$EVENT_CREATED_FILE"
}

@test "app-cve-scan: an improved promotion leaves the candidate's remaining ids out of the event" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml" TEST_LATEST_IDS_shopping_cart_basket=CVE-A
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1","resource":"pkg-a","installedVersion":"1.0"},{"severity":"CRITICAL","vulnerabilityID":"CVE-B","fixedVersion":"2","resource":"pkg-b","installedVersion":"2.0"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  export TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=$'CVE-A|HIGH|8.5 \n'
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  event_targets="$(sed -n '/targets.json: |/{n;p;}' "$EVENT_CREATED_FILE")"
  [ "$(printf '%s' "$event_targets" | jq -r '.[].id')" = CVE-B ]
  [ "$(printf '%s' "$event_targets" | jq 'length')" -eq 1 ]
  export TEST_REPORT_READ_FAIL_AT=5 TEST_REPORT_READ_COUNT_FILE="$BATS_TEST_TMPDIR/report-read-count"
  rm -f "$TEST_REPORT_READ_COUNT_FILE"
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  event_targets="$(sed -n '/targets.json: |/{n;p;}' "$EVENT_CREATED_FILE")"
  [ "$(printf '%s' "$event_targets" | jq -c '.')" = '[]' ]
}

@test "app-cve-scan: the daily run scans pending events after the service loop" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml"
  export TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  export APP_SERVICES=shopping-cart-basket
  _make_report_fixture '[]'
  event="$(_make_rescan_event daily)"
  printf '%s\n' "$event" >"$BATS_TEST_TMPDIR/daily-event.json"
  printf '{"items":[%s]}\n' "$event" >"$BATS_TEST_TMPDIR/daily-list.json"
  export TEST_RESCAN_EVENT_FILE="$BATS_TEST_TMPDIR/daily-event.json" TEST_RESCAN_LIST_FILE="$BATS_TEST_TMPDIR/daily-list.json" TEST_RESCAN_PATCH_FILE="$BATS_TEST_TMPDIR/daily-patch.json"
  export TEST_TRIVY_FULL_SCAN=1 TEST_TRIVY_FULL_JSON='{"SchemaVersion":2,"Metadata":{"OS":{"Family":"debian","Name":"13"}},"Results":[{"Class":"os-pkgs","Vulnerabilities":[]}]}' TEST_TRIVY_VERSION_JSON='{"Version":"0.63.0","VulnerabilityDB":{"UpdatedAt":"2026-12-18T01:02:03Z"}}'
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.data.rescan_status' "$TEST_RESCAN_PATCH_FILE")" = ok ]
  unset TEST_RESCAN_LIST_FILE TEST_RESCAN_EVENT_FILE TEST_RESCAN_PATCH_FILE
  rm -f "$BATS_TEST_TMPDIR/daily-patch.json"
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  run grep -q 'RESCAN: unable to list events' <<<"$output"
  [ "$status" -eq 0 ]
  run test -e "$BATS_TEST_TMPDIR/daily-patch.json"
  [ "$status" -eq 1 ]
}

_ledger_function_fixture() {
  local functions="$BATS_TEST_TMPDIR/ledger-functions.sh"
  awk '/^# === MAIN ===/ { exit } { print }' "$TEST_SCAN_SCRIPT" >"$functions"
  [ -s "$functions" ]
  printf '%s\n' "$functions"
}

_ledger_cm_fixture() {
  local register="$1"
  jq -cn --argjson register "$register" '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-basket",namespace:"platform-ops",resourceVersion:"7"},data:{"register.json":($register|tojson),"reintroduced.json":"{}"}}' >"$TEST_LEDGER_STATE"
  jq -e '.metadata.name == "cve-ledger-shopping-cart-basket"' "$TEST_LEDGER_STATE" >/dev/null
}

_ledger_digest() { printf 'sha256:%064d' 0 | tr 0 "$1"; }

# Prints one report; arguments: digest letter, updateTimestamp, CVE ids.
_ledger_snapshot() {
  local digest="$1" at="$2"; shift 2
  jq -cn --arg digest "$(_ledger_digest "$digest")" --arg at "$at" \
    '{report:{artifact:{repository:"wilddog64/shopping-cart-basket",digest:$digest},updateTimestamp:$at,vulnerabilities:[$ARGS.positional[]|{severity:"HIGH",vulnerabilityID:.,fixedVersion:"1"}]}}' --args "$@"
}

_ledger_harness() {
  export TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json" LEDGER_CALLS="$BATS_TEST_TMPDIR/ledger-calls"
  export LEDGER_FUNCTIONS LEDGER_SNAPSHOT="$BATS_TEST_TMPDIR/snapshot.json" LEDGER_READ_RC=0
  export LEDGER_OTHER_WRITER="$BATS_TEST_TMPDIR/other-writer.jq"
  LEDGER_FUNCTIONS="$(_ledger_function_fixture)"
  : >"$LEDGER_CALLS"
  rm -f "$LEDGER_OTHER_WRITER"
  LEDGER_STUBS='. "$LEDGER_FUNCTIONS"; APP_ARGOCD_NAME_PREFIX=ubuntu-hostinger
    _hub_kubectl() {
      case "$*" in
        *" get configmap cve-ledger-shopping-cart-basket "*) [ "$LEDGER_READ_RC" = 0 ] || return 1; [ -s "$TEST_LEDGER_STATE" ] && cat "$TEST_LEDGER_STATE" || : ;;
        *" create -f "*) echo create >>"$LEDGER_CALLS"; if [ "${LEDGER_ALLOW_CREATE:-0}" = 1 ]; then jq '.metadata.resourceVersion="7"' "$5" >"$TEST_LEDGER_STATE"; else return 1; fi ;;
        *" replace -f "*)
          echo replace >>"$LEDGER_CALLS"
          if [ -f "$LEDGER_OTHER_WRITER" ]; then
            jq -f "$LEDGER_OTHER_WRITER" "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.o" && mv "$TEST_LEDGER_STATE.o" "$TEST_LEDGER_STATE"
            rm -f "$LEDGER_OTHER_WRITER"
          fi
          _rv="$(jq -r .metadata.resourceVersion "$TEST_LEDGER_STATE")"
          if [ "$(jq -r --arg rv "$_rv" ".metadata.resourceVersion // \$rv" "$5")" != "$_rv" ]; then
            echo "Error from server (Conflict): object modified" >&2; return 1
          fi
          jq --arg rv "$((_rv + 1))" ".metadata.resourceVersion=\$rv" "$5" >"$TEST_LEDGER_STATE.o" && mv "$TEST_LEDGER_STATE.o" "$TEST_LEDGER_STATE" ;;
        *) return 0 ;;
      esac
    }
    _app_kubectl() { case "$*" in *" -A -o json") cat "$LEDGER_REPORT_LIST" ;; *) cat "$LEDGER_SNAPSHOT" ;; esac; }'
  export LEDGER_STUBS
}

# Arguments: count of digests, now, service.
_ledger_observe() {
  run /bin/sh -c 'eval "$LEDGER_STUBS"; _ledger_observe_reintroduction "$3" "$LEDGER_SNAPSHOT" "$1" "$2"' _ "$1" "$2" "${3:-shopping-cart-basket}"
  [ "$status" -eq 0 ]
}
_ledger_writes() { grep -c . "$LEDGER_CALLS" || true; }
_ledger_row() { jq -r --arg id "$1" --arg key "$2" '.data["reintroduced.json"]|fromjson|.[$id][$key]//"none"' "$TEST_LEDGER_STATE"; }
_timeline_observe() {
  run /bin/sh -c 'eval "$LEDGER_STUBS"; APP_ARGOCD_NAME_PREFIX=ubuntu-hostinger; _ledger_observe_timeline shopping-cart-basket "$LEDGER_SNAPSHOT" "$1" "$2"' _ "$1" "${2:-}"
  [ "$status" -eq 0 ]
}
_timeline_value() { jq -r --arg id "$1" --arg key "$2" '.data["timeline.json"]|fromjson|.cves[$id][$key]//""' "$TEST_LEDGER_STATE"; }
_ledger_register_with() {
  local register filter
  filter='{"CVE-A":({cluster:"ubuntu-hostinger",fixed_by:"fix-event",verified_digest:$d,verified_at:"2026-12-20T00:00:00Z"} | '"$1"')}'
  register="$(jq -cn --arg d "$(_ledger_digest a)" "$filter")"
  _ledger_cm_fixture "$register"
}

@test "timeline: first sight uses report time and the previous report, with on-or-before control" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq '.data["timeline.json"] = ({last_report_at:"2026-12-20T00:00:00Z",cves:{}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-21T04:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [ "$(jq -r '.data["timeline.json"]|fromjson|.last_report_at' "$TEST_LEDGER_STATE")" = 2026-12-21T04:00:00Z ]
  [ "$(_timeline_value CVE-A fix_first_seen) $(_timeline_value CVE-A last_scan_without_fix) $(_timeline_value CVE-A last_seen_at)" = "2026-12-21T04:00:00Z 2026-12-20T00:00:00Z 2026-12-21T04:00:00Z" ]
  _ledger_cm_fixture '{}'
  _ledger_snapshot b 2026-12-21T04:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [ "$(_timeline_value CVE-A last_scan_without_fix)" = "" ]
}

@test "timeline: first-seen stays across a digest change and a repeated report is a no-op" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  _ledger_snapshot b 2026-12-22T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A fix_first_seen) $(_timeline_value CVE-A last_seen_at)" = "2026-12-21T00:00:00Z 2026-12-22T00:00:00Z" ]
  : >"$LEDGER_CALLS"
  _timeline_observe 1
  [ "$(_ledger_writes)" -eq 0 ]
  jq '.data["register.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-12-21T12:00:00Z"}}|tojson) | .data["reintroduced.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-22T09:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _timeline_observe 1
  [ "$(_ledger_writes)" -eq 0 ]
  [ "$(_timeline_value CVE-A cycle)" = 1 ]
}

@test "timeline: one confirmed return starts one cycle; drift and continuous presence do not" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  _ledger_snapshot a 2026-12-22T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  jq '.data["register.json"]=( {"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-12-23T00:00:00Z"}}|tojson) | .data["reintroduced.json"]=( {"CVE-A":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-25T09:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-25T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A fix_first_seen) $(_timeline_value CVE-A last_scan_without_fix)" = "2 2026-12-25T00:00:00Z " ]
  _ledger_snapshot b 2026-12-26T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  _ledger_snapshot b 2026-12-27T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A fix_first_seen)" = "2 2026-12-25T00:00:00Z" ]
  jq '.data["timeline.json"]=( {last_report_at:"2026-12-27T00:00:00Z",cves:{"CVE-A":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-26T00:00:00Z",last_scan_without_fix:"2026-12-25T00:00:00Z",last_seen_at:"2026-12-26T00:00:00Z",cycle:1}}}|tojson) | .data["reintroduced.json"]=( {"CVE-A":{cluster:"ubuntu-hostinger",state:"drift",detected_at:"2026-12-26T12:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-28T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A fix_first_seen)" = "1 2026-12-26T00:00:00Z" ]
  jq '.data["register.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-12-27T00:00:00Z"}}|tojson) | .data["reintroduced.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-26T12:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-29T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A last_seen_at)" = "1 2026-12-29T00:00:00Z" ]
}

@test "timeline: a confirmed return absent from the previous report keeps that report time" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq '.data["timeline.json"] = ({last_report_at:"2026-12-20T00:00:00Z",cves:{"CVE-A":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-10T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2026-12-15T00:00:00Z",cycle:1}}}|tojson) | .data["register.json"] = ({"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-12-18T00:00:00Z"}}|tojson) | .data["reintroduced.json"] = ({"CVE-A":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-20T12:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A fix_first_seen) $(_timeline_value CVE-A last_scan_without_fix) $(_timeline_value CVE-A cycle)" = "2026-12-21T00:00:00Z 2026-12-20T00:00:00Z 2" ]
}

@test "timeline: failed, malformed, repeated and ambiguous reads change nothing; absent ledger is created" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  before="$(jq -c '.data["timeline.json"]' "$TEST_LEDGER_STATE")"
  jq '.report|=del(.vulnerabilities) | .report.updateTimestamp="2026-12-22T00:00:00Z"' "$LEDGER_SNAPSHOT" >"$LEDGER_SNAPSHOT.next" && mv "$LEDGER_SNAPSHOT.next" "$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(jq -c '.data["timeline.json"]' "$TEST_LEDGER_STATE")" = "$before" ]
  _ledger_snapshot a invalid CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  _ledger_snapshot a 2026-12-22T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 2
  [ "$(jq -c '.data["timeline.json"]' "$TEST_LEDGER_STATE")" = "$before" ]
  : >"$LEDGER_CALLS"
  export LEDGER_ALLOW_CREATE=1
  LEDGER_READ_RC=1; _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(jq -c '.data["timeline.json"]' "$TEST_LEDGER_STATE")" = "$before" ]
  [ "$(_ledger_writes)" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/timeline-out.json" ]
  LEDGER_READ_RC=0
  rm -f "$TEST_LEDGER_STATE"
  _timeline_observe 1
  unset LEDGER_ALLOW_CREATE
  jq -e '.data["timeline.json"]|fromjson|.cves|has("CVE-A")' "$TEST_LEDGER_STATE" >/dev/null
}

@test "timeline: hostile ids are dropped and published dates normalize then fill" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq -cn '{report:{updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[{severity:"HIGH",fixedVersion:"1",vulnerabilityID:"bad/id",publishedDate:"2026-01-01T00:00:00Z"},{severity:"HIGH",fixedVersion:"1",vulnerabilityID:"CVE-A",publishedDate:"2026-01-02T03:04:05.123+00:00"},{severity:"CRITICAL",fixedVersion:"2",vulnerabilityID:"CVE-A",publishedDate:"2026-01-02T03:04:06Z"}]}}' >"$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [ "$(jq -r '.data["timeline.json"]|fromjson|.cves|keys|join(",")' "$TEST_LEDGER_STATE")" = CVE-A ]
  [ "$(_timeline_value CVE-A published)" = 2026-01-02T03:04:05Z ]
  jq '.report.updateTimestamp="2026-12-22T00:00:00Z" | .report.vulnerabilities[1].publishedDate="" | .report.vulnerabilities=[.report.vulnerabilities[1]]' "$LEDGER_SNAPSHOT" >"$LEDGER_SNAPSHOT.next" && mv "$LEDGER_SNAPSHOT.next" "$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [ "$(_timeline_value CVE-A published)" = 2026-01-02T03:04:05Z ]
  _ledger_snapshot b 2026-12-23T00:00:00Z CVE-B >"$LEDGER_SNAPSHOT"
  jq '.report.vulnerabilities[0].publishedDate="01/02/2026"' "$LEDGER_SNAPSHOT" >"$LEDGER_SNAPSHOT.next" && mv "$LEDGER_SNAPSHOT.next" "$LEDGER_SNAPSHOT"
  _timeline_observe 1
  jq -e '.data["timeline.json"]|fromjson|.cves["CVE-B"].published == ""' "$TEST_LEDGER_STATE" >/dev/null
  jq '.report.updateTimestamp="2026-12-24T00:00:00Z" | .report.vulnerabilities[0].publishedDate="2026-01-05T00:00:00Z"' "$LEDGER_SNAPSHOT" >"$LEDGER_SNAPSHOT.next" && mv "$LEDGER_SNAPSHOT.next" "$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [ "$(_timeline_value CVE-B published) $(_timeline_value CVE-B fix_first_seen)" = "2026-01-05T00:00:00Z 2026-12-23T00:00:00Z" ]
}

@test "timeline: over 500 entries evicts oldest unlisted first and preserves listed ids" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq -n '{cves:({"CVE-LIST":{cluster:"ubuntu-hostinger",fix_first_seen:"2020-01-01T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2020-01-01T00:00:00Z",published:"",cycle:1}} + (reduce range(0;499) as $i ({}; .["CVE-OLD-\($i)"]={cluster:"ubuntu-hostinger",fix_first_seen:"2021-01-01T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2021-01-01T00:00:00Z",published:"",cycle:1})) | .["CVE-OLD-300"].last_seen_at="2020-06-01T00:00:00Z"),last_report_at:"2026-12-20T00:00:00Z"}' | jq -c '{last_report_at:.last_report_at,cves:.cves}' | jq -Rs '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-basket",namespace:"platform-ops",resourceVersion:"7"},data:{"register.json":"{}","reintroduced.json":"{}","timeline.json":.}}' >"$TEST_LEDGER_STATE"
  cp "$TEST_LEDGER_STATE" "$TEST_LEDGER_STATE.full"
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-LIST >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  jq -e '.data["timeline.json"]|fromjson|.cves|length==500 and has("CVE-OLD-300")' "$TEST_LEDGER_STATE" >/dev/null
  mv "$TEST_LEDGER_STATE.full" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-LIST CVE-NEW >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(jq -r '.data["timeline.json"]|fromjson|.cves|length' "$TEST_LEDGER_STATE")" -eq 500 ]
  jq -e '.data["timeline.json"]|fromjson|.cves|has("CVE-LIST") and has("CVE-NEW") and has("CVE-OLD-0") and (has("CVE-OLD-300")|not)' "$TEST_LEDGER_STATE" >/dev/null
}

@test "timeline: overflow drops the last sorted listed id and evicts the smaller tied id" {
  _ledger_harness; _ledger_cm_fixture '{}'
  local ids i
  ids=""
  for i in $(seq 0 500); do ids="${ids} CVE-$(printf '%03d' "$i")"; done
  _ledger_snapshot b 2026-12-21T00:00:00Z $ids >"$LEDGER_SNAPSHOT"
  _timeline_observe 1
  [[ "$output" == *LEDGER_OVERFLOW* ]] || false
  jq -e '.data["timeline.json"]|fromjson|.cves|length==500 and has("CVE-000") and (has("CVE-500")|not)' "$TEST_LEDGER_STATE" >/dev/null
  jq '.data["timeline.json"] |= (fromjson | del(.cves["CVE-499"]) | .cves += {"CVE-UNLISTED-B":{cluster:"ubuntu-hostinger",fix_first_seen:"2026-12-19T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2026-12-20T00:00:00Z",published:"",cycle:1},"CVE-UNLISTED-A":{cluster:"ubuntu-hostinger",fix_first_seen:"2026-12-19T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2026-12-20T00:00:00Z",published:"",cycle:1}} | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-22T00:00:00Z CVE-000 >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  jq -e '.data["timeline.json"]|fromjson|.cves|length==500 and has("CVE-UNLISTED-B") and (has("CVE-UNLISTED-A")|not)' "$TEST_LEDGER_STATE" >/dev/null
}

@test "timeline: damaged entries are dropped and valid entries retain only six fields" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq -n '{cves:{"CVE A":{cluster:"ubuntu-hostinger",published:"2026-01-01T00:00:00Z",fix_first_seen:"2026-12-18T00:00:00Z",last_scan_without_fix:"2026-12-19T00:00:00Z",last_seen_at:"2026-12-20T00:00:00Z",cycle:4},"CVE-B":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-18T00:00:00Z",last_scan_without_fix:"",last_seen_at:{},cycle:2},"CVE-GOOD":{cluster:"ubuntu-hostinger",published:"2026-01-01T00:00:00Z",fix_first_seen:"2026-12-18T00:00:00Z",last_scan_without_fix:"2026-12-19T00:00:00Z",last_seen_at:"2026-12-20T00:00:00Z",cycle:4,blob:"strip-me"}},last_report_at:"2026-12-20T00:00:00Z"}' | jq -c '{last_report_at:.last_report_at,cves:.cves}' | jq -Rs '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-basket",namespace:"platform-ops",resourceVersion:"7"},data:{"register.json":"{}","reintroduced.json":"{}","timeline.json":.}}' >"$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-GOOD >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  jq -e '.data["timeline.json"]|fromjson|.cves|has("CVE A")|not' "$TEST_LEDGER_STATE" >/dev/null
  jq -e '.data["timeline.json"]|fromjson|.cves|has("CVE-B")|not' "$TEST_LEDGER_STATE" >/dev/null
  jq -e '.data["timeline.json"]|fromjson|.cves["CVE-GOOD"] == {cluster:"ubuntu-hostinger",published:"2026-01-01T00:00:00Z",fix_first_seen:"2026-12-18T00:00:00Z",last_scan_without_fix:"2026-12-19T00:00:00Z",last_seen_at:"2026-12-21T00:00:00Z",cycle:4}' "$TEST_LEDGER_STATE" >/dev/null
}

@test "timeline: absence starts a cycle with QC7 upper bound, except open drift" {
  _ledger_harness; _ledger_cm_fixture '{}'
  jq -n '{last_report_at:"2026-12-20T00:00:00Z",cves:{"CVE-A":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-19T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2026-12-19T00:00:00Z",cycle:1}}}' | jq -c '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-basket",namespace:"platform-ops",resourceVersion:"7"},data:{"register.json":"{}","reintroduced.json":"{}","timeline.json":(tojson)}}' >"$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A last_scan_without_fix)" = "2 2026-12-20T00:00:00Z" ]
  jq '.data["timeline.json"]=( {last_report_at:"2026-12-22T00:00:00Z",cves:{"CVE-A":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-19T00:00:00Z",last_scan_without_fix:"",last_seen_at:"2026-12-19T00:00:00Z",cycle:1}}}|tojson) | .data["reintroduced.json"]=( {"CVE-A":{cluster:"ubuntu-hostinger",state:"drift",detected_at:"2026-12-21T00:00:00Z"}}|tojson) | .data["register.json"]=( {"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-12-20T00:00:00Z"}}|tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-23T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle)" = 1 ]
  jq '.data["register.json"]="{}" | .data["timeline.json"] |= (fromjson | .last_report_at="2026-12-24T00:00:00Z" | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-25T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(_timeline_value CVE-A cycle) $(_timeline_value CVE-A last_seen_at)" = "1 2026-12-25T00:00:00Z" ]
}

@test "timeline: a report without fixable CVEs still advances the report time" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  _ledger_snapshot b 2026-12-22T00:00:00Z >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(jq -r '.data["timeline.json"]|fromjson|.last_report_at' "$TEST_LEDGER_STATE")" = 2026-12-22T00:00:00Z ]
  [ "$(jq -r '.data["timeline.json"]|fromjson|.cves["CVE-A"].last_seen_at' "$TEST_LEDGER_STATE")" = 2026-12-21T00:00:00Z ]
}

@test "timeline: repeated report hands over its snapshot entries only" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A CVE-B >"$LEDGER_SNAPSHOT"
  _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(jq -r 'keys|join(",")' "$BATS_TEST_TMPDIR/timeline-out.json")" = "CVE-A,CVE-B" ]
  : >"$LEDGER_CALLS"
  _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(_ledger_writes)" -eq 0 ]
  _ledger_snapshot b 2026-12-22T00:00:00Z CVE-B >"$LEDGER_SNAPSHOT"
  _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(jq -r 'keys|join(",")' "$BATS_TEST_TMPDIR/timeline-out.json")" = CVE-B ]
  jq '.data["timeline.json"] |= (fromjson | .cves["CVE-X"]=(.cves["CVE-B"] + {cluster:"other-cluster"}) | .cves["CVE-Y"]="bad" | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(jq -r 'keys|join(",")' "$BATS_TEST_TMPDIR/timeline-out.json")" = CVE-B ]
  rm -f "$BATS_TEST_TMPDIR/timeline-out.json"
  _timeline_observe 2 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ ! -e "$BATS_TEST_TMPDIR/timeline-out.json" ]
}

@test "timeline: a write conflict re-decides against the other scanner's newer report" {
  _ledger_harness; _ledger_cm_fixture '{}'
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  cat >"$LEDGER_OTHER_WRITER" <<'JQ'
.metadata.resourceVersion="8" | .data["timeline.json"] = ({last_report_at:"2026-12-22T00:00:00Z",cves:{"CVE-B":{cluster:"ubuntu-hostinger",published:"",fix_first_seen:"2026-12-22T00:00:00Z",last_scan_without_fix:"2026-12-21T00:00:00Z",last_seen_at:"2026-12-22T00:00:00Z",cycle:1}}}|tojson)
JQ
  _timeline_observe 1 "$BATS_TEST_TMPDIR/timeline-out.json"
  [ "$(jq -r '.data["timeline.json"]|fromjson|.last_report_at' "$TEST_LEDGER_STATE")" = 2026-12-22T00:00:00Z ]
  [ "$(jq -r '.data["timeline.json"]|fromjson|.cves|keys|join(",")' "$TEST_LEDGER_STATE")" = CVE-B ]
  [ "$(jq -c . "$BATS_TEST_TMPDIR/timeline-out.json")" = '{}' ]
  printf '%s\n' '.metadata.resourceVersion="20" | .data["register.json"]="{\"CVE-Z\":{}}"' >"$LEDGER_OTHER_WRITER"
  _ledger_snapshot a 2026-12-23T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"; _timeline_observe 1
  [ "$(jq -r '.data["register.json"]' "$TEST_LEDGER_STATE")" = '{"CVE-Z":{}}' ]
  [ "$(_timeline_value CVE-A fix_first_seen)" = 2026-12-23T00:00:00Z ]
}

@test "timeline: a broken timeline is kept and logged; a broken entry, register or return key counts as none" {
  _ledger_harness
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  local broken
  for broken in 'not json' '[]'; do
    _ledger_cm_fixture '{}'
    jq --arg broken "$broken" '.data["timeline.json"]=$broken' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
    _timeline_observe 1
    [ "$(jq -r '.data["timeline.json"]' "$TEST_LEDGER_STATE")" = "$broken" ]
    [[ "$output" == *'timeline write failed'* ]] || false
  done
  for broken in 'not json' '[]' '{"CVE-A":"bad"}'; do
    _ledger_cm_fixture '{}'
    jq --arg broken "$broken" '.data["register.json"]=$broken | .data["reintroduced.json"]=$broken | .data["timeline.json"]="{\"cves\":{\"CVE-A\":\"bad\",\"CVE-B\":\"bad\"}}"' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
    _timeline_observe 1
    [ "$(_timeline_value CVE-A fix_first_seen) $(_timeline_value CVE-A cycle)" = "2026-12-21T00:00:00Z 1" ]
    [ "$(jq -r '.data["reintroduced.json"]' "$TEST_LEDGER_STATE")" = "$broken" ]
  done
}

@test "ledger observe: a registered CVE listed in a later report of a different digest is recorded reintroduced" {
  _ledger_harness; _ledger_register_with .
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-OTHER >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A CVE-OTHER >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-22T00:00:00Z shopping-cart-order
  [ "$(grep -c replace "$LEDGER_CALLS" || true)" -eq 0 ]
  [ "$(_ledger_row CVE-A state)" = none ]
  _ledger_register_with '.cluster="other-cluster"'
  : >"$LEDGER_CALLS"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
  _ledger_register_with .
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 1 ]
  [ "$(_ledger_row CVE-A state)" = reintroduced ]
  [ "$(_ledger_row CVE-A fixed_by)" = fix-event ]
  [ "$(_ledger_row CVE-A back_in_digest)" = "$(_ledger_digest b)" ]
  [ "$(_ledger_row CVE-A verified_digest)" = "$(_ledger_digest a)" ]
  [ "$(_ledger_row CVE-A detected_at)" = 2026-12-22T00:00:00Z ]
  [ "$(_ledger_row CVE-A report_at)" = 2026-12-21T00:00:00Z ]
  [ "$(_ledger_row CVE-OTHER state)" = none ]
}

@test "ledger observe: the verified digest itself is drift; drift then a different digest becomes reintroduced; reintroduced is never downgraded" {
  _ledger_harness
  local bad
  for bad in '.verified_digest=""' '.verified_digest="sha256:abc"' 'del(.verified_digest)' '.verified_digest+="\n"'; do
    _ledger_register_with "$bad"
    _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
    _ledger_observe 1 2026-12-22T00:00:00Z
    [ "$(_ledger_writes)" -eq 0 ]
  done
  _ledger_register_with .
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_row CVE-A state)" = drift ]
  _ledger_observe 1 2026-12-22T12:00:00Z
  [ "$(_ledger_row CVE-A state) $(_ledger_row CVE-A detected_at) $(_ledger_row CVE-A last_seen_at)" = "drift 2026-12-22T00:00:00Z 2026-12-22T12:00:00Z" ]
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_row CVE-A state) $(_ledger_row CVE-A detected_at)" = "reintroduced 2026-12-23T00:00:00Z" ]
  _ledger_snapshot a 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-24T00:00:00Z
  [ "$(_ledger_row CVE-A state) $(_ledger_row CVE-A detected_at) $(_ledger_row CVE-A last_seen_at)" = "reintroduced 2026-12-23T00:00:00Z 2026-12-24T00:00:00Z" ]
}

@test "ledger observe: an open return keeps its detected_at and moves last_seen_at; a return after closure gets a new detected_at" {
  _ledger_harness; _ledger_register_with .
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-22T00:00:00Z
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_row CVE-A detected_at) $(_ledger_row CVE-A last_seen_at)" = "2026-12-22T00:00:00Z 2026-12-23T00:00:00Z" ]
  # An older fix that is registered late does not make the open return a new one.
  jq '.data["register.json"] |= (fromjson | .["CVE-A"] += {verified_at:"2026-12-20T12:00:00Z",fixed_by:"fix-late"} | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next"
  mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_observe 1 2026-12-23T12:00:00Z
  [ "$(_ledger_row CVE-A detected_at) $(_ledger_row CVE-A fixed_by)" = "2026-12-22T00:00:00Z fix-late" ]
  jq '.data["register.json"] |= (fromjson | .["CVE-A"].verified_at="2026-12-24T00:00:00Z" | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next"
  mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot b 2026-12-25T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-26T00:00:00Z
  [ "$(_ledger_row CVE-A state) $(_ledger_row CVE-A detected_at)" = "reintroduced 2026-12-26T00:00:00Z" ]
  # The same after a closure, but in the verified image: drift, with a new time.
  jq '.data["register.json"] |= (fromjson | .["CVE-A"].verified_at="2026-12-27T00:00:00Z" | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next"
  mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_snapshot a 2026-12-28T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-29T00:00:00Z
  [ "$(_ledger_row CVE-A state) $(_ledger_row CVE-A detected_at)" = "drift 2026-12-29T00:00:00Z" ]
}

@test "ledger observe: a report from before the fix or an ambiguous repository writes nothing" {
  _ledger_harness; _ledger_register_with .
  export LEDGER_REPORT_LIST="$BATS_TEST_TMPDIR/reports.json"
  _ledger_snapshot b 2026-12-19T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-20T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
  _ledger_observe 2 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
  [[ "$output" == *ambiguous* ]] || false
  local second
  for second in "\"$(_ledger_digest c)\"" '""' null; do
    jq -c --argjson second "$second" '{items:[., (.report.artifact.digest=$second)]}' "$LEDGER_SNAPSHOT" >"$LEDGER_REPORT_LIST"
    run /bin/sh -c 'eval "$LEDGER_STUBS"; _ledger_observe_service shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket shopping-cart-apps basket-report'
    [ "$status" -eq 0 ]
    [[ "$output" == *ambiguous* ]] || false
    [ "$(_ledger_writes)" -eq 0 ]
  done
  jq -c '{items:[.,.]}' "$LEDGER_SNAPSHOT" >"$LEDGER_REPORT_LIST"
  run /bin/sh -c 'eval "$LEDGER_STUBS"; _ledger_observe_service shopping-cart-basket ghcr.io/wilddog64/shopping-cart-basket shopping-cart-apps basket-report'
  [ "$status" -eq 0 ]
  [ "$(_ledger_writes)" -eq 2 ]
  [ "$(_ledger_row CVE-A state)" = reintroduced ]
}

@test "ledger observe: a read error writes nothing" {
  _ledger_harness; _ledger_register_with .
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  LEDGER_READ_RC=1
  _ledger_observe 1 2026-12-22T00:00:00Z
  [[ "$output" == *'read failed'* ]] || false
  [ "$(_ledger_writes)" -eq 0 ]
  LEDGER_READ_RC=0
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(cat "$LEDGER_CALLS")" = replace ]
  : >"$LEDGER_CALLS"
  jq '.data["reintroduced.json"]="[]"' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next"
  mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_writes)" -eq 0 ]
}

# Arguments: numbers of closed, drift and open entries. The oldest of each kind has number 0.
_ledger_filled() {
  jq -cn --argjson closed "$1" --argjson drift "$2" --argjson open "$3" --arg a "$(_ledger_digest a)" --arg b "$(_ledger_digest b)" '
    def two: tostring | if length < 2 then "0"+. else . end;
    def at($i): "2026-12-21T\($i/3600|floor|two):\($i/60%60|floor|two):\($i%60|two)Z";
    def fix($t): {cluster:"ubuntu-hostinger",fixed_by:"fix",verified_digest:$a,verified_at:$t};
    def row($s;$i): {cluster:"ubuntu-hostinger",state:$s,back_in_digest:(if $s=="drift" then "" else $b end),report_at:at($i),detected_at:at($i),last_seen_at:at($i),fixed_by:"fix",verified_digest:$a};
    ([range($closed)|{key:"CVE-closed-\(.)",value:[fix("2026-12-22T00:00:00Z"),row("reintroduced";7200+.)]}] +
     [range($drift)|{key:"CVE-drift-\(.)",value:[fix("2026-12-20T00:00:00Z"),row("drift";3600+.)]}] +
     [range($open)|{key:"CVE-open-\(.)",value:[fix("2026-12-20T00:00:00Z"),row("reintroduced";.)]}]) as $all |
    {metadata:{name:"cve-ledger-shopping-cart-basket",resourceVersion:"9"},data:{
      "register.json":(($all|map({key,value:.value[0]})|from_entries)+{"CVE-NEW":fix("2026-12-20T00:00:00Z")}|tojson),
      "reintroduced.json":($all|map({key,value:.value[1]})|from_entries|tojson)}}' >"$TEST_LEDGER_STATE"
}
_ledger_ids() { jq -r --arg kind "$1" '[.data["reintroduced.json"]|fromjson|keys[]|select(startswith("CVE-"+$kind))]|length' "$TEST_LEDGER_STATE"; }

@test "ledger observe: over 500 entries drops closed, then drift, then the oldest open one with LEDGER_OVERFLOW" {
  _ledger_harness
  _ledger_snapshot b 2026-12-22T12:00:00Z CVE-NEW >"$LEDGER_SNAPSHOT"
  _ledger_filled 1 1 497
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_ids closed) $(_ledger_ids drift) $(_ledger_ids open) $(_ledger_ids NEW)" = "1 1 497 1" ]
  [[ "$output" != *LEDGER_OVERFLOW* ]] || false
  _ledger_filled 2 1 497
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_ids closed) $(_ledger_ids drift) $(_ledger_ids open) $(_ledger_ids NEW)" = "1 1 497 1" ]
  [ "$(_ledger_row CVE-closed-0 state) $(_ledger_row CVE-closed-1 state)" = "none reintroduced" ]
  _ledger_filled 0 2 498
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_ids drift) $(_ledger_ids open) $(_ledger_ids NEW)" = "1 498 1" ]
  [ "$(_ledger_row CVE-drift-0 state)" = none ]
  [[ "$output" != *LEDGER_OVERFLOW* ]] || false
  _ledger_filled 0 0 500
  _ledger_observe 1 2026-12-23T00:00:00Z
  [ "$(_ledger_ids open) $(_ledger_ids NEW)" = "499 1" ]
  [ "$(_ledger_row CVE-open-0 state) $(_ledger_row CVE-open-1 state)" = "none reintroduced" ]
  [[ "$output" == *'LEDGER_OVERFLOW cve-ledger-shopping-cart-basket'* ]] || false
}

@test "ledger observe: a write conflict re-reads and decides again, keeping the other writer's change" {
  export TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json" TEST_LEDGER_CONFLICT_FILE="$BATS_TEST_TMPDIR/conflicts" TEST_LEDGER_MUTATE_FILTER="$BATS_TEST_TMPDIR/conflict-mutate.jq"
  printf '1\n' >"$TEST_LEDGER_CONFLICT_FILE"
  _ledger_cm_fixture '{"CVE-A":{"cluster":"ubuntu-hostinger","fixed_by":"fix-a","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-20T00:00:00Z"}}'
  local functions filter input
  functions="$(_ledger_function_fixture)" filter="$BATS_TEST_TMPDIR/filter.jq" input="$BATS_TEST_TMPDIR/change.json"
  cat >"$TEST_LEDGER_MUTATE_FILTER" <<'JQ'
.data["register.json"] |= (fromjson | .["CVE-X"]={cluster:"ubuntu-hostinger",verified_at:"2026-12-22T00:00:00Z"} | tojson)
JQ
  cat >"$filter" <<'JQ'
($cm[0] | .data["register.json"] = (($old[0] + {($change[0].id):$change[0].entry}) | tojson))
JQ
  jq -cn '{id:"CVE-B",entry:{cluster:"ubuntu-hostinger",fixed_by:"fix-b",verified_digest:"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",verified_at:"2026-12-21T00:00:00Z"}}' >"$input"
  run /bin/sh -c '
    . "$1"; TEST_LEDGER_STATE="$2" TEST_LEDGER_CONFLICT_FILE="$3"
    _hub_kubectl() {
      case "$*" in
        *" get configmap "*) cat "$TEST_LEDGER_STATE" ;;
        *" replace -f "*)
          _n="$(cat "$TEST_LEDGER_CONFLICT_FILE")"
          if [ "$_n" -gt 0 ]; then
            printf "0\\n" >"$TEST_LEDGER_CONFLICT_FILE"
            jq -f "$TEST_LEDGER_MUTATE_FILTER" "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
            printf "%s\\n" "Error from server (Conflict): stale" >&2; return 1
          fi
          while [ "$1" != -f ]; do shift; done; cp "$2" "$TEST_LEDGER_STATE" ;;
      esac
    }
    _ledger_write shopping-cart-basket register.json "$4" "$5"
  ' _ "$functions" "$TEST_LEDGER_STATE" "$TEST_LEDGER_CONFLICT_FILE" "$filter" "$input"
  [ "$status" -eq 0 ]
  jq -e '.data["register.json"] | fromjson | (has("CVE-A") and has("CVE-B") and has("CVE-X"))' "$TEST_LEDGER_STATE" >/dev/null

  _ledger_cm_fixture '{"CVE-A":{"cluster":"ubuntu-hostinger","fixed_by":"fix-a","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-20T00:00:00Z"}}'
  cat >"$TEST_LEDGER_MUTATE_FILTER" <<'JQ'
.data["register.json"] |= (fromjson | .["CVE-A"].verified_at="2026-12-23T00:00:00Z" | tojson)
JQ
  local snapshot
  snapshot="$BATS_TEST_TMPDIR/conflict-snapshot.json"
  jq -cn '{report:{artifact:{digest:"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[{severity:"HIGH",vulnerabilityID:"CVE-A",fixedVersion:"1"}]}}' >"$snapshot"
  printf '1\n' >"$TEST_LEDGER_CONFLICT_FILE"
  run /bin/sh -c '
    . "$1"; TEST_LEDGER_STATE="$2" TEST_LEDGER_CONFLICT_FILE="$3" TEST_LEDGER_MUTATE_FILTER="$4"
    _hub_kubectl() {
      case "$*" in
        *" get configmap "*) cat "$TEST_LEDGER_STATE" ;;
        *" replace -f "*)
          _n="$(cat "$TEST_LEDGER_CONFLICT_FILE")"
          if [ "$_n" -gt 0 ]; then
            printf "%s\n" "$((_n - 1))" >"$TEST_LEDGER_CONFLICT_FILE"
            jq -f "$TEST_LEDGER_MUTATE_FILTER" "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.next" && mv "$TEST_LEDGER_STATE.next" "$TEST_LEDGER_STATE"
            printf "%s\n" "Error from server (Conflict): stale" >&2; return 1
          fi
          while [ "$1" != -f ]; do shift; done; cp "$2" "$TEST_LEDGER_STATE" ;;
      esac
    }
    _ledger_observe_reintroduction shopping-cart-basket "$5" 1 2026-12-22T00:00:00Z
  ' _ "$functions" "$TEST_LEDGER_STATE" "$TEST_LEDGER_CONFLICT_FILE" "$TEST_LEDGER_MUTATE_FILTER" "$snapshot"
  [ "$status" -eq 0 ]
  jq -e '.data["register.json"] | fromjson["CVE-A"].verified_at == "2026-12-23T00:00:00Z"' "$TEST_LEDGER_STATE" >/dev/null
  jq -e '.data["reintroduced.json"] | fromjson | length == 0' "$TEST_LEDGER_STATE" >/dev/null

  _ledger_cm_fixture '{"CVE-A":{"cluster":"ubuntu-hostinger","fixed_by":"fix-a","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-20T00:00:00Z"}}'
  printf '3\n' >"$TEST_LEDGER_CONFLICT_FILE"
  local before
  before="$(cat "$TEST_LEDGER_STATE")"
  run /bin/sh -c '
    . "$1"; TEST_LEDGER_STATE="$2" TEST_LEDGER_CONFLICT_FILE="$3"
    _hub_kubectl() {
      case "$*" in
        *" get configmap "*) cat "$TEST_LEDGER_STATE" ;;
        *" replace -f "*)
          _n="$(cat "$TEST_LEDGER_CONFLICT_FILE")"; printf "%s\n" "$((_n - 1))" >"$TEST_LEDGER_CONFLICT_FILE"
          printf "%s\n" "Error from server (Conflict): stale" >&2; return 1 ;;
      esac
    }
    _ledger_write shopping-cart-basket register.json "$4" "$5"
  ' _ "$functions" "$TEST_LEDGER_STATE" "$TEST_LEDGER_CONFLICT_FILE" "$filter" "$input"
  [ "$status" -eq 1 ]
  [ "$(cat "$TEST_LEDGER_STATE")" = "$before" ]
  [ "$(cat "$TEST_LEDGER_CONFLICT_FILE")" = 0 ]
}

@test "ledger observe: a second scanner's return is kept, and the last sight of a CVE never goes back in time" {
  _ledger_harness; _ledger_register_with .
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  cat >"$LEDGER_OTHER_WRITER" <<'JQ'
.metadata.resourceVersion="8" | .data["reintroduced.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-22T05:00:00Z",last_seen_at:"2026-12-22T05:00:00Z",report_at:"2026-12-22T04:00:00Z"},"CVE-Z":{cluster:"ubuntu-hostinger",state:"drift",detected_at:"2026-12-22T05:00:00Z"}}|tojson)
JQ
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_writes)" -eq 2 ]
  [ "$(_ledger_row CVE-Z state)" = drift ]
  [ "$(_ledger_row CVE-A detected_at)|$(_ledger_row CVE-A last_seen_at)|$(_ledger_row CVE-A report_at)" = "2026-12-22T05:00:00Z|2026-12-22T05:00:00Z|2026-12-22T04:00:00Z" ]
  _ledger_snapshot b 2026-12-23T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  _ledger_observe 1 2026-12-23T01:00:00Z
  [ "$(_ledger_row CVE-A last_seen_at)|$(_ledger_row CVE-A report_at)" = "2026-12-23T01:00:00Z|2026-12-23T00:00:00Z" ]
}

@test "ledger observe: a return of another cluster is not rewritten, and one without its fix is dropped before the valid ones" {
  _ledger_harness; _ledger_register_with .
  _ledger_snapshot b 2026-12-21T00:00:00Z CVE-A >"$LEDGER_SNAPSHOT"
  jq '.data["reintroduced.json"]="{\"CVE-A\":{\"cluster\":\"other-cluster\",\"state\":\"drift\",\"detected_at\":\"2026-01-01T00:00:00Z\"}}"' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.n" && mv "$TEST_LEDGER_STATE.n" "$TEST_LEDGER_STATE"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_row CVE-A cluster)|$(_ledger_row CVE-A detected_at)" = "other-cluster|2026-01-01T00:00:00Z" ]
  _ledger_register_with .
  jq '(reduce range(1000;1499) as $i ({}; .["CVE-\($i)"]={cluster:"ubuntu-hostinger",state:"drift",detected_at:"2026-12-21T00:00:00Z",last_seen_at:"2026-12-21T00:00:00Z"})) as $drift
    | .data["register.json"] |= (fromjson + ($drift | map_values({cluster:"ubuntu-hostinger",verified_at:"2026-12-20T00:00:00Z"})) | tojson)
    | .data["reintroduced.json"]=($drift + {"CVE-ORPHAN":{cluster:"ubuntu-hostinger",state:"reintroduced",detected_at:"2026-12-21T12:00:00Z",last_seen_at:"2026-12-21T12:00:00Z"}} | tojson)' "$TEST_LEDGER_STATE" >"$TEST_LEDGER_STATE.n" && mv "$TEST_LEDGER_STATE.n" "$TEST_LEDGER_STATE"
  _ledger_observe 1 2026-12-22T00:00:00Z
  [ "$(_ledger_row CVE-A state)|$(_ledger_row CVE-1000 state)|$(_ledger_row CVE-ORPHAN state)" = "reintroduced|drift|none" ]
}

@test "app-cve-scan: a clean service is still observed and a ledger error never changes the exit status" {
  export APP_SERVICES="shopping-cart-basket shopping-cart-frontend" TEST_NO_CANDIDATE=1 TEST_LEDGER_DIR="$BATS_TEST_TMPDIR/ledgers"
  mkdir -p "$TEST_LEDGER_DIR"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  TEST_REPORT_JSON="$(jq '.items[0].report.updateTimestamp="2026-12-21T00:00:00Z" | .items += [{metadata:{namespace:"shopping-cart-apps",name:"frontend-report"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-frontend",tag:"sha-old",digest:"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[]}}]' <<<"$TEST_REPORT_JSON")"
  export TEST_REPORT_JSON
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *'shopping-cart-frontend: deployed image'* ]] || false
  jq -e '.data["timeline.json"]|fromjson|.last_report_at == "2026-12-21T00:00:00Z" and (.cves|has("CVE-A"))' "$TEST_LEDGER_DIR/shopping-cart-basket.json" >/dev/null
  jq -e '.data["timeline.json"]|fromjson|.last_report_at == "2026-12-21T00:00:00Z" and (.cves|length==0)' "$TEST_LEDGER_DIR/shopping-cart-frontend.json" >/dev/null
  jq -e '.data|has("register.json")|not' "$TEST_LEDGER_DIR/shopping-cart-basket.json" >/dev/null
  rm -f "$TEST_LEDGER_DIR"/*.json
  export TEST_LEDGER_WRITE_FAIL=1
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *'shopping-cart-frontend: deployed image'* ]] || false
  [[ "$output" == *'timeline write failed'* ]] || false
  run grep -q 'get configmap cve-ledger-shopping-cart-frontend' "$KUBECTL_LOG"
  [ "$status" -eq 0 ]
}

@test "app-cve-scan: a return and the timeline are both recorded, and a ledger that cannot be written never blocks a promotion" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml" TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json" TEST_LEDGER_WRITE_FAIL=1
  export TEST_LATEST_DIGEST="sha256:feedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeeffeedbeef"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  TEST_REPORT_JSON="$(jq '.items[0].report.updateTimestamp="2026-12-21T00:00:00Z"' <<<"$TEST_REPORT_JSON")"
  export TEST_REPORT_JSON
  _ledger_cm_fixture '{"CVE-A":{"cluster":"ubuntu-hostinger","fixed_by":"fix-event","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-20T00:00:00Z"}}'
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *'timeline write failed'* ]] || false
  [[ "$output" == *'observation write failed'* ]] || false
  grep -q '"id":"CVE-A"' "$EVENT_CREATED_FILE"
  _assert_pinned shopping-cart-basket "$TEST_LATEST_DIGEST"
  export TEST_LEDGER_WRITE_FAIL=0
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  jq -e '(.data["reintroduced.json"]|fromjson|has("CVE-A")) and (.data["timeline.json"]|fromjson|.cves|has("CVE-A"))' "$TEST_LEDGER_STATE" >/dev/null
}

@test "app-cve-scan: a full run puts the dates of exactly its targets into the event on both promotion paths" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml" TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1","resource":"pkg-a"},{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1","resource":"pkg-b"},{"severity":"CRITICAL","vulnerabilityID":"CVE-B","fixedVersion":"2","resource":"pkg-c"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  TEST_REPORT_JSON="$(jq '.items[0].report.updateTimestamp="2026-12-21T00:00:00Z"' <<<"$TEST_REPORT_JSON")"
  export TEST_REPORT_JSON
  jq -n '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-basket",namespace:"platform-ops",resourceVersion:"1"},data:{"timeline.json":({last_report_at:"2026-12-20T00:00:00Z",cves:({"CVE-A":"2026-12-18","CVE-B":"2026-12-17"}|map_values({cluster:"ubuntu-hostinger",published:"2026-01-01T00:00:00Z",fix_first_seen:(.+"T00:00:00Z"),last_scan_without_fix:"2026-12-16T00:00:00Z",last_seen_at:"2026-12-20T00:00:00Z",cycle:1}))}|tojson)}}' >"$TEST_LEDGER_STATE"
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  event_timeline="$(sed -n '/timeline.json: |/{n;s/^    //;p;}' "$EVENT_CREATED_FILE")"
  [ "$(jq -r 'map_values(.fix_first_seen)|tojson' <<<"$event_timeline")" = '{"CVE-A":"2026-12-18T00:00:00Z","CVE-B":"2026-12-17T00:00:00Z"}' ]
  [ "$(yq -r '.data."targets.json"' "$EVENT_CREATED_FILE" | jq 'length')" -eq 3 ]
  rm -f "$EVENT_CREATED_FILE"
  export TEST_TRIVY_OUTPUT=$'CVE-B|CRITICAL|9.6 \n'
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(yq -r '.data."timeline.json"' "$EVENT_CREATED_FILE" | jq -c '.')" = '{"CVE-A":{"fix_first_seen":"2026-12-18T00:00:00Z","last_scan_without_fix":"2026-12-16T00:00:00Z","published":"2026-01-01T00:00:00Z"}}' ]
}

@test "app-cve-scan: full run keeps timeline dates isolated when another service has ambiguous reports" {
  export APP_SERVICES="shopping-cart-basket shopping-cart-frontend" GH_TOKEN=test-token TEST_SHA_TAG=sha-new TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml" TEST_LEDGER_DIR="$BATS_TEST_TMPDIR/ledgers"
  mkdir -p "$TEST_LEDGER_DIR"
  [[ "$TEST_LEDGER_DIR" == "$BATS_TEST_TMPDIR/ledgers" ]]
  TEST_REPORT_JSON="$(jq -cn '{items:[
    {metadata:{namespace:"shopping-cart-apps",name:"basket-report"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-basket",tag:"sha-old",digest:("sha256:"+("a"*64))},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[{severity:"HIGH",vulnerabilityID:"CVE-SAME",fixedVersion:"1"}]}},
    {metadata:{namespace:"shopping-cart-apps",name:"frontend-report-a"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-frontend",tag:"sha-old",digest:("sha256:"+("b"*64))},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[{severity:"HIGH",vulnerabilityID:"CVE-SAME",fixedVersion:"1"}]}},
    {metadata:{namespace:"shopping-cart-apps",name:"frontend-report-b"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-frontend",tag:"sha-old",digest:("sha256:"+("c"*64))},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[{severity:"HIGH",vulnerabilityID:"CVE-SAME",fixedVersion:"1"}]}}
  ]}')"
  export TEST_REPORT_JSON
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.data["timeline.json"]|fromjson|.cves["CVE-SAME"].last_seen_at' "$TEST_LEDGER_DIR/shopping-cart-basket.json")" = "2026-12-21T00:00:00Z" ]
  [ ! -e "$TEST_LEDGER_DIR/shopping-cart-frontend.json" ]
  grep -q 'annotate application ubuntu-hostinger-shopping-cart-basket argocd.argoproj.io/refresh=hard' "$KUBECTL_LOG"
  grep -q 'annotate application ubuntu-hostinger-shopping-cart-frontend argocd.argoproj.io/refresh=hard' "$KUBECTL_LOG"
  [ "$(yq -r '.data.service' "$EVENT_CREATED_FILE")" = "shopping-cart-frontend" ]
  [ "$(yq -r '.data."timeline.json"' "$EVENT_CREATED_FILE" | jq -c '.')" = "{}" ]
}

@test "app-cve-scan: event timeline is capped at the 200 target cut" {
  export APP_SERVICES=shopping-cart-basket GH_TOKEN=test-token TEST_SHA_TAG=sha-new TEST_TRIVY_HEADER=V3 TEST_TRIVY_OUTPUT=''
  export EVENT_CREATED_FILE="$BATS_TEST_TMPDIR/event-created.yaml" TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json"
  TEST_REPORT_JSON="$(jq -cn '{items:[{metadata:{namespace:"shopping-cart-apps",name:"basket-report"},report:{artifact:{repository:"ghcr.io/wilddog64/shopping-cart-basket",tag:"sha-old",digest:("sha256:"+("a"*64))},updateTimestamp:"2026-12-21T00:00:00Z",vulnerabilities:[range(0;201)|{severity:"HIGH",vulnerabilityID:("CVE-"+(if . < 10 then "00"+tostring elif . < 100 then "0"+tostring else tostring end)),fixedVersion:"1"} ]}}]}')"
  export TEST_REPORT_JSON
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  event_timeline="$(yq -r '.data."timeline.json"' "$EVENT_CREATED_FILE")"
  [ "$(jq 'keys|length' <<<"$event_timeline")" -eq 200 ]
  jq -e 'has("CVE-000") and has("CVE-199") and (has("CVE-200")|not)' <<<"$event_timeline" >/dev/null
}

@test "app-cve-scan: one report read per service feeds digest and ids" {
  export APP_SERVICES=shopping-cart-basket TEST_NO_CANDIDATE=1 TEST_LEDGER_STATE="$BATS_TEST_TMPDIR/ledger-state.json"
  _make_report_fixture '[{"severity":"HIGH","vulnerabilityID":"CVE-A","fixedVersion":"1"}]' sha-old sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  TEST_REPORT_JSON="$(jq '.items[0].report.updateTimestamp="2026-12-21T00:00:00Z"' <<<"$TEST_REPORT_JSON")"
  export TEST_REPORT_JSON
  rm -f "$TEST_LEDGER_STATE"
  : >"$KUBECTL_LOG"
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  local baseline_gets baseline_lists
  baseline_gets="$(grep -c 'get vulnerabilityreport.aquasecurity.github.io basket-report' "$KUBECTL_LOG" || true)"
  baseline_lists="$(grep -c 'get vulnerabilityreports.aquasecurity.github.io -A -o json' "$KUBECTL_LOG" || true)"
  _ledger_cm_fixture '{"CVE-A":{"cluster":"ubuntu-hostinger","fixed_by":"fix-event","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-20T00:00:00Z"}}'
  : >"$KUBECTL_LOG"
  run /bin/sh "$TEST_SCAN_SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'get vulnerabilityreport.aquasecurity.github.io basket-report' "$KUBECTL_LOG")" -eq "${baseline_gets}" ]
  [ "$(grep -c 'get vulnerabilityreports.aquasecurity.github.io -A -o json' "$KUBECTL_LOG")" -eq "${baseline_lists}" ]
  local no_observe_script no_observe_lists
  no_observe_script="$BATS_TEST_TMPDIR/app-cve-scan-no-observe.sh"
  sed '/_ledger_observe_service /d' "$TEST_SCAN_SCRIPT" >"$no_observe_script"
  [ "$(grep -c '_ledger_observe_service ' "$TEST_SCAN_SCRIPT")" -eq 1 ]
  [ "$(grep -c '_ledger_observe_service ' "$no_observe_script" || true)" -eq 0 ]
  : >"$KUBECTL_LOG"
  run /bin/sh "$no_observe_script"
  [ "$status" -eq 0 ]
  no_observe_lists="$(grep -c 'get vulnerabilityreports.aquasecurity.github.io -A -o json' "$KUBECTL_LOG" || true)"
  [ "${baseline_lists}" -eq "$((no_observe_lists + 1))" ]
}
