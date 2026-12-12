#!/usr/bin/env bats

load "codex_dispatch_helpers"

_hidden_setup_assertions() {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/"* ]]
  [[ "$HOME" == "$BATS_TEST_TMPDIR/"* ]]
}

_hidden_start_task() {
  local slug="$1"
  export STUB_ARGV="$BATS_TEST_TMPDIR/$slug.argv" STUB_ENV="$BATS_TEST_TMPDIR/$slug.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug "$slug" >/dev/null
  sleep 1
  printf '%s' "$K3DM_WORKTREE_ROOT/v9.9.9/$slug"
}

_hidden_add_tag_payload() {
  local task="$1"
  python3 - "$task/notes.txt" <<'PY'
from pathlib import Path
import sys
Path(sys.argv[1]).write_text("payload" + chr(0xE0041) + "\n", encoding="utf-8")
PY
}

@test "13a land refuses one commit that adds a tag-character string" {
  _hidden_setup_assertions
  local task before
  task="$(_hidden_start_task one-tag)"
  _hidden_add_tag_payload "$task"
  git -C "$task" add -A
  git -C "$task" commit -qm hidden
  before="$(git -C "$FIXTURE" rev-parse HEAD)"
  run dispatch land --slug one-tag --no-test
  [ "$status" -eq 2 ]
  [[ "$output" == *"hidden text found"* ]]
  jq -e 'select(.event=="land_refused" and .slug=="one-tag" and .reason=="hidden_text")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  [ "$(git -C "$FIXTURE" rev-parse HEAD)" = "$before" ]
}

@test "13b land scans hidden text from the first of two task commits" {
  _hidden_setup_assertions
  local task
  task="$(_hidden_start_task two-commits)"
  _hidden_add_tag_payload "$task"
  git -C "$task" add -A
  git -C "$task" commit -qm hidden-first
  printf 'second commit\n' >"$task/second.txt"
  git -C "$task" add second.txt
  git -C "$task" commit -qm safe-second
  run dispatch land --slug two-commits --no-test
  [ "$status" -eq 2 ]
  [[ "$output" == *"hidden text found"* ]]
  jq -e 'select(.event=="land_refused" and .slug=="two-commits" and .reason=="hidden_text")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

@test "13c --allow-instruction-files does not bypass hidden text" {
  _hidden_setup_assertions
  local task before
  task="$(_hidden_start_task allow-instructions)"
  _hidden_add_tag_payload "$task"
  git -C "$task" add -A
  git -C "$task" commit -qm hidden
  before="$(git -C "$FIXTURE" rev-parse HEAD)"
  run dispatch land --slug allow-instructions --no-test --allow-instruction-files
  [ "$status" -eq 2 ]
  [[ "$output" == *"hidden text found"* ]]
  jq -e 'select(.event=="land_refused" and .slug=="allow-instructions" and .reason=="hidden_text")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  [ "$(git -C "$FIXTURE" rev-parse HEAD)" = "$before" ]
}

@test "13d task scanner stubs cannot bypass the installed scanner when cwd is the task" {
  _hidden_setup_assertions
  local task shim real_git before
  task="$(_hidden_start_task scanner-copy)"
  _hidden_add_tag_payload "$task"
  git -C "$task" add -A
  git -C "$task" commit -qm hidden-first
  mkdir -p "$task/scripts/lib"
  printf '#!/usr/bin/env python3\nraise SystemExit(0)\n' >"$task/scripts/check-hidden-text.py"
  printf '# task-owned stub module\n' >"$task/scripts/lib/hidden_text.py"
  git -C "$task" add scripts
  git -C "$task" commit -qm task-scanner-stub
  shim="$BATS_TEST_TMPDIR/git-wrapper"
  mkdir -p "$shim"
  real_git="$(command -v git)"
  cat >"$shim/git" <<'GIT'
#!/usr/bin/env bash
if [[ "$*" == "rev-parse --show-toplevel" ]]; then
  exec "$REAL_GIT" -C "$GIT_ROOT_OVERRIDE_FIXTURE" "$@"
fi
exec "$REAL_GIT" "$@"
GIT
  chmod +x "$shim/git"
  export REAL_GIT="$real_git" GIT_ROOT_OVERRIDE_FIXTURE="$FIXTURE" PATH="$shim:$PATH"
  before="$(git -C "$FIXTURE" rev-parse HEAD)"
  export DISPATCH_BIN="$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" TASK_CWD="$task"
  run bash -c 'cd "$TASK_CWD" && "$DISPATCH_BIN" land --slug scanner-copy --no-test'
  PATH="${PATH#"$shim:"}"
  unset REAL_GIT GIT_ROOT_OVERRIDE_FIXTURE DISPATCH_BIN TASK_CWD
  [ "$status" -eq 2 ]
  [[ "$output" == *"hidden text found"* ]]
  jq -e 'select(.event=="land_refused" and .slug=="scanner-copy" and .reason=="hidden_text" and ((.detail // "") != "scanner_error"))' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  [ "$(git -C "$FIXTURE" rev-parse HEAD)" = "$before" ]
}

@test "13e clean committed task passes the hidden-text check with no scanner in fixture cwd" {
  _hidden_setup_assertions
  local task
  task="$(_hidden_start_task clean-control)"
  git -C "$task" add a.txt
  git -C "$task" commit -qm clean
  [ ! -e "$FIXTURE/scripts/check-hidden-text.py" ]
  run dispatch land --slug clean-control --no-test
  [ "$status" -eq 0 ]
  [[ "$output" == *"landed: clean-control"* ]]
}
