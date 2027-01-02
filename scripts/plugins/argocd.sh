#!/usr/bin/env bash
# shellcheck disable=SC2016
# scripts/plugins/argocd.sh
# Argo CD GitOps plugin for k3d-manager

# Source provider helpers for provider-scoped state. This is required, not
# optional: ARGOCD_BROWSER_TLS_DIR below resolves through _acg_provider_state_dir,
# and a silent skip here would leave the TLS material at a wrong absolute path.
PROVIDER_LIB="$SCRIPT_DIR/lib/provider.sh"
if [[ ! -r "$PROVIDER_LIB" ]]; then
   printf '[argocd] required provider helpers not readable: %s\n' "$PROVIDER_LIB" >&2
   # shellcheck disable=SC2317  # exit is reached when this file is executed rather than sourced
   return 1 2>/dev/null || exit 1
fi
# shellcheck disable=SC1090
source "$PROVIDER_LIB"

# shellcheck source=scripts/lib/port_forward_wrapper.sh
source "$SCRIPT_DIR/lib/port_forward_wrapper.sh"

# Source Vault plugin for PKI and secret management
VAULT_PLUGIN="$PLUGINS_DIR/vault.sh"
if [[ -r "$VAULT_PLUGIN" ]]; then
   # shellcheck disable=SC1090
   source "$VAULT_PLUGIN"
fi

# Source ESO plugin for credential syncing
ESO_PLUGIN="$PLUGINS_DIR/eso.sh"
if [[ -r "$ESO_PLUGIN" ]]; then
   # shellcheck disable=SC1090
   source "$ESO_PLUGIN"
fi

# Load Vault configuration variables for VAULT_ENDPOINT
VAULT_VARS_FILE="$SCRIPT_DIR/etc/vault/vars.sh"
if [[ -r "$VAULT_VARS_FILE" ]]; then
   # shellcheck disable=SC1090
   source "$VAULT_VARS_FILE"
fi

# Load Argo CD configuration variables
ARGOCD_CONFIG_DIR="$SCRIPT_DIR/etc/argocd"
ARGOCD_VARS_FILE="$ARGOCD_CONFIG_DIR/vars.sh"

if [[ ! -r "$ARGOCD_VARS_FILE" ]]; then
   _warn "[argocd] Configuration file not found: $ARGOCD_VARS_FILE"
   _warn "[argocd] Will use default values"
else
   # shellcheck disable=SC1090
   source "$ARGOCD_VARS_FILE"
fi

# Load LDAP configuration variables for dependency checks
ARGOCD_LDAP_VARS_FILE="$SCRIPT_DIR/etc/ldap/vars.sh"
if [[ -r "$ARGOCD_LDAP_VARS_FILE" ]]; then
   # shellcheck disable=SC1090
   source "$ARGOCD_LDAP_VARS_FILE"
fi

# Default configuration values
: "${ARGOCD_NAMESPACE:=argocd}"
: "${ARGOCD_HELM_RELEASE:=argocd}"
: "${ARGOCD_HELM_REPO_NAME:=argo}"
: "${ARGOCD_HELM_REPO_URL:=https://argoproj.github.io/argo-helm}"
: "${ARGOCD_HELM_CHART_REF:=argo/argo-cd}"
: "${ARGOCD_VIRTUALSERVICE_HOST:=argocd.dev.local.me}"
export ARGOCD_PUBLIC_URL="${ARGOCD_PUBLIC_URL:-https://argocd.3ai-talk.org}"
: "${ARGOCD_CHART_VERSION:=7.8.1}"
: "${ARGOCD_SERVER_WAIT_TIMEOUT:=600s}"
: "${ARGOCD_PORT_FORWARD_WAIT_TIMEOUT:=30}"
: "${ARGOCD_BROWSER_LISTENER_WAIT_TIMEOUT:=30}"
: "${ARGOCD_BROWSER_LISTENER_STARTUP_TIMEOUT:=30}"
: "${ARGOCD_BROWSER_HOST:=argocd.shopping-cart.local}"
: "${ARGOCD_BROWSER_PORT:=443}"
: "${ARGOCD_BROWSER_TLS_DIR:=$(_acg_provider_state_dir "${CLUSTER_PROVIDER:-k3s-aws}")/argocd-browser-https-tls}"
: "${ARGOCD_BROWSER_TLS_CERT_FILE:=${ARGOCD_BROWSER_TLS_DIR}/fullchain.crt}"
: "${ARGOCD_BROWSER_TLS_KEY_FILE:=${ARGOCD_BROWSER_TLS_DIR}/tls.key}"
: "${ARGOCD_BROWSER_TLS_CA_FILE:=${ARGOCD_BROWSER_TLS_DIR}/ca.crt}"
: "${ARGOCD_BROWSER_VAULT_PKI_PATH:=pki}"
: "${ARGOCD_BROWSER_VAULT_PKI_ROLE:=argocd-browser-tls}"
: "${ARGOCD_BROWSER_VAULT_PKI_ROLE_TTL:=${VAULT_PKI_ROLE_TTL:-720h}}"
: "${ARGOCD_DEPLOY_KEY_SECRETSTORE:=argocd-deploy-key-store}"
: "${ARGOCD_DEPLOY_KEY_ESO_SA:=eso-argocd-deploy-keys-sa}"
: "${ARGOCD_DEPLOY_KEY_VAULT_ROLE:=argocd-deploy-key-reader}"
: "${ARGOCD_GITHUB_ORG:=wilddog64}"

function _argocd_bootstrap_is_ready() {
   local -a required_resources=(
      "appproject/platform"
      "applicationset/demo-rollout"
      "applicationset/services-git"
   )

   local resource
   for resource in "${required_resources[@]}"; do
      if ! _kubectl --no-exit -n "$ARGOCD_NAMESPACE" get "$resource" >/dev/null 2>&1; then
         return 1
      fi
   done

   return 0
}

function _argocd_wait_for_local_port_forward() {
   local log_file="$1"
   local timeout="${2:-$ARGOCD_PORT_FORWARD_WAIT_TIMEOUT}"

   for ((attempt=1; attempt<=timeout; attempt++)); do
      if curl -sf --max-time 1 http://localhost:8080/healthz >/dev/null 2>&1; then
         return 0
      fi
      sleep 1
   done

   printf 'ERROR: %s\n' "[argocd] Argo CD did not become reachable on localhost:8080 within ${timeout}s — check ${log_file}" >&2
   {
      tail -n 20 "$log_file" 2>/dev/null || true
   } >&2
   return 1
}

function _argocd_wait_for_browser_https() {
   local log_file="$1"
   local timeout="${2:-$ARGOCD_PORT_FORWARD_WAIT_TIMEOUT}"
   local url="${3:-https://${ARGOCD_BROWSER_HOST}:${ARGOCD_BROWSER_PORT}/healthz}"

   for ((attempt=1; attempt<=timeout; attempt++)); do
      if curl -sk --max-time 1 "$url" >/dev/null 2>&1; then
         return 0
      fi
      sleep 1
   done

   printf 'ERROR: %s\n' "[argocd] Argo CD did not become reachable on ${ARGOCD_BROWSER_HOST}:${ARGOCD_BROWSER_PORT} within ${timeout}s — check ${log_file}" >&2
   {
      tail -n 20 "$log_file" 2>/dev/null || true
   } >&2
   return 1
}

function _argocd_browser_https_is_ready() {
   local url="${1:-https://${ARGOCD_BROWSER_HOST}:${ARGOCD_BROWSER_PORT}/healthz}"

   curl -sk --max-time 1 "$url" >/dev/null 2>&1
}

function _argocd_browser_tls_is_fresh() {
   local material_dir="${1:-}"
   local cert_file="${material_dir}/fullchain.crt"
   local key_file="${material_dir}/tls.key"

   [[ -n "${material_dir}" && -r "${cert_file}" && -s "${cert_file}" && -r "${key_file}" && -s "${key_file}" ]] || return 1
   _run_command --quiet --soft -- openssl x509 -in "${cert_file}" -noout -checkend 864000 >/dev/null 2>&1
}

function _argocd_browser_tls_allowed_domains() {
   local host="${1:-}"
   local host_no_wildcard="${host#\*\.}"

   case "$host_no_wildcard" in
      *.nip.io|*.sslip.io)
         printf '%s\n' "${host_no_wildcard#*.}"
         ;;
      *.*.*)
         printf '%s\n' "${host_no_wildcard#*.}"
         ;;
      *)
         printf '%s\n' "$host_no_wildcard"
         ;;
   esac
}

function _argocd_issue_browser_tls_material() {
   local material_dir="$1"
   local ns="${2:-$VAULT_NS_DEFAULT}"
   local release="${3:-$VAULT_RELEASE_DEFAULT}"
   local path="${4:-$ARGOCD_BROWSER_VAULT_PKI_PATH}"
   local role="${5:-$ARGOCD_BROWSER_VAULT_PKI_ROLE}"
   local host="${6:-$ARGOCD_BROWSER_HOST}"
   local ttl="${7:-$ARGOCD_BROWSER_VAULT_PKI_ROLE_TTL}"

   if [[ -z "${material_dir:-}" ]]; then
      _err "[argocd] browser TLS material directory not provided"
      return 1
   fi

   if ! declare -f _vault_upsert_pki_role >/dev/null 2>&1 || \
      ! declare -f _vault_exec >/dev/null 2>&1 || \
      ! declare -f _vault_login >/dev/null 2>&1; then
      _err "[argocd] Vault helpers not loaded before browser TLS issuance"
      return 1
   fi

   mkdir -p "$material_dir"

   local existing_serial=""
   local existing_cert_file="${material_dir}/fullchain.crt"
   if [[ -s "$existing_cert_file" ]]; then
      existing_serial=$(_vault_pki_extract_certificate_serial "$existing_cert_file" 2>/dev/null || true)
   fi

   local allowed_domains
   allowed_domains="$(_argocd_browser_tls_allowed_domains "$host")"

   _vault_login "$ns" "$release"
   _vault_upsert_pki_role "$ns" "$release" "$path" "$role" "$ttl" "$allowed_domains" "true" || return 1

   local json cert key ca
   json="$(_vault_exec "$ns" "vault write -format=json ${path}/issue/${role} common_name=\"${host}\" alt_names=\"${host}\" ttl=\"${ttl}\"" "$release")"
   cert=$(printf '%s' "$json" | jq -r '.data.certificate // empty')
   key=$(printf '%s' "$json" | jq -r '.data.private_key // empty')
   ca=$(printf '%s' "$json" | jq -r '.data.issuing_ca // empty')
   if [[ -z "$cert" || -z "$key" || -z "$ca" ]]; then
      _err "[argocd] failed to issue browser TLS cert from ${path}/issue/${role}"
      return 1
   fi

   umask 077
   local cert_tmp key_tmp ca_tmp chain_tmp
   cert_tmp="$(mktemp "${material_dir}/fullchain.crt.XXXXXX")"
   key_tmp="$(mktemp "${material_dir}/tls.key.XXXXXX")"
   ca_tmp="$(mktemp "${material_dir}/ca.crt.XXXXXX")"
   chain_tmp="$(mktemp "${material_dir}/tls.crt.XXXXXX")"

   {
      printf '%s\n' "$cert"
      printf '%s\n' "$ca"
   } > "$cert_tmp"
   printf '%s\n' "$cert" > "$chain_tmp"
   printf '%s\n' "$key" > "$key_tmp"
   printf '%s\n' "$ca" > "$ca_tmp"

   mv "$cert_tmp" "${material_dir}/fullchain.crt"
   mv "$chain_tmp" "${material_dir}/tls.crt"
   mv "$key_tmp" "${material_dir}/tls.key"
   mv "$ca_tmp" "${material_dir}/ca.crt"
   chmod 600 "${material_dir}/fullchain.crt" "${material_dir}/tls.crt" "${material_dir}/tls.key" "${material_dir}/ca.crt"

   if [[ -n "$existing_serial" ]]; then
      if ! _vault_pki_revoke_certificate_serial "$existing_serial" "$path" _vault_post_revoke_request "$ns" "$release"; then
         _warn "[argocd] failed to revoke previous browser TLS certificate serial $existing_serial"
      fi
   fi
}

function _argocd_write_browser_https_wrapper() {
   local wrapper_path="$1"
   local log_file="$2"
   local socat_bin="${3:-}"
   local curl_bin="${4:-}"
   local local_host="${5:-127.0.0.1}"
   local local_port="${6:-$ARGOCD_BROWSER_PORT}"
   local upstream_host="${7:-127.0.0.1}"
   local upstream_port="${8:-8080}"
   local cert_file="${9:-$ARGOCD_BROWSER_TLS_CERT_FILE}"
   local key_file="${10:-$ARGOCD_BROWSER_TLS_KEY_FILE}"
   local healthz_url="${11:-https://${ARGOCD_BROWSER_HOST}:${ARGOCD_BROWSER_PORT}/healthz}"

   case "$socat_bin" in
      "") socat_bin="$(command -v socat 2>/dev/null || true)" ;;
   esac
   case "$curl_bin" in
      "") curl_bin="$(command -v curl 2>/dev/null || true)" ;;
   esac

   case "$socat_bin" in
      "")
         _err "[argocd] socat not found while writing browser HTTPS wrapper"
         return 1
         ;;
   esac
   case "$curl_bin" in
      "")
         _err "[argocd] curl not found while writing browser HTTPS wrapper"
         return 1
         ;;
   esac

   local template_path="${SCRIPT_DIR}/etc/argocd/browser-https-wrapper.sh.tmpl"
   if [[ ! -r "$template_path" ]]; then
      _err "[argocd] Browser HTTPS wrapper template not found: $template_path"
      return 1
   fi

   local q_socat_bin q_curl_bin q_log_file q_local_host q_local_port q_upstream_host q_upstream_port q_cert_file q_key_file q_healthz_url q_startup_timeout
   printf -v q_socat_bin '%q' "$socat_bin"
   printf -v q_curl_bin '%q' "$curl_bin"
   printf -v q_log_file '%q' "$log_file"
   printf -v q_local_host '%q' "$local_host"
   printf -v q_local_port '%q' "$local_port"
   printf -v q_upstream_host '%q' "$upstream_host"
   printf -v q_upstream_port '%q' "$upstream_port"
   printf -v q_cert_file '%q' "$cert_file"
   printf -v q_key_file '%q' "$key_file"
   printf -v q_healthz_url '%q' "$healthz_url"
   printf -v q_startup_timeout '%q' "${ARGOCD_BROWSER_LISTENER_STARTUP_TIMEOUT:-30}"

   mkdir -p "$(dirname "$wrapper_path")"
   SOCAT_BIN="$q_socat_bin" \
   CURL_BIN="$q_curl_bin" \
   LOG_FILE="$q_log_file" \
   LOCAL_HOST="$q_local_host" \
   LOCAL_PORT="$q_local_port" \
   UPSTREAM_HOST="$q_upstream_host" \
   UPSTREAM_PORT="$q_upstream_port" \
   CERT_FILE="$q_cert_file" \
   KEY_FILE="$q_key_file" \
   HEALTHZ_URL="$q_healthz_url" \
   STARTUP_TIMEOUT="$q_startup_timeout" \
      envsubst '$SOCAT_BIN $CURL_BIN $LOG_FILE $LOCAL_HOST $LOCAL_PORT $UPSTREAM_HOST $UPSTREAM_PORT $CERT_FILE $KEY_FILE $HEALTHZ_URL $STARTUP_TIMEOUT' \
         < "$template_path" > "$wrapper_path"
   chmod 700 "$wrapper_path"
}

function _argocd_ensure_logged_in() {
   if argocd account get-context --server localhost:8080 >/dev/null 2>&1; then
      return 0
   fi

   _info "[argocd] Performing automated CLI login..."
   local pass
   pass=$(kubectl get secret argocd-initial-admin-secret -n "$ARGOCD_NAMESPACE" -o jsonpath='{.data.password}' | base64 -d)
   
   local _pf_pid=""
   if ! curl -sf http://localhost:8080/healthz >/dev/null 2>&1; then
      _info "[argocd] Starting background port-forward for login..."
      kubectl port-forward svc/argocd-server -n "$ARGOCD_NAMESPACE" 8080:443 >/dev/null 2>&1 &
      _pf_pid=$!
      # shellcheck disable=SC2064
      trap "[[ -n '${_pf_pid}' ]] && kill '${_pf_pid}' 2>/dev/null || true" RETURN
      sleep 3
   fi

   printf '%s\n' "$pass" | argocd login localhost:8080 --username admin \
      --plaintext --skip-test-tls --insecure --grpc-web >/dev/null
}

