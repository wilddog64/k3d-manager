#!/usr/bin/env bats

VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-values.yaml"
ACG_VALUES="${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml"

assert_grafana_server_url_contract() {
  local hub_values="$1" acg_values="$2" actual

  actual="$(yq -o=json -I=0 '.grafana."grafana.ini"' "$hub_values")" || return 1
  [ "$actual" = '{"server":{"domain":"grafana.3ai-talk.org","root_url":"https://grafana.3ai-talk.org/"},"auth.anonymous":{"hide_version":true}}' ] || return 1

  actual="$(yq -r '(.grafana.env // {}) | keys | .[] | select(test("^GF_SERVER_"))' "$hub_values")" || return 1
  [ -z "$actual" ] || return 1

  actual="$(yq -o=json -I=0 '.grafana."grafana.ini"' "$acg_values")" || return 1
  [ "$actual" = '{"auth.anonymous":{"enabled":false,"hide_version":true}}' ]
}

@test "hub Grafana server URL is public and Grafana access and version settings are secure" {
  [[ "${VALUES}" == "${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-values.yaml" ]]
  [[ "${ACG_VALUES}" == "${BATS_TEST_DIRNAME}/../../etc/helm/observability/kube-prometheus-stack-acg-values.yaml" ]]
  assert_grafana_server_url_contract "${VALUES}" "${ACG_VALUES}"
}

@test "Grafana URL contract rejects each forbidden values mutation" {
  local hub_copy="${BATS_TEST_TMPDIR}/hub-values.yaml"
  local acg_copy="${BATS_TEST_TMPDIR}/acg-values.yaml"
  local mutation
  [[ "${hub_copy}" == "${BATS_TEST_TMPDIR}/hub-values.yaml" ]]
  [[ "${acg_copy}" == "${BATS_TEST_TMPDIR}/acg-values.yaml" ]]

  for mutation in localhost cookie_secure enforce_domain env acg_server acg_anonymous hub_hide_version acg_hide_version; do
    cp "${VALUES}" "${hub_copy}"
    cp "${ACG_VALUES}" "${acg_copy}"
    case "${mutation}" in
      localhost) yq -i '.grafana."grafana.ini".server.root_url = "http://localhost:3000/"' "${hub_copy}" ;;
      cookie_secure) yq -i '.grafana."grafana.ini"."security.cookie_secure" = true' "${hub_copy}" ;;
      enforce_domain) yq -i '.grafana."grafana.ini".server.enforce_domain = true' "${hub_copy}" ;;
      env) yq -i '.grafana.env.GF_SERVER_ROOT_URL = "https://grafana.3ai-talk.org/"' "${hub_copy}" ;;
      acg_anonymous) yq -i '.grafana."grafana.ini"."auth.anonymous".enabled = true' "${acg_copy}" ;;
      hub_hide_version) yq -i 'del(.grafana."grafana.ini"."auth.anonymous".hide_version)' "${hub_copy}" ;;
      acg_hide_version) yq -i 'del(.grafana."grafana.ini"."auth.anonymous".hide_version)' "${acg_copy}" ;;
      acg_server) yq -i '.grafana."grafana.ini".server.domain = "grafana.3ai-talk.org"' "${acg_copy}" ;;
    esac
    run assert_grafana_server_url_contract "${hub_copy}" "${acg_copy}"
    [ "${status}" -ne 0 ]
  done
}
