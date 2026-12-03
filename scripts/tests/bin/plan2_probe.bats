#!/usr/bin/env bats
# Slack API shapes (chat.postMessage, conversations.history/replies) are synthetic stand-ins; replace with redacted
# real captures after the first live p1/p2 runs (plan v1.47.0 slack-agent-dispatch P1/P2).

setup() {
  STUB="$BATS_TEST_TMPDIR/bin"; GIT_STUB="$BATS_TEST_TMPDIR/git-bin"; mkdir -p "$STUB" "$GIT_STUB" "$BATS_TEST_TMPDIR/home" "$BATS_TEST_TMPDIR/repo/.git/objects" "$BATS_TEST_TMPDIR/repo/.git/refs/remotes/origin"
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
if [[ "$1" == bootstrap ]]; then
  r="$(jq -r '.ProgramArguments[1]' "$3")"
  if [[ "${P4B_BOOTSTRAP_FAIL:-0}" == 1 ]]; then exit 1; fi
  if [[ "${P4B_BLOCK:-0}" == 1 ]]; then sleep 2; exit 0; fi
  if [[ "${P4B_TIMEOUT:-0}" != 1 ]]; then
    env -i CALLS="$CALLS" GIT_LOG="$GIT_LOG" FETCH_LOG="$FETCH_LOG" EXPECTED_REPO="$EXPECTED_REPO" GIT_SCHEME="${GIT_SCHEME:-https}" GIT_FAIL="${GIT_FAIL:-0}" GIT_ZERO="${GIT_ZERO:-0}" SSH_AUTH_SOCK="" PATH="$(jq -r '.EnvironmentVariables.PATH // empty' "$3")" K3DM_REPO_ROOT="$(jq -r '.EnvironmentVariables.K3DM_REPO_ROOT // empty' "$3")" GIT_SSH_COMMAND="$(jq -r '.EnvironmentVariables.GIT_SSH_COMMAND // empty' "$3")" GIT_TERMINAL_PROMPT="$(jq -r '.EnvironmentVariables.GIT_TERMINAL_PROMPT // empty' "$3")" K3DM_PROBE_OUT="$(jq -r '.EnvironmentVariables.K3DM_PROBE_OUT // empty' "$3")" /bin/bash "$r"
  fi
fi
exit 0
S
  cat > "$STUB/plutil" <<'S'
#!/usr/bin/env bash
echo "plutil $*" >> "$CALLS"
if [[ "$1" == -extract ]]; then
  key="${2#EnvironmentVariables.}"; jq -er --arg k "$key" '.EnvironmentVariables[$k] // empty' "$6"
elif [[ "$1 $2 $3" == "-convert xml1 -o" && "$5" == - ]]; then cat > "$4"
else exit 9; fi
S
  cat > "$GIT_STUB/git" <<'S'
#!/usr/bin/env bash
printf 'PATH=%s|SSH=%s|PROMPT=%s|C=%s|ARGS=%s\n' "$PATH" "${GIT_SSH_COMMAND:-}" "${GIT_TERMINAL_PROMPT:-}" "${2:-}" "$*" >> "$GIT_LOG"
[[ "$1" == -C && "$2" == "$EXPECTED_REPO" ]] || exit 99
shift 2
[[ "${GIT_FAIL:-0}" != 1 ]] || exit 128
case "$1" in
  --version) echo 'git version 2.56.1' ;;
  remote) [[ "${GIT_SCHEME:-https}" == ssh ]] && echo 'git@github.com:o/r.git' || echo 'https://user:STUBCRED@host/STUBREPO.git' ;;
  ls-remote) [[ "${GIT_ZERO:-0}" == 1 ]] || { printf 'a refs/heads/k3d-manager-v9.9.9-STUBBRANCH\nb refs/heads/k3d-manager-v8.8.8-STUBBRANCH\n'; echo STUBMARKER >&2; } ;;
  fetch) echo "$*" >> "$FETCH_LOG" ;;
  config) echo '+refs/heads/*:refs/remotes/origin/*' ;;
  rev-parse) echo .git ;;