function deploy_argocd() {
   if [[ "$1" == "-h" || "$1" == "--help" ]]; then
      cat <<'HELP'
Usage: deploy_argocd [--help]

Install Argo CD via Helm into the cicd namespace and bootstrap the shopping-cart GitOps stack.

Options:
  -h, --help   Show this help text and exit
HELP
      return 0
   fi

   if [[ "${CLUSTER_ROLE:-infra}" == "app" ]]; then
      _info "[argocd] CLUSTER_ROLE=app — skipping deploy_argocd"
      return 0
   fi

   # 1. Smart Dependency Chain
   _info "[argocd] Verifying infrastructure foundations..."
   if ! _kubectl --no-exit get ns secrets >/dev/null 2>&1; then
      _info "[argocd] Vault foundation missing — triggering deploy_vault..."
      deploy_vault
   fi
   if ! _kubectl --no-exit get ns "${LDAP_NAMESPACE:-ldap}" >/dev/null 2>&1; then
      _info "[argocd] LDAP foundation missing — triggering deploy_ldap..."
      deploy_ldap
   fi

   local enable_ldap=1  # Default to smart enabled
   # ... option parsing ...

   # 2. Helm Installation
   _info "[argocd] Installing Argo CD via Helm"
   _argocd_helm_deploy_release "$enable_ldap" "0" || return 1

   # 3. Wait and Post-Deploy
   _kubectl -n "$ARGOCD_NAMESPACE" wait --for=condition=available --timeout="$ARGOCD_SERVER_WAIT_TIMEOUT" deployment/argocd-server
   
   # 4. Automatic Bootstrap
   _info "[argocd] Triggering automatic GitOps bootstrap..."
   _argocd_ensure_logged_in
   deploy_argocd_bootstrap
}

