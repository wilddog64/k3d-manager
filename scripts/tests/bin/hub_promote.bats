#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031

# Captures for deterministic command stubs (M4 Air, 2026-11-07 UTC):
# git ls-remote origin refs/heads/deploy/hub refs/heads/k3d-manager-v1.43.15
#   07b81638d32841067f1dc5364d946203808db982 refs/heads/k3d-manager-v1.43.15
# gh api repos/wilddog64/k3d-manager/commits/07b81638d32841067f1dc5364d946203808db982/check-runs
#   m4-air.local, 2026-11-07 20:28:49 UTC: {"total_count":0,"check_runs":[]}
# Test pages use that response shape; each run includes status and conclusion.
# kubectl get nodes -o wide
#   Unable to connect to the server 127.0.0.1:55730 (read-only capture; context unavailable)

setup() {
  REPO="${BATS_TEST_DIRNAME}/../../.."
  REPO="$(cd "$REPO" && pwd)"
  WORK="${BATS_TEST_TMPDIR}/scratch-repo"
  ORIGIN="${BATS_TEST_TMPDIR}/origin.git"
  HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "$HOME/.config/k3d-manager"
  printf 'hub\n' > "$HOME/.config/k3d-manager/machine-role"
  export HOME
  export XDG_CONFIG_HOME="$HOME/.config"
  git init --bare -q "$ORIGIN"
  git clone -q "$ORIGIN" "$WORK"
  WORK="$(cd "$WORK" && pwd -P)"
  ORIGIN="$(cd "$ORIGIN" && pwd -P)"
  origin_url="$(git -C "$WORK" remote get-url origin)"
  origin_url="$(cd "$origin_url" && pwd -P)"
  [ "$origin_url" = "$ORIGIN" ]
  git -C "$WORK" config user.name 'Hub promote tests'
  git -C "$WORK" config user.email 'hub-promote-tests@example.invalid'
  mkdir -p "$WORK/bin" "$WORK/scripts" "$WORK/scripts/etc/argocd/platform-ops" "$WORK/scripts/etc/machine"
  cp "$REPO/scripts/etc/machine/deploy-paths.tsv" "$WORK/scripts/etc/machine/"
  mkdir -p "$WORK/scripts/lib/foundation/scripts/lib"
  cp "$REPO/Makefile" "$WORK/Makefile"
  cp "$REPO/bin/k3dm-require-role" "$WORK/bin/"
  cp "${TEST_HUB_PROMOTE:-$REPO/bin/k3dm-hub-promote}" "$WORK/bin/k3dm-hub-promote" 2>/dev/null || true
  cp "$REPO/scripts/lib/foundation/scripts/lib/system.sh" "$WORK/scripts/lib/foundation/scripts/lib/"
  cat > "$WORK/scripts/k3d-manager" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ -f .fixture-root ]] || exit 88
printf 'DEPLOY_CWD=%s\n' "$PWD" >> "$CALLS"
printf 'BRANCH=%s %s\n' "${K3D_MANAGER_BRANCH:-}" "$*" | tee -a "$CALLS"
[[ "${FAIL_DEPLOY:-0}" != 1 ]] || exit 23
kubectl apply -f scripts/etc/argocd/platform-ops/test.yaml
EOF
  chmod +x "$WORK/scripts/k3d-manager"
  printf 'apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: tracked\n' > "$WORK/scripts/etc/argocd/platform-ops/test.yaml"
  printf 'scratch-repo\n' > "$WORK/.fixture-root"
  mkdir -p "$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$BATS_TEST_TMPDIR/guards"
  : > "$BATS_TEST_TMPDIR/sudo.hit"; : > "$BATS_TEST_TMPDIR/launchctl.hit"
  cat > "$BATS_TEST_TMPDIR/guards/sudo" <<'GUARD'
#!/bin/sh
: > "$BATS_TEST_TMPDIR/sudo.hit"
exit 1
GUARD
  cat > "$BATS_TEST_TMPDIR/guards/launchctl" <<'GUARD'
#!/bin/sh
: > "$BATS_TEST_TMPDIR/launchctl.hit"
exit 1
GUARD
  chmod +x "$BATS_TEST_TMPDIR/guards/"*
  REAL_GIT_PATH="$(command -v git)"
  REAL_DATE_PATH="$(command -v date)"
  export REAL_DATE_PATH DATE_COUNTER="$BATS_TEST_TMPDIR/date-counter"
  printf '0\n' > "$DATE_COUNTER"
  cat > "$BATS_TEST_TMPDIR/stubs/git" <<'EOF'
#!/usr/bin/env bash
# Git operations are constrained to the named scratch clone or its bare origin.
allowed=0
for arg in "$@"; do
  [[ "$arg" == "$SCRATCH_REPO" || "$arg" == "$MOVE_SOURCE_REPO" || "$arg" == "$TEST_ORIGIN" || "$arg" == "--git-dir=$TEST_ORIGIN" ]] && allowed=1
done
[[ "$allowed" == 1 ]] || { echo "git stub refused a non-fixture target: $*" >&2; exit 97; }
printf '%s\n' "$*" >> "${GIT_COMMANDS:-/dev/null}"
if [[ -n "${INJECT_GIT_FAILURE:-}" && " $* " == *" $INJECT_GIT_FAILURE "* ]]; then
  exit "${INJECT_GIT_STATUS:-128}"
fi
if [[ "${CHERRY_FAIL:-0}" == 1 && " $* " == *" cherry "* ]]; then
  echo "stubbed git cherry failure" >&2
  exit 1
fi
if [[ -n "${CAT_FILE_FAIL_SHA:-}" && "$*" == *"cat-file -e $CAT_FILE_FAIL_SHA^"* ]]; then
  echo "stubbed unavailable commit $CAT_FILE_FAIL_SHA" >&2
  exit 1
fi
if [[ "${MOVE_ON_LS_REMOTE:-0}" == 1 && ! -e "$MOVE_ONCE_FILE" && "$*" == *"ls-remote origin refs/heads/deploy/hub"* ]]; then
  : > "$MOVE_ONCE_FILE"
  "$REAL_GIT_PATH" -C "$MOVE_SOURCE_REPO" push "$TEST_ORIGIN" "$MOVE_HUB_SHA:refs/heads/race-promoter" >/dev/null 2>&1
  "$REAL_GIT_PATH" --git-dir="$TEST_ORIGIN" update-ref refs/heads/deploy/hub "$MOVE_HUB_SHA"
fi
exec "$REAL_GIT_PATH" "$@"
EOF
  export PULLS_JSON="$BATS_TEST_TMPDIR/pulls.json"
  printf '[]\n' > "$PULLS_JSON"
  cat > "$BATS_TEST_TMPDIR/stubs/gh" <<'EOF'
#!/usr/bin/env bash
# Read-only capture: m4-air.local, 2026-11-07 20:28:49 UTC:
# gh api repos/.../check-runs => {"total_count":0,"check_runs":[]}.
# Read-only capture: m4-air.local, 2026-11-16, gh 2.104.0: `gh api repos/wilddog64/k3d-manager/commits/9f5f0d89/pulls` returned PR objects with number, state, merged_at, merge_commit_sha, head.sha; this stub keeps those fields.
if [[ "$1" == api && "$2" == --paginate && "$3" == repos/wilddog64/k3d-manager/commits/*/pulls && "$4" == --jq ]]; then
  [[ "${PULLS_FAIL:-0}" != 1 ]] || exit 1
  jq -r "$5" "$PULLS_JSON"
  exit
fi
[[ "$1" == api && "$2" == --paginate && "$3" == repos/wilddog64/k3d-manager/commits/*/check-runs && "$4" == --jq && "$5" == '.check_runs[]' ]] || exit 97
if [[ "${GH_STUB_MODE:-empty}" == lookup-fail ]]; then
  exit 1
elif [[ "${GH_STUB_MODE:-empty}" == success ]]; then
  printf '{"status":"completed","conclusion":"success"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == pending ]]; then
  printf '{"status":"in_progress","conclusion":null}\n'
elif [[ "${GH_STUB_MODE:-empty}" == failed ]]; then
  printf '{"status":"completed","conclusion":"failure"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == neutral-only ]]; then
  printf '{"status":"completed","conclusion":"neutral"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == skipped-only ]]; then
  printf '{"status":"completed","conclusion":"skipped"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == neutral-skipped ]]; then
  printf '{"status":"completed","conclusion":"neutral"}\n{"status":"completed","conclusion":"skipped"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == success-neutral-skipped ]]; then
  printf '{"status":"completed","conclusion":"success"}\n{"status":"completed","conclusion":"neutral"}\n{"status":"completed","conclusion":"skipped"}\n'
elif [[ "${GH_STUB_MODE:-empty}" == page31 ]]; then
  page1="$(jq -cn '{total_count:31,check_runs:[range(0;30)|{status:"completed",conclusion:"success"}]}')"
  page2='{"total_count":31,"check_runs":[{"status":"completed","conclusion":"failure"}]}'
  jq -c '.check_runs[]' <<< "$page1"
  jq -c '.check_runs[]' <<< "$page2"
else
  :
fi
EOF
  cat > "$BATS_TEST_TMPDIR/stubs/date" <<'EOF'
#!/usr/bin/env bash
if [[ "$#" == 2 && "$1" == -u && "$2" == +%Y%m%dT%H%M%SZ ]]; then
  count="$(cat "$DATE_COUNTER")"
  count=$((count + 1))
  printf '%s\n' "$count" > "$DATE_COUNTER"
  printf '20261107T2100%02dZ\n' "$count"
else
  exec "$REAL_DATE_PATH" "$@"
fi
EOF
  cat > "$BATS_TEST_TMPDIR/stubs/kubectl" <<'EOF'
#!/usr/bin/env bash
# Captured read-only output: M4 Air, 2026-11-07 UTC, kubectl get nodes -o wide => connection refused at 127.0.0.1:55730.
[[ "$1" == apply && "$2" == -f ]] || exit 2
[[ -f .fixture-root && "$(cat .fixture-root)" == scratch-repo ]] || exit 98
printf 'TARGET=%s\n' "$PWD" >> "$CALLS"
cat "$3" >> "$KUBECTL_CAPTURE"
printf 'The connection to the server 127.0.0.1:55730 was refused - did you specify the right host or port?\n'
EOF
  chmod +x "$BATS_TEST_TMPDIR/stubs/gh" "$BATS_TEST_TMPDIR/stubs/kubectl" "$BATS_TEST_TMPDIR/stubs/date"
  chmod +x "$BATS_TEST_TMPDIR/stubs/git"
  export REAL_GIT_PATH SCRATCH_REPO="$WORK" TEST_ORIGIN="$ORIGIN"
  export PATH="$BATS_TEST_TMPDIR/guards:$BATS_TEST_TMPDIR/stubs:$PATH"
  [ "$(command -v sudo)" = "$BATS_TEST_TMPDIR/guards/sudo" ]
  [ "$(command -v launchctl)" = "$BATS_TEST_TMPDIR/guards/launchctl" ]
  git -C "$WORK" add Makefile scripts bin .fixture-root
  git -C "$WORK" commit -qm initial
  git -C "$WORK" branch -M k3d-manager-v1.43.15
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
  git -C "$WORK" checkout -qb feature/test
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/test
  git -C "$WORK" branch deploy/hub
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
  : > "$BATS_TEST_TMPDIR/calls"
  export CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$BATS_TEST_TMPDIR/kubectl-calls"
  export KUBECTL_CAPTURE="$BATS_TEST_TMPDIR/kubectl-calls"
}

