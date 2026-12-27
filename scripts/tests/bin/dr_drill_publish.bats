#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  export STUB_BIN="$BATS_TEST_TMPDIR/bin" HOME="$BATS_TEST_TMPDIR/home"
  export LOG="$BATS_TEST_TMPDIR/calls.log" SSH_MODE=good PUBLISHED_RESULT="$BATS_TEST_TMPDIR/published.json"
  mkdir -p "$STUB_BIN" "$HOME"
  : > "$LOG"
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
printf 'ssh %s\n' "$*" >> "$LOG"
if [[ "$SSH_MODE" == malicious ]]; then
  printf '%s\n' "x'; touch pwned; '.json"
elif [[ "${@: -1}" == cd\ * ]]; then
  printf '%s\n' './20261009T120000Z.json'
else
  printf '%s\n' '{"run_timestamp":"20261009T120000Z","export":"20261009T110000Z","success":true,"rto_seconds":42,"rpo_seconds":3600,"checks":{"V0":true,"V1":true,"V2":true,"V3":true,"V4":true,"V5":true,"V6":true,"V7":true}}'
fi
STUB
  cat > "$STUB_BIN/git" <<'STUB'
#!/usr/bin/env bash
printf 'git %s prompt=%s ssh=%s\n' "$*" "${GIT_TERMINAL_PROMPT:-unset}" "${GIT_SSH_COMMAND:-unset}" >> "$LOG"
if [[ "${1:-}" == clone ]]; then
  dest="${@: -1}"
  mkdir -p "$dest/results"
  [[ ! -f "$PUBLISHED_RESULT" ]] || cp "$PUBLISHED_RESULT" "$dest/results/20261009T120000Z.json"
fi
if [[ "${1:-}" == push && "${GIT_PUSH_FAIL:-0}" == 1 ]]; then exit 1; fi
if [[ "${1:-}" == push ]]; then cp "$PWD"/results/20261009T120000Z.json "$PUBLISHED_RESULT" 2>/dev/null || true; fi
exit 0
STUB
  cat > "$STUB_BIN/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "$LOG"