function _argocd_validate_image_tag() {
   [[ -z "${ARGOCD_IMAGE_TAG:-}" || "${ARGOCD_IMAGE_TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
      _err "[argocd] invalid ARGOCD_IMAGE_TAG '${ARGOCD_IMAGE_TAG}' (expected vX.Y.Z or empty)"
      return 1
   }
}

function _argocd_upgrade_refuse_older() {
   local what="$1" current="$2" wanted="$3" allow="$4" newest
   newest="$(printf '%s\n%s\n' "$current" "$wanted" | sort -V | tail -n 1)"
   if [[ "$newest" == "$current" && "$current" != "$wanted" && $allow -eq 0 ]]; then
      _err "[argocd-upgrade] refusing $what $current -> $wanted (use --allow-downgrade)"
      return 1
   fi
}

function _argocd_upgrade_print_command() {
   local namespace="$1" release="$2" target="$3" wanted="$4"
   printf 'helm upgrade --install --reset-values -n %q %q %q --create-namespace --set-string %q --set-string %q' "$namespace" "$release" "${ARGOCD_HELM_CHART_REF:-argo/argo-cd}" "configs.cm.url=${ARGOCD_PUBLIC_URL:-}" 'redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false'
   if [[ -n "${ARGOCD_IMAGE_TAG:-}" ]]; then
      printf ' --set-string %q' "global.image.tag=$wanted"
   fi
   printf ' --values <rendered %q> --version %q\n' "${ARGOCD_CONFIG_DIR:-scripts/etc/argocd}/values.yaml.tmpl" "$target"
}

function _argocd_upgrade_workloads_ready() {
   local namespace="$1" resource failed=0
   for resource in deployment/argocd-applicationset-controller deployment/argocd-notifications-controller deployment/argocd-redis deployment/argocd-repo-server deployment/argocd-server statefulset/argocd-application-controller; do
      _kubectl --no-exit -n "$namespace" rollout status "$resource" --timeout=1s >/dev/null 2>&1 || failed=1
   done
   if _kubectl --no-exit -n "$namespace" get deployment argocd-dex-server --ignore-not-found >/dev/null 2>&1; then
      local dex
      dex="$(_kubectl --no-exit -n "$namespace" get deployment argocd-dex-server --ignore-not-found -o name 2>/dev/null)" || failed=1
      if [[ -n "$dex" ]]; then _kubectl --no-exit -n "$namespace" rollout status deployment/argocd-dex-server --timeout=1s >/dev/null 2>&1 || failed=1; fi
   else failed=1; fi
   return "$failed"
}

function _argocd_render_values() {
   local output_var="$1" rendered_values
   rendered_values="$(mktemp "${TMPDIR:-/tmp}/argocd-values.XXXXXX")" || { printf '%s\n' '[argocd-upgrade] could not create rendered values file' >&2; return 1; }
   chmod 600 "$rendered_values" || { rm -f "$rendered_values"; printf '%s\n' '[argocd-upgrade] could not secure rendered values file' >&2; return 1; }
   envsubst '$ARGOCD_PUBLIC_URL $ARGOCD_VIRTUALSERVICE_HOST $ARGOCD_SERVER_INSECURE $ARGOCD_LDAP_HOST $ARGOCD_LDAP_PORT $ARGOCD_LDAP_BIND_DN $ARGOCD_LDAP_USER_SEARCH_BASE $ARGOCD_LDAP_BASE_DN $ARGOCD_LDAP_GROUP_SEARCH_BASE $ARGOCD_RBAC_DEFAULT_POLICY $ARGOCD_RBAC_ADMIN_GROUP $ARGOCD_KEYCLOAK_REALM_URL $ARGOCD_KEYCLOAK_CLIENT_ID $ARGOCD_SERVER_REPLICAS $ARGOCD_REPO_SERVER_REPLICAS $ARGOCD_APPLICATIONSET_REPLICAS' \
      < "${ARGOCD_CONFIG_DIR:-scripts/etc/argocd}/values.yaml.tmpl" > "$rendered_values" || { rm -f "$rendered_values"; printf '%s\n' '[argocd-upgrade] could not render values file' >&2; return 1; }
   printf -v "$output_var" '%s' "$rendered_values"
}

function _argocd_upgrade_trial_apply() {
   local release="$1" namespace="$2" target="$3" values_file="$4" rendered_file template_error="" template_rc=0 apply_rc=0
   rendered_file="$(mktemp "${TMPDIR:-/tmp}/argocd-trial.XXXXXX")" || { printf '%s\n' '[argocd-upgrade] could not create trial chart file' >&2; return 1; }
   chmod 600 "$rendered_file" || { rm -f "$rendered_file"; printf '%s\n' '[argocd-upgrade] could not secure trial chart file' >&2; return 1; }
   local -a template_args=("$release" "${ARGOCD_HELM_CHART_REF:-argo/argo-cd}" -n "$namespace" --version "$target" --is-upgrade --no-hooks --set-string "configs.cm.url=${ARGOCD_PUBLIC_URL:-}" --set-string 'redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false')
   if [[ -n "${ARGOCD_IMAGE_TAG:-}" ]]; then template_args+=(--set-string "global.image.tag=${ARGOCD_IMAGE_TAG}"); fi
   template_args+=(--values "$values_file")
   if _kubectl --no-exit get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1; then template_args+=(--api-versions monitoring.coreos.com/v1); fi
   _helm template "${template_args[@]}" >"$rendered_file" 2>"${rendered_file}.err" || template_rc=$?
   template_error="$(cat "${rendered_file}.err")"; rm -f "${rendered_file}.err"
   if ((template_rc != 0)) || [[ ! -s "$rendered_file" ]]; then
      rm -f "$rendered_file"
      [[ -z "$template_error" ]] || printf '%s\n' "$template_error" >&2
      printf '%s\n' '[argocd-upgrade] could not render target chart for conflict check' >&2
      return 1
   fi
   if _kubectl --no-exit -n "$namespace" apply --server-side --dry-run=server --field-manager=helm -f "$rendered_file" >"${rendered_file}.out" 2>"${rendered_file}.err"; then
      apply_rc=0
   else
      apply_rc=$?
   fi
   if ((apply_rc != 0)); then
      local document_indexes document_index document object_name object_kind object_error selected_error
      document_indexes="$(yq eval-all 'document_index' "$rendered_file" 2>/dev/null)" || document_indexes=""
      while IFS= read -r document_index; do
         [[ "$document_index" =~ ^[0-9]+$ ]] || continue
         document="$(yq eval "select(document_index == ${document_index})" "$rendered_file" 2>/dev/null)" || continue
         object_kind="$(yq eval 'select(document_index == 0) | .kind // "Unknown"' <<<"$document" 2>/dev/null)" || object_kind="Unknown"
         object_name="$(yq eval 'select(document_index == 0) | .metadata.name // "unknown"' <<<"$document" 2>/dev/null)" || object_name="unknown"
         object_error=""
         printf '%s\n' "$document" | _kubectl --no-exit -n "$namespace" apply --server-side --dry-run=server --field-manager=helm -f - >"${rendered_file}.object.out" 2>"${rendered_file}.object.err" || true
         object_error="$(cat "${rendered_file}.object.err")"
         selected_error="$(awk '/^(error: )?Apply failed with/ || /^- \./ { sub(/^error: /, ""); print }' <<<"$object_error")"
         if [[ -n "$selected_error" ]]; then
            printf '%s/%s:\n%s\n' "$object_kind" "$object_name" "$selected_error" >&2
         elif [[ -n "$object_error" ]]; then
            object_error="$(awk '!/^kubectl command failed/ && !/^Please review the fields above/ && !/^\* If you intend to manage/ && !/^  command with the `--force-conflicts` flag/ { print; exit }' <<<"$object_error")"
            [[ -z "$object_error" ]] || printf '%s/%s:\n%s\n' "$object_kind" "$object_name" "$object_error" >&2
         fi
      done <<<"$document_indexes"
      rm -f "$rendered_file" "${rendered_file}.err" "${rendered_file}.out" "${rendered_file}.object.err" "${rendered_file}.object.out"
      printf '%s\n' '[argocd-upgrade] nothing was changed; give both writers the same value, then run the command again' >&2
      return 1
   fi
   rm -f "$rendered_file" "${rendered_file}.err" "${rendered_file}.out"
}

function _argocd_upgrade_rollback_hint() {
   local release="$1" namespace="$2" revision="$3" previous="$4" wanted="$5" manifest image image_tag older=""
   manifest="$(_helm get manifest "$release" -n "$namespace" --revision "$revision" 2>/dev/null)" || manifest=""
   image="$(yq eval-all 'select(.kind == "Deployment" and .metadata.name == "argocd-server") | .spec.template.spec.containers[0].image // ""' <<<"$manifest" 2>/dev/null | head -n 1)" || image=""
   image_tag="${image##*:}"
   image_tag="${image_tag%%@*}"
   [[ "$image_tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || image_tag='image unknown'
   if [[ "$image_tag" != 'image unknown' ]]; then
      local newest
      newest="$(printf '%s\n%s\n' "$image_tag" "$wanted" | sort -V | tail -n 1)"
      [[ "$newest" != "$wanted" || "$image_tag" == "$wanted" ]] || older='; this brings back the older version'
   fi
   printf '[argocd-upgrade] rollback hint: helm rollback %s %s -n %s (restores chart %s and %s%s)\n' "$release" "$revision" "$namespace" "$previous" "$image_tag" "$older" >&2
}

function argocd_upgrade() {
   local target="${ARGOCD_HELM_CHART_VERSION:-}" dry_run=0 allow_downgrade=0
   while (($#)); do
      case "$1" in
         --to) (($# >= 2)) || { _err "[argocd-upgrade] --to requires a version"; return 2; }; target="$2"; shift 2 ;;
         --dry-run) dry_run=1; shift ;;
         --allow-downgrade) allow_downgrade=1; shift ;;
         -h|--help) printf 'Usage: argocd_upgrade [--to <chart-version>] [--dry-run] [--allow-downgrade]\n'; return 0 ;;
         *) _err "[argocd-upgrade] unknown option: $1"; return 2 ;;
      esac
   done
   [[ -n "$target" ]] || { _err '[argocd-upgrade] target chart version is empty'; return 1; }
   _argocd_validate_image_tag || return 1
   local namespace="${ARGOCD_NAMESPACE:-cicd}" release="${ARGOCD_HELM_RELEASE:-argocd}" state_dir="${K3DM_STATE_DIR:-${HOME}/.local/share/k3d-manager/state}"
   local history_json installed_chart previous revision stamp snapshot apps_file current_context hub_context="${ARGOCD_HUB_CONTEXT:-k3d-k3d-cluster}" release_state
   current_context="$(_kubectl --no-exit config current-context 2>/dev/null)"
   [[ "$current_context" == "$hub_context" ]] || { _err "[argocd-upgrade] current context '${current_context}' is not the hub (${hub_context})"; return 1; }
   _kubectl --no-exit get --raw=/readyz >/dev/null 2>&1 || { _err '[argocd-upgrade] hub context is unreachable'; return 1; }
   history_json="$(_helm history "$release" -n "$namespace" -o json 2>/dev/null)" || { _err '[argocd-upgrade] helm history failed'; return 1; }
   jq -e 'type == "array" and length > 0 and all(.[]; ((.status // "") | startswith("pending-") | not) and .status != "uninstalling")' <<<"$history_json" >/dev/null 2>&1 || { _err '[argocd-upgrade] helm history is empty, invalid, or contains a pending revision'; return 1; }
   release_state="$(jq -r '.[-1].status // empty' <<<"$history_json")"
   [[ "$release_state" == deployed || ("$release_state" == failed && $(jq '[.[] | select(.status == "deployed")] | length' <<<"$history_json") -gt 0) ]] || { _err "[argocd-upgrade] refusing release state '$release_state'"; return 1; }
   installed_chart="$(jq -r '[.[] | select(.status == "deployed")][-1].chart // empty' <<<"$history_json" 2>/dev/null)" || installed_chart=""
   [[ "$installed_chart" =~ ^argo-cd-[0-9]+\.[0-9]+\.[0-9]+$ ]] || { _err '[argocd-upgrade] could not read deployed chart version from helm history'; return 1; }
   previous="${installed_chart#argo-cd-}"
   revision="$(jq -r '[.[] | select(.status == "deployed")][-1].revision // empty' <<<"$history_json")"
   [[ "$revision" =~ ^[0-9]+$ ]] || { _err '[argocd-upgrade] could not read deployed revision from helm history'; return 1; }
   _helm repo update "${ARGOCD_HELM_REPO_NAME:-argo}" >/dev/null || { _err '[argocd-upgrade] helm repo update failed'; return 1; }
   local chart_info app_version wanted running
   chart_info="$(_helm show chart "${ARGOCD_HELM_CHART_REF:-argo/argo-cd}" --version "$target" 2>/dev/null)" || { _err "[argocd-upgrade] unknown chart version: $target"; return 1; }
   app_version="$(sed -n 's/^appVersion:[[:space:]]*//p' <<<"$chart_info" | head -n 1)"
   app_version="${app_version//\"/}"
   app_version="${app_version//\'/}"
   app_version="${app_version// /}"
   [[ "$app_version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { _err '[argocd-upgrade] could not read a valid chart appVersion'; return 1; }
   wanted="${ARGOCD_IMAGE_TAG:-$app_version}"
   if [[ -n "${ARGOCD_IMAGE_TAG:-}" ]]; then
      local app_cmp
      app_cmp="$(printf '%s\n%s\n' "$wanted" "$app_version" | sort -V | tail -n 1)"
      [[ "$app_cmp" == "$wanted" ]] || { _err '[argocd-upgrade] ARGOCD_IMAGE_TAG is older than target chart appVersion; remove ARGOCD_IMAGE_TAG'; return 1; }
   fi
   running="$(_kubectl --no-exit -n "$namespace" get deployment argocd-server -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)" || { _err '[argocd-upgrade] could not read running Argo CD image'; return 1; }
   running="${running##*:}"
   [[ "$running" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { _err '[argocd-upgrade] could not read a valid running Argo CD image tag'; return 1; }
   if [[ "$release_state" == deployed && "$target" == "$previous" && "$wanted" == "$running" ]]; then _info "[argocd-upgrade] already at $target ($wanted)"; return 0; fi
   _argocd_upgrade_refuse_older "downgrade" "$previous" "$target" "$allow_downgrade" || return 1
   _argocd_upgrade_refuse_older "image downgrade" "$running" "$wanted" "$allow_downgrade" || return 1
   stamp="$(date -u +%Y%m%dT%H%M%SZ)"; snapshot="$state_dir/argocd-upgrade/$stamp"; mkdir -p "$snapshot" || return 1
   apps_file="$snapshot/before.json"
   _kubectl --no-exit -n "$namespace" get applications.argoproj.io -o json |
      jq '[.items[] | {name:.metadata.name,sync:.status.sync.status,health:.status.health.status}]' >"$apps_file" || { _err '[argocd-upgrade] could not snapshot Applications'; return 1; }
   jq -n --arg chart_version "$previous" --arg previous_version "$running" --arg wanted_version "$wanted" --argjson revision "${revision:-0}" --slurpfile applications "$apps_file" '{chart_version:$chart_version,previous_version:$previous_version,wanted_version:$wanted_version,revision:$revision,applications:$applications[0]}' >"$snapshot/metadata.json"
   local values_file=""
   _argocd_render_values values_file || return 1
   _argocd_upgrade_trial_apply "$release" "$namespace" "$target" "$values_file" || { rm -f "$values_file"; return 1; }
   if [[ "$release_state" == failed ]]; then jq -r '.[] | select(.sync != "Synced" or .health != "Healthy") | "\(.name) sync=\(.sync // "unknown") health=\(.health // "unknown")"' "$apps_file"; fi
   if ((dry_run)); then
      rm -f "$values_file"
      _info "[argocd-upgrade] snapshot: $snapshot (chart=$previous revision=$revision)"
      _argocd_upgrade_print_command "$namespace" "$release" "$target" "$wanted"
      return 0
   fi
   if ! ARGOCD_HELM_CHART_VERSION="$target" _argocd_helm_deploy_release 1 1 "$values_file"; then
      rm -f "$values_file"
      local image_count=0 image_read_failed=0 workload image
      for workload in deployment/argocd-server deployment/argocd-repo-server deployment/argocd-applicationset-controller deployment/argocd-notifications-controller statefulset/argocd-application-controller; do
         image="$(_kubectl --no-exit -n "$namespace" get "$workload" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)" || image=""
         [[ "$image" == *:* ]] || image_read_failed=1
         [[ "${image##*:}" == "$wanted" ]] && image_count=$((image_count + 1))
      done
      if ((image_read_failed)); then printf 'ERROR: [argocd-upgrade] Helm reported an error, but the images could not be read\n' >&2; else printf 'ERROR: [argocd-upgrade] Helm reported an error, but %s of 5 parts already run %s\n' "$image_count" "$wanted" >&2; fi
      printf '%s\n' 'ERROR: [argocd-upgrade] fix the cause and run the command again' >&2
      _argocd_upgrade_rollback_hint "$release" "$namespace" "$revision" "$previous" "$wanted"
      return 1
   fi
   rm -f "$values_file"
   local deadline=$((SECONDS + ${ARGOCD_UPGRADE_SETTLE_SECONDS:-600})) failed=0
   while :; do
      failed=0
      _argocd_upgrade_workloads_ready "$namespace" || failed=1
      ((failed == 0 || SECONDS >= deadline)) && break
      sleep 2
   done
   local apps_after="$snapshot/after.json"
   _kubectl --no-exit -n "$namespace" get applications.argoproj.io -o json |
      jq '[.items[] | {name:.metadata.name,sync:.status.sync.status,health:.status.health.status}]' >"$apps_after" || { printf '%s\n' '[argocd-upgrade] could not snapshot post-upgrade Applications' >&2; _argocd_upgrade_rollback_hint "$release" "$namespace" "$revision" "$previous" "$wanted"; return 1; }
   # Keep checking the baseline healthy set until the settle deadline.
   while ((failed == 0 && SECONDS < deadline)); do
      if jq -e --slurpfile after "$apps_after" 'all(.[]; . as $old | $old.sync != "Synced" or $old.health != "Healthy" or any($after[0][]; .name == $old.name and .sync == "Synced" and .health == "Healthy"))' "$apps_file" >/dev/null; then break; fi
      sleep 2
      _kubectl --no-exit -n "$namespace" get applications.argoproj.io -o json | jq '[.items[] | {name:.metadata.name,sync:.status.sync.status,health:.status.health.status}]' >"$apps_after" || { printf '%s\n' '[argocd-upgrade] could not refresh Applications' >&2; _argocd_upgrade_rollback_hint "$release" "$namespace" "$revision" "$previous" "$wanted"; return 1; }
   done
   local worsened
   local workload image
   for workload in deployment/argocd-server deployment/argocd-repo-server deployment/argocd-applicationset-controller deployment/argocd-notifications-controller statefulset/argocd-application-controller; do
      image="$(_kubectl --no-exit -n "$namespace" get "$workload" -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)" || image=""
      [[ "${image##*:}" == "$wanted" ]] || failed=1
   done
   worsened="$(jq -n --slurpfile before "$apps_file" --slurpfile after "$apps_after" '$before[0] as $b | $after[0] as $a | [$b[] as $old | select($old.sync=="Synced" and $old.health=="Healthy") | (([$a[] | select(.name==$old.name)] | first) // {sync:"Missing",health:"Missing"}) | select(.sync!="Synced" or .health!="Healthy") | {name:$old.name,sync:.sync,health:.health}]')"
   if ((failed)) || [[ "$worsened" != '[]' ]]; then
      printf '%s\n' "$worsened"
      printf '[argocd-upgrade] postcheck failed; snapshot: %s\n' "$snapshot" >&2
      _argocd_upgrade_rollback_hint "$release" "$namespace" "$revision" "$previous" "$wanted"
      return 1
   fi
   _info "[argocd-upgrade] completed; snapshot: $snapshot"
}

function _argocd_check_dependencies() {
   local missing_deps=()

   if ! _kubectl --no-exit get ns istio-system >/dev/null 2>&1; then
      missing_deps+=("Istio (istio-system namespace not found)")
   fi

   if (( ${#missing_deps[@]} > 0 )); then
      _warn "[argocd] Missing optional dependencies:"
      printf '  - %s\n' "${missing_deps[@]}"
   fi

   return 0
}

function _argocd_helm_deploy_release() {
   local enable_ldap="$1"
   local release_exists="$2"
   local values_file="${3:-}" owns_values=0
   _argocd_validate_image_tag || return 1

   local -a helm_args=(
      --create-namespace
      --set-string "configs.cm.url=${ARGOCD_PUBLIC_URL}"
      --set-string "redisSecretInit.podAnnotations.sidecar\.istio\.io/inject=false"
   )
   if [[ -n "${ARGOCD_IMAGE_TAG:-}" ]]; then
      helm_args+=(--set-string "global.image.tag=${ARGOCD_IMAGE_TAG}")
   fi

   if [[ -n "${ARGOCD_HELM_CHART_VERSION:-}" ]]; then
      helm_args+=(--version "$ARGOCD_HELM_CHART_VERSION")
   fi

   if (( enable_ldap )); then
      _info "[argocd] Configuring LDAP/Dex authentication"
      if [[ -z "$values_file" ]]; then
         _argocd_render_values values_file || return 1
         owns_values=1
      fi
      helm_args+=(--values "$values_file")
   else
      helm_args+=(
         --set "server.insecure=true"
         --set "server.service.type=ClusterIP"
      )
   fi

   if [[ "$ARGOCD_HELM_CHART_REF" == "${ARGOCD_HELM_REPO_NAME}/"* ]]; then
      _helm repo add --force-update "$ARGOCD_HELM_REPO_NAME" "$ARGOCD_HELM_REPO_URL" >/dev/null || {
         ((owns_values == 0)) || rm -f "$values_file"
         printf '[argocd] helm repo add %s %s failed\n' "$ARGOCD_HELM_REPO_NAME" "$ARGOCD_HELM_REPO_URL" >&2
         return 1
      }
   fi

   local helm_rc=0
   if (( release_exists )); then
      _info "[argocd] Upgrading existing release with new configuration"
      ( _helm upgrade --install --reset-values \
         -n "$ARGOCD_NAMESPACE" \
         "$ARGOCD_HELM_RELEASE" \
         "$ARGOCD_HELM_CHART_REF" \
         "${helm_args[@]}" ) || helm_rc=$?
   else
      ( _helm upgrade --install \
         -n "$ARGOCD_NAMESPACE" \
         "$ARGOCD_HELM_RELEASE" \
         "$ARGOCD_HELM_CHART_REF" \
         "${helm_args[@]}" ) || helm_rc=$?
   fi

   if (( helm_rc == 0 )); then
      ( _argocd_ensure_servicemonitors "$values_file" ) || _warn "[argocd] ServiceMonitor ensure failed; continuing"
   fi

   if ((owns_values)) && [[ -n "$values_file" && -f "$values_file" ]]; then
      rm -f "$values_file"
   fi
   (( helm_rc == 0 )) || return "$helm_rc"
}

function _argocd_ensure_servicemonitors() {
   local values_file="${1:-}"
   local rendered_servicemonitors=""
   _argocd_validate_image_tag || return 1
   local -a sm_args=(
      -n "$ARGOCD_NAMESPACE"
      --api-versions monitoring.coreos.com/v1
   )

   if ! _kubectl --no-exit get crd servicemonitors.monitoring.coreos.com >/dev/null 2>&1; then
      _info "[argocd] ServiceMonitor CRD absent; skipping argocd ServiceMonitor ensure"
      return 0
   fi

   if [[ -n "${ARGOCD_HELM_CHART_VERSION:-}" ]]; then
      sm_args+=(--version "$ARGOCD_HELM_CHART_VERSION")
   fi
   if [[ -n "${ARGOCD_IMAGE_TAG:-}" ]]; then
      sm_args+=(--set-string "global.image.tag=${ARGOCD_IMAGE_TAG}")
   fi

   if [[ -n "$values_file" ]]; then
      sm_args+=(--values "$values_file")
   else
      sm_args+=(
         --set "server.insecure=true"
         --set "server.service.type=ClusterIP"
      )
   fi

   rendered_servicemonitors="$(
      _helm template \
         "$ARGOCD_HELM_RELEASE" \
         "$ARGOCD_HELM_CHART_REF" \
         "${sm_args[@]}" \
         | yq eval-all 'select(.kind == "ServiceMonitor")' -
   )"

   if [[ -z "$rendered_servicemonitors" ]]; then
      _info "[argocd] No argocd ServiceMonitors rendered; skipping apply"
      return 0
   fi

   printf '%s\n' "$rendered_servicemonitors" | _kubectl apply -f - >/dev/null
}

function _argocd_configure_vault_eso() {
   local enable_ldap="$1"

   _info "[argocd] Configuring Vault/ESO integration"
   _info "[argocd] Creating SecretStore and ServiceAccount"
   _argocd_setup_vault_policies
   envsubst < "$ARGOCD_CONFIG_DIR/secretstore.yaml.tmpl" | _kubectl apply -f - >/dev/null
   _argocd_seed_vault_admin_secret
   sleep 2

   if (( enable_ldap )); then
      _info "[argocd] Creating LDAP bind password ExternalSecret"
      envsubst < "$ARGOCD_CONFIG_DIR/externalsecret-ldap.yaml.tmpl" | _kubectl apply -f - >/dev/null

      if ! _kubectl -n "$ARGOCD_NAMESPACE" wait --for=condition=Ready --timeout=60s externalsecret/"$ARGOCD_LDAP_SECRET_NAME" 2>/dev/null; then
         _warn "[argocd] Timeout waiting for LDAP ExternalSecret; check ESO status"
      fi
   fi

   _info "[argocd] Creating admin credentials ExternalSecret"
   envsubst < "$ARGOCD_CONFIG_DIR/externalsecret-admin.yaml.tmpl" | _kubectl apply -f - >/dev/null

   if ! _kubectl -n "$ARGOCD_NAMESPACE" wait --for=condition=Ready --timeout=60s externalsecret/"$ARGOCD_ADMIN_SECRET_NAME" 2>/dev/null; then
      _warn "[argocd] Timeout waiting for admin ExternalSecret; check ESO status"
   fi

   _info "[argocd] Vault/ESO integration configured"
}

function _argocd_seed_vault_admin_secret() {
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"
   local secret_path="${ARGOCD_VAULT_KV_MOUNT}/${ARGOCD_ADMIN_VAULT_PATH}"

   if _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
         vault kv get -format=json "$secret_path" >/dev/null 2>&1; then
      _info "[argocd] Vault admin secret already exists at ${secret_path}, skipping"
      return 0
   fi

   _info "[argocd] Seeding ArgoCD admin password in Vault"
   local password
   password=$(LC_ALL=C tr -dc 'A-Za-z0-9!@#%^&*' </dev/urandom | head -c 24)

   _vault_login "$ns" "$release"
   local rc=0
   local json
   json=$(printf '%s' "$password" | jq -Rsc --arg key "$ARGOCD_ADMIN_PASSWORD_KEY" '{($key):.}') || {
      _err "[argocd] Failed to seed ArgoCD admin password in Vault (exit code 1). Check Vault status and authentication."
      return 1
   }
   if [[ -z "$json" ]]; then
      _err "[argocd] Failed to seed ArgoCD admin password in Vault (exit code 1). Check Vault status and authentication."
      return 1
   fi
   printf '%s' "$json" | \
      _vault_exec_stream --no-exit --stdin --pod "$pod" "$ns" "$release" -- vault kv put "$secret_path" - || rc=$?
   if (( rc != 0 )); then
      _err "[argocd] Failed to seed ArgoCD admin password in Vault (exit code $rc). Check Vault status and authentication."
      return "$rc"
   fi

   _info "[argocd] ArgoCD admin password seeded. Retrieve via Kubernetes secret after ESO sync"
}

function _argocd_seed_vectordb_postgres() {
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"
   local secret_path="vectordb/postgres"

   if _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
         vault kv get -mount=secret "$secret_path" >/dev/null 2>&1; then
      _info "[argocd] Vault secret secret/${secret_path} already present, not rotating"
      return 0
   fi

   _info "[argocd] Seeding vectordb Postgres credentials in Vault"
   _vault_login "$ns" "$release"

   local rc=0
   _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
      sh -c 'P=$(LC_ALL=C tr -dc "A-Za-z0-9" < /dev/urandom | head -c 32); printf "{\"username\":\"postgres\",\"password\":\"%s\"}" "$P" | vault kv put -mount=secret vectordb/postgres -' || rc=$?

   if (( rc != 0 )); then
      _err "[argocd] Failed to seed secret/${secret_path} in Vault (exit ${rc})"
      return "$rc"
   fi

   _info "[argocd] vectordb Postgres credentials seeded"
}

function _argocd_seed_stock_demo_postgres() {
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"
   local err rc=0

   _vault_login "$ns" "$release" || return $?

   err=$(_vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
      sh -c 'vault kv get -mount=secret -field=password stock-demo/postgres 2>&1 >/dev/null') || rc=$?
   if (( rc == 0 )); then
      :
   elif [[ "$err" == *"No value found at"* ]]; then
      _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
         sh -c 'P=$(LC_ALL=C tr -dc "A-Za-z0-9" < /dev/urandom | head -c 32); G=$(LC_ALL=C tr -dc "A-Za-z0-9" < /dev/urandom | head -c 32); printf "{\"password\":\"%s\",\"grafana_password\":\"%s\"}" "$P" "$G" | vault kv put -cas=0 -mount=secret stock-demo/postgres -' || return $?
      return 0
   else
      _err "[argocd] Could not determine whether secret/stock-demo/postgres exists: ${err}"
      return "${rc:-1}"
   fi

   rc=0
   err=$(_vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
      sh -c 'vault kv get -mount=secret -field=grafana_password stock-demo/postgres 2>&1 >/dev/null') || rc=$?
   if (( rc == 0 )); then
      _info "[argocd] stock-demo Vault credentials already present, not rotating"
      return 0
   elif [[ "$err" == *"not present in secret"* ]]; then
      _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
         sh -c 'G=$(LC_ALL=C tr -dc "A-Za-z0-9" < /dev/urandom | head -c 32); printf "{\"grafana_password\":\"%s\"}" "$G" | vault kv patch -mount=secret stock-demo/postgres -' || return $?
      return 0
   fi

   _err "[argocd] Could not read grafana_password from secret/stock-demo/postgres: ${err}"
   return "${rc:-1}"
}

function deploy_tw_stock_demo_prereqs() {
   if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
      cat <<'EOF'
Usage: deploy_tw_stock_demo_prereqs --confirm

Configure the ESO Vault reader policy, seed the tw-stock-demo Postgres passwords,
and apply the platform AppProject destination.
EOF
      return 0
   fi

   if _dry_run_active; then
      _info "[argocd] DRY_RUN: configure ESO reader role for stock-demo"
      _info "[argocd] DRY_RUN: seed missing stock-demo Vault credentials"
      _info "[argocd] DRY_RUN: deploy platform AppProject"
      return 0
   fi

   # Re-read the environment-aware defaults for this explicit recovery command.
   # shellcheck disable=SC1090
   source "$SCRIPT_DIR/etc/ldap/vars.sh"
   if [[ ",${LDAP_VAULT_POLICY_PREFIX}," != *,stock-demo,* ]]; then
      _err "[argocd] LDAP_VAULT_POLICY_PREFIX must contain stock-demo"
      return 1
   fi

   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   _vault_configure_secret_reader_role "$ns" "$release" "$LDAP_ESO_SERVICE_ACCOUNT" "$LDAP_NAMESPACE" "$LDAP_VAULT_KV_MOUNT" "$LDAP_VAULT_POLICY_PREFIX" "$LDAP_ESO_ROLE" || return 1
   _argocd_seed_stock_demo_postgres || return 1
   _argocd_deploy_appproject || return 1
}

function _argocd_setup_vault_policies() {
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"
   local eso_sa="${ARGOCD_ESO_SERVICE_ACCOUNT}"
   local eso_ns="${ARGOCD_NAMESPACE}"
   local policy_name="${ARGOCD_ESO_ROLE}"

   # Check if policy already exists
   if _vault_policy_exists "$ns" "$release" "$policy_name"; then
      _info "[argocd] Vault policy '$policy_name' already exists, skipping setup"
      return 0
   fi

   _info "[argocd] Creating Vault policy and Kubernetes role for ESO"
   _vault_login "$ns" "$release"

   # Create policy for ArgoCD ESO access
   cat <<'HCL' | _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
     vault policy write "${ARGOCD_ESO_ROLE}" -
     # ArgoCD ESO policy - read LDAP admin credentials and ArgoCD admin password
     path "secret/data/ldap/*"      { capabilities = ["read"] }
     path "secret/metadata/ldap"    { capabilities = ["list"] }
     path "secret/metadata/ldap/*"  { capabilities = ["read","list"] }
     path "secret/data/argocd/*"    { capabilities = ["read"] }
     path "secret/metadata/argocd"  { capabilities = ["list"] }
     path "secret/metadata/argocd/*" { capabilities = ["read","list"] }
HCL

   # Map ArgoCD ESO service account to the policy
   _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
     vault write "auth/kubernetes/role/${policy_name}" \
       "bound_service_account_names=${eso_sa}" \
       "bound_service_account_namespaces=${eso_ns}" \
       "policies=${policy_name}" \
       ttl=1h

   _info "[argocd] Vault policy and Kubernetes role created successfully"
}

function configure_vault_argocd_repos() {
   if [[ "$1" == "-h" || "$1" == "--help" ]]; then
      cat <<EOF
Usage: configure_vault_argocd_repos [--seed-vault] [--dry-run]

Create Vault-managed deploy key plumbing for the shopping-cart ArgoCD repos.

Options:
   --seed-vault   Seed placeholder deploy keys (REPLACE_ME) in Vault KV
   --dry-run      Show rendered manifests and Vault actions without applying
   -h, --help     Show this help message

EOF
      return 0
   fi

   local seed_vault=0
   local dry_run=0
   while [[ $# -gt 0 ]]; do
      case "$1" in
         --seed-vault)
            seed_vault=1
            shift
            ;;
         --dry-run)
            dry_run=1
            shift
            ;;
         -h|--help)
            cat <<'EOF'
Usage: configure_vault_argocd_repos [--seed-vault] [--dry-run]
EOF
            return 0
            ;;
         *)
            _err "[argocd] Unknown option: $1"
            return 1
            ;;
      esac
   done

   local ns="$ARGOCD_NAMESPACE"
   local vault_ns="${VAULT_NS_DEFAULT:-vault}"
   local vault_release="${VAULT_RELEASE_DEFAULT:-vault}"
   local vault_pod="${vault_release}-0"
   _argocd_validate_deploy_key_prereqs "$dry_run" "$ns" "$vault_ns" "$vault_pod" || return 1

   _info "[argocd] Configuring Vault-managed deploy keys for shopping-cart repos"
   if (( dry_run )); then
      _info "[argocd] Dry-run mode enabled — no changes will be applied"
   fi

   _argocd_setup_deploy_key_resources "$dry_run" "$ns" || return 1

   local -a repo_names=(basket frontend order payment product-catalog)

   if (( seed_vault )); then
      if (( dry_run )); then
         _info "[argocd] (dry-run) Would seed placeholder deploy keys in Vault"
      else
         _warn "[argocd] --seed-vault writes REPLACE_ME placeholders. Suspend ArgoCD auto-sync before proceeding."
         if ! _argocd_seed_deploy_key_placeholders "${repo_names[@]}"; then
            return 1
         fi
      fi
   fi

   _argocd_apply_repo_deploy_keys "$dry_run" "$ns" "${repo_names[@]}" || return 1

   _info "[argocd] Vault-managed deploy keys configured"
   _info "[argocd] Rotation: vault kv put secret/argocd/deploy-keys/<repo> private_key=@<new-key-file>"
   _info "[argocd] Update shopping-cart Application CRs to SSH URLs:"
   for repo in "${repo_names[@]}"; do
      local repo_url="git@github.com:${ARGOCD_GITHUB_ORG}/shopping-cart-${repo}.git"
      _info "  - ${repo_url}"
   done

   _info "[argocd] Verify: kubectl -n $ns get externalsecret -l argocd-deploy-key=true"
   return 0
}

function _argocd_apply_deploy_key_externalsecrets() {
   local repo_name="$1"
   local repo_url="$2"
   local dry_run="${3:-0}"
   local template="$ARGOCD_CONFIG_DIR/externalsecret-deploy-key.yaml.tmpl"

   if [[ ! -f "$template" ]]; then
      _err "[argocd] ExternalSecret template missing: $template"
      return 1
   fi

   local rendered
   rendered=$(mktemp)
   # shellcheck disable=SC2064
   trap 'trap - RETURN; rm -f "'"${rendered}"'" 2>/dev/null || true' RETURN
   ARGOCD_REPO_NAME="$repo_name" \
   ARGOCD_REPO_SSH_URL="$repo_url" \
   envsubst '$ARGOCD_NAMESPACE $ARGOCD_DEPLOY_KEY_SECRETSTORE $ARGOCD_REPO_NAME $ARGOCD_REPO_SSH_URL' \
      < "$template" > "$rendered"

   if (( dry_run )); then
      cat "$rendered"
      rm -f "$rendered"
      return 0
   fi

   local rc=0
   _kubectl apply -f "$rendered" >/dev/null || rc=$?
   rm -f "$rendered"
   return "$rc"
}

function _argocd_setup_deploy_key_policy() {
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"
   local policy="${ARGOCD_DEPLOY_KEY_VAULT_ROLE}"
   local sa="${ARGOCD_DEPLOY_KEY_ESO_SA}"
   local eso_ns="${ARGOCD_NAMESPACE}"

   _vault_login "$ns" "$release"

   if _vault_policy_exists "$ns" "$release" "$policy"; then
      _info "[argocd] Vault policy ${policy} already exists"
   else
      _info "[argocd] Writing Vault policy ${policy}"
      if ! _argocd_deploy_key_policy_hcl | _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
            vault policy write "$policy" - >/dev/null; then
         _err "[argocd] Failed to write policy ${policy}"
         return 1
      fi
   fi

   if ! _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
         vault write "auth/kubernetes/role/${policy}" \
            "bound_service_account_names=${sa}" \
            "bound_service_account_namespaces=${eso_ns}" \
            "policies=${policy}" \
            ttl=1h >/dev/null; then
      _err "[argocd] Failed to bind service account ${sa} to Vault role ${policy}"
      return 1
   fi

   return 0
}

function _argocd_seed_deploy_key_placeholders() {
   local -a repos=("$@")
   local ns="${VAULT_NS_DEFAULT:-vault}"
   local release="${VAULT_RELEASE_DEFAULT:-vault}"
   local pod="${release}-0"

   _vault_login "$ns" "$release"

   for repo in "${repos[@]}"; do
      local path="secret/argocd/deploy-keys/${repo}"
      if _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
            vault kv get "$path" >/dev/null 2>&1; then
         _info "[argocd] Vault path ${path} already exists — skipping placeholder"
         continue
      fi

      _info "[argocd] Seeding placeholder deploy key at ${path}"
      if ! _vault_exec_stream --no-exit --pod "$pod" "$ns" "$release" -- \
            vault kv put "$path" private_key=REPLACE_ME >/dev/null; then
         _err "[argocd] Failed to seed placeholder for ${repo}"
         return 1
      fi
   done

   return 0
}

function _argocd_deploy_key_policy_hcl() {
   cat <<'HCL'
path "secret/data/argocd/deploy-keys/*" {
  capabilities = ["read"]
}
path "secret/metadata/argocd/deploy-keys/*" {
  capabilities = ["read", "list"]
}
HCL
}

function _argocd_validate_deploy_key_prereqs() {
   local dry_run="$1" ns="$2" vault_ns="$3" vault_pod="$4"

   if (( dry_run )); then
      return 0
   fi

   local errors=0

   if ! _kubectl --no-exit get ns "$ns" >/dev/null 2>&1; then
      _err "[argocd] Namespace '$ns' not found. Deploy ArgoCD first."
      errors=1
   fi

   if ! _kubectl --no-exit -n "$ns" get deployment argocd-server >/dev/null 2>&1; then
      _err "[argocd] Deployment argocd-server not found in namespace '$ns'."
      errors=1
   fi

   local -a required_crds=(externalsecrets.external-secrets.io secretstores.external-secrets.io)
   local crd_missing=0
   for crd in "${required_crds[@]}"; do
      if ! _kubectl --no-exit get crd "$crd" >/dev/null 2>&1; then
         _err "[argocd] Missing CRD $crd. Install External Secrets Operator."
         crd_missing=1
      fi
   done

   if (( crd_missing )); then
      errors=1
   fi

   if ! _kubectl --no-exit -n "$vault_ns" get pod "$vault_pod" >/dev/null 2>&1; then
      _err "[argocd] Vault pod ${vault_pod} not found in namespace ${vault_ns}."
      errors=1
   fi

   if (( errors )); then
      _err "[argocd] Aborting configure_vault_argocd_repos due to missing prerequisites"
      return 1
   fi

   return 0
}

function _argocd_setup_deploy_key_resources() {
   local dry_run="$1" ns="$2"

   local sa_manifest
   sa_manifest=$(cat <<EOF
apiVersion: v1
kind: ServiceAccount
metadata:
  name: ${ARGOCD_DEPLOY_KEY_ESO_SA}
  namespace: ${ns}
EOF
)

   if (( dry_run )); then
      _info "[argocd] (dry-run) ServiceAccount manifest:"
      printf '%s\n' "$sa_manifest"
   else
      printf '%s\n' "$sa_manifest" | _kubectl apply -f - >/dev/null
   fi

   if (( dry_run )); then
      _info "[argocd] (dry-run) Would ensure Vault policy ${ARGOCD_DEPLOY_KEY_VAULT_ROLE} bound to SA ${ARGOCD_DEPLOY_KEY_ESO_SA}"
   else
      if ! _argocd_setup_deploy_key_policy; then
         _err "[argocd] Failed to configure Vault policy ${ARGOCD_DEPLOY_KEY_VAULT_ROLE}"
         return 1
      fi
   fi

   local secretstore_tmpl="$ARGOCD_CONFIG_DIR/secretstore-deploy-key.yaml.tmpl"
   if [[ ! -f "$secretstore_tmpl" ]]; then
      _err "[argocd] SecretStore template not found: $secretstore_tmpl"
      return 1
   fi

   local secretstore_render
   secretstore_render=$(mktemp)
   # shellcheck disable=SC2064
   trap 'trap - RETURN; rm -f "'"${secretstore_render}"'" 2>/dev/null || true' RETURN
   ARGOCD_NAMESPACE="$ns" \
   envsubst '$ARGOCD_NAMESPACE $ARGOCD_DEPLOY_KEY_SECRETSTORE $VAULT_ENDPOINT $ARGOCD_VAULT_KV_MOUNT $ARGOCD_DEPLOY_KEY_VAULT_ROLE $ARGOCD_DEPLOY_KEY_ESO_SA' \
      < "$secretstore_tmpl" > "$secretstore_render"

   if (( dry_run )); then
      _info "[argocd] (dry-run) SecretStore manifest:"
      cat "$secretstore_render"
   else
      _kubectl apply -f "$secretstore_render" >/dev/null
   fi

   rm -f "$secretstore_render"
   return 0
}

function _argocd_apply_repo_deploy_keys() {
   local dry_run="$1" ns="$2"
   shift 2
   local -a repos=("$@")
   local -a applied_externalsecrets=()

   for repo in "${repos[@]}"; do
      local url="git@github.com:${ARGOCD_GITHUB_ORG}/shopping-cart-${repo}.git"
      _info "[argocd] Configuring deploy key sync for ${repo} (${url})"
      if (( dry_run )); then
         _argocd_apply_deploy_key_externalsecrets "$repo" "$url" 1 || return 1
      else
         if ! _argocd_apply_deploy_key_externalsecrets "$repo" "$url" 0; then
            return 1
         fi
         applied_externalsecrets+=("argocd-deploy-key-${repo}")
      fi
   done

   if (( dry_run )); then
      return 0
   fi

   local wait_failed=0
   for externalsecret in "${applied_externalsecrets[@]}"; do
      if ! _kubectl -n "$ns" wait --for=condition=Ready --timeout=60s "externalsecret/${externalsecret}" >/dev/null 2>&1; then
         _err "[argocd] ExternalSecret ${externalsecret} failed to reach Ready"
         wait_failed=1
      fi
   done

   if (( wait_failed )); then
      _err "[argocd] Deploy key configuration incomplete; resolve ESO errors and rerun"
      return 1
   fi

   return 0
}

# shellcheck disable=SC2120
function deploy_argocd_bootstrap() {
   if [[ "${CLUSTER_ROLE:-infra}" == "app" ]]; then
      _info "[argocd] CLUSTER_ROLE=app — skipping deploy_argocd_bootstrap"
      return 0
   fi
   if [[ "$1" == "-h" || "$1" == "--help" ]]; then
      cat <<EOF
Usage: deploy_argocd_bootstrap [options]

Deploy ArgoCD AppProjects and ApplicationSets for GitOps foundation.

This function deploys:
  - AppProject definitions for platform services
  - Sample ApplicationSet manifests demonstrating different generators:
    * List generator (multi-namespace deployment)
    * Cluster generator (multi-cluster deployment)
    * Git generator (automatic discovery from repository)

Options:
   --skip-applicationsets   Skip ApplicationSet deployment (AppProject only)
   --skip-appproject        Skip AppProject deployment (ApplicationSets only)
   -h, --help               Show this help message

Environment Variables:
   ARGOCD_NAMESPACE         Namespace for Argo CD (default: argocd)
   ARGOCD_CONFIG_DIR        Path to ArgoCD configuration directory

Examples:
   # Deploy everything (AppProjects + ApplicationSets)
   ./scripts/k3d-manager deploy_argocd_bootstrap

   # Deploy only AppProject
   ./scripts/k3d-manager deploy_argocd_bootstrap --skip-applicationsets

   # Deploy only ApplicationSets
   ./scripts/k3d-manager deploy_argocd_bootstrap --skip-appproject

EOF
      return 0
   fi

   local skip_applicationsets=0
   local skip_appproject=0

   while [[ $# -gt 0 ]]; do
      case "$1" in
         --skip-applicationsets)
            skip_applicationsets=1
            shift
            ;;
         --skip-appproject)
            skip_appproject=1
            shift
            ;;
         *)
            _err "[argocd] Unknown option: $1"
            return 1
            ;;
      esac
   done

   _info "[argocd] Starting ArgoCD bootstrap deployment"

   # Verify ArgoCD is running
   if ! _kubectl get ns "$ARGOCD_NAMESPACE" >/dev/null 2>&1; then
      _err "[argocd] ArgoCD namespace not found. Deploy ArgoCD first with: deploy_argocd"
      return 1
   fi

   if ! _kubectl -n "$ARGOCD_NAMESPACE" get deployment argocd-server >/dev/null 2>&1; then
      _err "[argocd] ArgoCD server deployment not found. Deploy ArgoCD first with: deploy_argocd"
      return 1
   fi

   _argocd_deploy_image_updater

   # Deploy the platform-ops CVE/observability tier (namespace, CronJobs, dashboards).
   # Deployed here so it survives a hub rebuild instead of needing a manual one-shot.
   deploy_argocd_platform_ops || _warn "[argocd] platform-ops deploy reported a problem — CVE scan/dashboards may be incomplete"

   # Seed the vectordb Postgres credential before the ApplicationSets create its
   # ExternalSecret, so a rebuilt hub does not need a manual Vault write.
   _argocd_seed_vectordb_postgres || _warn "[argocd] vectordb credential seeding reported a problem — the vectordb ExternalSecret may stay SecretSyncedError"

   # Deploy AppProject
   if (( ! skip_appproject )); then
      _argocd_deploy_appproject
   fi

   # Deploy ApplicationSets
   if (( ! skip_applicationsets )); then
      _argocd_deploy_applicationsets
   fi

   _info "[argocd] Bootstrap deployment complete!"
   _info "[argocd] View AppProjects: kubectl -n $ARGOCD_NAMESPACE get appproject"
   _info "[argocd] View ApplicationSets: kubectl -n $ARGOCD_NAMESPACE get applicationset"
   _info "[argocd] View Applications: kubectl -n $ARGOCD_NAMESPACE get application"

   return 0
}

function _argocd_deploy_appproject() {
   local -a appprojects=(platform shopping-cart)
   local -a rendered_files=()
   local proj appproject_tmpl rendered

   for proj in "${appprojects[@]}"; do
      _info "[argocd] Deploying ${proj} AppProject"

      appproject_tmpl="$ARGOCD_CONFIG_DIR/projects/${proj}.yaml.tmpl"
      if [[ ! -f "$appproject_tmpl" ]]; then
         _err "[argocd] AppProject file not found: $appproject_tmpl"
         return 1
      fi

      rendered=$(mktemp -t argocd-appproject.XXXXXX.yaml)
      rendered_files+=("$rendered")
      trap '$(_cleanup_trap_command "${rendered_files[@]}")' EXIT RETURN
      envsubst '$ARGOCD_NAMESPACE' < "$appproject_tmpl" > "$rendered"
      _kubectl apply --server-side -f "$rendered" >/dev/null

      _info "[argocd] AppProject deployed: ${proj}"
   done

   return 0
}

function _argocd_ensure_ghcr_pull_secret() {
   local user="${GITHUB_USERNAME:-wilddog64}"
   local pat="" http netrc
   local restore_xtrace=0
   case "$-" in *x*) restore_xtrace=1; set +x ;; esac

   _ghcr_pat_valid() {
      [[ -z "$1" ]] && return 1
      netrc=$(mktemp) && chmod 0600 "$netrc"
      # shellcheck disable=SC2064
      trap 'trap - RETURN; rm -f "'"${netrc}"'" 2>/dev/null || true' RETURN
      printf 'machine api.github.com login %s password %s\n' "$user" "$1" > "$netrc"
      http=$(curl -s -o /dev/null -w "%{http_code}" --netrc-file "$netrc" "https://api.github.com/user" 2>/dev/null || true)
      rm -f "$netrc"
      [[ "$http" == "200" ]]
   }

   if _ghcr_pat_valid "${GHCR_PAT:-}"; then
      pat="${GHCR_PAT}"
      _info "[argocd] using validated GHCR_PAT from env for ghcr-pull-secret"
   elif [[ -n "${_vault_local_port:-}" ]]; then
      local vault_token vault_pat
      vault_token=$(_kubectl -n secrets get secret vault-root -o jsonpath='{.data.root_token}' 2>/dev/null | base64 -d 2>/dev/null || true)
      if [[ -n "$vault_token" ]]; then
         vault_pat=$(_curl_with_secret_header X-Vault-Token "$vault_token" -s --max-time 0 "http://localhost:${_vault_local_port}/v1/secret/data/github/pat" 2>/dev/null | jq -r '.data.data.token // empty' 2>/dev/null || true)
         if _ghcr_pat_valid "$vault_pat"; then
            pat="$vault_pat"
            _info "[argocd] using PAT from Vault for ghcr-pull-secret"
         fi
      fi
   fi

   if [[ -z "$pat" ]] && command -v gh >/dev/null 2>&1; then
      local gh_token
      gh_token=$(gh auth token 2>/dev/null || true)
      if [[ -n "$gh_token" ]] && GH_TOKEN="$gh_token" gh api user >/dev/null 2>&1; then
         pat="$gh_token"
         _info "[argocd] using gh CLI token for ghcr-pull-secret"
      fi
   fi

   if [[ -z "$pat" ]]; then
      _warn "[argocd] No valid GHCR PAT (env/Vault/gh) — skipping ghcr-pull-secret; Image Updater auth will fail until it exists. Set GHCR_PAT or run: gh auth login"
      (( restore_xtrace == 0 )) || set -x
      return 0
   fi

   local ghcr_auth ghcr_dockerconfig ghcr_dockerconfig_b64
   ghcr_auth="$(printf '%s:%s' "$user" "$pat" | base64 | tr -d '\n')"
   ghcr_dockerconfig="{\"auths\":{\"ghcr.io\":{\"auth\":\"${ghcr_auth}\"}}}"
   ghcr_dockerconfig_b64="$(printf '%s' "$ghcr_dockerconfig" | base64 | tr -d '\n')"
   if printf 'apiVersion: v1\nkind: Secret\nmetadata:\n  name: ghcr-pull-secret\n  namespace: %s\ntype: kubernetes.io/dockerconfigjson\ndata:\n  .dockerconfigjson: %s\n' \
      "$ARGOCD_NAMESPACE" "$ghcr_dockerconfig_b64" \
      | _run_command -- kubectl apply -n "$ARGOCD_NAMESPACE" -f - >/dev/null 2>&1; then
      _info "[argocd] ghcr-pull-secret ensured in namespace $ARGOCD_NAMESPACE"
   else
      _warn "[argocd] failed to apply ghcr-pull-secret in $ARGOCD_NAMESPACE"
   fi
   (( restore_xtrace == 0 )) || set -x
}

function _argocd_deploy_image_updater() {
   if [[ "${ARGOCD_SKIP_IMAGE_UPDATER:-0}" == "1" ]]; then
      _info "[argocd] Skipping ArgoCD Image Updater install (ARGOCD_SKIP_IMAGE_UPDATER=1)"
      return 0
   fi

   local updater_dir="$ARGOCD_CONFIG_DIR/image-updater"
   if [[ ! -d "$updater_dir" ]]; then
      _warn "[argocd] Image Updater config dir not found: $updater_dir"
      return 0
   fi

   _argocd_ensure_ghcr_pull_secret

   _info "[argocd] Installing ArgoCD Image Updater (v0.15.0)"
   if ! _kubectl apply -k "$updater_dir" >/dev/null 2>&1; then
      _warn "[argocd] Image Updater install failed (apply -k); continuing"
      return 0
   fi

   _kubectl -n "$ARGOCD_NAMESPACE" rollout restart deploy/argocd-image-updater >/dev/null 2>&1 || true
   if ! _kubectl --no-exit -n "$ARGOCD_NAMESPACE" rollout status deploy/argocd-image-updater --timeout=120s; then
      _warn "[argocd] Image Updater not Ready within timeout; check: kubectl -n $ARGOCD_NAMESPACE get deploy argocd-image-updater"
   fi
   _info "[argocd] ArgoCD Image Updater install complete"
}

function _argocd_validate_appset_rollout_stages() {
   local appsets_dir="$1" file stage
   while IFS= read -r -d '' file; do
      stage="$(sed -n 's/^    k3dm\.k3d\.io\/rollout-stage: *//p' "$file" | head -1)"
      case "$stage" in
         hub|app-cluster) ;;
         *)
            _err "[argocd] ${file##*/}: missing or unknown k3dm.k3d.io/rollout-stage '${stage}'"
            return 1
            ;;
      esac
   done < <(find "$appsets_dir" -maxdepth 1 -type f -name '*.yaml' -print0 2>/dev/null)
}

function _argocd_confirm_applicationset_stage() {
   local stage="$1" confirm_timeout="${K3DM_APPSET_CONFIRM_TIMEOUT:-90}"
   local confirm_interval="${K3DM_APPSET_CONFIRM_INTERVAL:-5}" elapsed confirm_out
   local owners
   [[ "$confirm_timeout" =~ ^[0-9]+$ ]] || confirm_timeout=90
   [[ "$confirm_interval" =~ ^[1-9][0-9]*$ ]] || confirm_interval=5
   owners="$(_argocd_appset_stage_names "$stage")"
   [[ -n "$owners" ]] || { _err "[argocd] no ApplicationSet manifests carry rollout stage ${stage}"; return 1; }
   _info "[argocd] Confirming ${stage} ApplicationSet values-branch pin (${K3D_MANAGER_BRANCH})"
   elapsed="$confirm_interval"

   if (( confirm_timeout > 0 )) && confirm_out="$(argocd_check_values_branch "${K3D_MANAGER_BRANCH}" k3d-k3d-cluster "$owners" 2>&1)"; then
      printf '%s\n' "$confirm_out"
      return 0
   fi
   while (( elapsed < confirm_timeout )); do
      _info "[argocd] waiting for ApplicationSet controller to regenerate ${stage} Applications (${elapsed}s/${confirm_timeout}s)"
      sleep "$confirm_interval"
      if confirm_out="$(argocd_check_values_branch "${K3D_MANAGER_BRANCH}" k3d-k3d-cluster "$owners" 2>&1)"; then
         printf '%s\n' "$confirm_out"
         return 0
      fi
      elapsed=$((elapsed + confirm_interval))
   done
   argocd_check_values_branch "${K3D_MANAGER_BRANCH}" k3d-k3d-cluster "$owners"
}

function _argocd_appset_in_stage() {
   local file="$1" stage="$2"
   [[ "$stage" == all ]] && return 0
   grep -q "^    k3dm\.k3d\.io/rollout-stage: ${stage}$" "$file"
}

function _argocd_appset_stage_names() {
   local stage="$1" file file_stage name
   local -a names=()
   for file in "$ARGOCD_CONFIG_DIR"/applicationsets/*.yaml; do
      [[ -f "$file" ]] || continue
      file_stage="$(sed -n 's/^    k3dm\.k3d\.io\/rollout-stage: *//p' "$file" | head -1)"
      if [[ "$file_stage" == "$stage" ]]; then
         name="$(sed -n 's/^  name: //p' "$file" | head -1)"
         [[ -n "$name" ]] && names+=("$name")
      fi
   done
   local IFS=,
   printf '%s' "${names[*]}"
}

function _argocd_apply_and_confirm_appset_stage() {
   local stage="$1" verify="$2" prepared="${3:-}"
   _argocd_deploy_applicationsets "$stage" "$prepared" || return 1
   if (( verify )) && declare -f argocd_check_values_branch >/dev/null 2>&1; then
      if _dry_run_active; then
         _info "[argocd] DRY_RUN: skipping the values-branch confirmation for ${stage}"
      else
         _argocd_confirm_applicationset_stage "$stage" || return 1
      fi
   fi
}

function _argocd_prepare_applicationsets() {
   K3D_MANAGER_BRANCH="${K3D_MANAGER_BRANCH:-deploy/hub}"
   export K3D_MANAGER_BRANCH

   local appsets_dir="$ARGOCD_CONFIG_DIR/applicationsets"
   if [[ ! -d "$appsets_dir" ]]; then
      _err "[argocd] ApplicationSets directory not found: $appsets_dir"
      return 1
   fi
   _argocd_validate_appset_rollout_stages "$appsets_dir" || return 1

   local _active_app_cluster=""
   if declare -f _acg_provider_context >/dev/null 2>&1 && declare -f _acg_resolve_provider >/dev/null 2>&1; then
      _active_app_cluster="$(_acg_provider_context "$(_acg_resolve_provider)" 2>/dev/null)"
   fi
   APP_CLUSTER_NAME="${APP_CLUSTER_NAME:-${_active_app_cluster:-ubuntu-k3s}}"
   export APP_CLUSTER_NAME
   _active_app_cluster="${_active_app_cluster:-${APP_CLUSTER_NAME}}"
   _argocd_set_active_app_cluster "${_active_app_cluster}"
   _info "[argocd] Preparing ApplicationSets (values ref ${K3D_MANAGER_BRANCH}, app-cluster ${APP_CLUSTER_NAME})"
}

function deploy_argocd_applicationsets() {
   if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
      cat <<'EOF'
Usage: deploy_argocd_applicationsets [--no-verify]

Reapply every ApplicationSet under scripts/etc/argocd/applicationsets/ so each
`$values` source is pinned to the hub deployment ref (`deploy/hub` by default).
ApplicationSets freeze their values ref at apply time, so a promoted ref is
visible in-cluster after the sets are reapplied. Surgical — unlike
deploy_argocd_bootstrap it does NOT redeploy the image updater or platform-ops.

After reapplying it confirms each rollout stage with argocd_check_values_branch
unless --no-verify is given. Set K3DM_APPSETS_STAGE=hub to apply only the hub
stage; the default all applies and confirms both stages in order.

As a deploy_* entrypoint this mutates the cluster, so the dispatcher deploy-guard
requires --confirm (or --dry-run/-n) when no other option is passed.

Options:
   --confirm     Required to apply (consumed by the dispatcher deploy-guard)
   --no-verify   Skip the post-apply argocd_check_values_branch confirmation
   -h, --help    Show this help message

Environment Variables:
   K3D_MANAGER_BRANCH   Values ref to pin (default: deploy/hub)
   APP_CLUSTER_NAME     App-cluster name for sets not yet live (default: resolved/ubuntu-k3s)
   ARGOCD_NAMESPACE     Namespace for Argo CD (default: cicd)
   ARGOCD_APPSET_IGNORE_LIVE
                        1 = do not preserve each live set's destination cluster and
                        istio-cni dirs (default: preserve; a reapply never retargets)
   K3DM_APPSETS_STAGE   hub or all (default: all)

Examples:
   # Reapply + verify, pinning to deploy/hub
   ./scripts/k3d-manager deploy_argocd_applicationsets --confirm

   # Pin a different ref only for a deliberate non-production use
   K3D_MANAGER_BRANCH=deploy/staging ./scripts/k3d-manager deploy_argocd_applicationsets --confirm
EOF
      return 0
   fi

   local verify=1
   case "${1:-}" in
      "") ;;
      --no-verify) verify=0 ;;
      *) _err "[argocd] Unknown option: $1"; return 1 ;;
   esac

   local rollout_stage="${K3DM_APPSETS_STAGE:-all}"
   if [[ "$rollout_stage" != hub && "$rollout_stage" != all ]]; then
      _err "[argocd] K3DM_APPSETS_STAGE must be hub or all (got: $rollout_stage)"
      return 1
   fi
   _argocd_prepare_applicationsets || return 1
   case "$rollout_stage" in
      hub)
         _argocd_apply_and_confirm_appset_stage hub "$verify" prepared
         ;;
      all)
         _argocd_apply_and_confirm_appset_stage hub "$verify" prepared || {
            _err "[argocd] hub stage failed — app-cluster ApplicationSets NOT applied"
            return 1
         }
         _argocd_apply_and_confirm_appset_stage app-cluster "$verify" prepared
         ;;
   esac
}