@test "C1/C2: a successful check is required, while success with neutral and skipped remains green" {
  _make_candidate
  local before="$BATS_TEST_TMPDIR/deploy-before" mode
  git -C "$WORK" push -q origin "$(git -C "$WORK" rev-parse HEAD^):refs/heads/deploy/hub"
  git -C "$ORIGIN" rev-parse refs/heads/deploy/hub > "$before"
  for mode in neutral-only skipped-only neutral-skipped; do
    run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE="$mode" "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 < /dev/null
    [ "$status" -ne 0 ]
    [[ "$output" == *'no GitHub check run succeeded'* ]]
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$(cat "$before")" ]
    [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
    run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE="$mode" "$WORK/bin/k3dm-hub-promote" is-green "$(git -C "$WORK" rev-parse HEAD)"
    [ "$status" -eq 3 ]
  done
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=success-neutral-skipped "$WORK/bin/k3dm-hub-promote" is-green "$(git -C "$WORK" rev-parse HEAD)"
  [ "$status" -eq 0 ]
  _run_promoter_tty promote success-neutral-skipped promote "$(git -C "$WORK" rev-parse HEAD)" 0
  [ "$status" -eq 0 ]
}

teardown() {
  if [ -e "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops" ]; then
    chmod 600 "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops" 2>/dev/null || true
  fi
  [ ! -s "$BATS_TEST_TMPDIR/sudo.hit" ] || { echo 'sudo guard was hit' >&2; return 1; }
  [ ! -s "$BATS_TEST_TMPDIR/launchctl.hit" ] || { echo 'launchctl guard was hit' >&2; return 1; }
}

_install_approval_client_stub() {
  local client_dir="${1:-$WORK}"
  cat > "$client_dir/bin/k3dm-promote-client" <<'CLIENT'
#!/usr/bin/env bash
# Stub of the Part 2c client, written from the Part 2a B.5-B.6 contract; not a capture.
printf '%s\n' "$*" >> "$CLIENT_ARGS"
printf '%s\n' "${*: -1}" >> "$CLIENT_SHAS"
for name in BREAK_GLASS SKIP_CHECK_RUNS SKIP_CHECK_RUNS_REASON REF MAKEFLAGS MFLAGS MAKELEVEL; do
  [[ ! -v $name ]] || printf '%s=%s\n' "$name" "${!name}" >> "$CLIENT_ENV"
done
printf '%s\n' "$CLIENT_REPLY"
exit "${CLIENT_EXIT:-0}"
CLIENT
  chmod +x "$client_dir/bin/k3dm-promote-client"
  export CLIENT_ARGS="$BATS_TEST_TMPDIR/client-args" CLIENT_SHAS="$BATS_TEST_TMPDIR/client-shas"
  export CLIENT_ENV="$BATS_TEST_TMPDIR/client-env"
  : > "$CLIENT_ARGS"; : > "$CLIENT_SHAS"; : > "$CLIENT_ENV"
}

_assert_approval_client_sha() {
  local expected_sha="$1" expected_id="${2:-p123-abcdef12}"
  [ "$(tail -n 1 "$CLIENT_ARGS")" = "promote --id $expected_id --sha $expected_sha" ]
  [ "$(tail -n 1 "$CLIENT_SHAS")" = "$expected_sha" ]
  [[ "$expected_sha" =~ ^[0-9a-f]{40}([0-9a-f]{24})?$ ]]
}

# Captured read-only GitHub check conclusion shapes: m4-air, 2026-12-01; CodeQL runs include neutral.
@test "M4: is-green shares promote classification and distinguishes lookup failure" {
  sha="$(git -C "$WORK" rev-parse HEAD)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=success "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 0 ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=pending "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 3 ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=failed "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 3 ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=empty "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 3 ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=lookup-fail "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 2 ]
  for mode in neutral-only skipped-only neutral-skipped; do
    run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE="$mode" "$WORK/bin/k3dm-hub-promote" is-green "$sha"
    [ "$status" -eq 3 ]
  done
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=success-neutral-skipped "$WORK/bin/k3dm-hub-promote" is-green "$sha"
  [ "$status" -eq 0 ]
}

_run_promoter_tty() {
  local answer="$1"
  local mode="$2"
  shift 2
  run env GH_STUB_MODE="$mode" TEST_ORIGIN="$ORIGIN" MOVE_HUB_SHA="${MOVE_HUB_SHA:-}" REAL_GIT="${REAL_GIT_PATH:-$(command -v git)}" PROMOTER_TTY_LIMIT="${PROMOTER_TTY_LIMIT:-60}" python3 - "$WORK/bin/k3dm-hub-promote" "$HOME" "$XDG_CONFIG_HOME" "$PATH" "$ORIGIN" "$answer" "$@" <<'PY'
import os, pty, select, subprocess, sys, time
import signal

script, home, config, path, origin, answer, *args = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.environ.update(HOME=home, XDG_CONFIG_HOME=config, PATH=path,
                      GH_STUB_MODE=os.environ.get("GH_STUB_MODE", "empty"),
                      TEST_ORIGIN=origin, MOVE_HUB_SHA=os.environ.get("MOVE_HUB_SHA", ""),
                      REAL_GIT=os.environ.get("REAL_GIT", "git"))
    os.execv(script, [script, *args])
data = b""
sent = reaped = False
limit = float(os.environ.get("PROMOTER_TTY_LIMIT", "60"))
deadline = time.monotonic() + limit
while not reaped and time.monotonic() < deadline:
    ready, _, _ = select.select([fd], [], [], min(0.2, max(0, deadline - time.monotonic())))
    if ready:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            chunk = b""
        if not chunk:
            done, status = os.waitpid(pid, os.WNOHANG)
            if done:
                reaped = True
                break
            time.sleep(0.05)
            continue
        data += chunk
        if b"Type 'promote' to continue:" in data and not sent:
            move_sha = os.environ.get("MOVE_HUB_SHA", "")
            if move_sha:
                subprocess.run([os.environ["REAL_GIT"], f"--git-dir={origin}",
                                "update-ref", "refs/heads/deploy/hub", move_sha], check=True)
            os.write(fd, (answer + "\n").encode())
            sent = True
    done, status = os.waitpid(pid, os.WNOHANG)
    if done:
        reaped = True
        break
if not reaped:
    try:
        os.killpg(pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    drain_deadline = time.monotonic() + 5
    eof = False
    while time.monotonic() < drain_deadline:
        ready, _, _ = select.select([fd], [], [], min(0.1, max(0, drain_deadline - time.monotonic())))
        if ready and not eof:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                chunk = b""
            if chunk:
                data += chunk
            else:
                eof = True
        done, status = os.waitpid(pid, os.WNOHANG)
        if done:
            reaped = True
            break
        if eof:
            time.sleep(0.05)
    if reaped:
        reason = f"promoter tty driver: no end after {limit:g} s, stopped"
    else:
        os.close(fd)
        reason = f"promoter tty driver: no end after {limit:g} s, stopped; process not collected after 5 s"
    timed_out = True
else:
    timed_out = False
    drain_deadline = time.monotonic() + 5
    while time.monotonic() < drain_deadline:
        ready, _, _ = select.select([fd], [], [], min(0.2, max(0, drain_deadline - time.monotonic())))
        if not ready:
            continue
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        data += chunk
if timed_out:
    data += (reason + "\n").encode()
sys.stdout.write(data.decode(errors="replace"))
sys.exit(124 if timed_out else os.waitstatus_to_exitcode(status))
PY
}

@test "promoter TTY driver reads output after 10 seconds and preserves exit status" {
  [ "$WORK" = "$(cd "$BATS_TEST_TMPDIR" && pwd -P)/scratch-repo" ]
  cat > "$WORK/bin/k3dm-hub-promote" <<'STUB'
#!/usr/bin/env bash
sleep 12
printf 'last line after 12 seconds\n'
exit 7
STUB
  chmod +x "$WORK/bin/k3dm-hub-promote"
  _run_promoter_tty promote empty
  [ "$status" -eq 7 ]
  [[ "$output" == *"last line after 12 seconds"* ]]
  [[ "$output" != *"promoter tty driver:"* ]]
}

@test "promoter TTY driver kills an over-limit process group and explains status 124" {
  [ "$WORK" = "$(cd "$BATS_TEST_TMPDIR" && pwd -P)/scratch-repo" ]
  child_pid_file="$BATS_TEST_TMPDIR/tty-child.pid"
  cat > "$WORK/bin/k3dm-hub-promote" <<'STUB'
#!/usr/bin/env bash
(trap '' HUP; exec sleep 60) &
printf '%s\n' "$!" > "$TTY_CHILD_PID_FILE"
wait
STUB
  chmod +x "$WORK/bin/k3dm-hub-promote"
  export TTY_CHILD_PID_FILE="$child_pid_file"
  start_time="$(date +%s)"
  PROMOTER_TTY_LIMIT=2 _run_promoter_tty promote empty
  elapsed=$(( $(date +%s) - start_time ))
  [ "$status" -eq 124 ]
  [[ "$output" == *"promoter tty driver: no end after 2 s, stopped"* ]]
  [ "$elapsed" -lt 15 ]
  child_pid="$(cat "$child_pid_file")"
  [[ "$child_pid" =~ ^[0-9]+$ ]]
  run kill -0 "$child_pid"
  [ "$status" -ne 0 ]
}

@test "promoter TTY driver drains all output after the program ends" {
  [ "$WORK" = "$(cd "$BATS_TEST_TMPDIR" && pwd -P)/scratch-repo" ]
  cat > "$WORK/bin/k3dm-hub-promote" <<'STUB'
#!/usr/bin/env bash
for line in $(seq 1 200); do printf 'output line %s\n' "$line"; done
exit 0
STUB
  chmod +x "$WORK/bin/k3dm-hub-promote"
  _run_promoter_tty promote empty
  [ "$status" -eq 0 ]
  [[ "$output" == *"output line 200"* ]]
  [[ "$output" != *"promoter tty driver:"* ]]
}

@test "promoter TTY driver stops an endless output flood at its limit" {
  [ "$WORK" = "$(cd "$BATS_TEST_TMPDIR" && pwd -P)/scratch-repo" ]
  cat > "$WORK/bin/k3dm-hub-promote" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$$" > "$FLOOD_PID_FILE"
while :; do echo flood; done
STUB
  chmod +x "$WORK/bin/k3dm-hub-promote"
  export FLOOD_PID_FILE="$BATS_TEST_TMPDIR/flood.pid"
  start_time="$(date +%s)"
  PROMOTER_TTY_LIMIT=2 _run_promoter_tty promote empty
  elapsed=$(( $(date +%s) - start_time ))
  [ "$status" -eq 124 ]
  [[ "$output" == *"promoter tty driver: no end after 2 s, stopped"* ]]
  [ "$elapsed" -lt 15 ]
  child_pid="$(cat "$FLOOD_PID_FILE")"
  [[ "$child_pid" =~ ^[0-9]+$ ]]
  run kill -0 "$child_pid"
  [ "$status" -ne 0 ]
}

_prepare_promotion_history() {
  local label
  for label in A B C D; do
    printf '%s\n' "$label" > "$WORK/promotion-$label.txt"
    git -C "$WORK" add "promotion-$label.txt"
    git -C "$WORK" commit -qm "promotion $label"
    case "$label" in
      A) A_SHA="$(git -C "$WORK" rev-parse HEAD)" ;;
      B) B_SHA="$(git -C "$WORK" rev-parse HEAD)" ;;
      C) C_SHA="$(git -C "$WORK" rev-parse HEAD)" ;;
      D) D_SHA="$(git -C "$WORK" rev-parse HEAD)" ;;
    esac
  done
  git -C "$WORK" push -q origin "$D_SHA:refs/heads/k3d-manager-v1.43.15"
}

_make_candidate() {
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  printf 'candidate\n' > "$WORK/candidate.txt"
  git -C "$WORK" add candidate.txt
  git -C "$WORK" commit -qm candidate
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
}

_promote_sha() {
  _run_promoter_tty promote success promote "$1" 0
  [ "$status" -eq 0 ]
}

_rollback_to() {
  local expected="$1"
  local tag_ref tag_data
  _run_promoter_tty promote empty rollback
  if [ "$status" -ne 0 ]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
  local actual
  actual="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  if [ "$actual" != "$expected" ]; then
    printf 'expected rollback target %s; got %s\n' "$expected" "$actual" >&2
    return 1
  fi
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}' | sort -r | head -1)"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  grep -Fxq 'action: rollback' <<< "$tag_data"
  grep -Fxq "new: $expected" <<< "$tag_data"
}

_install_rollback_git_wrapper() {
  mkdir -p "$BATS_TEST_TMPDIR/rollback-git"
  cat > "$BATS_TEST_TMPDIR/rollback-git/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
"$REAL_GIT_PATH" "$@"
rc=$?
if [[ " $* " == *" fetch "* ]]; then
  printf 'fetch\n' >> "$FETCH_WRAPPER_CALLS"
  if [[ "${FETCH_WRAPPER_FAIL:-0}" == 1 && " $* " == *"refs/tags/hub-promote"* ]]; then exit 44; fi
  if [[ -n "${FETCH_WRAPPER_INJECT:-}" ]]; then
    printf '%s\n' "$FETCH_WRAPPER_INJECT" > "$SCRATCH_REPO/.git/FETCH_HEAD"
  else
    : > "$SCRATCH_REPO/.git/FETCH_HEAD"
  fi
fi
exit "$rc"
EOF
  chmod +x "$BATS_TEST_TMPDIR/rollback-git/git"
  export FETCH_WRAPPER_CALLS="$BATS_TEST_TMPDIR/fetch-wrapper-calls"
  : > "$FETCH_WRAPPER_CALLS"
}

