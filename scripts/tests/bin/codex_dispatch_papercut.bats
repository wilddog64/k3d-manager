#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

setup() {
  _base_setup() {
    unset -f setup
  # shellcheck disable=SC1091
  source "$BATS_TEST_DIRNAME/codex_dispatch_helpers.bash"
    setup
  }
  _base_setup
  export FOREIGN="$BATS_TEST_TMPDIR/foreign"
  git init "$FOREIGN" >/dev/null
  git -C "$FOREIGN" checkout -b paper-branch >/dev/null
  git -C "$FOREIGN" config user.email test@example.com
  git -C "$FOREIGN" config user.name Test
  printf 'foreign\n' >"$FOREIGN/a.txt"
  git -C "$FOREIGN" add a.txt
  git -C "$FOREIGN" commit -m base >/dev/null
  git init --bare "$BATS_TEST_TMPDIR/foreign.git" >/dev/null
  git -C "$FOREIGN" remote add origin "$BATS_TEST_TMPDIR/foreign.git"
  git -C "$FOREIGN" push -u origin paper-branch >/dev/null
  export K3DM_PAPERCUT_DIR="$BATS_TEST_TMPDIR/papercuts"
  mkdir -p "$K3DM_PAPERCUT_DIR"
  assert_scratch() {
    [[ "$HOME" == "$BATS_TEST_TMPDIR"/* && "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"/* && "$K3DM_PAPERCUT_DIR" == "$BATS_TEST_TMPDIR"/* ]] || false
  }
  assert_scratch
  export STUB_REPORT_DIR="$BATS_TEST_TMPDIR/reports"
  mkdir -p "$STUB_REPORT_DIR"
  cat >"$K3DM_CODEX_BIN" <<'CODEX'
#!/usr/bin/env bash
set -eu
out=
while (($#)); do
  if [[ "$1" == -o ]]; then out="$2"; shift 2; else shift; fi
done
printf 'session id: 01a122dd-71c3-7763-87f0-3de505f10168\n'
[[ -z "$out" ]] || cp "$STUB_REPORT_DIR/report.md" "$out"
if [[ -n "${STUB_WAIT_FILE:-}" ]]; then while [[ ! -e "$STUB_CONTINUE" ]]; do sleep 0.05; done; fi
exit "${STUB_RC:-0}"
CODEX
  chmod +x "$K3DM_CODEX_BIN"
  export RECORDER_LOG="$BATS_TEST_TMPDIR/recorder.log" K3DM_PAPERCUT_BIN="$BATS_TEST_TMPDIR/recorder"
  cat >"$K3DM_PAPERCUT_BIN" <<'RECORDER'
#!/usr/bin/env bash
set -eu
printf '%s|ledger_has_codex_exit=%s\n' "$*" "$(grep -q '"event":"codex_exit"' "$K3DM_WORKTREE_ROOT/ledger.jsonl" 2>/dev/null && echo yes || echo no)" >>"$RECORDER_LOG"
printf '%s\n' "$$" >"$RECORDER_LOG.pid"
if [[ -n "${RECORDER_SLEEP:-}" && "$RECORDER_SLEEP" != 0 ]]; then
  sleep "$RECORDER_SLEEP" & sleeper="$!"
  trap 'kill "$sleeper" 2>/dev/null || true' EXIT
  wait "$sleeper"
fi
[[ -z "${RECORDER_NOISY:-}" ]] || { printf 'STUBTEXT\n'; printf 'STUBTEXT\n' >&2; }
exit "${RECORDER_RC:-0}"
RECORDER
  chmod +x "$K3DM_PAPERCUT_BIN"
  printf 'Papercuts: none\n' >"$STUB_REPORT_DIR/report.md"
}

poll_recorder() {
  for _ in {1..200}; do
    [[ -f "$RECORDER_LOG" ]] && return 0
    sleep 0.05
  done
  return 1
}

@test "dispatch worker prompt asks for a Papercuts section for k3d-manager codex runs only" {
  assert_scratch
  export STUB_ARGV="$BATS_TEST_TMPDIR/argv" STUB_ENV="$BATS_TEST_TMPDIR/env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-prompt >/dev/null
  run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/paper-prompt.run"
  grep -q 'Papercuts:' "$run_dir/prompt.md"
  grep -q 'Your last message must list every file you changed.' "$run_dir/prompt.md"
  dispatch start --parent paper-parent --role review --spec docs/plans/v9.9.9-demo.md --slug paper-review >/dev/null
  grep -q 'Papercuts:' "$K3DM_WORKTREE_ROOT/v9.9.9/paper-review.run/prompt.md"
  dispatch start --agent agy --spec docs/plans/v9.9.9-demo.md --slug paper-agy >/dev/null
  run grep -q 'Papercuts:' "$K3DM_WORKTREE_ROOT/v9.9.9/paper-agy.run/prompt.md"
  [ "$status" -eq 1 ]
  dispatch start --repo "$FOREIGN" --branch paper-branch --spec docs/plans/v9.9.9-demo.md --slug paper-foreign >/dev/null
  run grep -q 'Papercuts:' "$K3DM_WORKTREE_ROOT/v9.9.9/paper-foreign.run/prompt.md"
  [ "$status" -eq 1 ]
  printf 'foreign|%s|wilddog64/foreign|branch|main\n' "$FOREIGN" >"$BATS_TEST_TMPDIR/projects.list"
  export K3DM_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects.list"
  dispatch start --project foreign --branch paper-branch --spec docs/plans/v9.9.9-demo.md --slug paper-project >/dev/null
  run grep -q 'Papercuts:' "$K3DM_WORKTREE_ROOT/main/paper-project.run/prompt.md"
  [ "$status" -eq 1 ]
}

@test "codex exit harvests after ledger attempt and does not wait or alter exit" {
  assert_scratch
  export STUB_ARGV="$BATS_TEST_TMPDIR/argv" STUB_ENV="$BATS_TEST_TMPDIR/env" STUB_RC=7
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-harvest >/dev/null
  poll_recorder
  grep -q 'harvest --run .*paper-harvest.run --n 1|ledger_has_codex_exit=yes' "$RECORDER_LOG"
  [ "$(cat "$K3DM_WORKTREE_ROOT/v9.9.9/paper-harvest.run/exit")" = 7 ]
  rm -f "$RECORDER_LOG"
  export RECORDER_RC=1 RECORDER_NOISY=1
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-noisy >/dev/null
  poll_recorder
  run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/paper-noisy.run"
  [ "$(cat "$run_dir/exit")" = 7 ]
  run grep -R -q 'STUBTEXT' "$run_dir"
  [ "$status" -eq 1 ]
  rm -f "$RECORDER_LOG"
  export RECORDER_RC=0 RECORDER_NOISY=0 RECORDER_SLEEP=30
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-slow >/dev/null
  run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/paper-slow.run"
  worker_pid="$(cat "$run_dir/pid")"
  for _ in {1..100}; do [[ -f "$run_dir/exit" ]] && break; sleep 0.1; done
  [ -f "$run_dir/exit" ]
  worker_gone=0
  for _ in {1..100}; do if ! kill -0 "$worker_pid" 2>/dev/null; then worker_gone=1; break; fi; sleep 0.1; done
  [ "$worker_gone" -eq 1 ]
  [ -f "$RECORDER_LOG.pid" ] && kill "$(cat "$RECORDER_LOG.pid")" 2>/dev/null || true
  rm -f "$RECORDER_LOG" "$RECORDER_LOG.pid"
  export RECORDER_SLEEP=0
  export STUB_WAIT_FILE=1 STUB_CONTINUE="$BATS_TEST_TMPDIR/continue-ledger-fail"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-ledger-fail >/dev/null
  rm -rf "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  mkdir "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  touch "$STUB_CONTINUE"
  poll_recorder
  run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/paper-ledger-fail.run"
  grep -q 'Codex bookkeeping failed' "$run_dir/supervisor.log"
  [ "$(cat "$run_dir/exit")" = 7 ]
  grep -q 'ledger_has_codex_exit=no' "$RECORDER_LOG"
}

@test "harvest is skipped when disabled and for foreign projects" {
  assert_scratch
  export STUB_ARGV="$BATS_TEST_TMPDIR/argv" STUB_ENV="$BATS_TEST_TMPDIR/env"
  ( export K3DM_PAPERCUT_ENABLED=0; dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-disabled >/dev/null )
  sleep 1
  [ ! -e "$RECORDER_LOG" ]
  dispatch start --repo "$FOREIGN" --branch paper-branch --spec docs/plans/v9.9.9-demo.md --slug paper-repo >/dev/null
  sleep 1
  [ ! -e "$RECORDER_LOG" ]
  printf 'foreign|%s|wilddog64/foreign|branch|main\n' "$FOREIGN" >"$BATS_TEST_TMPDIR/projects.list"
  ( export K3DM_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects.list"; dispatch start --project foreign --branch paper-branch --spec docs/plans/v9.9.9-demo.md --slug paper-skip >/dev/null )
  [ -f "$K3DM_WORKTREE_ROOT/main/paper-skip.run/prompt.md" ]
  sleep 1
  [ ! -e "$RECORDER_LOG" ]
  ( export K3DM_PAPERCUT_ENABLED=1; dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-enabled >/dev/null )
  poll_recorder
  [ "$(wc -l <"$RECORDER_LOG" | tr -d ' ')" -eq 1 ]
}

@test "resume harvests the second report" {
  assert_scratch
  export STUB_ARGV="$BATS_TEST_TMPDIR/argv" STUB_ENV="$BATS_TEST_TMPDIR/env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug paper-resume >/dev/null
  for _ in {1..100}; do [[ -f "$K3DM_WORKTREE_ROOT/v9.9.9/paper-resume.run/exit" ]] && break; sleep 0.1; done
  printf 'continue\n' >"$BATS_TEST_TMPDIR/prompt.md"
  dispatch resume --slug paper-resume --prompt-file "$BATS_TEST_TMPDIR/prompt.md" --reason continue_prompt >/dev/null
  for _ in {1..200}; do grep -q 'harvest --run .*paper-resume.run --n 2' "$RECORDER_LOG" 2>/dev/null && return 0; sleep 0.05; done
  false
}