function _argocd_warn_generic_cni_dirs() {
   local name="$1" conf="$2" provider="$3"
   if [[ "${conf}" != "/etc/cni/net.d" ]]; then
      return 0
   fi
   if [[ -n "${provider}" && "${provider}" != unknown ]]; then
      return 0
   fi
   _warn "[argocd] ${name}: provider is '${provider:-<empty>}' — writing GENERIC CNI dirs, which are wrong for any k3s or k3d substrate"
   _warn "[argocd] ${name}: re-register the target so its k3d-manager/provider label is set"
}

function _argocd_appset_cni_overrides() {
   local name="$1" live="$2" target="$3" value conf bin provider dirs
   if ! declare -f _istio_ambient_cni_dirs >/dev/null 2>&1 && [[ -r "${PLUGINS_DIR}/istio_ambient.sh" ]]; then
      # shellcheck disable=SC1090,SC1091
      source "${PLUGINS_DIR}/istio_ambient.sh"
   fi
   if declare -f _istio_ambient_target_provider >/dev/null 2>&1; then
      provider="${AMBIENT_CNI_PROVIDER:-$(_istio_ambient_target_provider "${ARGOCD_CONTEXT:-k3d-k3d-cluster}" "${ARGOCD_NAMESPACE:-cicd}" "${target}")}"
      if [[ -n "${provider}" ]]; then
         dirs="$(_istio_ambient_cni_dirs "${provider}")"
         conf="${dirs%% *}"
         bin="${dirs##* }"
      fi
   fi
   if [[ -z "${conf:-}" || -z "${bin:-}" ]] && [[ -n "${live}" ]]; then
      value="$(printf '%s' "${live}" | jq -r '[.spec.generators[]?.list.elements[]? | select(.name == "istio-cni") | .values][0] // ""')"
      conf="$(printf '%s\n' "${value}" | sed -n 's/^[[:space:]]*cniConfDir:[[:space:]]*//p' | head -1)"
      bin="$(printf '%s\n' "${value}" | sed -n 's/^[[:space:]]*cniBinDir:[[:space:]]*//p' | head -1)"
   fi
   if [[ -n "${conf:-}" && "${conf}" == "/etc/cni/net.d" ]] \
      && declare -f _istio_ambient_cni_provider_is_specific >/dev/null 2>&1 \
      && _istio_ambient_cni_provider_is_specific "${provider:-}"; then
      _warn "[argocd] ${name}: refusing generic CNI dirs for provider ${provider}"
      conf=""
      bin=""
   fi
   _argocd_warn_generic_cni_dirs "${name}" "${conf:-}" "${provider:-}"
   if [[ -n "${conf:-}" && -n "${bin:-}" ]]; then
      printf 'AMBIENT_CNI_CONF_DIR=%s\nAMBIENT_CNI_BIN_DIR=%s\n' "${conf}" "${bin}"
   fi
   return 0
}