_seed_abc_rollback() {
  _prepare_promotion_history
  local initial
  initial="$(git -C "$WORK" rev-parse "$A_SHA^")"
  for tag in "20261107T210001Z $initial $A_SHA" "20261107T210002Z $A_SHA $B_SHA" "20261107T210003Z $B_SHA $C_SHA"; do
    read -r stamp prior promoted <<< "$tag"
    git -C "$WORK" tag -a "hub-promote/$stamp" "$promoted" -m "action: promote
old: $prior
new: $promoted
REF: $promoted"
  done
  git -C "$WORK" push -q origin 'refs/tags/hub-promote/*'
  git --git-dir="$ORIGIN" update-ref refs/heads/deploy/hub "$C_SHA"
}

@test "rollback works while FETCH_HEAD is replaced after every fetch" {
  _seed_abc_rollback
  _install_rollback_git_wrapper
  printf '20\n' > "$DATE_COUNTER"
  PATH="$BATS_TEST_TMPDIR/rollback-git:$PATH" _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ -s "$FETCH_WRAPPER_CALLS" ]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$B_SHA" ]
}

@test "rollback reads each promotion tag, not another fetch's object" {
  _seed_abc_rollback
  _install_rollback_git_wrapper
  injected="$BATS_TEST_TMPDIR/injected-tag"
  git -C "$WORK" tag -a injected "$C_SHA" -m "action: promote
old: $A_SHA
new: $C_SHA
REF: $C_SHA"
  printf '%s\t%s\n' "$(git -C "$WORK" rev-parse injected)" 'tag refs/tags/injected' > "$injected"
  export FETCH_WRAPPER_INJECT="$(cat "$injected")"
  PATH="$BATS_TEST_TMPDIR/rollback-git:$PATH" _run_promoter_tty promote empty rollback
  [ -s "$FETCH_WRAPPER_CALLS" ]
  [[ "$output" == *"$B_SHA"* ]]
}

@test "rollback refuses without changes when the tags cannot be fetched" {
  _seed_abc_rollback
  git -C "$WORK" fetch -q origin '+refs/tags/hub-promote/*:refs/k3dm/rollback-read/*'
  _install_rollback_git_wrapper
  before="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  before_count="$(git -C "$ORIGIN" for-each-ref refs/tags/hub-promote | wc -l | tr -d ' ')"
  PATH="$BATS_TEST_TMPDIR/rollback-git:$PATH" FETCH_WRAPPER_FAIL=1 _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot read the promotion tags from origin"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$before" ]
  [ "$(git -C "$ORIGIN" for-each-ref refs/tags/hub-promote | wc -l | tr -d ' ')" = "$before_count" ]
  printf '20\n' > "$DATE_COUNTER"
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$B_SHA" ]
}

@test "a tag deleted on origin is not replayed from an old local copy" {
  _seed_abc_rollback
  git -C "$WORK" fetch -q origin '+refs/tags/hub-promote/*:refs/k3dm/rollback-read/*'
  git --git-dir="$ORIGIN" update-ref -d refs/tags/hub-promote/20261107T210001Z
  printf '20\n' > "$DATE_COUNTER"
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" for-each-ref refs/k3dm/rollback-read | wc -l | tr -d ' ')" -eq 2 ]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$B_SHA" ]
}

