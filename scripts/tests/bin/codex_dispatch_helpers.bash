# shellcheck disable=SC2034,SC2154
# The real list names a project that no scratch registry holds, so each test starts with an empty list of its own.
if [[ -n "${BATS_TEST_TMPDIR:-}" ]]; then
  export K3DM_ISOLATED_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects-isolated.list"
  : >"$K3DM_ISOLATED_PROJECTS_LIST"
fi
setup() {
  unset K3DM_TEST_LOCK K3DM_TEST_LOCK_BIN K3DM_TEST_LOCK_DIR K3DM_TEST_LOCK_WAIT K3DM_TEST_LOCK_HELD K3DM_FAST_GATE_LOCKED
  export K3DM_DISPATCH_PRIOR_ART=0
  export K3DM_DISPATCH_ENV_KEEP="STUB_ARGV STUB_CONTINUE STUB_ENV STUB_EDITS STUB_LOG_MARKER STUB_MODEL_LINE STUB_RC STUB_REPORT_DIR STUB_SLEEP STUB_USAGE STUB_WAIT_FILE AGY_ARGV AGY_COMMIT AGY_EDIT AGY_NO_USAGE LOCK_CALLS LOCK_FAIL_AT LOCK_FAIL_RC METRICS_ACTIVE METRICS_OVERLAP METRICS_STARTS WORK_REPO"
  unset K3DM_COORDINATOR
  export FIXTURE="$BATS_TEST_TMPDIR/fixture" ORIGIN="$BATS_TEST_TMPDIR/origin.git"
  export K3DM_WORKTREE_ROOT="$BATS_TEST_TMPDIR/worktrees" HOME="$BATS_TEST_TMPDIR/home"
  export K3DM_DISPATCH_PUSHGATEWAY_URL="http://127.0.0.1:9" CODEX_HOME="$BATS_TEST_TMPDIR/codex-home"
  export K3DM_CODEX_BIN="$BATS_TEST_TMPDIR/codex-stub"
  mkdir -p "$FIXTURE" "$HOME" "$K3DM_WORKTREE_ROOT"
  export K3DM_DISPATCH_METRICS_BIN="$BATS_TEST_TMPDIR/metrics-stub"
  cat >"$K3DM_DISPATCH_METRICS_BIN" <<'METRICS'
#!/usr/bin/env bash
set -euo pipefail
printf 'start\n' >>"$METRICS_STARTS"
mkdir "$METRICS_ACTIVE" 2>/dev/null || : >"$METRICS_OVERLAP"
sleep 1
rmdir "$METRICS_ACTIVE" 2>/dev/null || true
METRICS
  chmod +x "$K3DM_DISPATCH_METRICS_BIN"
  export METRICS_STARTS="$BATS_TEST_TMPDIR/metrics-starts"
  export METRICS_ACTIVE="$BATS_TEST_TMPDIR/metrics-active" METRICS_OVERLAP="$BATS_TEST_TMPDIR/metrics-overlap"
  git init --bare "$ORIGIN" >/dev/null
  git clone "$ORIGIN" "$FIXTURE" >/dev/null
  git -C "$FIXTURE" checkout -b k3d-manager-v9.9.9 >/dev/null
  git -C "$FIXTURE" config user.email test@example.com; git -C "$FIXTURE" config user.name Test
  printf 'original\n' >"$FIXTURE/a.txt"
  mkdir -p "$FIXTURE/memory-bank"; touch "$FIXTURE/memory-bank/.keep"
  mkdir -p "$FIXTURE/docs/plans"; printf '# Readme\n\nNo files section here.\n' >"$FIXTURE/README.md"
  mkdir -p "$FIXTURE/scripts/tests" "$FIXTURE/docs"
  printf 'original test\n' >"$FIXTURE/scripts/tests/land.bats"
  printf 'original doc\n' >"$FIXTURE/docs/note.md"
  cat >"$FIXTURE/docs/plans/v9.9.9-demo.md" <<'EOF'
# Test spec

**Intent approved:** operator, 2026-11-07

## Files

| File |
|---|
| `a.txt` |
| `scripts/tests/land.bats` |
| `docs/note.md` |
| `docs/plans/v9.9.9-demo.md` |
| `scripts/ci/fast_gate.sh` |
EOF
  mkdir -p "$FIXTURE/scripts/ci"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$FIXTURE/scripts/ci/fast_gate.sh"
  chmod +x "$FIXTURE/scripts/ci/fast_gate.sh"
  git -C "$FIXTURE" add a.txt README.md docs scripts docs/plans/v9.9.9-demo.md memory-bank/.keep; git -C "$FIXTURE" commit -m base >/dev/null
  git -C "$FIXTURE" push -u origin k3d-manager-v9.9.9 >/dev/null
  give_operator_yes "$FIXTURE/docs/plans/v9.9.9-demo.md" docs/plans/v9.9.9-demo.md
  cat >"$K3DM_CODEX_BIN" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${STUB_ARGV:?}"
printf '%s\n' "$PWD" >>"${STUB_ARGV}.cwd"
[[ -z "${STUB_MODEL_LINE+x}" ]] || printf '%s\n' "$STUB_MODEL_LINE"
printf 'session id: 01a122dd-71c3-7763-87f0-3de505f10168\n'
[[ -z "${STUB_LOG_MARKER:-}" ]] || printf '%s\n' "$STUB_LOG_MARKER"
printf 'K3DM_REPO_ROOT=%s\nK3DM_JOB_DIR=%s\nK3DM_RUN_DIR=%s\nK3DM_STATE_DIR=%s\nK3DM_LOG_DIR=%s\nK3DM_TMP_ROOT=%s\nK3DM_PORT_CACHE_DIR=%s\nTMPDIR=%s\nHOME=%s\n' "$K3DM_REPO_ROOT" "$K3DM_JOB_DIR" "$K3DM_RUN_DIR" "$K3DM_STATE_DIR" "$K3DM_LOG_DIR" "$K3DM_TMP_ROOT" "$K3DM_PORT_CACHE_DIR" "$TMPDIR" "$HOME" >"${STUB_ENV:?}"
codex_dir="${K3DM_REPO_ROOT:-}"
out_file=""
while (($#)); do
  if [[ "$1" == -C ]]; then codex_dir="$2"; shift 2
  elif [[ "$1" == -o ]]; then out_file="$2"; shift 2
  else shift; fi
done
[[ -n "$codex_dir" ]] || exit 1
if [[ -n "$out_file" ]]; then printf 'stub last message\n' >"$out_file"; fi
[[ -z "${STUB_SLEEP:-}" ]] || sleep "$STUB_SLEEP"
if [[ "$*" != *"exec resume"* ]]; then
  IFS=, read -ra edits <<<"${STUB_EDITS:-a.txt}"
  for edit in "${edits[@]}"; do printf 'edited\n' >"$codex_dir/$edit"; done
fi
[[ "${STUB_USAGE:-}" == none ]] || printf 'tokens used\n%s\n' "${STUB_USAGE:-12,345}"
exit "${STUB_RC:-0}"
STUB
  chmod +x "$K3DM_CODEX_BIN"
  export K3DM_AGY_BIN="$BATS_TEST_TMPDIR/agy-stub"
  cat >"$K3DM_AGY_BIN" <<'AGY'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == models ]]; then
  printf 'Fetching available models...\n'
  printf 'gemini-4-neon-medium\tGemini 4 Neon (Medium)\n'
  printf 'gemini-4-neon-low\tGemini 4 Neon (Low)\n'
  printf 'gemini-4-neon-high\tGemini 4 Neon (High)\n'
  printf 'gemini-4-neon-xhigh\tGemini 4 Neon (XHigh)\n'
  printf 'gemini-4-carbon-medium\tGemini 4 Carbon (Medium)\n'
  printf 'gemini-4-carbon-high\tGemini 4 Carbon (High)\n'
  printf 'gemini-4-carbon-low\tGemini 4 Carbon (Low)\n'
  printf 'gemini-4-hydrogen-medium\tGemini 4 Hydrogen (Medium)\n'
  printf 'gemini-4-hydrogen-low\tGemini 4 Hydrogen (Low)\n'
  printf 'gemini-test\tGemini Test\n'
  exit 0
fi
printf '%s\n' "$*" >>"${AGY_ARGV:?}"
printf '%s\n' "$PWD" >>"${AGY_ARGV}.cwd"
printf 'K3DM_DISPATCH_SLUG=%s\n' "${K3DM_DISPATCH_SLUG:-}" >>"${AGY_ARGV}.env"
[[ "${AGY_EDIT:-0}" != 1 ]] || printf 'agy working-tree edit\n' >a.txt
if [[ "${AGY_NO_USAGE:-0}" == 1 ]]; then
  printf '{"conversation_id":"agy-conversation-1"}\n'
else
  printf '{"conversation_id":"agy-conversation-1","usage":{"input_tokens":11,"output_tokens":3}}\n'
fi
[[ "${AGY_COMMIT:-0}" != 1 ]] || { printf 'agy commit\n' >a.txt; git add -A; git commit -m agy-commit >/dev/null; }
AGY
  chmod +x "$K3DM_AGY_BIN"
}