function _argocd_appset_live_overrides() {
   local file="$1" name live value target
   name="$(sed -n 's/^  name: //p' "$file" | head -1)"
   [[ -z "${name}" ]] && return 0
   live="$(_kubectl --no-exit get applicationset "${name}" -n "${ARGOCD_NAMESPACE:-cicd}" -o json 2>/dev/null || true)"
   [[ -z "${live}" ]] || printf '%s' "${live}" | jq -e '.kind == "ApplicationSet"' >/dev/null 2>&1 || live=""

   target="${APP_CLUSTER_NAME:-ubuntu-k3s}"
   if grep -q '\${APP_CLUSTER_NAME}' "$file" && [[ -n "${live}" ]]; then
      value="$(printf '%s' "${live}" | jq -r '.spec.template.spec.destination.name // ""')"
      if [[ -n "${value}" && "${value}" != *'{{'* && "${value}" != *'$'* ]]; then
         printf 'APP_CLUSTER_NAME=%s\n' "${value}"
         target="${value}"
      fi
   fi

   if grep -q '\${AMBIENT_CNI_CONF_DIR}' "$file"; then
      _argocd_appset_cni_overrides "${name}" "${live}" "${target}"
   fi
   return 0
}

function _argocd_ambient_appset_wanted() {
   local _live_probe
   [[ "${1:-}" == istio-ambient.yaml ]] || return 0
   [[ "${ISTIO_AMBIENT_APPSET_ENABLE:-0}" == 1 ]] && return 0
   if [[ "${ARGOCD_APPSET_IGNORE_LIVE:-0}" == 1 ]]; then
      _info "[argocd] skipping istio-ambient.yaml: live reads disabled and ISTIO_AMBIENT_APPSET_ENABLE unset"
      return 1
   fi
   if _live_probe="$(_kubectl --no-exit get applicationset istio-ambient -n "${ARGOCD_NAMESPACE:-cicd}" -o name 2>&1)"; then
      return 0
   fi
   if [[ "${_live_probe}" == *NotFound* ]]; then
      _info "[argocd] skipping istio-ambient.yaml: no live ApplicationSet and ISTIO_AMBIENT_APPSET_ENABLE unset (Hostinger Istio adoption needs its own spec)"
      return 1
   fi
   _warn "[argocd] skipping istio-ambient.yaml: could not inspect live ApplicationSet: ${_live_probe}"
   return 1
}