@test "rollback names a commit that another clone put on deploy/hub" {
  _seed_abc_rollback
  second_clone="$BATS_TEST_TMPDIR/second-clone"
  "$REAL_GIT_PATH" clone -q --no-local --single-branch --branch k3d-manager-v1.43.15 "$ORIGIN" "$second_clone"
  [[ "$second_clone/" == "$BATS_TEST_TMPDIR/"* ]]
  [ -f "$second_clone/.git/config" ]
  [ "$("$REAL_GIT_PATH" -C "$second_clone" remote get-url origin)" = "$ORIGIN" ]
  "$REAL_GIT_PATH" -C "$second_clone" config user.name 'Hub promote second clone'
  "$REAL_GIT_PATH" -C "$second_clone" config user.email 'hub-promote-second@example.invalid'
  "$REAL_GIT_PATH" -C "$second_clone" checkout -q --detach "$C_SHA"
  printf 'uncontained D\n' > "$second_clone/uncontained-d.txt"
  "$REAL_GIT_PATH" -C "$second_clone" add uncontained-d.txt
  "$REAL_GIT_PATH" -C "$second_clone" commit -qm 'uncontained D'
  D_SHA="$("$REAL_GIT_PATH" -C "$second_clone" rev-parse HEAD)"
  "$REAL_GIT_PATH" -C "$second_clone" push -q origin HEAD:refs/heads/deploy/hub
  run ! git -C "$WORK" cat-file -e "$D_SHA^{commit}"

  printf '20\n' > "$DATE_COUNTER"
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"uncontained commits"* ]]
  [[ "$output" == *"${D_SHA:0:7}"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$D_SHA" ]

  fresh_work="$BATS_TEST_TMPDIR/fresh-work"
  "$REAL_GIT_PATH" clone -q --no-local --single-branch --branch k3d-manager-v1.43.15 "$ORIGIN" "$fresh_work"
  [[ "$fresh_work/" == "$BATS_TEST_TMPDIR/"* ]]
  [ -f "$fresh_work/.git/config" ]
  [ "$("$REAL_GIT_PATH" -C "$fresh_work" remote get-url origin)" = "$ORIGIN" ]
  "$REAL_GIT_PATH" -C "$fresh_work" config remote.origin.fetch '+refs/heads/*:refs/remotes/origin/*'
  "$REAL_GIT_PATH" -C "$fresh_work" config user.name 'Hub promote fresh clone'
  "$REAL_GIT_PATH" -C "$fresh_work" config user.email 'hub-promote-fresh@example.invalid'
  "$REAL_GIT_PATH" -C "$fresh_work" checkout -q --detach "$C_SHA"
  cp "$WORK/bin/k3dm-hub-promote" "$fresh_work/bin/k3dm-hub-promote"
  cp "$WORK/scripts/lib/foundation/scripts/lib/system.sh" "$fresh_work/scripts/lib/foundation/scripts/lib/system.sh"
  WORK="$fresh_work"
  export WORK SCRATCH_REPO="$WORK"
  run ! git -C "$WORK" cat-file -e "$D_SHA^{commit}"
  printf '20\n' > "$DATE_COUNTER"
  _run_promoter_tty promote empty rollback 1
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$B_SHA" ]
}

_seed_exhausted_promotion_stack() {
  _prepare_promotion_history
  initial="$(git -C "$WORK" rev-parse HEAD~4)"
  git -C "$WORK" tag -a hub-promote/20261107T210001Z "$A_SHA" -m "action: promote
old: $initial
new: $A_SHA
REF: $A_SHA"
  git -C "$WORK" tag -a hub-promote/20261107T210002Z "$B_SHA" -m "action: promote
old: $A_SHA
new: $B_SHA
REF: $B_SHA"
  git -C "$WORK" tag -a hub-promote/20261107T210003Z "$C_SHA" -m "action: promote
old: $B_SHA
new: $C_SHA
REF: $C_SHA"
  git -C "$WORK" tag -a hub-promote/20261107T210004Z "$B_SHA" -m "action: rollback
old: $C_SHA
new: $B_SHA
REF: $B_SHA
rollback: yes"
  git -C "$WORK" tag -a hub-promote/20261107T210005Z "$A_SHA" -m "action: rollback
old: $B_SHA
new: $A_SHA
REF: $A_SHA
rollback: yes"
  git -C "$WORK" push -q origin refs/tags/hub-promote/20261107T210001Z refs/tags/hub-promote/20261107T210002Z refs/tags/hub-promote/20261107T210003Z refs/tags/hub-promote/20261107T210004Z refs/tags/hub-promote/20261107T210005Z
  git --git-dir="$ORIGIN" update-ref refs/heads/deploy/hub "$A_SHA"
  printf '5\n' > "$DATE_COUNTER"
}

@test "M3 N3: promoter commit arriving between fetch and ls-remote is preserved" {
  _prepare_promotion_history
  git -C "$WORK" fetch -q origin
  git -C "$WORK" branch -f k3d-manager-v1.43.15 "$D_SHA"
  git -C "$WORK" checkout -q feature/test
  MOVE_SOURCE_REPO="$BATS_TEST_TMPDIR/race-source"
  export MOVE_SOURCE_REPO
  git clone -q --branch k3d-manager-v1.43.15 "$ORIGIN" "$MOVE_SOURCE_REPO"
  git -C "$MOVE_SOURCE_REPO" config user.name 'Race promoter'
  git -C "$MOVE_SOURCE_REPO" config user.email 'race-promoter@example.invalid'
  echo promoter > "$MOVE_SOURCE_REPO/promoter-arrival.txt"
  git -C "$MOVE_SOURCE_REPO" add promoter-arrival.txt
  git -C "$MOVE_SOURCE_REPO" commit -qm "promoter arrival"
  MOVE_HUB_SHA="$(git -C "$MOVE_SOURCE_REPO" rev-parse HEAD)"
  export MOVE_HUB_SHA MOVE_SOURCE_REPO MOVE_ONCE_FILE="$BATS_TEST_TMPDIR/move-once" MOVE_ON_LS_REMOTE=1
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"deploy/hub contains 1 commit"* ]]
  [[ "$output" == *"promoter arrival"* ]]
  [[ "$output" != *"no commits between refs"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$MOVE_HUB_SHA" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "M3: promote fails closed on git cherry error and succeeds when restored" {
  _make_candidate
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  export CHERRY_FAIL=1
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot check deploy/hub containment"* ]]
  [[ "$output" == *"stubbed git cherry failure"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  export CHERRY_FAIL=0
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" != "$old" ]
}

@test "M3: promote names an unavailable deploy/hub SHA and succeeds when available" {
  _make_candidate
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  export CAT_FILE_FAIL_SHA="$old"
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"deploy/hub commit $old is not available locally; refusing to promote"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  export CAT_FILE_FAIL_SHA=
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" != "$old" ]
}

@test "N3: appsets-reapply pins deploy/hub despite BRANCH and checked-out branch" {
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" CALLS="$CALLS" make -C "$WORK" --no-print-directory appsets-reapply BRANCH=feature/test APPSETS_STAGE=hub
  [ "$status" -eq 0 ]
  [[ "$output" == *"BRANCH=deploy/hub deploy_argocd_applicationsets --confirm"* ]]
}

@test "N2: promote refuses missing checks without changing refs or tags" {
  _make_candidate
  [ -n "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub)" ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"check runs"* || "$output" == *"checks"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$(git -C "$WORK" rev-parse deploy/hub)" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "M2 bootstrap creates deploy/hub only after the normal confirmation" {
  git --git-dir="$ORIGIN" update-ref -d refs/heads/deploy/hub
  _run_promoter_tty promote success promote HEAD 0
  [ "$status" -eq 0 ]
  sha="$(git -C "$WORK" rev-parse HEAD)"
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$sha" ]
  [[ "$output" == *"bootstrap: deploy/hub does not exist yet"* ]]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  git -C "$WORK" fetch -q origin "$tag_ref"
  [[ "$(git -C "$WORK" cat-file -p FETCH_HEAD)" == *"old: 0000000000000000000000000000000000000000"* ]]
}

@test "N2: pending and failed check runs refuse without moving deploy/hub" {
  _make_candidate
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  for mode in pending failed; do
    run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE="$mode" "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 < /dev/null
    [ "$status" -ne 0 ]
    [[ "$output" == *"pending or failed"* ]]
    [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
    [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  done
}

@test "N2: a failure on the second check-runs page refuses promotion" {
  _make_candidate
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=page31 "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"pending or failed"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "N2: a local-only commit is refused and leaves origin unchanged" {
  printf 'local only\n' > "$WORK/local-only.txt"
  git -C "$WORK" add local-only.txt
  git -C "$WORK" commit -qm local-only
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" "$WORK/bin/k3dm-hub-promote" promote HEAD 1 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"not reachable from an origin branch"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "N2: non-TTY and wrong confirmation refuse without changing refs or tags" {
  _make_candidate
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=success "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"requires a TTY"* ]]
  _run_promoter_tty nope success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not match promote"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "M2: promote updates deploy/hub with lease and records an annotated tag" {
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  printf 'promoted control\n' > "$WORK/promoted.txt"
  git -C "$WORK" add promoted.txt
  git -C "$WORK" commit -qm 'promoted control'
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
  new="$(git -C "$WORK" rev-parse HEAD)"
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"--force-with-lease"* || "$output" == *"moved deploy/hub"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$new" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  [[ "$tag_ref" =~ ^refs/tags/hub-promote/[0-9]{8}T[0-9]{6}Z$ ]]
  tag_name="${tag_ref#refs/tags/}"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  grep -Fxq "old: $old" <<< "$tag_data"
  grep -Fxq "new: $new" <<< "$tag_data"
  grep -Fxq 'REF: k3d-manager-v1.43.15' <<< "$tag_data"
  [[ "$tag_data" == *"action: promote"* ]]
  [ -n "$tag_name" ]
}

@test "M1: promoting current deploy/hub is a no-op" {
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" "$WORK/bin/k3dm-hub-promote" promote "$old" 1 < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at $old"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "M2: rollback skips duplicate consecutive promotions and returns to prior distinct commit" {
  _prepare_promotion_history
  initial="$(git -C "$WORK" rev-parse "$A_SHA^" )"
  for spec in "20261107T210011Z $initial $A_SHA" "20261107T210012Z $A_SHA $B_SHA" "20261107T210013Z $B_SHA $B_SHA"; do
    read -r stamp prior promoted <<< "$spec"
    git -C "$WORK" tag -a "hub-promote/$stamp" "$promoted" -m "action: promote
old: $prior
new: $promoted
REF: $promoted"
  done
  git -C "$WORK" push -q origin refs/tags/hub-promote/20261107T210011Z refs/tags/hub-promote/20261107T210012Z refs/tags/hub-promote/20261107T210013Z
  git --git-dir="$ORIGIN" update-ref refs/heads/deploy/hub "$B_SHA"
  printf '13\n' > "$DATE_COUNTER"
  [ "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')" -eq 3 ]
  _rollback_to "$A_SHA"
}

@test "M3: non-lease push failure reports git reason without lease rejection" {
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  printf 'hook failure control\n' > "$WORK/hook-failure.txt"
  git -C "$WORK" add hook-failure.txt
  git -C "$WORK" commit -qm hook-failure
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
  mkdir -p "$WORK/.git/hooks"
  printf '#!/bin/sh\necho pre-push-blocked >&2\nexit 1\n' > "$WORK/.git/hooks/pre-push"
  chmod +x "$WORK/.git/hooks/pre-push"
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 1
  [ "$status" -ne 0 ]
  [[ "$output" == *"pre-push"* || "$output" == *"hook"* ]]
  [[ "$output" == *"pre-push-blocked"* ]]
  [[ "$output" != *"lease rejected"* ]]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "E1: promote and rollback push hooks do not inherit promote make or env vars (M1, M2, M3, N1)" {
  _prepare_promotion_history
  initial_sha="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"

  hook_log="$BATS_TEST_TMPDIR/pre-push-seen.log"
  : > "$hook_log"
  mkdir -p "$WORK/.git/hooks"
  cat > "$WORK/.git/hooks/pre-push" <<EOF
#!/bin/sh
echo "HOOK_CALL" >> "$hook_log"
[ -n "\${HOOK_SENTINEL+x}" ] && echo "SEEN_HOOK_SENTINEL=\$HOOK_SENTINEL" >> "$hook_log"
[ -n "\${REF+x}" ] && echo "SEEN_REF=\$REF" >> "$hook_log"
[ -n "\${BREAK_GLASS+x}" ] && echo "SEEN_BREAK_GLASS=\$BREAK_GLASS" >> "$hook_log"
[ -n "\${SKIP_CHECK_RUNS+x}" ] && echo "SEEN_SKIP_CHECK_RUNS=\$SKIP_CHECK_RUNS" >> "$hook_log"
[ -n "\${SKIP_CHECK_RUNS_REASON+x}" ] && echo "SEEN_SKIP_CHECK_RUNS_REASON=\$SKIP_CHECK_RUNS_REASON" >> "$hook_log"
[ -n "\${MAKEFLAGS+x}" ] && echo "SEEN_MAKEFLAGS=\$MAKEFLAGS" >> "$hook_log"
[ -n "\${MFLAGS+x}" ] && echo "SEEN_MFLAGS=\$MFLAGS" >> "$hook_log"
[ -n "\${MAKELEVEL+x}" ] && echo "SEEN_MAKELEVEL=\$MAKELEVEL" >> "$hook_log"
exit 0
EOF
  chmod +x "$WORK/.git/hooks/pre-push"

  export REF="b5b931df"
  export BREAK_GLASS="1"
  export SKIP_CHECK_RUNS="1"
  export SKIP_CHECK_RUNS_REASON="testing hook isolation"
  export MAKEFLAGS=' REF=x BREAK_GLASS=1'
  export MFLAGS='-j4'
  export MAKELEVEL="2"
  export HOOK_SENTINEL="sentinel_present"

  # Promote with the variables exported
  _run_promoter_tty promote success promote "$A_SHA" 1
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$A_SHA" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}' | sort -r | head -1)"
  [ -n "$tag_ref" ]

  # 2 pushes: deploy/hub branch and promotion tag
  [ "$(grep -c 'HOOK_CALL' "$hook_log")" -eq 2 ]

  # Rollback with the variables exported
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$initial_sha" ]

  # 4 pushes total: 2 from promote, 2 from rollback
  [ "$(grep -c 'HOOK_CALL' "$hook_log")" -eq 4 ]

  # Positive control: HOOK_SENTINEL was seen by every hook invocation
  [ "$(grep -c 'SEEN_HOOK_SENTINEL=sentinel_present' "$hook_log")" -eq 4 ]

  # None of the 7 promote/make variables were seen by any hook invocation
  for var in REF BREAK_GLASS SKIP_CHECK_RUNS SKIP_CHECK_RUNS_REASON MAKEFLAGS MFLAGS MAKELEVEL; do
    run grep "SEEN_${var}=" "$hook_log"
    [ "$status" -ne 0 ]
  done
}

@test "H1: promote and rollback use the real promote-ref hook without running the gate" {
  _prepare_promotion_history
  mkdir -p "$WORK/.githooks" "$WORK/scripts/ci"
  cp "${TEST_PRE_PUSH:-$REPO/.githooks/pre-push}" "$WORK/.githooks/pre-push"
  [ "$(cd "$WORK" && pwd -P)/.githooks/pre-push" = "$WORK/.githooks/pre-push" ]
  git -C "$WORK" config core.hooksPath .githooks
  hook_log="$BATS_TEST_TMPDIR/fast-gate.log"
  cat > "$WORK/scripts/ci/fast_gate.sh" <<EOF
#!/bin/sh
echo ran >> "$hook_log"
exit 1
EOF
  chmod +x "$WORK/scripts/ci/fast_gate.sh"
  [ -n "$(git -C "$WORK" for-each-ref --count=1 --contains "$A_SHA" refs/remotes/origin/)" ]
  _run_promoter_tty promote success promote "$A_SHA" 1
  [ "$status" -eq 0 ]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$A_SHA" ]
  [ -n "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  [ ! -s "$hook_log" ]

  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ ! -s "$hook_log" ]

  run git -C "$WORK" push origin HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [ -s "$hook_log" ]
}

@test "M4: divergent local and origin branch is rejected with both SHAs" {
  _prepare_promotion_history
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  git -C "$WORK" reset --hard -q "$A_SHA"
  old="$(git -C "$ORIGIN" rev-parse refs/heads/k3d-manager-v1.43.15)"
  local_sha="$(git -C "$WORK" rev-parse HEAD)"
  [ "$old" != "$local_sha" ]
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 1 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"$local_sha"* && "$output" == *"$old"* ]]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "H4 E5: break glass still requires green checks" {
  _make_candidate
  hub_before="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  for mode in empty pending failed lookup-fail; do
    _run_promoter_tty promote "$mode" promote k3d-manager-v1.43.15 1
    [ "$status" -ne 0 ]
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$hub_before" ]
    [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  done
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 1
  [ "$status" -eq 0 ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  git -C "$WORK" fetch -q origin "$tag_ref"
  [[ "$(git -C "$WORK" cat-file -p FETCH_HEAD)" == *"mode: break-glass"* ]]
}

@test "M3: two rollbacks after A, B, C reach B then A" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  _promote_sha "$C_SHA"
  _rollback_to "$B_SHA"
  [[ "$output" == *"action: rollback"* || "$output" == *"moved deploy/hub"* ]]
  _rollback_to "$A_SHA"
}

@test "M3: after rollback to B and promote D, rollback returns to B" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  _promote_sha "$C_SHA"
  _rollback_to "$B_SHA"
  _promote_sha "$D_SHA"
  _rollback_to "$B_SHA"
}

@test "N5: exhausted promotion stack refuses after returning to bootstrap state" {
  _seed_exhausted_promotion_stack
  initial="$(git -C "$WORK" rev-parse "$A_SHA^")"
  _rollback_to "$initial"
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  tag_count="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')"
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"no earlier promotion"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')" = "$tag_count" ]
}

@test "N5: bootstrap-only history refuses rollback without changes" {
  _make_candidate
  git --git-dir="$ORIGIN" update-ref -d refs/heads/deploy/hub
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 1
  [ "$status" -eq 0 ]
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  tag_count="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')"
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"bootstrap"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
  [ "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')" = "$tag_count" ]
}

@test "M1 N1 E1: rollback preserves a promoter commit present before the last promotion" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _prepare_kept_pin_promotion
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$B_WITH_X" ]

  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [[ "$output" == *"will be removed from deploy/hub"* ]]
  [[ "$output" == *"promotion B"* ]]
  [[ "$output" != *"no commits between refs"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$X_SHA" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}' | sort -r | head -1)"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  grep -Fxq 'action: rollback' <<< "$tag_data"
  grep -Fxq "old: $B_WITH_X" <<< "$tag_data"
  grep -Fxq "new: $X_SHA" <<< "$tag_data"
}

@test "N1 E1: the rollback target retains X that was live before the last promotion" {
  _prepare_kept_pin_promotion
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$X_SHA" ]
}

@test "N3 E2: rollback with dropped commits never says no commits between refs" {
  _prepare_kept_pin_promotion
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [[ "$output" != *"no commits between refs"* ]]
}

@test "M2 E2: rollback confirmation lists the commits removed" {
  _prepare_kept_pin_promotion
  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [[ "$output" == *"will be removed from deploy/hub"* ]]
  [[ "$output" == *"promotion B includes X"* ]]
}

@test "M3: after rollback keeps X, the next rollback removes X and B and reaches A" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  git -C "$WORK" fetch -q origin deploy/hub
  git -C "$WORK" checkout -q -B deploy/hub origin/deploy/hub
  printf 'CVE pin X\n' > "$WORK/cve-pin-x.txt"
  git -C "$WORK" add cve-pin-x.txt
  git -C "$WORK" commit -qm 'fix(cve): pin image X'
  X_SHA="$(git -C "$WORK" rev-parse HEAD)"
  B_WITH_X="$X_SHA"
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
  git -C "$WORK" checkout -q -B feature/promotion-C "$X_SHA"
  printf 'promotion C\n' > "$WORK/promotion-C.txt"
  git -C "$WORK" add promotion-C.txt
  git -C "$WORK" commit -qm 'promotion C includes X'
  C_WITH_X="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/promotion-C
  _promote_sha feature/promotion-C
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$C_WITH_X" ]

  _rollback_to "$B_WITH_X"
  _rollback_to "$A_SHA"
  [[ "$output" == *"will be removed from deploy/hub"* ]]
  [[ "$output" == *"fix(cve): pin image X"* ]]
  [[ "$output" == *"promotion B"* ]]
}

@test "M4: a BREAK_GLASS rollback tag replays before a second rollback" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  _promote_sha "$C_SHA"
  git -C "$WORK" fetch -q origin deploy/hub
  git -C "$WORK" checkout -q -B deploy/hub origin/deploy/hub
  printf 'uncontained Y\n' > "$WORK/uncontained-y.txt"
  git -C "$WORK" add uncontained-y.txt
  git -C "$WORK" commit -qm 'uncontained Y'
  Y_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub

  _run_promoter_tty promote empty rollback 1
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$B_SHA" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}' | sort -r | head -1)"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  grep -Fxq 'action: rollback' <<< "$tag_data"
  grep -Fxq "old: $Y_SHA" <<< "$tag_data"
  grep -Fxq "new: $B_SHA" <<< "$tag_data"
  _rollback_to "$A_SHA"
}

@test "M2: rollback confirmation lists commits added from a divergent target" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  git -C "$WORK" checkout -q -B feature/divergent-promotion "$A_SHA^"
  printf 'divergent promotion\n' > "$WORK/divergent.txt"
  git -C "$WORK" add divergent.txt
  git -C "$WORK" commit -qm 'divergent target commit'
  target="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/divergent-promotion
  _run_promoter_tty promote success promote feature/divergent-promotion 1
  [ "$status" -eq 0 ]

  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  [[ "$output" == *"will be added to deploy/hub"* ]]
  [[ "$output" == *"promotion A"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$A_SHA" ]
  [ "$target" != "$A_SHA" ]
}

@test "N2: rollback fails closed when the tag old SHA is absent locally" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  missing=1111111111111111111111111111111111111111
  if git -C "$WORK" cat-file -e "$missing^{commit}" 2>/dev/null; then false; fi
  git -C "$WORK" tag -a hub-promote/20261107T211500Z "$B_SHA" -m "action: promote
old: $missing
new: $B_SHA
REF: $B_SHA"
  git -C "$WORK" push -q origin refs/tags/hub-promote/20261107T211500Z
  old="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"cannot list rollback commits in range $missing..$old"* ]]
  [[ "$output" != *"Type 'promote' to continue"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$old" ]
}

@test "M4: rollback replay warns and continues when old SHA cannot be fetched" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  _promote_sha "$C_SHA"
  missing=1111111111111111111111111111111111111111
  if git -C "$WORK" cat-file -e "$missing^{commit}" 2>/dev/null; then false; fi
  printf '4\n' > "$DATE_COUNTER"
  git -C "$WORK" tag -a hub-promote/20261107T210004Z "$B_SHA" -m "action: rollback
old: $missing
new: $B_SHA
REF: $B_SHA
rollback: yes"
  git -C "$WORK" push -q origin refs/tags/hub-promote/20261107T210004Z
  git --git-dir="$ORIGIN" update-ref refs/heads/deploy/hub "$B_SHA"

  _run_promoter_tty promote empty rollback
  [ "$status" -eq 0 ]
  if [[ "$output" != *"WARNING: rollback tag refs/tags/hub-promote/20261107T210004Z old SHA $missing is unavailable locally"* ]]; then
    printf '%s\n' "$output" >&2
    return 1
  fi
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$A_SHA" ]
}

@test "N5: rollback refuses when deploy/hub moved outside the promotion stack" {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"
  git -C "$WORK" update-ref refs/heads/outside "$D_SHA"
  git --git-dir="$ORIGIN" update-ref refs/heads/deploy/hub "$D_SHA"
  tag_count="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')"
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not match the promotion stack top"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$D_SHA" ]
  [ "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {n++} END {print n+0}')" = "$tag_count" ]
}

@test "M5: status reports deploy/hub, tags and ahead count without changing refs" {
  before_branches="$(git -C "$WORK" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags | sort)"
  before_head="$(git -C "$WORK" rev-parse HEAD)"
  before_index="$(git -C "$WORK" write-tree)"
  before_worktree="$(git -C "$WORK" status --porcelain)"
  sha="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" RELEASE_BRANCH=k3d-manager-v1.43.15 PATH="$PATH" "$WORK/bin/k3dm-hub-promote" status < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"deploy/hub: $sha"* ]]
  [[ "$output" == *"k3d-manager-v1.43.15 ahead of deploy/hub: 0"* ]]
  [ "$(git -C "$WORK" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags | sort)" = "$before_branches" ]
  [ "$(git -C "$WORK" rev-parse HEAD)" = "$before_head" ]
  [ "$(git -C "$WORK" write-tree)" = "$before_index" ]
  [ "$(git -C "$WORK" status --porcelain)" = "$before_worktree" ]
}

@test "G regression: non-TTY promoter test completes when suite stdin is a terminal" {
  clean_path="${PATH#"$BATS_TEST_TMPDIR/guards:"}"
  clean_path="${clean_path#"$BATS_TEST_TMPDIR/stubs:"}"
  clean_path="$(printf '%s' "$clean_path" | tr ':' '\n' | grep -v '/libexec/bats-core$' | paste -sd: -)"
  if script --version 2>/dev/null | grep -q util-linux; then
    inner="$(printf '%q ' bats --tap -f 'N2: non-TTY' "$BATS_TEST_FILENAME")"
    run env -i HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" PATH="$clean_path" \
      perl -e 'alarm 120; exec @ARGV' script -qec "$inner" /dev/null
  else
    run env -i HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" PATH="$clean_path" \
      perl -e 'alarm 120; exec @ARGV' script -q /dev/null bats -f 'N2: non-TTY' "$BATS_TEST_FILENAME"
  fi
  [ "$status" -eq 0 ]
}

@test "M5: status counts origin and reports stale local release position" {
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  for index in 1 2 3 4 5; do
    printf 'release %s\n' "$index" >> "$WORK/release.txt"
    git -C "$WORK" add release.txt
    git -C "$WORK" commit -q -m "release $index"
    if [ "$index" -eq 2 ]; then second="$(git -C "$WORK" rev-parse HEAD)"; fi
  done
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
  git -C "$WORK" fetch -q origin
  git -C "$WORK" reset --hard -q "$second"
  before_branches="$(git -C "$WORK" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags | sort)"
  before_head="$(git -C "$WORK" rev-parse HEAD)"
  before_index="$(git -C "$WORK" write-tree)"
  before_worktree="$(git -C "$WORK" status --porcelain)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" RELEASE_BRANCH=k3d-manager-v1.43.15 PATH="$PATH" "$WORK/bin/k3dm-hub-promote" status < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"k3d-manager-v1.43.15 ahead of deploy/hub: 5"* ]]
  [[ "$output" == *"local k3d-manager-v1.43.15 is 3 behind / 0 ahead of origin"* ]]
  [ "$(git -C "$WORK" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags | sort)" = "$before_branches" ]
  [ "$(git -C "$WORK" rev-parse HEAD)" = "$before_head" ]
  [ "$(git -C "$WORK" write-tree)" = "$before_index" ]
  [ "$(git -C "$WORK" status --porcelain)" = "$before_worktree" ]
}

@test "Makefile hub-promote passes REF and break-glass to the command" {
  _make_candidate
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" PATH="$PATH" GH_STUB_MODE=success make -C "$WORK" --no-print-directory hub-promote REF=HEAD BREAK_GLASS=1 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"action: promote"* ]]
  [[ "$output" == *"REF: HEAD"* ]]
  [[ "$output" == *"confirmation requires a TTY"* ]]
}

@test "M4: platform-ops removes the archive tree when deployment fails" {
  : > "$CALLS"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" CALLS="$CALLS" KUBECTL_CAPTURE="$KUBECTL_CAPTURE" FAIL_DEPLOY=1 make -C "$WORK" --no-print-directory platform-ops
  [ "$status" -ne 0 ]
  target="$(sed -n 's/^DEPLOY_CWD=//p' "$CALLS" | tail -1)"
  [ -n "$target" ]
  [ "$target" != "$WORK" ]
  [ ! -e "$target" ]
}

@test "M4: platform-ops applies deploy/hub SHA and removes the archive on success" {
  sha="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" CALLS="$CALLS" KUBECTL_CAPTURE="$KUBECTL_CAPTURE" make -C "$WORK" --no-print-directory platform-ops
  [ "$status" -eq 0 ]
  [[ "$output" == *"applied deploy/hub $sha"* ]]
  target="$(sed -n 's/^DEPLOY_CWD=//p' "$CALLS" | tail -1)"
  [ -n "$target" ]
  [ "$target" != "$WORK" ]
  [ ! -e "$target" ]
}

@test "N4: stale lease refuses and creates no promotion tag" {
  git -C "$WORK" checkout -qb feature/moved
  printf 'moved deployment ref\n' > "$WORK/moved.txt"
  git -C "$WORK" add moved.txt
  git -C "$WORK" commit -qm moved
  moved_sha="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/moved
  git -C "$WORK" checkout -q feature/test
  git -C "$WORK" checkout -qb feature/promoted
  printf 'promoted target\n' > "$WORK/promoted.txt"
  git -C "$WORK" add promoted.txt
  git -C "$WORK" commit -qm promoted
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/promoted
  MOVE_HUB_SHA="$moved_sha" _run_promoter_tty promote success promote HEAD 1
  [ "$status" -ne 0 ]
  [[ "$output" == *"lease"* || "$output" == *"changed"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$moved_sha" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "N1: platform-ops ignores an uncommitted manifest edit" {
  printf 'UNCOMMITTED_SECRET\n' >> "$WORK/scripts/etc/argocd/platform-ops/test.yaml"
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" CALLS="$CALLS" KUBECTL_CAPTURE="$KUBECTL_CAPTURE" make -C "$WORK" --no-print-directory platform-ops
  [ "$status" -eq 0 ]
  [[ "$output" != *UNCOMMITTED_SECRET* ]]
  if grep -q UNCOMMITTED_SECRET "$KUBECTL_CAPTURE"; then
    echo "uncommitted platform manifest reached kubectl" >&2
    return 1
  fi
}

@test "N1 positive control: committed manifest reaches platform-ops source" {
  printf 'COMMITTED_CONTROL\n' >> "$WORK/scripts/etc/argocd/platform-ops/test.yaml"
  git -C "$WORK" add scripts/etc/argocd/platform-ops/test.yaml
  git -C "$WORK" commit -qm 'platform control'
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" CALLS="$CALLS" KUBECTL_CAPTURE="$KUBECTL_CAPTURE" make -C "$WORK" --no-print-directory platform-ops
  [ "$status" -eq 0 ]
  grep -q COMMITTED_CONTROL "$KUBECTL_CAPTURE"
}

_create_promoter_commit_on_hub() {
  local msg="${1:-fix(cve): pin shopping-cart-frontend to sha256:14bf71a5}"
  git -C "$WORK" fetch -q origin deploy/hub
  git -C "$WORK" checkout -q -B deploy/hub origin/deploy/hub
  printf 'sha256:14bf71a5\n' > "$WORK/cve-pin.txt"
  git -C "$WORK" add cve-pin.txt
  git -C "$WORK" commit -qm "$msg"
  PROMOTER_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
}

_prepare_kept_pin_promotion() {
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  git -C "$WORK" fetch -q origin deploy/hub
  git -C "$WORK" checkout -q -B deploy/hub origin/deploy/hub
  printf 'CVE pin X\n' > "$WORK/cve-pin-x.txt"
  git -C "$WORK" add cve-pin-x.txt
  git -C "$WORK" commit -qm 'fix(cve): pin image X'
  X_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
  git -C "$WORK" checkout -q -B feature/promotion-B "$X_SHA"
  printf 'promotion B\n' > "$WORK/promotion-B.txt"
  git -C "$WORK" add promotion-B.txt
  git -C "$WORK" commit -qm 'promotion B includes X'
  B_WITH_X="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/promotion-B
  _promote_sha feature/promotion-B
}

@test "N1: promote refuses when deploy/hub contains uncontained promoter commit (E1)" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _make_candidate
  _create_promoter_commit_on_hub
  promoter_sha="$PROMOTER_SHA"
  promoter_short="$(git -C "$WORK" rev-parse --short "$promoter_sha")"
  hub_before="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  [ "$hub_before" = "$promoter_sha" ]

  # Promotion without BREAK_GLASS must refuse and name the dropped commit
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"$promoter_short"* ]]
  [[ "$output" == *"fix(cve): pin shopping-cart-frontend"* ]]
  [[ "$output" == *"git cherry-pick -x"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$hub_before" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]

  # BREAK_GLASS=1 skips containment refusal
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 1
  [ "$status" -eq 0 ]
  new_head="$(git -C "$WORK" rev-parse refs/remotes/origin/k3d-manager-v1.43.15)"
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$new_head" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  git -C "$WORK" fetch -q origin "$tag_ref"
  [[ "$(git -C "$WORK" cat-file -p FETCH_HEAD)" == *"mode: break-glass"* ]]
}

@test "M1: promote succeeds when target contains promoter commit by cherry-pick" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _make_candidate
  _create_promoter_commit_on_hub
  promoter_sha="$PROMOTER_SHA"
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  git -C "$WORK" cherry-pick -x "$promoter_sha"
  candidate_sha="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15

  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$candidate_sha" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  [ -n "$tag_ref" ]
}

@test "M1 positive control: promote succeeds when target contains deploy/hub by ancestry" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  git -C "$WORK" checkout -q deploy/hub
  git -C "$WORK" checkout -qb feature/ancestor-candidate
  printf 'feature on deploy/hub\n' > "$WORK/anc.txt"
  git -C "$WORK" add anc.txt
  git -C "$WORK" commit -qm 'anc commit'
  anc_sha="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/feature/ancestor-candidate

  _run_promoter_tty promote success promote feature/ancestor-candidate 0
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$anc_sha" ]
}

@test "N2: rollback refuses promoter commits not in stack top; BREAK_GLASS=1 permits (E3)" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _prepare_promotion_history
  _promote_sha "$A_SHA"
  _promote_sha "$B_SHA"

  _create_promoter_commit_on_hub "fix(cve): pin service to sha256:2222"
  promoter_sha="$PROMOTER_SHA"
  promoter_short="$(git -C "$WORK" rev-parse --short "$promoter_sha")"
  hub_before="$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)"
  [ "$hub_before" = "$promoter_sha" ]

  # Rollback without BREAK_GLASS must refuse and name the promoter commit
  _run_promoter_tty promote empty rollback
  [ "$status" -ne 0 ]
  [[ "$output" == *"$promoter_short"* ]]
  [[ "$output" == *"fix(cve): pin service"* ]]
  [[ "$output" == *"git cherry-pick -x"* ]]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$hub_before" ]

  # Rollback with BREAK_GLASS=1 succeeds and returns to earlier promotion
  _run_promoter_tty promote empty rollback 1
  [ "$status" -eq 0 ]
  [ "$(git -C "$WORK" ls-remote origin refs/heads/deploy/hub | cut -f1)" = "$A_SHA" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}' | sort -r | head -1)"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  grep -Fxq 'action: rollback' <<< "$tag_data"
  grep -Fxq "new: $A_SHA" <<< "$tag_data"
  [[ "$tag_data" == *"mode: break-glass"* ]]
}

