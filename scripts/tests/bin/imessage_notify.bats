#!/usr/bin/env bats

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../../../bin/k3dm-imessage-notify"
  export STUB_DIR="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUB_DIR"
  export PATH="$STUB_DIR:$PATH"
  export K3DM_OSASCRIPT_BIN="$STUB_DIR/osascript"
  cat > "$STUB_DIR/security" <<'STUB'
#!/bin/bash
cat "$STUB_DIR/security_out"
cat "$STUB_DIR/security_err" >&2
exit "$(cat "$STUB_DIR/security_status")"
STUB
  chmod +x "$STUB_DIR/security"
  cat > "$K3DM_OSASCRIPT_BIN" <<'STUB'
#!/bin/bash
printf '%s' "$#" > "$STUB_DIR/argc"
i=0
for arg in "$@"; do
  i=$((i + 1))
  printf '%s' "$arg" > "$STUB_DIR/arg$i"
done
printf '%s' "$K3DM_IMSG_TO" > "$STUB_DIR/env_to"
cat > "$STUB_DIR/script"
cat "$STUB_DIR/osa_out"
cat "$STUB_DIR/osa_err" >&2
exit "$(cat "$STUB_DIR/osa_status")"
STUB
  chmod +x "$K3DM_OSASCRIPT_BIN"
  [[ "$(command -v security)" == "$STUB_DIR/security" ]] || false
  [[ "$K3DM_OSASCRIPT_BIN" == "$BATS_TEST_TMPDIR/"* && -x "$K3DM_OSASCRIPT_BIN" ]] || false
  printf '%s' '+15550100' > "$STUB_DIR/security_out"
  : > "$STUB_DIR/security_err"
  printf 0 > "$STUB_DIR/security_status"
  : > "$STUB_DIR/osa_out"
  : > "$STUB_DIR/osa_err"
  printf 0 > "$STUB_DIR/osa_status"
}

send_message() {
  printf '%s' "$1" | "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT" > "$STUB_DIR/stdout" 2> "$STUB_DIR/stderr"
}

@test "imessage-notify: number only in the environment, text only as an argument" {
  message='" \'$'\n''$(touch "$BATS_TEST_TMPDIR/x") " & (do shell script "touch $BATS_TEST_TMPDIR/y") & "'
  run send_message "$message"
  [[ "$status" -eq 0 ]] || false
  [[ "$(cat "$STUB_DIR/argc")" == 2 ]] || false
  [[ "$(cat "$STUB_DIR/arg1")" == - ]] || false
  printf '%s' "$message" > "$STUB_DIR/expected_message"
  cmp -s "$STUB_DIR/expected_message" "$STUB_DIR/arg2"
  if grep -F '+15550100' "$STUB_DIR"/arg*; then false; fi
  [[ "$(cat "$STUB_DIR/env_to")" == '+15550100' ]] || false
  cat > "$STUB_DIR/expected_script" <<'OSA'
on run argv
  set toAddr to system attribute "K3DM_IMSG_TO"
  with timeout of 30 seconds
    tell application "Messages"
      set svc to 1st account whose service type = iMessage
      send (item 1 of argv) to participant toAddr of svc
    end tell
  end timeout
end run
OSA
  cmp -s "$STUB_DIR/expected_script" "$STUB_DIR/script"
  if grep -F '+15550100' "$STUB_DIR/script"; then false; fi
  if grep -F '$(touch' "$STUB_DIR/script"; then false; fi
  [[ ! -e "$BATS_TEST_TMPDIR/x" && ! -e "$BATS_TEST_TMPDIR/y" ]] || false
  [[ ! -s "$STUB_DIR/stdout" && ! -s "$STUB_DIR/stderr" ]] || false
}

@test "imessage-notify: missing recipient, empty message and failed send are one fixed line" {
  printf '%s\n' 'security: SecKeychainSearchCopyNext: not found' > "$STUB_DIR/security_err"
  printf 44 > "$STUB_DIR/security_status"
  run send_message hello
  [[ "$status" -eq 1 ]] || false
  [[ "$(cat "$STUB_DIR/stderr")" == 'k3dm-imessage-notify: recipient not configured' ]] || false
  [[ $(wc -l < "$STUB_DIR/stderr") -eq 1 && ! -s "$STUB_DIR/stdout" && ! -e "$STUB_DIR/argc" ]] || false
  : > "$STUB_DIR/security_out"
  : > "$STUB_DIR/security_err"
  printf 0 > "$STUB_DIR/security_status"
  run send_message hello
  [[ "$status" -eq 1 ]] || false
  [[ "$(cat "$STUB_DIR/stderr")" == 'k3dm-imessage-notify: recipient not configured' ]] || false
  [[ $(wc -l < "$STUB_DIR/stderr") -eq 1 && ! -s "$STUB_DIR/stdout" && ! -e "$STUB_DIR/argc" ]] || false
  run send_message ''
  [[ "$status" -eq 2 ]] || false
  [[ "$(cat "$STUB_DIR/stderr")" == 'k3dm-imessage-notify: empty message' ]] || false
  [[ $(wc -l < "$STUB_DIR/stderr") -eq 1 && ! -s "$STUB_DIR/stdout" && ! -e "$STUB_DIR/argc" ]] || false
  printf '%s' '+15550100' > "$STUB_DIR/security_out"
  printf '%s' '+15550100' > "$STUB_DIR/osa_out"
  printf '%s' '+15550100' > "$STUB_DIR/osa_err"
  printf 1 > "$STUB_DIR/osa_status"
  run send_message hello
  [[ "$status" -eq 1 ]] || false
  [[ "$(cat "$STUB_DIR/stderr")" == 'k3dm-imessage-notify: send failed' ]] || false
  [[ $(wc -l < "$STUB_DIR/stderr") -eq 1 && ! -s "$STUB_DIR/stdout" ]] || false
  printf 0 > "$STUB_DIR/osa_status"
  run send_message hello
  [[ "$status" -eq 0 && ! -s "$STUB_DIR/stdout" && ! -s "$STUB_DIR/stderr" ]] || false
}