function _argocd_retire_legacy_observability_acg_apps() {
   local ns="${ARGOCD_NAMESPACE:-cicd}" app json owned=0
   local -a legacy_apps=(acg-kube-prometheus-stack loki acg-trivy-operator)

   if [[ -n "${1:-}" && "${1}" != "observability-acg.yaml" ]]; then
      return 0
   fi

   for app in "${legacy_apps[@]}"; do
      json="$(_kubectl --no-exit get application "${app}" -n "${ns}" -o json 2>&1)" || {
         [[ "${json}" == *NotFound* ]] && continue
         _err "[argocd] Failed to inspect legacy observability Application ${app}: ${json}"
         return 1
      }
      if printf '%s' "${json}" | jq -e '.metadata.ownerReferences[]? | select(.kind == "ApplicationSet" and .name == "observability-acg")' >/dev/null 2>&1; then
         owned=1
      fi
   done
   (( owned == 1 )) || return 0

   json="$(_kubectl --no-exit get applicationset observability-acg -n "${ns}" -o name 2>&1)" || {
      if [[ "${json}" != *NotFound* ]]; then
         _err "[argocd] Failed to inspect ApplicationSet observability-acg: ${json}"
         return 1
      fi
      json=""
   }
   if [[ -n "${json}" ]]; then
      _kubectl patch applicationset observability-acg -n "${ns}" --type=merge \
         -p '{"spec":{"syncPolicy":{"preserveResourcesOnDeletion":true}}}' >/dev/null || {
         _err "[argocd] Failed to preserve resources before retiring legacy observability-acg Applications"
         return 1
      }
   fi

   for app in "${legacy_apps[@]}"; do
      json="$(_kubectl --no-exit get application "${app}" -n "${ns}" -o json 2>&1)" || {
         [[ "${json}" == *NotFound* ]] && continue
         _err "[argocd] Failed to inspect legacy observability Application ${app}: ${json}"
         return 1
      }
      if printf '%s' "${json}" | jq -e '.metadata.ownerReferences[]? | select(.kind == "ApplicationSet" and .name == "observability-acg")' >/dev/null 2>&1; then
         if ! _kubectl patch "application/${app}" -n "${ns}" --type=merge \
            -p '{"metadata":{"finalizers":null}}' >/dev/null; then
            _err "[argocd] Failed to remove finalizer from legacy Application ${app}; refusing to apply observability-acg"
            return 1
         fi
      fi
   done
}

function _argocd_services_pin_guard() {
   local filename="$1" pin_lookup_rc=0
   [[ "$filename" == services-git.yaml ]] || return 0
   GIT_TERMINAL_PROMPT=0 _run_command --soft -- git ls-remote --exit-code https://github.com/wilddog64/k3d-manager refs/heads/cve-pins/hub >/dev/null || pin_lookup_rc=$?
   (( pin_lookup_rc == 0 )) && return 0
   if (( pin_lookup_rc == 2 )); then
      _warn "[argocd] Refusing to apply services-git.yaml: pin branch cve-pins/hub not found (exit $pin_lookup_rc)"
   else
      _warn "[argocd] Refusing to apply services-git.yaml: pin branch lookup failed (rc $pin_lookup_rc)"
   fi
   return 1
}