for arg in "$@"; do [[ "$arg" == @* ]] && cat "${arg#@}" >> "$LOG"; done
[[ "${CURL_FAIL:-0}" == 1 ]] && exit 1
exit 0
STUB
  chmod +x "$STUB_BIN"/*
  export PATH="$STUB_BIN:$PATH" K3DM_HUB_DATA_REPO=stub-repo K3DM_DR_DRILL_HOST=m2jump
}

@test "dr drill publish: reads M2, commits results, then pushes all metrics" {
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  grep -q 'git clone.*--branch results' "$LOG"
  grep -q 'prompt=0 ssh=ssh -o BatchMode=yes -o ConnectTimeout=15' "$LOG"
  grep -q 'git.*results/20261009T120000Z.json' "$LOG"
  grep -q 'git push origin results' "$LOG"
  grep -q -- '--request PUT' "$LOG"
  grep -q -- '--connect-timeout 10 --max-time 30' "$LOG"
  grep -q 'http://localhost:19094/metrics/job/k3dm-dr-drill' "$LOG"
  [ "$(grep -n 'git push origin results' "$LOG" | cut -d: -f1)" -lt "$(grep -n '^curl ' "$LOG" | cut -d: -f1)" ]
  expected="$(python3 -c 'import datetime; print(int(datetime.datetime.strptime("20261009T120000Z", "%Y%m%dT%H%M%SZ").replace(tzinfo=datetime.timezone.utc).timestamp()))')"
  grep -q "k3dm_dr_drill_last_run_timestamp_seconds $expected" "$LOG"
  for check in V0 V1 V2 V3 V4 V5 V6 V7; do grep -q "check=\\\"$check\\\"" "$LOG"; done
  grep -q 'ssh .* cat -- .k3dm/dr-drill/20261009T120000Z.json' "$LOG"
}

@test "dr drill publish: a listing outside the result directory is refused" {
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
printf 'ssh %s\n' "$*" >> "$LOG"
if [[ "${@: -1}" == cd\ * ]]; then printf '%s\n' './sub/20261009T120000Z.json'; else printf '%s\n' '{}'; fi
STUB
  chmod +x "$STUB_BIN/ssh"
  run bin/dr-drill-publish
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing unexpected M2 result path"* ]]
  [ "$(grep -c ' cat -- ' "$LOG" || true)" -eq 0 ]
}

@test "P1: the same result retries metrics, including after a failed send" {
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  : > "$LOG"
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  [[ "$output" == *'already published: 20261009T120000Z'* ]]
  [ "$(grep -c '^curl ' "$LOG")" -eq 1 ]
  rm -f "$PUBLISHED_RESULT"
  export CURL_FAIL=1
  run bin/dr-drill-publish
  [ "$status" -eq 1 ]
  unset CURL_FAIL
  : > "$LOG"
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  [[ "$output" == *'already published: 20261009T120000Z'* ]]
  [ "$(grep -c '^curl ' "$LOG")" -eq 1 ]
}

@test "P2: different bytes for an existing stamp are refused unchanged" {
  printf '%s\n' different > "$PUBLISHED_RESULT"
  cp "$PUBLISHED_RESULT" "$BATS_TEST_TMPDIR/before"
  run bin/dr-drill-publish
  [ "$status" -eq 1 ]
  cmp -s "$PUBLISHED_RESULT" "$BATS_TEST_TMPDIR/before"
  [[ "$output" == *'result already exists with different bytes'* ]]
  [ "$(grep -c '^curl ' "$LOG" || true)" -eq 0 ]
}

@test "dr drill publish: identical result skips commit and pushes metrics with PUT" {
  cat > "$STUB_BIN/git" <<'STUB'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >> "$LOG"
if [[ "${1:-}" == clone ]]; then
  dest="${@: -1}"
  mkdir -p "$dest/results"
  printf '%s\n' '{"run_timestamp":"20261009T120000Z","export":"20261009T110000Z","success":true,"rto_seconds":42,"rpo_seconds":3600,"checks":{"V0":true,"V1":true,"V2":true,"V3":true,"V4":true,"V5":true,"V6":true,"V7":true}}' > "$dest/results/20261009T120000Z.json"
fi
STUB
  chmod +x "$STUB_BIN/git"
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  [ "$(grep -c '^git commit' "$LOG" || true)" -eq 0 ]
  grep -q '^curl .*--request PUT' "$LOG"
  grep -q 'k3dm_dr_drill_success 1' "$LOG"
}

@test "dr drill publish: same timestamp with different bytes refuses without sending metrics" {
  cat > "$STUB_BIN/git" <<'STUB'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >> "$LOG"
if [[ "${1:-}" == clone ]]; then dest="${@: -1}"; mkdir -p "$dest/results"; printf other > "$dest/results/20261009T120000Z.json"; fi
STUB
  chmod +x "$STUB_BIN/git"
  run bin/dr-drill-publish
  [ "$status" -ne 0 ]
  [[ "$output" == *'result already exists with different bytes'* ]]
  [ "$(grep -c '^git push' "$LOG" || true)" -eq 0 ]
  [ "$(grep -c '^curl ' "$LOG" || true)" -eq 0 ]
}

@test "dr drill publish: invalid schema refuses before git" {
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
if [[ "${@: -1}" == cd\ * ]]; then printf '%s\n' './20261009T120000Z.json'; else printf '%s\n' '{"run_timestamp":"20261009T120000Z","success":"true","rto_seconds":1,"rpo_seconds":1,"checks":{}}'; fi
STUB
  chmod +x "$STUB_BIN/ssh"
  run bin/dr-drill-publish
  [ "$status" -ne 0 ]
  [ "$(grep -c '^git ' "$LOG" || true)" -eq 0 ]
}

@test "dr drill publish: unexpected M2 filename is refused before second ssh" {
  export SSH_MODE=malicious
  run bin/dr-drill-publish
  [ "$status" -ne 0 ]
  [ "$(grep -c '^ssh ' "$LOG" || true)" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
}

@test "dr drill publish: Pushgateway failure is reported after git push" {
  export CURL_FAIL=1
  run bin/dr-drill-publish
  [ "$status" -ne 0 ]
  [[ "$output" == *"metrics push failed"* ]]
  grep -q 'git push origin results' "$LOG"
}

@test "P3: refusal is published, while invalid refusal and empty checks are rejected" {
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
printf 'ssh %s\n' "$*" >> "$LOG"
if [[ "${@: -1}" == cd\ * ]]; then printf '%s\n' './20261009T120000Z.json'; else printf '%s\n' '{"run_timestamp":"20261009T120000Z","success":false,"rto_seconds":0,"rpo_seconds":0,"checks":{},"refused":"ERROR: unavailable"}'; fi
STUB
  chmod +x "$STUB_BIN/ssh"
  run bin/dr-drill-publish
  [ "$status" -eq 0 ]
  grep -q 'k3dm_dr_drill_success 0' "$LOG"

  for invalid in '{"run_timestamp":"20261009T120000Z","success":true,"rto_seconds":0,"rpo_seconds":0,"checks":{},"refused":"no"}' '{"run_timestamp":"20261009T120000Z","success":false,"rto_seconds":0,"rpo_seconds":0,"checks":{}}'; do
    cat > "$STUB_BIN/ssh" <<STUB
#!/usr/bin/env bash
if [[ "\${@: -1}" == cd\\ * ]]; then printf '%s\\n' './20261009T120000Z.json'; else printf '%s\\n' '$invalid'; fi
STUB
    chmod +x "$STUB_BIN/ssh"
    : > "$LOG"
    run bin/dr-drill-publish
    [ "$status" -ne 0 ]
    [ "$(grep -c '^git ' "$LOG" || true)" -eq 0 ]
  done
}

@test "P4: missing M2 folder is clear and git is noninteractive" {
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
printf 'M2 has no result JSON\n'
STUB
  chmod +x "$STUB_BIN/ssh"
  run bin/dr-drill-publish
  [ "$status" -eq 1 ]
  [[ "$output" == *'M2 has no result JSON'* ]]
  [ "$(grep -c '^git ' "$LOG" || true)" -eq 0 ]
}

@test "dr drill publish: M2 authentication failure is actionable and stops publishing" {
  cat > "$STUB_BIN/ssh" <<'STUB'
#!/usr/bin/env bash
printf 'ssh %s\n' "$*" >> "$LOG"
printf '%s\n' 'Permission denied (publickey,password,keyboard-interactive).' >&2
exit 255
STUB
  cat > "$STUB_BIN/ssh-add" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' '256 SHA256:fixtureFingerprint example@host (ED25519)'
STUB
  chmod +x "$STUB_BIN/ssh" "$STUB_BIN/ssh-add"
  run bin/dr-drill-publish
  [ "$status" -eq 1 ]
  [[ "$output" == *"cannot authenticate to m2jump"* ]]
  [[ "$output" == *"SHA256:fixtureFingerprint"* ]]
  [[ "$output" == *"ssh-copy-id -i ~/.ssh/id_ed25519.pub m2jump"* ]]
  [ "$(grep -c '^git clone\|^git push\|^curl ' "$LOG" || true)" -eq 0 ]
}

@test "dr drill publish: SSH options do not weaken authentication or write authorized_keys" {
  run grep -Eq 'StrictHostKeyChecking=no|PasswordAuthentication' bin/dr-drill-publish
  [ "$status" -ne 0 ]
  run grep -Eq '(^|[[:space:]])(>>?|tee)[[:space:]].*authorized_keys|authorized_keys[[:space:]]+(>>?|tee)' bin/dr-drill-publish
  [ "$status" -ne 0 ]

  cp bin/dr-drill-publish "$BATS_TEST_TMPDIR/dr-drill-publish"
  printf '\n%s\n' 'StrictHostKeyChecking=no' >> "$BATS_TEST_TMPDIR/dr-drill-publish"
  run grep -Eq 'StrictHostKeyChecking=no|PasswordAuthentication' "$BATS_TEST_TMPDIR/dr-drill-publish"
  [ "$status" -eq 0 ]
}