@test "status reports uncontained commits on deploy/hub" {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  [[ "$ORIGIN" != *"github.com"* ]]
  _make_candidate
  _create_promoter_commit_on_hub "fix(cve): pin shopping-cart to sha256:abcd"
  promoter_sha="$PROMOTER_SHA"
  promoter_short="$(git -C "$WORK" rev-parse --short "$promoter_sha")"

  run env HOME="$HOME" XDG_CONFIG_HOME="$XDG_CONFIG_HOME" RELEASE_BRANCH=k3d-manager-v1.43.15 PATH="$PATH" "$WORK/bin/k3dm-hub-promote" status < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"uncontained commits on deploy/hub"* ]]
  [[ "$output" == *"$promoter_short"* ]]
  [[ "$output" == *"carry them over: git cherry-pick -x"* ]]
}

_make_squash_release() {
  [ "$(cd "$(git -C "$WORK" remote get-url origin)" && pwd -P)" = "$ORIGIN" ]
  git -C "$WORK" checkout -qb rel-old k3d-manager-v1.43.15
  printf '1\n' > "$WORK/f1.txt"
  git -C "$WORK" add f1.txt
  git -C "$WORK" commit -qm c1
  printf 'c2\n' > "$WORK/f2.txt"
  git -C "$WORK" add f2.txt
  git -C "$WORK" commit -qm c2
  OLD_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/deploy/hub
  printf '2\n' > "$WORK/f1.txt"
  git -C "$WORK" commit -qam c3
  HEAD_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin "$HEAD_SHA:refs/pull/160/head"
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  git -C "$WORK" merge --squash rel-old >/dev/null
  git -C "$WORK" commit -qm squash
  MERGE_SHA="$(git -C "$WORK" rev-parse HEAD)"
  printf 'candidate\n' > "$WORK/candidate.txt"
  git -C "$WORK" add candidate.txt
  git -C "$WORK" commit -qm candidate
  NEW_SHA="$(git -C "$WORK" rev-parse HEAD)"
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
  jq -n --arg h "$HEAD_SHA" --arg m "$MERGE_SHA" '[{number:160,state:"closed",merged_at:"2026-11-16T00:00:00Z",merge_commit_sha:$m,head:{sha:$h}}]' > "$PULLS_JSON"
  [[ "$(git -C "$WORK" cherry "$NEW_SHA" "$OLD_SHA")" == *+* ]]
  run ! git -C "$WORK" merge-base --is-ancestor "$OLD_SHA" "$NEW_SHA"
  git -C "$WORK" merge-base --is-ancestor "$OLD_SHA" "$HEAD_SHA"
  git -C "$WORK" merge-base --is-ancestor "$MERGE_SHA" "$NEW_SHA"
  run ! git -C "$WORK" merge-tree --write-tree "$NEW_SHA" "$OLD_SHA" >/dev/null 2>&1
}