function _argocd_deploy_applicationsets() {
   local stage="${1:-all}" prepared="${2:-}"
   if [[ "$prepared" != prepared ]]; then
      _argocd_prepare_applicationsets || return 1
   fi

   local appsets_dir="$ARGOCD_CONFIG_DIR/applicationsets"
   _info "[argocd] Deploying ${stage} ApplicationSets"

   # Find all ApplicationSet YAML files
   local -a appset_files=()
   while IFS= read -r -d '' file; do
      appset_files+=("$file")
   done < <(find "$appsets_dir" -maxdepth 1 -type f -name '*.yaml' -print0 2>/dev/null)

   if (( ${#appset_files[@]} == 0 )); then
      _warn "[argocd] No ApplicationSet files found in: $appsets_dir"
      return 0
   fi

   local selected_count=0
   local skipped_count=0
   for file in "${appset_files[@]}"; do
      _argocd_appset_in_stage "$file" "$stage" || continue
      selected_count=$((selected_count + 1))
   done
   if [[ "$stage" == all ]]; then
      _info "[argocd] Found ${#appset_files[@]} ApplicationSet file(s)"
   else
      _info "[argocd] Found ${#appset_files[@]} ApplicationSet file(s), ${selected_count} in stage ${stage}"
   fi

   # Deploy each ApplicationSet in the requested rollout stage.
   local deployed_count=0 failed_count=0 _line
   for file in "${appset_files[@]}"; do
      local filename
      filename=$(basename "$file")
      _argocd_appset_in_stage "$file" "$stage" || continue

      _argocd_ambient_appset_wanted "$filename" || {
         skipped_count=$((skipped_count + 1))
         continue
      }
      _info "[argocd] Deploying ApplicationSet: $filename"

      _argocd_retire_legacy_observability_acg_apps "${filename}" || return 1

      _argocd_services_pin_guard "$filename" || { failed_count=$((failed_count + 1)); continue; }
      local _vars _v _name _unset=""
      _vars="$(grep -oh '\${[A-Za-z_][A-Za-z0-9_]*}' "$file" 2>/dev/null \
         | tr -d '${}' | sort -u | sed 's/^/$/' | tr '\n' ' ')"
      for _v in ${_vars}; do
         _name="${_v#\$}"
         [[ -z "${!_name:-}" ]] && _unset="${_unset} ${_name}"
      done
      if [[ -n "${_unset}" ]]; then
         _err "[argocd] Refusing to apply ${filename}: unset variable(s):${_unset}"
         failed_count=$((failed_count + 1))
         continue
      fi
      local -a _overrides=()
      local _ov
      if [[ "${ARGOCD_APPSET_IGNORE_LIVE:-0}" != "1" ]]; then
         while IFS= read -r _ov; do
            [[ -n "${_ov}" ]] && _overrides+=("${_ov}")
         done < <(_argocd_appset_live_overrides "$file")
      fi
      if (( ${#_overrides[@]} > 0 )); then
         _info "[argocd] ${filename}: resolved overrides ${_overrides[*]}"
      fi
      local _apply_err _apply_rc=0
      _apply_err="$(env ${_overrides[@]+"${_overrides[@]}"} envsubst "${_vars}" < "$file" \
         | _kubectl apply -f - 2>&1 >/dev/null)" || _apply_rc=$?
      if (( _apply_rc == 0 )); then
         deployed_count=$((deployed_count + 1))
      else
         failed_count=$((failed_count + 1))
         _warn "[argocd] Failed to deploy ApplicationSet: $filename"
         while IFS= read -r _line; do
            [[ -n "${_line}" ]] && _warn "[argocd]   ${_line}"
         done <<< "${_apply_err}"
      fi
   done

   selected_count=$((selected_count - skipped_count))

   _info "[argocd] Successfully deployed $deployed_count/${selected_count} ${stage} ApplicationSet(s)"
   if (( failed_count > 0 )); then
      _err "[argocd] ${failed_count} of ${selected_count} ${stage} ApplicationSet(s) did not apply"
      return 1
   fi
   return 0
}

function _argocd_set_active_app_cluster() {
   local _active="${1:-}"
   if [[ -z "${_active}" ]]; then
      _err "[argocd] _argocd_set_active_app_cluster: active cluster name required"
      return 1
   fi
   local _ns="${ARGOCD_NAMESPACE:-cicd}"
   local _exclusive="${K3DM_EXCLUSIVE_APP_CLUSTER:-false}"
   local _s _cname
   while IFS= read -r _s; do
      [[ -z "${_s}" ]] && continue
      _cname="$(_kubectl get "${_s}" -n "${_ns}" -o jsonpath='{.metadata.labels.argocd\.argoproj\.io/cluster-name}' 2>/dev/null)"
      if [[ "${_cname}" == "${_active}" ]]; then
         _kubectl label "${_s}" -n "${_ns}" k3d-manager/role=app-cluster --overwrite >/dev/null 2>&1 || true
      elif [[ "${_exclusive}" == "true" ]]; then
         _kubectl label "${_s}" -n "${_ns}" k3d-manager/role- >/dev/null 2>&1 || true
      fi
   done < <(_kubectl get secrets -n "${_ns}" -l argocd.argoproj.io/secret-type=cluster -o name 2>/dev/null)
   if [[ "${_exclusive}" == "true" ]]; then
      _info "[argocd] app-cluster role label set on '${_active}' (exclusive: cleared from others)"
   else
      _info "[argocd] app-cluster role label set on '${_active}' (additive: other app-clusters keep their role)"
   fi
}

function _argocd_hub_kubectl_cmd() {
   local _hub_context="${ARGOCD_HUB_CONTEXT:-k3d-k3d-cluster}"
   printf 'kubectl --context %s\n' "${_hub_context}"
}

function register_app_cluster() {
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    cat <<'HELP'
Usage: register_app_cluster

Register the Ubuntu k3s app cluster with ArgoCD by applying a cluster secret.
Bypasses argocd cluster add (gRPC over SSH tunnel is unreliable).

Requires a service account token from the ubuntu-k3s cluster:
  ssh ubuntu kubectl create token argocd-manager -n kube-system --duration=8760h

Config (override via env or scripts/etc/argocd/vars.sh):
  ARGOCD_APP_CLUSTER_SECRET_NAME   Secret name   (default: cluster-ubuntu-k3s)
  ARGOCD_APP_CLUSTER_NAME          Cluster name  (default: ubuntu-k3s)
  ARGOCD_APP_CLUSTER_SERVER        API server    (default: https://host.k3d.internal:16443, the sandbox tunnel)
  ARGOCD_APP_CLUSTER_INSECURE      Skip TLS      (default: true — dev only)
  ARGOCD_APP_CLUSTER_CA_DATA       CA bundle     (optional, base64; when set forces insecure=false)
  ARGOCD_APP_CLUSTER_TOKEN         Bearer token  (required unless SERVER=https://kubernetes.default.svc)
  ARGOCD_APP_CLUSTER_SHOPPING_CART Run the shopping-cart stack on this cluster (default: false)
                                   Only "true" opts the cluster into the data-git and services-git
                                   ApplicationSets. The hub must stay false.
HELP
    return 0
  fi

  local _in_cluster=0
  [[ "${ARGOCD_APP_CLUSTER_SERVER:-}" == "https://kubernetes.default.svc" ]] && _in_cluster=1

  if (( ! _in_cluster )) && [[ -z "${ARGOCD_APP_CLUSTER_TOKEN:-}" ]]; then
    _err "[argocd] ARGOCD_APP_CLUSTER_TOKEN is required — get it with:"
    _err "  ssh ubuntu kubectl create token argocd-manager -n kube-system --duration=8760h"
    return 1
  fi

  _info "[argocd] registering app cluster '${ARGOCD_APP_CLUSTER_NAME}' -> ${ARGOCD_APP_CLUSTER_SERVER}"

  local _platform_labels=""
  if (( ! _in_cluster )); then
    printf -v _platform_labels '    environment: "%s"\n    argocd-chart-version: "%s"\n    argocd-replicas: "2"\n' \
      "${ARGOCD_APP_CLUSTER_ENVIRONMENT:-dev}" "${ARGOCD_CHART_VERSION}"
  fi

  local _tls_client_config
  if [[ -n "${ARGOCD_APP_CLUSTER_CA_DATA:-}" ]]; then
    _tls_client_config="\"caData\": \"${ARGOCD_APP_CLUSTER_CA_DATA}\", \"insecure\": false"
  else
    _tls_client_config="\"insecure\": ${ARGOCD_APP_CLUSTER_INSECURE:-true}"
  fi

  local rendered
  rendered="$(mktemp -t argocd-cluster-secret.XXXXXX.yaml)"
  trap '$(_cleanup_trap_command "$rendered")' RETURN

  local _registered_at="${ARGOCD_APP_CLUSTER_REGISTERED_AT:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  local _release="${ARGOCD_APP_CLUSTER_RELEASE:-${K3D_MANAGER_BRANCH:-unknown}}"
  local _release_label
  _release_label="$(printf '%s' "${_release}" | tr -cs 'A-Za-z0-9_.-' '-' | cut -c1-63)"
  _release_label="${_release_label:-unknown}"
  local _shopping_cart="${ARGOCD_APP_CLUSTER_SHOPPING_CART:-false}"
  if [[ "${_shopping_cart}" != "true" && "${_shopping_cart}" != "false" ]]; then
    _err "[argocd] ARGOCD_APP_CLUSTER_SHOPPING_CART must be 'true' or 'false'"
    return 1
  fi
  local _role_label=""
  local _existing_role
  _existing_role="$(_kubectl --no-exit --quiet get secret "${ARGOCD_APP_CLUSTER_SECRET_NAME}" -n "${ARGOCD_NAMESPACE}" \
    -o jsonpath='{.metadata.labels.k3d-manager/role}' 2>/dev/null || true)"
  case "${_existing_role}" in
    app-cluster) _role_label='    k3d-manager/role: "app-cluster"' ;;
  esac
  local _managed="${ARGOCD_APP_CLUSTER_MANAGED:-false}"
  if [[ "${_managed}" == "true" ]] && {
    [[ -z "${ARGOCD_APP_CLUSTER_PROVIDER:-}" || -z "${ARGOCD_APP_CLUSTER_SANDBOX_ID:-}" ||
      -z "${ARGOCD_APP_CLUSTER_EXPIRES_AT:-}" || "${_release_label}" == "unknown" ]];
  }; then
    _err "[argocd] managed registrations require provider, sandbox-id, expires-at, and release metadata"
    return 1
  fi

  if [[ -z "${ARGOCD_APP_CLUSTER_PROVIDER:-}" ]]; then
    _warn "[argocd] ARGOCD_APP_CLUSTER_PROVIDER unset — registering ${ARGOCD_APP_CLUSTER_NAME:-<unnamed>} with provider 'unknown'"
    _warn "[argocd] Substrate-derived config (ambient CNI dirs) will fall back to generic defaults for this cluster"
  fi

  local _wasx=0
  case $- in *x*) _wasx=1; set +x;; esac
  local _config_json
  if (( _in_cluster )); then
    _config_json="{}"
  else
    printf -v _config_json '{\n      "bearerToken": "%s",\n      "tlsClientConfig": { %s }\n    }' \
      "${ARGOCD_APP_CLUSTER_TOKEN}" "${_tls_client_config}"
  fi
  cat > "$rendered" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${ARGOCD_APP_CLUSTER_SECRET_NAME}
  namespace: ${ARGOCD_NAMESPACE}
  labels:
    argocd.argoproj.io/secret-type: cluster
    argocd.argoproj.io/cluster-name: "${ARGOCD_APP_CLUSTER_NAME}"
${_platform_labels}${_role_label:+${_role_label}
}    k3d-manager/managed: "${_managed}"
    k3d-manager/shopping-cart: "${_shopping_cart}"
    k3d-manager/provider: "${ARGOCD_APP_CLUSTER_PROVIDER:-unknown}"
    k3d-manager/release: "${_release_label}"
    k3dm.k3d.io/e2e-profile: "none"
  annotations:
    k3d-manager/sandbox-id: "${ARGOCD_APP_CLUSTER_SANDBOX_ID:-}"
    k3d-manager/registered-at: "${_registered_at}"
    k3d-manager/expires-at: "${ARGOCD_APP_CLUSTER_EXPIRES_AT:-}"
type: Opaque
stringData:
  name: ${ARGOCD_APP_CLUSTER_NAME}
  server: ${ARGOCD_APP_CLUSTER_SERVER}
  config: |
    ${_config_json}
EOF
  _kubectl apply -f "$rendered"
  rm -f "$rendered"
  trap - RETURN
  (( _wasx )) && set -x

  _info "[argocd] cluster secret applied — verify with: kubectl get secret ${ARGOCD_APP_CLUSTER_SECRET_NAME} -n ${ARGOCD_NAMESPACE}"
  _argocd_set_active_app_cluster "${ARGOCD_APP_CLUSTER_NAME}"
}

function argocd_require_app_cluster_registration() {
  local _secret="${1:?secret name required}"
  local _name="${2:?cluster name required}"
  local _provider="${3:?provider required}"
  local _server="${4:?server required}"
  local _actual
  _actual="$(_kubectl --no-exit --quiet -n "${ARGOCD_NAMESPACE}" get secret "${_secret}" -o json 2>/dev/null \
    | jq -r '[.metadata.labels["argocd.argoproj.io/cluster-name"] // "", .metadata.labels["k3d-manager/provider"] // "", (.data.name // "" | @base64d), (.data.server // "" | @base64d)] | join("\t")' 2>/dev/null || true)"
  if [[ "${_actual}" != "${_name}"$'\t'"${_provider}"$'\t'"${_name}"$'\t'"${_server}" ]]; then
    _err "[argocd] required app-cluster registration ${ARGOCD_NAMESPACE}/${_secret} is missing or mismatched"
    _err "[argocd] expected name=${_name}, provider=${_provider}, server=${_server}; observed '${_actual:-unavailable}'"
    return 1
  fi
  _info "[argocd] verified app-cluster registration ${ARGOCD_NAMESPACE}/${_secret}: ${_name} (${_provider})"
}

function _argocd_apply_secret_from_stdin() {
   local _value="${1:?value required}"
   local _ns="${2:?namespace required}"
   local _name="${3:?secret name required}"
   local _key="${4:-token}"
   printf '%s' "${_value}" \
      | _kubectl -n "${_ns}" create secret generic "${_name}" \
           --from-file="${_key}=/dev/stdin" --dry-run=client -o yaml \
      | _kubectl apply -f -
}

function _argocd_keychain_value() {
   local _service="${1:?service required}"
   local _account="${2:?account required}"
   [[ "$(uname -s)" == "Darwin" ]] || return 0
   # shellcheck disable=SC2016
   _no_trace bash -c 'security find-generic-password -s "$1" -a "$2" -w' _ "${_service}" "${_account}" 2>/dev/null || true
}

function _argocd_keychain_unreadable() {
   local _service="${1:?service required}" _account="${2:?account required}"
   [[ "$(uname -s)" == "Darwin" ]] || return 1
   security find-generic-password -s "${_service}" -a "${_account}" >/dev/null 2>&1 || return 1
   _warn "[argocd] ${_service} present in Keychain but unreadable (login Keychain locked?)"
}

function argocd_sync_webhook_token_secret() {
   local _ns="${1:-cicd}"
   local _service="k3dm-webhook-token"
   local _account="k3dm"
   local _token=""

   _token=$(_argocd_keychain_value "${_service}" "${_account}")

   if [[ -z "${_token}" ]]; then
      if _argocd_keychain_unreadable "${_service}" "${_account}"; then return 0; fi
      _warn "[argocd] ${_service} not found in Keychain (${_service}/${_account}) — run bin/k3dm-webhook-setup to create it, then re-run; skipping cluster Secret sync"
      return 0
   fi

   _info "[argocd] Syncing ${_service} Secret into namespace ${_ns} from Keychain..."
   _no_trace _argocd_apply_secret_from_stdin "${_token}" "${_ns}" "${_service}" token
}

function argocd_sync_app_rebuild_secret() {
   local _ns="${1:-platform-ops}"
   local _service="platform-ops-app-rebuild"
   local _account="k3dm"
   local _name="platform-ops-app-rebuild"
   local _token=""

   _token=$(_argocd_keychain_value "${_service}" "${_account}")

   if [[ -z "${_token}" ]]; then
      if _argocd_keychain_unreadable "${_service}" "${_account}"; then return 0; fi
      if _kubectl --no-exit get secret "${_name}" -n "${_ns}" >/dev/null 2>&1; then
         _info "[argocd] ${_service} not in Keychain (${_service}/${_account}) — Secret already present in ${_ns}; leaving as-is"
      elif _kubectl --no-exit get cronjob app-cve-scan -n "${_ns}" >/dev/null 2>&1; then
         _warn "[argocd] ${_service} MISSING from Keychain (${_service}/${_account}) AND no ${_name} Secret in ${_ns}: the app-cve-scan CronJob will wedge on CreateContainerConfigError until a dedicated PAT is stored. Store a dedicated PAT (do NOT reuse a broad gh CLI token), then re-run argocd_sync_app_rebuild_secret ${_ns}."
      else
         _info "[argocd] ${_service} not in Keychain (${_service}/${_account}) — optional app-rebuild gh-token; skipping (store a dedicated PAT there to enable auto-sync — do NOT reuse a broad gh CLI token)"
      fi
      return 0
   fi

   _info "[argocd] Syncing ${_name} Secret (gh-token) into namespace ${_ns} from Keychain..."
   _no_trace _argocd_apply_secret_from_stdin "${_token}" "${_ns}" "${_name}" gh-token
}

function argocd_sync_git_writer_secret() {
   local _ns="${1:-platform-ops}"
   local _service="platform-ops-git-writer"
   local _account="k3dm"
   local _name="platform-ops-git-writer"
   local _token=""

   _token=$(_argocd_keychain_value "${_service}" "${_account}")

   if [[ -z "${_token}" ]]; then
      if _argocd_keychain_unreadable "${_service}" "${_account}"; then return 0; fi
      _info "[argocd] ${_service} not in Keychain (${_service}/${_account}) — optional CVE git-writer PAT; skipping (store a dedicated fine-grained PAT scoped to wilddog64/k3d-manager contents:write ONLY — do NOT reuse a broad gh CLI token)"
      return 0
   fi

   _info "[argocd] Syncing ${_name} Secret (git-token) into namespace ${_ns} from Keychain..."
   _no_trace _argocd_apply_secret_from_stdin "${_token}" "${_ns}" "${_name}" git-token
}

function _argocd_sync_notifications_slack_secret_untraced() {
   local _ns="${1:-platform-ops}"
   local _service="k3dm-platform-ops-slack-url"
   local _account="k3dm"
   local _value=""
   local _payload_file=""

   _value=$(_argocd_keychain_value "${_service}" "${_account}")
   if [[ -z "${_value}" ]]; then
      if _argocd_keychain_unreadable "${_service}" "${_account}"; then return 0; fi
      _info "[argocd] ${_service} not in Keychain"
      return 0
   fi

   _payload_file="$(mktemp "${TMPDIR:-/tmp}/k3dm-platform-ops-slack.XXXXXX")" || return 1
   {
      printf '{"data":{"slack-incoming-webhook-url":"'
      printf '%s' "${_value}" | base64 | tr -d '\n'
      printf '"}}'
   } >"${_payload_file}"
   _value=""
   local _rc=0
   _kubectl -n "${_ns}" patch secret platform-ops-notifications \
      --type=merge --patch-file="${_payload_file}" >/dev/null || _rc=$?
   rm -f -- "${_payload_file}"
   return "${_rc}"
}

function argocd_sync_notifications_slack_secret() {
   _no_trace _argocd_sync_notifications_slack_secret_untraced "${1:-platform-ops}"
}

function _argocd_apply_credential_rotator() {
   local _manifest="${ARGOCD_CONFIG_DIR}/platform-ops/argocd-credential-rotator.yaml"
   [[ -f "${_manifest}" ]] || { _err "[argocd] ArgoCD rotator manifest missing: ${_manifest}"; return 1; }
   _kubectl apply -f "${_manifest}" >/dev/null || return 1
   _info "[argocd] ArgoCD monthly credential rotator applied"
   if declare -f _vault_configure_secret_writer_role >/dev/null 2>&1; then
      _vault_configure_secret_writer_role "secrets" "vault" \
         "argocd-credential-rotator" "cicd" "secret" "argocd/admin" \
         "argocd-rotation" "argocd-rotation" \
         || { _err "[argocd] failed to configure ArgoCD rotation Vault role"; return 1; }
   fi
}

function _argocd_platform_ops_rotator() {
   local name="$1" namespace="$2" func="$3"
   if ! _kubectl --no-exit get namespace "$namespace" >/dev/null 2>&1; then
      _info "[argocd] ${name} rotator: skipped (namespace ${namespace} absent)"
      return 0
   fi
   if ! declare -F "$func" >/dev/null; then
      printf 'ERROR: [argocd] rotator apply function %s is not defined\n' "$func" >&2
      _info "[argocd] ${name} rotator: failed"
      return 1
   fi
   local rotator_rc=0
   if ( "$func" "$namespace" ); then
      _info "[argocd] ${name} rotator: applied"
   else
      rotator_rc=$?
      if (( rotator_rc == 2 )); then
         _info "[argocd] ${name} rotator: skipped (not installed)"
         return 0
      fi
      _info "[argocd] ${name} rotator: failed"
      return 1
   fi
}

function _argocd_apply_existing_keycloak_rotator() {
   local namespace="$1" found
   if ! found=$(_kubectl --no-exit -n "$namespace" get cronjob keycloak-credential-rotator \
      --ignore-not-found -o name); then
      _err "[argocd] Keycloak rotator: failed to check whether it is installed"
      return 1
   fi
   if [[ -z "$found" ]]; then
      _info "[argocd] Keycloak rotator: not installed here, left alone"
      return 2
   fi
   _keycloak_apply_credential_rotator
}

function _argocd_platform_ops_rotators() {
   local rc=0 plugin
   for plugin in observability ldap keycloak; do
      if [[ -r "${PLUGINS_DIR}/${plugin}.sh" ]]; then
         # shellcheck disable=SC1090
         source "${PLUGINS_DIR}/${plugin}.sh" || rc=1
      else
         printf 'ERROR: [argocd] cannot load %s plugin\n' "$plugin" >&2
         rc=1
      fi
   done
   _argocd_platform_ops_rotator ArgoCD "${ARGOCD_NAMESPACE:-cicd}" _argocd_apply_credential_rotator || rc=1
   _argocd_platform_ops_rotator Grafana monitoring _observability_apply_grafana_rotator || rc=1
   if [[ "${LDAP_ROTATOR_ENABLED:-1}" == 0 ]]; then
      _info "[argocd] LDAP rotator: skipped (disabled)"
   else
      _argocd_platform_ops_rotator LDAP "${LDAP_NAMESPACE:-identity}" _ldap_deploy_password_rotator || rc=1
   fi
   _argocd_platform_ops_rotator Keycloak "${KEYCLOAK_NAMESPACE:-identity}" _argocd_apply_existing_keycloak_rotator || rc=1
   return "$rc"
}

function deploy_argocd_platform_ops() {
   if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
      cat <<'HELP'
Usage: deploy_argocd_platform_ops

Deploy the platform-ops namespace, RBAC, CVE scan CronJob, and notification Secret
for the ArgoCD CVE upgrade pipeline. CronJob runs on this Hub cluster (k3d) and
patches cluster secrets directly — no webhook dependency.

All credentials are optional — missing vars disable that channel gracefully.

Required env vars (all optional — missing = channel disabled):
  SENDGRID_API_KEY        SendGrid v3 API key
  PAGERDUTY_ROUTING_KEY   PagerDuty Events API v2 routing key
  NOTIFICATION_EMAIL      Recipient email address
  NOTIFICATION_FROM       Sender address (default: argocd-cve@k3d-manager)

After deploying, optionally create the OCI kubeconfig Secret to enable OCI upgrades:
  kubectl create secret generic oci-kubeconfig \
    --from-file=config=/path/to/oci-kubeconfig -n platform-ops
HELP
      return 0
   fi

   local _dir="${ARGOCD_CONFIG_DIR}/platform-ops"

   _info "[argocd] Ensuring platform-ops namespace..."
   _kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Namespace
metadata:
  name: platform-ops
  labels:
    managed-by: k3d-manager
EOF

   _info "[argocd] Deploying RBAC..."
   _kubectl apply -f "${_dir}/rbac.yaml"

   _info "[argocd] Deploying CVE scan CronJob..."
   _kubectl apply -f "${_dir}/cve-scan-cronjob.yaml"

   _info "[argocd] Deploying app-image CVE scan CronJob..."
   _kubectl apply -f "${_dir}/app-cve-scan-cronjob.yaml"

   _info "[argocd] Deploying cosign public-key ExternalSecret (promoter verify gate)..."
   _kubectl apply -f "${_dir}/cosign-pub-externalsecret.yaml"

   _info "[argocd] Deploying scan script ConfigMap..."
   _kubectl create configmap argocd-cve-scan-script \
      --from-file=cve-scan.sh="${_dir}/cve-scan.sh" \
      --from-file=app-cve-scan.sh="${_dir}/app-cve-scan.sh" \
      --from-file=notify.sh="${_dir}/notify.sh" \
      --namespace platform-ops \
      --dry-run=client -o yaml | _kubectl apply -f -

   _info "[argocd] Deploying CVE remediation verify script ConfigMap..."
   _kubectl create configmap cve-remediation-verify-script \
      --from-file=cve-remediation-verify.sh="${_dir}/cve-remediation-verify.sh" \
      --namespace platform-ops \
      --dry-run=client -o yaml | _kubectl apply -f -

   _info "[argocd] Deploying notification Secret scaffold..."
   NOTIFICATION_FROM="${NOTIFICATION_FROM:-argocd-cve@k3d-manager}" \
   SENDGRID_API_KEY="${SENDGRID_API_KEY:-}" \
   PAGERDUTY_ROUTING_KEY="${PAGERDUTY_ROUTING_KEY:-}" \
   NOTIFICATION_EMAIL="${NOTIFICATION_EMAIL:-}" \
   envsubst '$SENDGRID_API_KEY $PAGERDUTY_ROUTING_KEY $NOTIFICATION_EMAIL $NOTIFICATION_FROM' \
     < "${_dir}/notification-secret.yaml.tmpl" | _kubectl apply -f -

   _info "[argocd] Deploying ACG expiry ConfigMap script..."
   _kubectl create configmap acg-expiry-script \
      --from-file=acg-expiry.sh="${_dir}/acg-expiry.sh" \
      --namespace platform-ops \
      --dry-run=client -o yaml | _kubectl apply -f -

   _info "[argocd] Deploying ACG expiry CronJob..."
   _kubectl apply -f "${_dir}/acg-expiry-cronjob.yaml"

   if _kubectl --no-exit get crd prometheusrules.monitoring.coreos.com >/dev/null 2>&1 && \
      _kubectl --no-exit get namespace monitoring >/dev/null 2>&1; then
      _info "[argocd] Deploying PrometheusRule..."
      _kubectl apply -f "${_dir}/prometheusrule.yaml"

      _info "[argocd] Deploying Grafana dashboard (ArgoCD apps + image-updater sync)..."
      _kubectl apply -f "${_dir}/grafana-dashboard-argocd.yaml"

      _info "[argocd] Deploying AlertmanagerConfig..."
      _kubectl apply -f "${_dir}/alertmanager-config.yaml"

      _info "[argocd] Deploying vulnerability inventory exporter..."
      _kubectl apply -f "${_dir}/vulnerability-inventory-exporter.yaml"
      _kubectl rollout restart deployment/vulnerability-inventory-exporter -n platform-ops >/dev/null 2>&1 || true

      _info "[argocd] Deploying CVE auto-patch Grafana dashboard..."
      _kubectl apply -f "${_dir}/grafana-dashboard-cve-autopatch.yaml"

      _info "[argocd] Deploying E2E verification Grafana dashboard..."
      _kubectl apply -f "${_dir}/grafana-dashboard-e2e.yaml"

      _info "[argocd] Deploying Alertmanager delivery Grafana dashboard..."
      _kubectl apply -f "${_dir}/grafana-dashboard-alertmanager-delivery.yaml"

      _info "[argocd] Deploying VectorDB Grafana dashboard..."
      _kubectl apply -f "${_dir}/grafana-dashboard-vectordb.yaml"
   else
      _info "[argocd] Prometheus-Operator CRDs / monitoring namespace absent; skipping PrometheusRule, AlertmanagerConfig, inventory-exporter, and Grafana dashboards (monitoring stack not yet installed)"
   fi

   _info "[argocd] Syncing secrets from Keychain (DR — see argocd_sync_webhook_token_secret / argocd_sync_app_rebuild_secret)..."
   argocd_sync_webhook_token_secret cicd
   argocd_sync_app_rebuild_secret platform-ops
   argocd_sync_git_writer_secret platform-ops
   argocd_sync_notifications_slack_secret platform-ops
   if ! _kubectl -n platform-ops get secret platform-ops-notifications -o json 2>/dev/null \
      | jq -e '.data["slack-incoming-webhook-url"] | type == "string" and length > 0' >/dev/null 2>&1; then
      _warn "[argocd] platform-ops-notifications has no slack-incoming-webhook-url — system notices will not be sent"
   fi
   local _rotator_rc=0
   _argocd_platform_ops_rotators || _rotator_rc=1

   _info "[argocd] platform-ops deployed — app CVE scan daily 01:00, ArgoCD CVE scan daily 01:30 (America/Los_Angeles), expiry check every 30m, remediation verify every 15m"
   return "$_rotator_rc"
}

function argocd_check_values_branch() {
   local _expected="${1:-${K3D_MANAGER_BRANCH:-deploy/hub}}"
   local _context="${2:-k3d-k3d-cluster}"
   local _owners="${3:-}"
   local _namespace="${ARGOCD_NAMESPACE:-cicd}"
   local _apps
   local _drift

   _apps="$(_kubectl get application -n "${_namespace}" --context "${_context}" -o json 2>/dev/null)"
   if [[ -z "${_apps}" ]]; then
      _warn "[argocd] Could not read Applications from ${_context}/${_namespace}"
      return 2
   fi

   _info "[argocd] Expected values branch: ${_expected}"

   local _rc=0
   _drift="$(printf '%s' "${_apps}" | _argocd_values_branch_drift "${_expected}" "${_owners}")" || _rc=$?

   case "${_rc}" in
      0) ;;
      4)
         _warn "[argocd] Values-branch gate inspected 0 references — treating as a failure, not a clean result"
         return 2
         ;;
      *)
         _warn "[argocd] Could not evaluate values-branch drift (exit ${_rc})"
         return 2
         ;;
   esac

   if [[ -z "${_drift}" ]]; then
      if [[ -n "${_owners}" ]]; then
         _info "[argocd] All Applications of ApplicationSets ${_owners} reference values branch ${_expected}"
      else
         _info "[argocd] All Applications reference values branch ${_expected}"
      fi
      return 0
   fi

   local _stale _degraded
   _stale="$(printf '%s\n' "${_drift}" | grep -v ' health Degraded$' || true)"
   _degraded="$(printf '%s\n' "${_drift}" | grep ' health Degraded$' || true)"
   if [[ -n "${_stale}" ]]; then
      _warn "[argocd] Applications on a stale values branch:"
      printf '%s\n' "${_stale}" >&2
      _warn "[argocd] Fix: reapply the ApplicationSets with K3D_MANAGER_BRANCH=${_expected}"
   fi
   if [[ -n "${_degraded}" ]]; then
      _warn "[argocd] Applications Degraded on the expected branch (health, not a values-branch problem):"
      printf '%s\n' "${_degraded}" >&2
      _warn "[argocd] Fix: inspect the Application's resources (often an ExternalSecret behind a sealed Vault); reapplying will not fix these"
   fi
   return 1
}

function _argocd_values_branch_drift() {
   local _expected="$1"
   local _owners="${2:-}"
   local _repo="https://github.com/wilddog64/k3d-manager"

   python3 -c '
import json
import sys

expected = sys.argv[1]
repo = sys.argv[2]
owners = {name for name in sys.argv[3].split(",") if name}

try:
    doc = json.load(sys.stdin)
except ValueError:
    print("[argocd] values-branch input is not JSON", file=sys.stderr)
    sys.exit(3)

checked = 0
tracking_head = 0
for app in doc.get("items", []):
    if owners and not any(
        ref.get("kind") == "ApplicationSet" and ref.get("name") in owners
        for ref in app.get("metadata", {}).get("ownerReferences", [])
    ):
        continue
    spec = app.get("spec", {})
    sources = spec.get("sources") or ([spec["source"]] if "source" in spec else [])
    for src in sources:
        if repo not in src.get("repoURL", ""):
            continue
        if src.get("targetRevision", "") == "HEAD":
            tracking_head += 1
            continue
        checked += 1
        revision = src.get("targetRevision", "")
        if revision != expected:
            print("  {} {}".format(app.get("metadata", {}).get("name", "?"), revision))
    if owners and app.get("status", {}).get("health", {}).get("status") == "Degraded":
        print("  {} health Degraded".format(app.get("metadata", {}).get("name", "?")))

print("[argocd] checked {} k3d-manager references ({} tracking HEAD, ignored)".format(
    checked, tracking_head), file=sys.stderr)
if checked == 0:
    print("[argocd] no values references found — the query or the filter is wrong", file=sys.stderr)
    sys.exit(4)
' "${_expected}" "${_repo}" "${_owners}"
}

function argocd_reclaim_release_ownership() {
   local _context="k3d-k3d-cluster"
   local _namespace="${ARGOCD_NAMESPACE:-cicd}"
   local _release="${ARGOCD_HELM_RELEASE:-argocd}"
   local _apply=0

   while [[ $# -gt 0 ]]; do
      case "$1" in
         --context)
            if [[ -z "${2:-}" ]]; then
               _warn "[argocd] --context requires a value"
               return 2
            fi
            _context="$2"
            shift 2
            ;;
         --confirm)
            _apply=1
            shift
            ;;
         -h|--help)
            cat <<'EOF'
Usage: argocd_reclaim_release_ownership [--context <kube-context>] [--confirm]

Find ArgoCD Helm release objects (ConfigMaps, Secrets, ServiceAccounts) whose labels
were taken over by an ArgoCD Application (field manager argocd-controller), and
orphans that Application left behind. Dry run by default.

  --context   Kube context (default: k3d-k3d-cluster)
  --confirm   Strip the argocd-controller managedFields entries and the
              argocd.argoproj.io/instance label from release objects, and
              delete orphan ServiceAccounts. Orphan ConfigMaps/Secrets are
              only reported.
EOF
            return 0
            ;;
         *)
            _warn "[argocd] Unknown option: $1"
            return 2
            ;;
      esac
   done

   local _objects _apps _plan
   _objects="$(_kubectl --no-exit --context "${_context}" -n "${_namespace}" \
      get configmap,secret,serviceaccount -o json --show-managed-fields 2>/dev/null)"
   [[ -n "${_objects}" ]] || {
      _warn "[argocd] Could not read ConfigMaps/Secrets/ServiceAccounts from ${_context}/${_namespace}"
      return 2
   }
   _apps="$(_kubectl --no-exit --context "${_context}" -n "${_namespace}" \
      get applications.argoproj.io -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)"

   if ! _plan="$(printf '%s' "${_objects}" | _argocd_foreign_ownership_plan "${_release}" "${_apps}")"; then
      _warn "[argocd] Could not parse objects from ${_context}/${_namespace}"
      return 2
   fi
   [[ -n "${_plan}" ]] || {
      _info "[argocd] No foreign ownership on ${_namespace} objects of Helm release ${_release}"
      return 0
   }

   local _action _kind _name _indices _instance _patch _idx _rc=0
   local -a _idx_list
   while IFS=$'\t' read -r _action _kind _name _indices _instance; do
      case "${_action}" in
         strip)
            _info "[argocd] ${_kind}/${_name}: argocd-controller managedFields [${_indices}], tracking label ${_instance}"
            (( _apply )) || continue
            if [[ "${_indices}" != "-" ]]; then
               _patch="["
               IFS=',' read -r -a _idx_list <<<"${_indices}"
               for _idx in "${_idx_list[@]}"; do
                  _patch+="{\"op\":\"test\",\"path\":\"/metadata/managedFields/${_idx}/manager\",\"value\":\"argocd-controller\"},"
                  _patch+="{\"op\":\"remove\",\"path\":\"/metadata/managedFields/${_idx}\"},"
               done
               _patch="${_patch%,}]"
               if ! _kubectl --no-exit --context "${_context}" -n "${_namespace}" \
                  patch "${_kind}" "${_name}" --type=json -p "${_patch}" >/dev/null; then
                  _warn "[argocd] ${_kind}/${_name}: managedFields strip failed"
                  _rc=1
                  continue
               fi
            fi
            if [[ "${_instance}" != "-" ]]; then
               if ! _kubectl --no-exit --context "${_context}" -n "${_namespace}" \
                  label "${_kind}" "${_name}" argocd.argoproj.io/instance- >/dev/null; then
                  _warn "[argocd] ${_kind}/${_name}: tracking label removal failed"
                  _rc=1
               fi
            fi
            ;;
         orphan)
            _info "[argocd] ${_kind}/${_name}: orphan of removed Application ${_instance}"
            (( _apply )) || continue
            if ! _kubectl --no-exit --context "${_context}" -n "${_namespace}" \
               delete "${_kind}" "${_name}" >/dev/null; then
               _warn "[argocd] ${_kind}/${_name}: delete failed"
               _rc=1
            fi
            ;;
         review)
            _warn "[argocd] ${_kind}/${_name}: orphan of removed Application ${_instance}; review manually (not deleted)"
            ;;
      esac
   done <<<"${_plan}"

   if (( ! _apply )); then
      _info "[argocd] Dry run; rerun with --confirm to apply"
   fi
   return "${_rc}"
}

