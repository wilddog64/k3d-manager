#!/usr/bin/env bats

setup() {
  exec </dev/null
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  export REPO_ROOT
  TEST_TMPDIR="$(mktemp -d)"
  STUB_BIN="$TEST_TMPDIR/bin"
  mkdir -p "$STUB_BIN" "$TEST_TMPDIR/home" "$TEST_TMPDIR/tmp"
  export HOME="$TEST_TMPDIR/home" TMPDIR="$TEST_TMPDIR/tmp" STUB_LOG="$TEST_TMPDIR/argv" STUB_DIR="$TEST_TMPDIR"
  cat >"$STUB_BIN/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
for arg in "$@"; do case "$arg" in @/dev/fd/*) cat "${arg#@}" > "$STUB_DIR/header" ;; esac; done
cat > "$STUB_DIR/body"
if [[ "${CURL_HOLD:-0}" == 1 ]]; then printf "%s" "$$" > "$STUB_DIR/curl-pid"; find "$HOME" "$TMPDIR" -type f -print > "$STUB_DIR/during"; : > "$STUB_DIR/ready"; while [[ ! -e "$STUB_DIR/release" ]]; do :; done; fi
exit "${CURL_RC:-0}"
STUB
  cat >"$STUB_BIN/jq" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
exec /usr/bin/jq "$@"
STUB
  cat >"$STUB_BIN/sed" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
exec /usr/bin/sed "$@"
STUB
  cat >"$STUB_BIN/kubectl" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
cat > "$STUB_DIR/kubectl-stdin"
exit "${KUBECTL_RC:-0}"
STUB
  cat >"$STUB_BIN/python3" <<'STUB'
#!/bin/bash
printf '%s\0' "$0" "$@" >> "$STUB_LOG"
exec /usr/bin/python3 "$@"
STUB
  # /usr/bin/mktemp on macOS ignores TMPDIR, so its file would be outside the directories that the tests list.
  cat >"$STUB_BIN/mktemp" <<'STUB'
#!/bin/bash
exec /usr/bin/mktemp "$TMPDIR/stub.XXXXXX"
STUB
  chmod +x "$STUB_BIN"/*
  export PATH="$STUB_BIN:$PATH"
  source "$REPO_ROOT/scripts/lib/system.sh"
  source "$REPO_ROOT/scripts/lib/core.sh"
}

teardown() { rm -rf "$TEST_TMPDIR"; }

@test "helper sends the header through a pipe" {
  local value='quoted" slash\\ %d'
  printf 'body-payload' | _curl_with_secret_header Authorization "Bearer $value" --data-binary @-
  [ -s "$STUB_LOG" ]
  [ "$(cat "$TEST_TMPDIR/header")" = "Authorization: Bearer $value" ]
  [ "$(cat "$TEST_TMPDIR/body")" = body-payload ]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" == *'@/dev/fd/'* ]]
  [[ "$(tr '\0' '\n' < "$STUB_LOG")" != *"$value"* ]]
}

@test "helper reports a curl failure and the caller goes on" {
  export CURL_RC=22
  local rc=0
  set -euo pipefail
  _curl_with_secret_header Authorization 'Bearer s3cr3t-sentinel-fail' || rc=$?
  printf '%s' "$rc" > "$TEST_TMPDIR/rc"
  printf next > "$TEST_TMPDIR/next"
  [ -s "$STUB_LOG" ]
  [ "$(cat "$TEST_TMPDIR/rc")" = 1 ]
  [ -e "$TEST_TMPDIR/next" ]
}

@test "helper keeps the caller's traps, trace setting and fd 9" {
  run bash -c '
    source "$REPO_ROOT/scripts/lib/system.sh"
    source "$REPO_ROOT/scripts/lib/core.sh"
    before="$-"; trap_out="$STUB_DIR/traps"
    exec 9<<<caller-fd
    trap '\'':'\'' RETURN
    trap '\'':'\'' EXIT
    caller_func() { _curl_with_secret_header Authorization "Bearer s3cr3t-sentinel-traps"; }
    caller_func
    [[ "$-" == "$before" ]] || exit 10
    value=$(cat <&9); [[ "$value" == caller-fd ]] || exit 11
    trap -p RETURN EXIT > "$STUB_DIR/trap-state"
    printf ok
  '
  [ "$status" -eq 0 ]
  [[ "$output" == *ok* ]]
  [ -s "$STUB_LOG" ]
  [ -s "$TEST_TMPDIR/trap-state" ]
  grep -q RETURN "$TEST_TMPDIR/trap-state"
  grep -q EXIT "$TEST_TMPDIR/trap-state"
}

@test "helper refuses line breaks and sends nothing" {
  run _curl_with_secret_header Authorization $'Bearer s3cr3t-sentinel\nnext'
  [ "$status" -eq 2 ]
  run _curl_with_secret_header Authorization $'Bearer s3cr3t-sentinel\rnext'
  [ "$status" -eq 2 ]
  run _curl_with_secret_header $'Authorization\nInjected' token
  [ "$status" -eq 2 ]
  [ ! -s "$STUB_LOG" ]
}

@test "helper writes no file" {
  local probe
  probe="$(mktemp)"
  [ "$(find "$HOME" "$TMPDIR" -type f -print)" = "$probe" ]
  rm -f "$probe"
  _curl_with_secret_header Authorization 'Bearer s3cr3t-sentinel-files'
  [ -s "$STUB_LOG" ]
  [ -z "$(find "$HOME" "$TMPDIR" -type f -print)" ]
  CURL_HOLD=1 _curl_with_secret_header Authorization 'Bearer s3cr3t-sentinel-kill' &
  local helper_pid=$!
  local tries=0
  while [[ ! -e "$TEST_TMPDIR/ready" && "$tries" -lt 100000 ]]; do tries=$((tries + 1)); done
  [ -e "$TEST_TMPDIR/ready" ]
  [ -z "$(cat "$TEST_TMPDIR/during")" ]
  local curl_pid
  curl_pid=$(cat "$TEST_TMPDIR/curl-pid")
  kill -9 "$helper_pid"
  wait "$helper_pid" 2>/dev/null || true
  kill -9 "$curl_pid" 2>/dev/null || true
  [ -z "$(find "$HOME" "$TMPDIR" -type f -print)" ]
}

@test "helper adds no trace of the value" {
  local trace_file="$TEST_TMPDIR/trace" value=s3cr3t-sentinel-trace
  (set -x; _curl_with_secret_header Authorization "Bearer $value") 2>"$trace_file"
  [ -s "$STUB_LOG" ]
  local filtered="$TEST_TMPDIR/filtered"
  sed '/^+ _curl_with_secret_header /d' "$trace_file" > "$filtered"
  run grep -F "$value" "$filtered"
  [ "$status" -eq 1 ]
}