esac
S
  for t in agy codex; do printf '#!/usr/bin/env bash\necho "%s $*" >> "$CALLS"; exit 0\n' "$t" > "$STUB/$t"; done
  chmod +x "$STUB"/* "$GIT_STUB/git"
  export PATH="$STUB:$PATH" K3DM_PLUTIL="$STUB/plutil"
  git init -q "$BATS_TEST_TMPDIR/repo"
  export GIT_LOG="$BATS_TEST_TMPDIR/git.log" FETCH_LOG="$BATS_TEST_TMPDIR/fetch.log" EXPECTED_REPO="$BATS_TEST_TMPDIR/repo"
  export K3DM_WEBHOOK_PLIST="$BATS_TEST_TMPDIR/webhook.plist"
  jq -n --arg p "$GIT_STUB:/usr/bin:/bin:/marker" --arg r "$EXPECTED_REPO" '{EnvironmentVariables:{PATH:$p,K3DM_REPO_ROOT:$r}}' > "$K3DM_WEBHOOK_PLIST"
  : > "$GIT_LOG"; : > "$FETCH_LOG"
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

@test "p4b passes only webhook settings to launchd and reports safe results" {
  K3DM_PROBE_WAIT=2 run bin/k3dm-plan2-probe p4b
  [ "$status" -eq 0 ]
  for line in git_version=2.56.1 origin_scheme=https ssh_auth_sock=unset ls_remote_heads_rc=0 release_heads=2 fetch_dry_run_rc=0 tracking_refspec=wildcard objects_writable=1 done; do
    [[ "$output" == *"$line"* ]]
  done
  [[ "$output" =~ ssh_add_l_rc=[0-9]+ ]]
  [[ "$output" != *STUBCRED* && "$output" != *STUBREPO* && "$output" != *STUBBRANCH* && "$output" != *STUBMARKER* ]]
  grep -Fq "PATH=$GIT_STUB:/usr/bin:/bin:/marker|SSH=/usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=8 -o UseKeychain=yes|PROMPT=0|C=$EXPECTED_REPO" "$GIT_LOG"
  grep -q 'ls-remote --heads origin k3d-manager-v\*' "$GIT_LOG"
  [ "$(grep -c -- 'fetch --dry-run origin' "$GIT_LOG")" -eq 1 ]
  [ ! -e "$HOME/.local/state/k3dm/plan2-probe/com.k3d-manager.plan2-probe-p4b.plist" ]
  [ ! -e "$HOME/.local/state/k3dm/plan2-probe/run-p4b.sh" ]
  [ ! -e "$HOME/.local/state/k3dm/plan2-probe/out-p4b.txt" ]
}

@test "p4b counts zero heads and supports ssh origin" {
  GIT_SCHEME=ssh K3DM_PROBE_WAIT=2 run bin/k3dm-plan2-probe p4b
  [ "$status" -eq 0 ]; [[ "$output" == *origin_scheme=ssh* && "$output" == *release_heads=2* && "$output" == *done* ]]
  GIT_ZERO=1 K3DM_PROBE_WAIT=2 run bin/k3dm-plan2-probe p4b
  [ "$status" -eq 0 ]; [[ "$output" == *release_heads=0* && "$output" == *ls_remote_heads_rc=0* && "$output" == *done* ]]
}

@test "p4b reports failing git codes and never fetches without dry-run" {
  GIT_FAIL=1 K3DM_PROBE_WAIT=2 run bin/k3dm-plan2-probe p4b
  [ "$status" -eq 0 ]; [[ "$output" == *ls_remote_heads_rc=128* && "$output" == *fetch_dry_run_rc=128* && "$output" == *done* ]]
  grep -q 'fetch --dry-run origin' "$GIT_LOG"
}

@test "p4b rejects missing plist, empty key and non-git root before launchctl" {
  mv "$K3DM_WEBHOOK_PLIST" "$K3DM_WEBHOOK_PLIST.saved"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
  mv "$K3DM_WEBHOOK_PLIST.saved" "$K3DM_WEBHOOK_PLIST"
  jq 'del(.EnvironmentVariables.PATH)' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
  jq --arg p "$GIT_STUB:/usr/bin:/bin:/marker" '.EnvironmentVariables.PATH=$p' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  jq '.EnvironmentVariables.PATH=""' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
  jq 'del(.EnvironmentVariables.K3DM_REPO_ROOT)' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
  jq '.EnvironmentVariables.PATH="/usr/bin:/bin" | .EnvironmentVariables.K3DM_REPO_ROOT=""' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
  jq --arg r "$BATS_TEST_TMPDIR/not-repo" '.EnvironmentVariables.PATH="/usr/bin:/bin" | .EnvironmentVariables.K3DM_REPO_ROOT=$r' "$K3DM_WEBHOOK_PLIST" > "$K3DM_WEBHOOK_PLIST.tmp"; mv "$K3DM_WEBHOOK_PLIST.tmp" "$K3DM_WEBHOOK_PLIST"
  run bin/k3dm-plan2-probe p4b; [ "$status" -eq 1 ]; [ "$(grep -c '^launchctl ' "$CALLS")" -eq 0 ]
}

@test "p4b cleans up after bootstrap failure and timeout" {
  P4B_BOOTSTRAP_FAIL=1 K3DM_PROBE_WAIT=1 run bin/k3dm-plan2-probe p4b
  [ "$status" -ne 0 ]
  for f in "$HOME/.local/state/k3dm/plan2-probe/com.k3d-manager.plan2-probe-p4b.plist" "$HOME/.local/state/k3dm/plan2-probe/run-p4b.sh" "$HOME/.local/state/k3dm/plan2-probe/out-p4b.txt"; do [ ! -e "$f" ]; done
  P4B_TIMEOUT=1 K3DM_PROBE_WAIT=0 run bin/k3dm-plan2-probe p4b
  [ "$status" -ne 0 ]; [[ "$output" == *"no result within 0s"* ]]
  for f in "$HOME/.local/state/k3dm/plan2-probe/com.k3d-manager.plan2-probe-p4b.plist" "$HOME/.local/state/k3dm/plan2-probe/run-p4b.sh" "$HOME/.local/state/k3dm/plan2-probe/out-p4b.txt"; do [ ! -e "$f" ]; done
}

@test "p4b cleans up when interrupted during bootstrap" {
  P4B_BLOCK=1 K3DM_PROBE_WAIT=5 bin/k3dm-plan2-probe p4b > "$BATS_TEST_TMPDIR/interrupted.out" 2>&1 &
  probe_pid=$!
  for _ in {1..50}; do grep -q '^launchctl bootstrap' "$CALLS" && break; sleep 0.05; done
  kill -TERM "$probe_pid"
  wait "$probe_pid" || true
  for f in "$HOME/.local/state/k3dm/plan2-probe/com.k3d-manager.plan2-probe-p4b.plist" "$HOME/.local/state/k3dm/plan2-probe/run-p4b.sh" "$HOME/.local/state/k3dm/plan2-probe/out-p4b.txt"; do [ ! -e "$f" ]; done
  grep -q '^launchctl bootout gui/' "$CALLS"
}

@test "unknown mode exits 2 before any Keychain read or network call" {
  run bin/k3dm-plan2-probe p3
  [ "$status" -eq 2 ]; [[ "$output" == *usage* ]]
  [ ! -s "$CALLS" ]
}
