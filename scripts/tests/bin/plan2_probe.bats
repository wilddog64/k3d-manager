#!/usr/bin/env bats
# Slack API shapes (chat.postMessage, conversations.history/replies) are synthetic stand-ins; replace with redacted
# real captures after the first live p1/p2 runs (plan v1.47.0 slack-agent-dispatch P1/P2).

setup() {
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB" "$BATS_TEST_TMPDIR/home"
  export CALLS="$BATS_TEST_TMPDIR/calls" BODIES="$BATS_TEST_TMPDIR/bodies" HOME="$BATS_TEST_TMPDIR/home"
  export SLACK_CHANNEL_ID=C0STUBCHAN K3DM_SLACK_API=https://slack.stub.test/api
  : > "$CALLS"; : > "$BODIES"
  cat > "$STUB/security" <<'S'
#!/usr/bin/env bash
echo "security $*" >> "$CALLS"; printf 'stub-bot-value-STUBBOTSECRET'
S
  cat > "$STUB/curl" <<'S'
#!/usr/bin/env bash
echo "curl $*" >> "$CALLS"
hdr="$(cat)"; [[ "$hdr" == *STUBBOTSECRET* ]] && echo "auth-on-stdin" >> "$CALLS"
for a in "$@"; do last="$a"; done
for ((i = 1; i <= $#; i++)); do [[ "${!i}" == --data-binary ]] && { j=$((i + 1)); printf '%s\n' "${!j}" >> "$BODIES"; }; done
case "$*" in
  *chat.postMessage*) if grep -q thread_ts <<<"$*$(tail -1 "$BODIES")"; then echo '{"ok":true,"ts":"200.2","message":{"thread_ts":"100.1"}}'; else echo '{"ok":true,"ts":"100.1"}'; fi ;;
  *conversations.history*) echo '{"ok":true,"messages":[{"ts":"3.0","text":"codex dispatch <http://docs/plans/x.md|docs/plans/x.md> model=gpt-6.1-terra"},{"ts":"2.0","text":"unrelated chatter"},{"ts":"1.0","text":"parent","reply_count":2}]}' ;;
  *conversations.replies*) echo '{"ok":true,"messages":[{"ts":"1.0","text":"parent"},{"ts":"1.1","text":"Codex dispatch docs/plans/x.md model=gpt-6.1-terra"},{"ts":"1.2","text":"private note"}]}' ;;
esac
S
  cat > "$STUB/launchctl" <<'S'
#!/usr/bin/env bash
echo "launchctl $*" >> "$CALLS"
if [[ "$1" == bootstrap ]]; then r="$(jq -r '.ProgramArguments[1]' "$3")"; /bin/bash "$r"; fi
exit 0
S
  cat > "$STUB/plutil" <<'S'
#!/usr/bin/env bash
echo "plutil $*" >> "$CALLS"
[[ "$1 $2 $3" == "-convert xml1 -o" && "$5" == - ]] || exit 9
cat > "$4"
S
  for t in agy codex; do printf '#!/usr/bin/env bash\necho "%s $*" >> "$CALLS"; exit 0\n' "$t" > "$STUB/$t"; done
  chmod +x "$STUB"/*
  export PATH="$STUB:$PATH" K3DM_PLUTIL="$STUB/plutil"
  [ "$(command -v curl)" = "$STUB/curl" ]; [ "$(command -v launchctl)" = "$STUB/launchctl" ]
}

@test "p1 posts a parent, then a threaded card whose buttons the Worker accepts" {
  run bin/k3dm-plan2-probe p1
  [ "$status" -eq 0 ]
  [ "$(grep -c chat.postMessage "$CALLS")" -eq 2 ]
  card="$(sed -n 2p "$BODIES")"
  [ "$(jq -r .thread_ts <<<"$card")" = "100.1" ]
  [ "$(jq -r '.blocks[1].elements | map(.action_id) | join(",")' <<<"$card")" = "hermes_approve,hermes_deny" ]
  v="$(jq -r '.blocks[1].elements[1].value' <<<"$card")"
  [[ "$v" =~ ^c[0-9]+-[0-9a-f]{8}\|[0-9a-f]{16}$ ]]
  [[ "$output" == *"threaded\":true"* && "$output" == *"press Deny"* ]]
}

@test "p1 keeps the bot token out of output and argv; it goes on stdin" {
  run bin/k3dm-plan2-probe p1
  [[ "$output" != *STUBBOTSECRET* ]]
  run grep -c 'auth-on-stdin' "$CALLS"; [ "$output" -eq 2 ]
  run grep '^curl .*STUBBOTSECRET' "$CALLS"; [ "$status" -eq 1 ]
}

@test "p2 prints only codex dispatch texts, top-level and in threads" {
  run bin/k3dm-plan2-probe p2
  [ "$status" -eq 0 ]
  [ "$(grep -c '"where":"top-level"' <<<"$output")" -eq 1 ]
  [ "$(grep -c '"where":"thread"' <<<"$output")" -eq 1 ]
  [[ "$output" == *'<http://docs/plans/x.md|docs/plans/x.md>'* ]]
  [[ "$output" != *unrelated* && "$output" != *"private note"* && "$output" != *STUBBOTSECRET* ]]
}

@test "p4 reports exit codes from the launchd run and removes its agent" {
  git init -q "$BATS_TEST_TMPDIR/repo"
  K3DM_PROBE_PATH="$STUB:/usr/bin:/bin" K3DM_PROBE_REPO="$BATS_TEST_TMPDIR/repo" K3DM_PROBE_WAIT=5 run bin/k3dm-plan2-probe p4
  [ "$status" -eq 0 ]
  [[ "$output" == *agy_models_rc=0* && "$output" == *codex_version_rc=0* && "$output" == *git_ls_remote_origin_rc=* ]]
  grep -q 'agy models' "$CALLS"; grep -q 'codex --version' "$CALLS"
  grep -q '^launchctl bootout' "$CALLS"
  grep -q '^plutil -convert xml1 -o .*com.k3d-manager.plan2-probe.plist -$' "$CALLS"
  grep -q '^launchctl bootstrap gui/[0-9]* .*com.k3d-manager.plan2-probe.plist$' "$CALLS"
  [ ! -e "$HOME/Library/LaunchAgents/com.k3d-manager.plan2-probe.plist" ]
  [ ! -e "$HOME/.local/state/k3dm/plan2-probe/run.sh" ]
}

@test "positive control: p4 reports a failing tool as a non-zero code" {
  printf '#!/usr/bin/env bash\nexit 7\n' > "$STUB/agy"
  git init -q "$BATS_TEST_TMPDIR/repo"
  K3DM_PROBE_PATH="$STUB:/usr/bin:/bin" K3DM_PROBE_REPO="$BATS_TEST_TMPDIR/repo" K3DM_PROBE_WAIT=5 run bin/k3dm-plan2-probe p4
  [[ "$output" == *agy_models_rc=7* ]]
}

@test "unknown mode exits 2 before any Keychain read or network call" {
  run bin/k3dm-plan2-probe p3
  [ "$status" -eq 2 ]; [[ "$output" == *usage* ]]
  [ ! -s "$CALLS" ]
}
