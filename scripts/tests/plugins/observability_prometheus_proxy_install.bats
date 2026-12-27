#!/usr/bin/env bats
# shellcheck shell=bash

setup() {
  REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  SCRIPT_DIR="${BATS_TEST_TMPDIR}/scripts"
  PLUGINS_DIR="${BATS_TEST_TMPDIR}/plugins"
  export SCRIPT_DIR PLUGINS_DIR
  source "${REPO_ROOT}/scripts/plugins/observability.sh"
  TEST_ROOT="$BATS_TEST_TMPDIR/fixture"
  SCRIPT_DIR="$TEST_ROOT/scripts"
  export HOME="$TEST_ROOT/home" SCRIPT_DIR
  mkdir -p "$HOME/.local/share/k3d-manager" "$SCRIPT_DIR/etc/launchd"
  _is_mac() { return 0; }
  _info() { :; }
  _warn() { :; }
  _observability_python3_path() { command -v python3; }
  _observability_launchd_reload() { touch "$TEST_ROOT/loaded"; }
  printf 'user: {{PROMETHEUS_AUTH_FILE}}\npython: {{PYTHON3_PATH}}\n' > "$SCRIPT_DIR/etc/launchd/com.k3d-manager.prometheus-auth-proxy.plist.tmpl"
  printf 'PROMETHEUS_USER=test\n' > "$HOME/.local/share/k3d-manager/prometheus-basic-auth.env"
}

@test 'strict installer writes the plist without loading when agent load is disabled' {
  export K3DM_AGENT_LOAD=0
  if observability_install_prometheus_auth_proxy; then status=0; else status=$?; fi
  [ "$status" -eq 0 ]
  [ -s "$HOME/Library/LaunchAgents/com.k3d-manager.prometheus-auth-proxy.plist" ]
  [ ! -e "$TEST_ROOT/loaded" ]
}

@test 'strict installer reports missing login file as failure' {
  rm "$HOME/.local/share/k3d-manager/prometheus-basic-auth.env"
  if observability_install_prometheus_auth_proxy; then status=0; else status=$?; fi
  [ "$status" -eq 1 ]
}

_break_case() {
  case "$1" in
    not-macos) _is_mac() { return 1; } ;;
    no-python) command() { [[ "$*" != '-v python3' ]] || return 1; builtin command "$@"; } ;;
    no-launchctl) command() { [[ "$*" != '-v launchctl' ]] || return 1; builtin command "$@"; } ;;
    no-login) rm "$HOME/.local/share/k3d-manager/prometheus-basic-auth.env" ;;
    no-template) rm "$SCRIPT_DIR/etc/launchd/com.k3d-manager.prometheus-auth-proxy.plist.tmpl" ;;
    no-folder) : > "$HOME/Library" ;;
    no-write) mkdir -p "$HOME/Library/LaunchAgents/com.k3d-manager.prometheus-auth-proxy.plist" ;;
  esac
}

_result_of() {
  (_break_case "$1"; if "$2"; then echo 0; else echo "$?"; fi) 2>/dev/null
}

_restore_inputs() {
  rm -rf "$HOME/Library"
  printf 'PROMETHEUS_USER=test\n' > "$HOME/.local/share/k3d-manager/prometheus-basic-auth.env"
  printf 'user: {{PROMETHEUS_AUTH_FILE}}\n' > "$SCRIPT_DIR/etc/launchd/com.k3d-manager.prometheus-auth-proxy.plist.tmpl"
  launchctl() { :; }
}

@test 'strict installer fails for every step it cannot do, and loads nothing' {
  for name in not-macos no-python no-launchctl no-login no-template no-folder no-write; do
    _restore_inputs
    echo "case $name"
    [ "$(_result_of "$name" observability_install_prometheus_auth_proxy)" = 1 ]
    [ ! -e "$TEST_ROOT/loaded" ]
  done
}

@test 'soft installer skips with 0 where the strict one fails' {
  for name in not-macos no-python no-launchctl no-login no-template; do
    _restore_inputs
    echo "case $name"
    [ "$(_result_of "$name" _observability_install_prometheus_auth_proxy)" = 0 ]
    [ ! -e "$TEST_ROOT/loaded" ]
  done
}

@test 'without launchctl the plist is still written when loading is off' {
  export K3DM_AGENT_LOAD=0
  [ "$(_result_of no-launchctl observability_install_prometheus_auth_proxy)" = 0 ]
  [ -s "$HOME/Library/LaunchAgents/com.k3d-manager.prometheus-auth-proxy.plist" ]
}

@test 'strict installer loads the agent when everything is there' {
  launchctl() { :; }
  observability_install_prometheus_auth_proxy
  [ -e "$TEST_ROOT/loaded" ]
}