@test "E1: squash PR permits promotion" {
  _make_squash_release
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ]
  [[ "$output" == *"merged PR #160"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$NEW_SHA" ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  [ -n "$tag_ref" ]
  git -C "$WORK" fetch -q origin "$tag_ref"
  [[ "$(git -C "$WORK" cat-file -p FETCH_HEAD)" != *"mode: break-glass"* ]]
}

@test "E2: status recognises squash PR" {
  _make_squash_release
  run env RELEASE_BRANCH=k3d-manager-v1.43.15 "$WORK/bin/k3dm-hub-promote" status
  [ "$status" -eq 0 ]
  [[ "$output" != *"uncontained commits on deploy/hub"* ]]
}

@test "R1: promoter tip is not contained" {
  _make_squash_release
  _create_promoter_commit_on_hub
  run ! git -C "$WORK" cat-file -e "$NEW_SHA:cve-pin.txt" 2>/dev/null
  printf '[]\n' > "$PULLS_JSON"
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in"* && "$output" == *"$(git -C "$WORK" rev-parse --short "$PROMOTER_SHA")"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$PROMOTER_SHA" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "R2: merge commit outside target refuses" {
  _make_squash_release
  run ! git -C "$WORK" merge-base --is-ancestor "$HEAD_SHA" "$NEW_SHA"
  jq --arg h "$HEAD_SHA" '.[0].merge_commit_sha=$h' "$PULLS_JSON" > "$PULLS_JSON.tmp"
  mv "$PULLS_JSON.tmp" "$PULLS_JSON"
  _assert_squash_refused
}

@test "R3: mismatched remote PR head refuses" {
  _make_squash_release
  git -C "$ORIGIN" update-ref refs/pull/160/head "$OLD_SHA"
  _assert_squash_refused
}

@test "R4: unmerged PR refuses" {
  _make_squash_release
  jq '.[0].merged_at=null' "$PULLS_JSON" > "$PULLS_JSON.tmp"
  mv "$PULLS_JSON.tmp" "$PULLS_JSON"
  _assert_squash_refused
}

@test "R5: failed PR lookup refuses" {
  _make_squash_release
  export PULLS_FAIL=1
  _assert_squash_refused
}

@test "R6: PR head without old refuses" {
  _make_squash_release
  head="$(git -C "$WORK" rev-parse "$OLD_SHA^" )"
  run ! git -C "$WORK" merge-base --is-ancestor "$OLD_SHA" "$head"
  jq --arg h "$head" '.[0].head.sha=$h' "$PULLS_JSON" > "$PULLS_JSON.tmp"
  mv "$PULLS_JSON.tmp" "$PULLS_JSON"
  git -C "$ORIGIN" update-ref refs/pull/160/head "$head"
  _assert_squash_refused
}

_assert_squash_refused() {
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$OLD_SHA" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "E7: is-contained recognises squash and rejects bad input and promoter" {
  _make_squash_release
  run "$WORK/bin/k3dm-hub-promote" is-contained "$NEW_SHA" "$OLD_SHA"
  [ "$status" -eq 0 ]
  _create_promoter_commit_on_hub
  printf '[]\n' > "$PULLS_JSON"
  run "$WORK/bin/k3dm-hub-promote" is-contained "$NEW_SHA" "$PROMOTER_SHA"
  [ "$status" -eq 1 ]
  run "$WORK/bin/k3dm-hub-promote" is-contained "$NEW_SHA"
  [ "$status" -eq 2 ]
  run "$WORK/bin/k3dm-hub-promote" is-contained "$NEW_SHA" bad-sha
  [ "$status" -eq 2 ]
}

@test "E8: skip checks requires reason and preserves containment and confirmation" {
  _make_candidate
  hub_before="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  for reason in '' '   ' $'two\nlines'; do
    export SKIP_CHECK_RUNS_REASON="$reason"
    _run_promoter_tty promote lookup-fail promote k3d-manager-v1.43.15 0 1
    [ "$status" -ne 0 ]
    [[ "$output" == *"needs SKIP_CHECK_RUNS_REASON"* ]]
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$hub_before" ]
    [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  done
  unset SKIP_CHECK_RUNS_REASON
  _run_promoter_tty promote lookup-fail promote k3d-manager-v1.43.15 0 1
  [ "$status" -ne 0 ]
  [[ "$output" == *"needs SKIP_CHECK_RUNS_REASON"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$hub_before" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  export SKIP_CHECK_RUNS_REASON='GitHub outage'
  run env GH_STUB_MODE=lookup-fail "$WORK/bin/k3dm-hub-promote" promote k3d-manager-v1.43.15 0 1 < /dev/null
  [ "$status" -ne 0 ]
  [[ "$output" == *"confirmation requires a TTY"* ]]
  _run_promoter_tty promote lookup-fail promote k3d-manager-v1.43.15 0 1
  [ "$status" -eq 0 ]
  tag_ref="$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*' | awk '$2 !~ /\^\{\}$/ {print $2}')"
  git -C "$WORK" fetch -q origin "$tag_ref"
  tag_data="$(git -C "$WORK" cat-file -p FETCH_HEAD)"
  [[ "$tag_data" == *"mode: skip-check-runs"* && "$tag_data" == *"reason: GitHub outage"* ]]
}

@test "E8: skip checks cannot bypass uncontained commit" {
  _make_candidate
  _create_promoter_commit_on_hub
  export SKIP_CHECK_RUNS_REASON='GitHub outage'
  _run_promoter_tty promote lookup-fail promote k3d-manager-v1.43.15 0 1
  [ "$status" -ne 0 ]
  [[ "$output" == *"not in"* ]]
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$PROMOTER_SHA" ]
  [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
}

@test "E8: make passes both flags" {
  root="$BATS_TEST_TMPDIR/make-fixture"
  mkdir -p "$root/bin"
  root="$(cd "$root" && pwd -P)"
  cp "$REPO/Makefile" "$root/Makefile"
  export MAKE_RECORD="$root/record"
  cat > "$root/bin/k3dm-hub-promote" <<'STUB'
#!/usr/bin/env bash
[[ "$PWD/bin/k3dm-hub-promote" == "$MAKE_FIXTURE_ROOT/bin/k3dm-hub-promote" ]] || exit 98
printf '%s\n' "$@" "${SKIP_CHECK_RUNS_REASON:-}" > "$MAKE_RECORD"
STUB
  chmod +x "$root/bin/k3dm-hub-promote"
  export MAKE_FIXTURE_ROOT="$root"
  [[ "$root" == "$(cd "$BATS_TEST_TMPDIR" && pwd -P)/"* && -x "$root/bin/k3dm-hub-promote" ]]
  run make --no-print-directory -C "$root" hub-promote REF=x BREAK_GLASS=1 SKIP_CHECK_RUNS=1 SKIP_CHECK_RUNS_REASON='gh outage'
  if [ "$status" -ne 0 ]; then printf '%s\n' "$output" >&3; fi
  [ "$status" -eq 0 ]
  [ "$(cat "$MAKE_RECORD")" = $'promote\nx\n1\n1\ngh outage' ]
}

@test "E4 E8: bypass flags still require origin reachability and confirmation" {
  _make_candidate
  printf 'local only\n' > "$WORK/local-only.txt"
  git -C "$WORK" add local-only.txt
  git -C "$WORK" commit -qm 'local only'
  local_sha="$(git -C "$WORK" rev-parse HEAD)"
  hub_before="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  export SKIP_CHECK_RUNS_REASON='GitHub outage'
  for flags in '1 0' '0 1'; do
    read -r break_flag skip_flag <<< "$flags"
    _run_promoter_tty promote success promote "$local_sha" "$break_flag" "$skip_flag"
    [ "$status" -ne 0 ]
    [[ "$output" == *"not reachable from an origin branch"* ]]
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$hub_before" ]
    [ -z "$(git -C "$WORK" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  done
  for flags in '1 0' '0 1'; do
    read -r break_flag skip_flag <<< "$flags"
    run env GH_STUB_MODE=success "$WORK/bin/k3dm-hub-promote" promote refs/remotes/origin/k3d-manager-v1.43.15 "$break_flag" "$skip_flag" < /dev/null
    [ "$status" -ne 0 ]
    [[ "$output" == *"confirmation requires a TTY"* ]]
    [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$hub_before" ]
  done
}

@test 'E1 approval client receives the full resolved sha and valid ok prints two machine lines' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  cat > "$WORK/bin/k3dm-promote-client" <<'CLIENT'
#!/usr/bin/env bash
# Stub of the Part 2c client, written from the Part 2a contract; not a capture.
printf '%s\n' "$*" > "$CLIENT_ARGS"
for name in BREAK_GLASS SKIP_CHECK_RUNS SKIP_CHECK_RUNS_REASON REF MAKEFLAGS MFLAGS MAKELEVEL; do [[ ! -v $name ]] || printf '%s=%s\n' "$name" "${!name}" >> "$CLIENT_ENV"; done
printf '{"v":1,"result":"ok","code":"ok","message":"moved","data":{"outcome":"moved","old":"%s","new":"%s","tag":"hub-promote/20261107T210001Z"}}\n' "$EXPECTED_SHA" "$EXPECTED_SHA"
CLIENT
  chmod +x "$WORK/bin/k3dm-promote-client"
  export CLIENT_ARGS="$BATS_TEST_TMPDIR/client-args" CLIENT_ENV="$BATS_TEST_TMPDIR/client-env" EXPECTED_SHA="$sha"
  : > "$CLIENT_ENV"
  run --separate-stderr "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  [ "$(cat "$CLIENT_ARGS")" = "promote --id p123-abcdef12 --sha $sha" ]
  [ ! -s "$CLIENT_ENV" ]
  [ "$output" = $'approved-sha '$sha$'\napproved-old '$sha ]
  [[ "$stderr" == *"approval p123-abcdef12 moved deploy/hub"* ]]
}

@test 'E2 approval refuses bypass and strips empty and zero bypass variables before client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  cat > "$WORK/bin/k3dm-promote-client" <<'CLIENT'
#!/usr/bin/env bash
# Stub of the Part 2c client, written from the Part 2a contract; not a capture.
printf '%s\n' "$*" > "$CLIENT_ARGS"
for name in BREAK_GLASS SKIP_CHECK_RUNS SKIP_CHECK_RUNS_REASON REF MAKEFLAGS MFLAGS MAKELEVEL; do [[ ! -v $name ]] || printf '%s=%s\n' "$name" "${!name}" >> "$CLIENT_ENV"; done
printf '{"v":1,"result":"ok","code":"ok","message":"moved","data":{"outcome":"moved","old":"%s","new":"%s","tag":"hub-promote/20261107T210001Z"}}\n' "$EXPECTED_SHA" "$EXPECTED_SHA"
CLIENT
  chmod +x "$WORK/bin/k3dm-promote-client"
  export CLIENT_ARGS="$BATS_TEST_TMPDIR/client-args" CLIENT_ENV="$BATS_TEST_TMPDIR/client-env" EXPECTED_SHA="$sha"
  run env BREAK_GLASS=1 "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 1 ]
  [ ! -e "$CLIENT_ARGS" ]
  run env SKIP_CHECK_RUNS=1 "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 1 ]
  [ ! -e "$CLIENT_ARGS" ]
  : > "$CLIENT_ENV"
  run env BREAK_GLASS=0 SKIP_CHECK_RUNS= "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  [ "$(cat "$CLIENT_ARGS")" = "promote --id p123-abcdef12 --sha $sha" ]
  [ ! -s "$CLIENT_ENV" ]
}

@test 'E1 malformed ok replies map to 75 after the client receives the full requested sha' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  other_sha="$(printf '%040d' 1)"
  malformed=(
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"},"extra":true}'
    '{"v":true,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":"1","result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"no","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"no","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"ok","message":7,"data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z","extra":true}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z","missing":"extra"}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"other","old":"'"$sha"'","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$other_sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"abc","new":"'"$sha"'","tag":"hub-promote/20261107T210001Z"}}'
    '{"v":1,"result":"ok","code":"ok","message":"x","data":{"outcome":"moved","old":"'"$sha"'","new":"'"$sha"'","tag":"bad"}}'
  )
  labels=('wrong-key' 'boolean-v' 'string-v' 'wrong-result' 'wrong-code' 'non-string-message' 'extra-data-key' 'wrong-data-keys' 'bad-outcome' 'wrong-new' 'bad-old' 'bad-tag')
  for i in "${!malformed[@]}"; do
    : > "$CLIENT_ARGS"; : > "$CLIENT_SHAS"
    export CLIENT_REPLY="${malformed[$i]}" CLIENT_EXIT=0
    run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
    if [ "$status" -ne 75 ]; then printf 'case=%s expected=75 got=%s output=%s\n' "${labels[$i]}" "$status" "$output" >&3; return 1; fi
    _assert_approval_client_sha "$sha" || { printf 'case=%s client sha mismatch\n' "${labels[$i]}" >&3; return 1; }
    [[ "$output" == *"reply for approval p123-abcdef12 did not match"* ]] || { printf 'case=%s missing invalid-reply diagnostic\n' "${labels[$i]}" >&3; return 1; }
  done
}

@test 'E1 valid refused kept reply maps to 1 after client receives the full sha' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export CLIENT_EXIT=1 CLIENT_REPLY='{"v":1,"result":"refused","code":"policy","message":"not eligible","data":{"approval":"kept"}}'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 1 ]
  _assert_approval_client_sha "$sha"
  [[ "$output" == *'not eligible; approval p123-abcdef12 is kept'* ]]
}

@test 'E1 client exit 75 keeps retry status and names show after reaching client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export CLIENT_EXIT=75 CLIENT_REPLY='{"v":1,"result":"unknown","code":"pending","message":"not final","data":{}}'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 75 ]
  _assert_approval_client_sha "$sha"
  [[ "$output" == *'bin/k3dm-promote-client show --id p123-abcdef12 reports its state'* ]]
  [[ "$output" != *'is kept'* ]]
}

@test 'E1 client exit 2 maps to 2 for a malformed reply after reaching client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export CLIENT_EXIT=2 CLIENT_REPLY='not-json'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 2 ]
  _assert_approval_client_sha "$sha"
  [[ "$output" == *'client denied approval (malformed reply)'* ]]
}

@test 'E2 ignores a client path override while the script-local client receives the full sha' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  other="$BATS_TEST_TMPDIR/other-client"
  printf '#!/usr/bin/env bash\nprintf called > "%s"\n' "$BATS_TEST_TMPDIR/other-client.hit" > "$other"
  chmod +x "$other"
  export K3DM_PROMOTE_CLIENT="$other" CLIENT_EXIT=0
  export CLIENT_REPLY="{\"v\":1,\"result\":\"ok\",\"code\":\"ok\",\"message\":\"moved\",\"data\":{\"outcome\":\"moved\",\"old\":\"$sha\",\"new\":\"$sha\",\"tag\":\"hub-promote/20261107T210001Z\"}}"
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  _assert_approval_client_sha "$sha"
  [ ! -e "$BATS_TEST_TMPDIR/other-client.hit" ]
}

