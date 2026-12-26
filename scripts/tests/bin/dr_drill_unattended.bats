#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  export HOME="$BATS_TEST_TMPDIR/home" TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$HOME" "$TMPDIR"
  [[ "$HOME" == "$BATS_TEST_TMPDIR/home" ]]
  export DR_DRILL_CMD="$BATS_TEST_TMPDIR/drill"
  export RESULT_DIR="$HOME/.k3dm/dr-drill"
}

@test "U1: passing drill result remains the only result" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
printf '{"run_timestamp":"20261226T010204Z"}\n' > "$HOME/.k3dm/dr-drill/20261226T010204Z.json"
exit 0
STUB
  chmod +x "$DR_DRILL_CMD"
  run bin/dr-drill-unattended
  [ "$status" -eq 0 ]
  [ "$(find "$RESULT_DIR" -maxdepth 1 -name '*.json' | wc -l | tr -d ' ')" -eq 1 ]
}

@test "U2: timeout leaves a refusal result with time limit" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
sleep 20
STUB
  chmod +x "$DR_DRILL_CMD"
  export DR_DRILL_TIME_LIMIT_S=1 DR_DRILL_KILL_AFTER_S=1
  run bin/dr-drill-unattended
  [ "$status" -eq 124 ]
  [ "$(jq -r .refused "$RESULT_DIR"/*.json)" = 'time limit' ]
}

@test "U3: a refusal before the drill trap leaves its ERROR reason" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
echo 'ERROR: drill must run on m2-air.local' >&2
exit 2
STUB
  chmod +x "$DR_DRILL_CMD"
  run bin/dr-drill-unattended
  [ "$status" -eq 2 ]
  [ "$(jq -r .refused "$RESULT_DIR"/*.json)" = 'ERROR: drill must run on m2-air.local' ]
}

@test "U4: held lock exit 75 creates no result" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
exit 75
STUB
  chmod +x "$DR_DRILL_CMD"
  run bin/dr-drill-unattended
  [ "$status" -eq 75 ]
  [ "$(find "$RESULT_DIR" -maxdepth 1 -name '*.json' | wc -l | tr -d ' ')" -eq 0 ]
}

@test "U5: drill gets closed stdin and unattended environment overrides audit" {
  export DR_DRILL_CREDENTIAL_POLICY=audit
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
[[ ! -t 0 ]] || exit 10
if IFS= read -r answer; then exit 14; fi
[[ "$DR_DRILL_UNATTENDED" == 1 && "$DR_DRILL_REPLACE" == 1 ]] || exit 11
[[ "$DR_DRILL_CREDENTIAL_POLICY" == enforce ]] || exit 12
[[ "$GIT_TERMINAL_PROMPT" == 0 && "$GIT_SSH_COMMAND" == *BatchMode=yes* ]] || exit 13
exit 0
STUB
  chmod +x "$DR_DRILL_CMD"
  run bash -c 'printf "yes\n" | bin/dr-drill-unattended'
  [ "$status" -eq 0 ]
}

@test "U6: wrapper refusal includes fields accepted by publisher schema" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
echo 'ERROR: no start' >&2
exit 2
STUB
  chmod +x "$DR_DRILL_CMD"
  run bin/dr-drill-unattended
  [ "$status" -eq 2 ]
  jq -e '(.run_timestamp|type == "string") and (.refused|type == "string" and length > 0) and (.success == false) and (.checks|length == 0)' "$RESULT_DIR"/*.json
}

@test "U7: child retaining output file does not hold wrapper open" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
sleep 30 &
exit 0
STUB
  chmod +x "$DR_DRILL_CMD"
  run timeout 3 bin/dr-drill-unattended
  [ "$status" -eq 0 ]
}

@test "U8: quoted and escaped refusal reason is valid JSON" {
  cat > "$DR_DRILL_CMD" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' 'ERROR: says "no" and path \\tmp' >&2
exit 2
STUB
  chmod +x "$DR_DRILL_CMD"
  run bin/dr-drill-unattended
  [ "$status" -eq 2 ]
  jq -e '.refused|contains("\"no\"") and contains("\\tmp")' "$RESULT_DIR"/*.json
}