# Write an invented session log into the scratch HOME: the code of the spec's checks, and a plain yes.
give_operator_yes() {
  local spec_file="$1" recorded_name="$2" root code
  [[ -n "$BATS_TEST_TMPDIR" && "$HOME" == "$BATS_TEST_TMPDIR"/* ]] || { echo "give_operator_yes: HOME is not scratch" >&2; return 1; }
  root="$BATS_TEST_DIRNAME/../../.."
  code="$(python3 "$root/scripts/lib/spec_intent.py" code "$spec_file" --name "$recorded_name")" || return 1
  mkdir -p "$HOME/.claude/projects/test"
  python3 - "$HOME/.claude/projects/test/$code.jsonl" "$code" <<'PYLOG'
import datetime, json, sys
now = datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z")
rows = [
    {"type": "assistant", "uuid": "fixture", "timestamp": now, "message": {"role": "assistant", "content": [{"type": "text", "text": f"Do you approve? {sys.argv[2]}"}]}},
    {"type": "user", "timestamp": now, "sessionId": "fixture-session", "origin": {"kind": "human"}, "promptSource": "typed", "entrypoint": "cli",
     "message": {"role": "user", "content": "yes"}},
]
with open(sys.argv[1], "w", encoding="utf-8") as log:
    log.writelines(json.dumps(row) + "\n" for row in rows)
PYLOG
}

# Give the yes for the spec that this start names; for a project spec, as it stands on the pushed branch.
approve_start() {
  local spec="" branch="" file="$BATS_TEST_TMPDIR/approved-spec.md"
  [[ "${1:-}" == start ]] || return 0
  while (($#)); do
    case "$1" in
      --spec) spec="${2:-}" ;;
      --branch) branch="${2:-}" ;;
    esac
    shift
  done
  if [[ "$spec" == dirused:* ]]; then
    git -C "$DIRUSED" show "origin/$branch:${spec#*:}" >"$file" 2>/dev/null || return 0
  elif [[ -n "$spec" && -f "$FIXTURE/$spec" ]]; then
    cp "$FIXTURE/$spec" "$file"
  else
    return 0
  fi
  give_operator_yes "$file" "$spec"
}

# Remove the invented log again: one test asserts that a start leaves HOME empty.
forget_operator_yes() {
  [[ -n "$BATS_TEST_TMPDIR" && "$HOME" == "$BATS_TEST_TMPDIR"/* ]] || return 1
  rm -rf "$HOME/.claude/projects/test" "$HOME/.local/share/k3d-manager/approval-text"
  (cd "$HOME" && rmdir -p .claude/projects .local/share/k3d-manager) 2>/dev/null || true
}

# A start or a resume returns while the stub worker still runs. Wait until each worker has ended, so
# that a test does not depend on the load of the machine. A stub that must keep running sets STUB_SLEEP
# or STUB_WAIT_FILE.
dispatch() {
  local rc=0
  approve_start "$@" || return 1
  (cd "$FIXTURE" && "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" "$@") || rc=$?
  if [[ "$1" == start ]]; then forget_operator_yes; fi
  if [[ "$rc" -eq 0 && ( "$1" == start || "$1" == resume ) && -z "${STUB_SLEEP:-}${STUB_WAIT_FILE:-}" ]]; then workers_ended; fi
  return "$rc"
}

workers_ended() {
  local run_dir pid busy _
  for _ in {1..100}; do
    busy=0
    for run_dir in "$K3DM_WORKTREE_ROOT"/*/*.run; do
      # Only a real start writes prompt.md; its pid file comes a moment later.
      [[ -f "$run_dir/prompt.md" ]] || continue
      if [[ ! -f "$run_dir/exit" || ! -f "$run_dir/pid" ]]; then busy=1; continue; fi
      pid="$(<"$run_dir/pid")"
      if kill -0 "$pid" 2>/dev/null; then busy=1; fi
    done
    [[ "$busy" -eq 1 ]] || return 0
    sleep 0.05
  done
  return 0
}

s1_snapshot() {
  find "$K3DM_WORKTREE_ROOT" "$FIXTURE" \( -name "metrics.lock" -o -name "metrics.log" -o -name "metrics.pending" \) -prune -o -print | sort
  find "$K3DM_WORKTREE_ROOT" "$FIXTURE" \( -name "metrics.lock" -o -name "metrics.log" -o -name "metrics.pending" \) -prune -o -type f -exec shasum -a 256 {} \; | sort
}

s1_refused_unchanged() {
  local before after
  before="$(s1_snapshot)"
  run dispatch "$@"
  [ "$status" -eq 2 ]
  after="$(s1_snapshot)"
  [ "$before" = "$after" ]
}

s1_start_finished() {
  local slug="$1" run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/$1.run" tries
  export STUB_ARGV="$BATS_TEST_TMPDIR/$slug.argv" STUB_ENV="$BATS_TEST_TMPDIR/$slug.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug "$slug" >/dev/null
  local pid=""
  for tries in {1..100}; do
    [[ -n "$pid" || ! -f "$run_dir/pid" ]] || pid="$(<"$run_dir/pid")"
    if [[ -f "$run_dir/exit" && -n "$pid" ]] && ! kill -0 "$pid" 2>/dev/null; then return 0; fi
    sleep 0.1
  done
  echo "worker did not finish: $slug" >&2
  return 1
}