@test 'E1 refused final, malformed refusal, and client exit 2 map correctly after reaching client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export CLIENT_EXIT=1 CLIENT_REPLY='{"v":1,"result":"refused","code":"policy","message":"closed request","data":{"approval":"final"}}'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 1 ]
  _assert_approval_client_sha "$sha"
  [[ "$output" == *'approval p123-abcdef12 is closed; request a new one'* ]]

  : > "$CLIENT_ARGS"; : > "$CLIENT_SHAS"
  export CLIENT_EXIT=1 CLIENT_REPLY='{"v":1,"result":"refused","code":"policy","message":"bad refusal","data":{"approval":"unknown"}}'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 75 ]
  _assert_approval_client_sha "$sha"

  : > "$CLIENT_ARGS"; : > "$CLIENT_SHAS"
  export CLIENT_EXIT=2 CLIENT_REPLY='{"v":1,"result":"refused","code":"denied","message":"operator denied","data":{"approval":"kept"}}'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 2 ]
  _assert_approval_client_sha "$sha"
  [[ "$output" == *'operator denied'* ]]
}

@test 'E1 rerun with the same approval id calls client again and reports already with the same machine lines' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export CLIENT_EXIT=0 CLIENT_REPLY="{\"v\":1,\"result\":\"ok\",\"code\":\"ok\",\"message\":\"moved\",\"data\":{\"outcome\":\"moved\",\"old\":\"$sha\",\"new\":\"$sha\",\"tag\":\"hub-promote/20261107T210001Z\"}}"
  run --separate-stderr "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  first_output="$output"
  _assert_approval_client_sha "$sha"
  export CLIENT_REPLY="{\"v\":1,\"result\":\"ok\",\"code\":\"ok\",\"message\":\"already\",\"data\":{\"outcome\":\"already\",\"old\":\"$sha\",\"new\":\"$sha\",\"tag\":\"hub-promote/20261107T210001Z\"}}"
  run --separate-stderr "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$CLIENT_ARGS" | tr -d ' ')" = 2 ]
  [ "$(wc -l < "$CLIENT_SHAS" | tr -d ' ')" = 2 ]
  [ "$(sed -n '1p' "$CLIENT_SHAS")" = "$sha" ] && [ "$(sed -n '2p' "$CLIENT_SHAS")" = "$sha" ]
  [ "$output" = "$first_output" ]
  [[ "$stderr" == *'had already moved deploy/hub'* ]]
}

@test 'E1 approval does not take already-at shortcut while TTY path still does' {
  sha="$(git -C "$WORK" rev-parse deploy/hub)"
  _install_approval_client_stub
  export CLIENT_EXIT=0 CLIENT_REPLY="{\"v\":1,\"result\":\"ok\",\"code\":\"ok\",\"message\":\"already\",\"data\":{\"outcome\":\"already\",\"old\":\"$sha\",\"new\":\"$sha\",\"tag\":\"hub-promote/20261107T210001Z\"}}"
  run --separate-stderr "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 0 ]
  _assert_approval_client_sha "$sha"
  run "$WORK/bin/k3dm-hub-promote" promote deploy/hub
  [ "$status" -eq 0 ]
  [[ "$output" == *'deploy/hub is already at'* ]]
  [ "$(wc -l < "$CLIENT_ARGS" | tr -d ' ')" = 1 ]
}

@test 'E1 malformed ids and misplaced approval exit 2 without reaching client' {
  _install_approval_client_stub
  for id in p1-xyz r1-0123abcd ''; do
    run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval "$id"
    [ "$status" -eq 2 ]
    [ ! -s "$CLIENT_ARGS" ]
  done
  run "$WORK/bin/k3dm-hub-promote" promote feature/test p123-abcdef12 --approval
  [ "$status" -eq 2 ]
  [ ! -s "$CLIENT_ARGS" ]
}

@test 'E1 positional BREAK_GLASS=1 retains the base path behavior' {
  _make_candidate
  cp "$WORK/bin/k3dm-hub-promote" "$WORK/bin/k3dm-hub-promote-fixed"
  "$REAL_GIT_PATH" show HEAD:bin/k3dm-hub-promote > "$WORK/bin/k3dm-hub-promote-base"
  chmod +x "$WORK/bin/k3dm-hub-promote-base"
  run "$WORK/bin/k3dm-hub-promote-base" promote k3d-manager-v1.43.15 1
  base_status="$status" base_output="$output"
  run "$WORK/bin/k3dm-hub-promote-fixed" promote k3d-manager-v1.43.15 1
  [ "$status" -eq "$base_status" ]
  [ "$output" = "$base_output" ]
  [ "$status" -eq 1 ]
  [[ "$output" == *'no GitHub check runs exist'* || "$output" == *'requires a TTY'* ]]
}

