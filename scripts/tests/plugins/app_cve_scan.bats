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

case "$*" in
  "-n cicd get secret cluster-ubuntu-hostinger -o jsonpath={.data.server}")
    printf '%s' "${TEST_SECRET_SERVER_B64}"
    exit 0
    ;;
  "-n cicd get secret cluster-ubuntu-hostinger -o jsonpath={.data.config}")
    printf '%s' "${TEST_SECRET_CONFIG_B64}"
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
