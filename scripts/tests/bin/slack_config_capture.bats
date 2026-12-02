#!/usr/bin/env bats
# Fixture shape follows Slack's apps.manifest.export response (ok + manifest.settings); synthetic values.
# Replace with a redacted real capture after the first live `events` run (plan v1.47.0 slack-agent-dispatch P3).

setup() {
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export CALLS="$BATS_TEST_TMPDIR/calls" FIXTURE="$PWD/scripts/tests/fixtures/slack-manifest-export.json"
  : > "$CALLS"
  cat > "$STUB/security" <<'STUBEOF'
#!/usr/bin/env bash
echo "security $*" >> "$CALLS"
if [[ "$1" == find-generic-password ]]; then
  case " $* " in *" k3dm-slack-config-token "*) printf 'stub-access-value-STUBACCESSTOKEN' ;; *" k3dm-slack-config-refresh-token "*) printf 'stub-refresh-value-STUBREFRESHTOKEN' ;; esac
  exit 0
fi
cat >> "$CALLS"
STUBEOF
  cat > "$STUB/curl" <<'STUBEOF'
#!/usr/bin/env bash
echo "curl $*" >> "$CALLS"
cat > /dev/null
cat "$FIXTURE"
STUBEOF
  chmod +x "$STUB/security" "$STUB/curl"
  export PATH="$STUB:$PATH"
  [ "$(command -v security)" = "$STUB/security" ]
  [ "$(command -v curl)" = "$STUB/curl" ]
}

@test "events prints only the event and interactivity settings, query and fragment stripped" {
  run bin/k3dm-slack-config-capture events
  [ "$status" -eq 0 ]
  line="$(printf '%s\n' "$output" | sed -n 's/^event settings: //p')"
  [ "$(jq -r '.event_request_url' <<<"$line")" = "https://relay.example.test/slack/events" ]
  [ "$(jq -r '.interactivity_url' <<<"$line")" = "https://relay.example.test/slack/interactivity" ]
  [ "$(jq -c '.bot_events' <<<"$line")" = '["app_mention","message.channels"]' ]
  [ "$(jq -c 'keys' <<<"$line")" = '["bot_events","error","event_request_url","interactivity_enabled","interactivity_url","ok","socket_mode","user_events"]' ]
  [[ "$output" != *STUBQUERY* && "$output" != *stub-app* && "$output" != *chat:write* ]]
}

@test "events never shows a token, never writes the Keychain, never rotates" {
  run bin/k3dm-slack-config-capture events
  [ "$status" -eq 0 ]
  [[ "$output" != *STUBACCESSTOKEN* && "$output" != *STUBREFRESHTOKEN* ]]
  run grep -c 'apps.manifest.export' "$CALLS"
  [ "$output" -ge 1 ]
  run grep -E 'tooling.tokens.rotate|add-generic-password| -i' "$CALLS"
  [ "$status" -eq 1 ]
}

@test "positive control: rotate mode does call rotate (the stub records it)" {
  run bin/k3dm-slack-config-capture rotate
  grep -q 'tooling.tokens.rotate' "$CALLS"
}

@test "unknown mode exits 2 before reading the Keychain or calling Slack" {
  run bin/k3dm-slack-config-capture evnets
  [ "$status" -eq 2 ]
  [[ "$output" == *usage* ]]
  [ ! -s "$CALLS" ]
}