@test 'E1 approval never pushes, reads credentials, or prompts and forwards a 64-hex sha' {
  sha_work="$BATS_TEST_TMPDIR/sha256-repo"
  sha_origin="$BATS_TEST_TMPDIR/sha256-origin.git"
  "$REAL_GIT_PATH" init --bare --object-format=sha256 -q "$sha_origin"
  "$REAL_GIT_PATH" init --object-format=sha256 -q "$sha_work"
  "$REAL_GIT_PATH" -C "$sha_work" config user.name 'Hub promote SHA256 tests'
  "$REAL_GIT_PATH" -C "$sha_work" config user.email 'sha256@example.invalid'
  mkdir -p "$sha_work/bin" "$sha_work/scripts/lib/foundation/scripts/lib"
  cp "${TEST_HUB_PROMOTE:-$REPO/bin/k3dm-hub-promote}" "$sha_work/bin/k3dm-hub-promote"
  cp "$REPO/scripts/lib/foundation/scripts/lib/system.sh" "$sha_work/scripts/lib/foundation/scripts/lib/"
  printf 'sha256\n' > "$sha_work/fixture"
  "$REAL_GIT_PATH" -C "$sha_work" add .
  "$REAL_GIT_PATH" -C "$sha_work" commit -qm sha256
  "$REAL_GIT_PATH" -C "$sha_work" branch -M feature/test
  "$REAL_GIT_PATH" -C "$sha_work" remote add origin "$sha_origin"
  "$REAL_GIT_PATH" -C "$sha_work" push -q origin feature/test
  sha="$("$REAL_GIT_PATH" -C "$sha_work" rev-parse HEAD)"
  [ "${#sha}" -eq 64 ]
  _install_approval_client_stub "$sha_work"
  export SCRATCH_REPO="$sha_work" TEST_ORIGIN="$sha_origin" EXPECTED_SHA="$sha"
  export CLIENT_REPLY="{\"v\":1,\"result\":\"ok\",\"code\":\"ok\",\"message\":\"moved\",\"data\":{\"outcome\":\"moved\",\"old\":\"$sha\",\"new\":\"$sha\",\"tag\":\"hub-promote/20261107T210001Z\"}}"
  export GIT_COMMANDS="$BATS_TEST_TMPDIR/git-commands" SECURITY_HITS="$BATS_TEST_TMPDIR/security-hits"
  : > "$GIT_COMMANDS"; : > "$SECURITY_HITS"
  cat > "$BATS_TEST_TMPDIR/stubs/security" <<'SECURITY'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SECURITY_HITS"
exit 1
SECURITY
  chmod +x "$BATS_TEST_TMPDIR/stubs/security"
  run --separate-stderr env SCRATCH_REPO="$sha_work" TEST_ORIGIN="$sha_origin" "$sha_work/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12 < /dev/null
  [ "$status" -eq 0 ]
  _assert_approval_client_sha "$sha"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]]
  if rg -q '(^| )push( |$)' "$GIT_COMMANDS"; then printf 'unexpected git commands:\n%s\n' "$(cat "$GIT_COMMANDS")" >&3; return 1; fi
  [ ! -s "$SECURITY_HITS" ]
  [[ "$stderr" != *'Type '* && "$stderr" != *'TTY'* ]]
  [[ "$output" == $'approved-sha '$sha$'\napproved-old '$sha ]]
}

@test 'E3 fetch failure returns 75 and does not reach client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  mv "$ORIGIN" "$ORIGIN.offline"
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 75 ]
  [ ! -s "$CLIENT_ARGS" ]
  [[ "$output" == *'could not fetch origin for approval p123-abcdef12'* ]]
  mv "$ORIGIN.offline" "$ORIGIN"
  [ -n "$sha" ]
}

@test 'E3 git status failures return 75 and do not reach client' {
  sha="$(git -C "$WORK" rev-parse feature/test)"
  _install_approval_client_stub
  export GIT_COMMANDS="$BATS_TEST_TMPDIR/git-commands"
  : > "$GIT_COMMANDS"
  for pair in 'show-ref 128' 'rev-parse 128' 'for-each-ref 129'; do
    read -r operation code <<< "$pair"
    : > "$CLIENT_ARGS"; : > "$GIT_COMMANDS"
    run env INJECT_GIT_FAILURE="$operation" INJECT_GIT_STATUS="$code" "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
    if [ "$status" -ne 75 ]; then printf 'operation=%s expected=75 got=%s output=%s\n' "$operation" "$status" "$output" >&3; return 1; fi
    [ ! -s "$CLIENT_ARGS" ] || { printf 'operation=%s unexpectedly reached client with %s\n' "$operation" "$(cat "$CLIENT_ARGS")" >&3; return 1; }
    [[ "$output" == *'approval p123-abcdef12'* ]] || { printf 'operation=%s missing approval id diagnostic\n' "$operation" >&3; return 1; }
    grep -q "$operation" "$GIT_COMMANDS"
  done
  [ -n "$sha" ]
}

@test 'E3 unresolved REF maps to refusal 2 and does not reach client' {
  _install_approval_client_stub
  run "$WORK/bin/k3dm-hub-promote" promote missing-ref --approval p123-abcdef12
  [ "$status" -eq 2 ]
  [ ! -s "$CLIENT_ARGS" ]
  [[ "$output" == *"cannot resolve REF 'missing-ref' to a commit"* ]]
}

@test 'E3 differing local and origin refs and unreachable commits refuse without client call' {
  _install_approval_client_stub
  printf 'local divergence\n' >> "$WORK/fixture"
  git -C "$WORK" add fixture
  git -C "$WORK" commit -qm 'local only divergence'
  run "$WORK/bin/k3dm-hub-promote" promote feature/test --approval p123-abcdef12
  [ "$status" -eq 2 ]
  [ ! -s "$CLIENT_ARGS" ]
  [[ "$output" == *"branch 'feature/test' differs"*'approval p123-abcdef12'* ]]

  git -C "$WORK" checkout -qb local-only refs/remotes/origin/feature/test
  printf 'unreachable\n' > "$WORK/unreachable"
  git -C "$WORK" add unreachable
  git -C "$WORK" commit -qm unreachable
  run "$WORK/bin/k3dm-hub-promote" promote local-only --approval p123-abcdef12
  [ "$status" -eq 2 ]
  [ ! -s "$CLIENT_ARGS" ]
  [[ "$output" == *'not reachable from an origin branch'*'approval p123-abcdef12'* ]]
}

_hint_marker() {
  mkdir -p "$HOME/.local/share/k3d-manager/repo-sync"
  printf '%s\n' "$1" > "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops"
}

_hint_change() {
  local path="$1" content="${2:-changed}"
  git -C "$WORK" checkout -q k3d-manager-v1.43.15
  mkdir -p "$WORK/$(dirname "$path")"
  printf '%s\n' "$content" > "$WORK/$path"
  git -C "$WORK" add -- "$path"
  git -C "$WORK" commit -qm "hint change $path"
  git -C "$WORK" push -q origin HEAD:refs/heads/k3d-manager-v1.43.15
}

_hint_promote() {
  _run_promoter_tty promote success promote k3d-manager-v1.43.15 0
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&2; return 1; }
}

@test "hint: a promote that changes no cluster manifests says nothing to apply" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  _hint_marker "$old"
  _hint_change docs/hint-note.md note
  _hint_promote || false
  [[ "$output" == *"next: nothing to apply on the cluster"* ]] || false
  [[ "$output" != *"make platform-ops"* && "$output" != *"make appsets-reapply"* ]] || false
}

@test "hint: a platform-ops manifest change names make platform-ops and appsets-check" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  _hint_change scripts/etc/argocd/platform-ops/x.yaml
  _hint_promote || false
  [[ "$output" == *"next: make platform-ops"* && "$output" == *"platform-ops/x.yaml"* && "$output" == *"then: make appsets-check"* ]] || false
  [[ "$output" != *"make appsets-reapply"* && "$output" != *"nothing to apply"* ]] || false
}

@test "hint: an ApplicationSet change names make appsets-reapply" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  _hint_change scripts/etc/argocd/applicationsets/x.yaml
  _hint_promote || false
  [[ "$output" == *"next: make appsets-reapply"* && "$output" == *"applicationsets/x.yaml"* && "$output" == *"then: make appsets-check"* ]] || false
  [[ "$output" != *"next: make platform-ops"* ]] || false
}

@test "hint: an unapplied earlier platform-ops change is still named" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  marker="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$marker"
  _hint_change scripts/etc/argocd/platform-ops/earlier.yaml
  _hint_promote || false
  deployed="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  [ "$deployed" != "$marker" ] || false
  git --git-dir="$ORIGIN" cat-file -e "$deployed:scripts/etc/argocd/platform-ops/earlier.yaml" || false
  _hint_marker "$marker"
  [ "$(cat "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops")" = "$marker" ] || false
  _hint_change docs/later.md later
  _hint_promote || false
  [[ "$output" == *"next: make platform-ops"* && "$output" == *"since ${marker:0:7}"* && "$output" == *"platform-ops/earlier.yaml"* ]] || false
  new="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"
  [ "$new" != "$marker" ] || false
  _hint_marker "$new"
  _hint_change docs/second.md second
  _hint_promote || false
  [[ "$output" == *"nothing to apply"* ]] || false
}

@test "hint: a failed comparison falls back to the full sequence" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  _hint_marker 1111111111111111111111111111111111111111
  _hint_change docs/fail.md fail
  _hint_promote || false
  [[ "$output" == *"could not compare"* && "$output" == *"make appsets-reapply, make appsets-check, make platform-ops"* ]] || false
  [[ "$output" != *"nothing to apply"* ]] || false
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" = "$(git -C "$WORK" rev-parse HEAD)" ] || false
}

@test "hint: more than three changed paths are summarised" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  for n in 1 2 3 4 5; do _hint_change "scripts/etc/argocd/platform-ops/x$n.yaml" "$n"; done
  _hint_promote || false
  [[ "$output" == *"(+2 more)"* ]] || false
}

@test "hint: an unusable deploy-paths table falls back" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  for state in missing comment no-appsets; do
    case "$state" in
      missing) rm "$WORK/scripts/etc/machine/deploy-paths.tsv" ;;
      comment) printf '# only\n' > "$WORK/scripts/etc/machine/deploy-paths.tsv" ;;
      no-appsets) printf 'scripts/etc/argocd/platform-ops/\tplatform-ops\n' > "$WORK/scripts/etc/machine/deploy-paths.tsv" ;;
    esac
    _hint_change "docs/table-$state.md" "$state"
    _hint_promote || false
    [[ "$output" == *"could not compare"* && "$output" == *"make appsets-reapply, make appsets-check, make platform-ops"* ]] || false
    [[ "$output" != *"nothing to apply"* ]] || false
    cp "$REPO/scripts/etc/machine/deploy-paths.tsv" "$WORK/scripts/etc/machine/"
  done
}

@test "hint: a bad or missing marker never compares from old" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  _hint_marker not-a-sha; _hint_change docs/bad-marker.md bad; _hint_promote || false
  [[ "$output" == *"could not compare marker.."* ]] || false
  printf '%s\n\n' "$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)" > "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops"
  _hint_change docs/multiline-marker.md multiline; _hint_promote || false
  [[ "$output" == *"could not compare marker.."* ]] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  if [ "$(id -u)" -ne 0 ]; then
    chmod 000 "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops"
    _hint_change docs/unreadable-marker.md unreadable
    _hint_promote || false
    [[ "$output" == *"could not compare marker.."* ]] || false
    chmod 600 "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops"
  fi
  current="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$current"
  _hint_change docs/no-marker.md missing
  rm "$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops"
  _hint_promote || false
  [[ "$output" == *"next: make platform-ops  (no deployed-platform-ops marker"* ]] || false
  [[ "$output" != *"nothing to apply"* ]] || false
}

@test "hint: bootstrap names the full sequence" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  git --git-dir="$ORIGIN" update-ref -d refs/heads/deploy/hub
  _run_promoter_tty promote success promote HEAD 0
  [ "$status" -eq 0 ] || false
  [[ "$output" == *"next: bootstrap promote; run the full sequence"* ]] || false
}

@test "hint: manual-only cluster steps are named" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  _hint_change scripts/etc/prometheus/alertmanager.yaml.tmpl alert
  _hint_change scripts/etc/prometheus/rules/public-endpoint-probes.yaml probes
  _hint_change scripts/etc/observability/istio.yaml istio
  _hint_change scripts/etc/ldap/ldap-password-rotator.yaml.tmpl ldap
  _hint_promote || false
  [[ "$output" == *"next: make alertmanager-config and make alertmanager-config CONTEXT=ubuntu-hostinger"* && "$output" == *"next: make prometheus-rules"* && "$output" == *"next: make observability"* && "$output" == *"next: make platform-ops"* && "$output" == *"then: make appsets-check"* ]] || false
}

@test "hint: hub-host changes are notes, not cluster steps" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/home" ] || false
  old="$(git -C "$ORIGIN" rev-parse refs/heads/deploy/hub)"; _hint_marker "$old"
  _hint_change bin/k3dm-cloud-bridge agent
  _hint_change scripts/etc/launchd/com.k3d-manager.cleanup.plist.tmpl launchd
  _hint_promote || false
  [[ "$output" == *"note: hub agent code changed"* && "$output" == *"note: LaunchAgent templates changed"* && "$output" == *"next: nothing to apply on the cluster"* ]] || false
}