function _argocd_foreign_ownership_plan() {
   python3 -c '
import json
import sys

release = sys.argv[1]
apps = set(sys.argv[2].split())
tracking = "argocd.argoproj.io/instance"

try:
    doc = json.load(sys.stdin)
except ValueError:
    sys.exit(3)

for obj in doc.get("items", []):
    meta = obj.get("metadata", {})
    kind = obj.get("kind", "").lower()
    name = meta.get("name", "")
    labels = meta.get("labels") or {}
    annotations = meta.get("annotations") or {}
    instance = labels.get(tracking, "")
    if annotations.get("meta.helm.sh/release-name") == release:
        indices = [str(i) for i, entry in enumerate(meta.get("managedFields") or [])
                   if entry.get("manager") == "argocd-controller"]
        if indices or instance:
            print("\t".join(["strip", kind, name, ",".join(reversed(indices)) or "-", instance or "-"]))
    elif instance and instance not in apps and labels.get("app.kubernetes.io/part-of") == "argocd":
        action = "orphan" if kind == "serviceaccount" else "review"
        print("\t".join([action, kind, name, "-", instance]))
' "$1" "${2:-}"
}

function _argocd_app_cluster_inventory() {
   local _table="${ARGOCD_APP_CLUSTER_TABLE:-${SCRIPT_DIR}/etc/argocd/app-clusters.tsv}"
   if [[ ! -r "${_table}" ]]; then
      _err "[argocd] app-cluster inventory not readable: ${_table}"
      return 1
   fi
   grep -v '^[[:space:]]*#' "${_table}" | grep -v '^[[:space:]]*$'
}

function argocd_reconcile_app_cluster_registrations() {
   if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
      cat <<'HELP'
Usage: argocd_reconcile_app_cluster_registrations

Re-register any app cluster listed in scripts/etc/argocd/app-clusters.tsv that has a local
kubeconfig context but no cluster Secret on the hub. Additive only; never aborts the caller.
A cluster with no kubeconfig context is skipped, not an error.
HELP
      return 0
   fi
   if [[ "${K3DM_EXCLUSIVE_APP_CLUSTER:-false}" == "true" ]]; then
      _err "[argocd] app-cluster reconcile is additive-only; K3DM_EXCLUSIVE_APP_CLUSTER=true would strip the app-cluster role from other registrations"
      return 1
   fi
   local _ns="${ARGOCD_NAMESPACE:-cicd}"
   local _dispatcher="${K3DM_DISPATCHER:-${SCRIPT_DIR}/k3d-manager}"
   local -a _hub_kubectl=()
   read -r -a _hub_kubectl <<< "$(_argocd_hub_kubectl_cmd)"
   local _rows _context _secret _provider _restored=0 _gaps=0
   _rows="$(_argocd_app_cluster_inventory)" || return 1
   while IFS=$'\t' read -r _context _secret _provider; do
      [[ -z "${_context}" ]] && continue
      if ! kubectl config get-contexts "${_context}" >/dev/null 2>&1; then
         _info "[argocd] ${_context}: no kubeconfig context on this host — skipping"
         continue
      fi
      if "${_hub_kubectl[@]}" get secret "${_secret}" -n "${_ns}" >/dev/null 2>&1; then
         _info "[argocd] ${_context}: already registered (${_ns}/${_secret})"
         continue
      fi
      _warn "[argocd] ${_context}: hub registration ${_ns}/${_secret} is MISSING — re-registering additively"
      if CLUSTER_PROVIDER="${_provider}" K3DM_EXCLUSIVE_APP_CLUSTER=false \
            "${_dispatcher}" refresh_registration; then
         _restored=$(( _restored + 1 ))
         _info "[argocd] ${_context}: re-registered"
      else
         _gaps=$(( _gaps + 1 ))
         _warn "[argocd] ${_context}: re-registration FAILED"
      fi
   done <<< "${_rows}"
   _info "[argocd] app-cluster reconcile: ${_restored} restored, ${_gaps} still missing"
   if (( _gaps > 0 )); then
      printf '%s\n' "!! APP-CLUSTER REGISTRATION GAP: ${_gaps} cluster(s) not registered with the hub — rerun: make refresh-registration CLUSTER_PROVIDER=k3s-hostinger" >&2
   fi
   return 0
}
