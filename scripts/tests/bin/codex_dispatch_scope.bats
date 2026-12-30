#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

make_spec() {
  local name="$1" path
  shift
  cat >"$FIXTURE/docs/plans/$name.md" <<EOF
# $name

**Intent approved:** operator, 2026-12-26

## Files

| File | Change |
|---|---|
EOF
  for path in "$@"; do printf '| `%s` | edit |\n' "$path" >>"$FIXTURE/docs/plans/$name.md"; done
  git -C "$FIXTURE" add "docs/plans/$name.md"
  git -C "$FIXTURE" commit -qm "$name spec"
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
}

instruction_change_refused() {
  local slug="$1" path="$2" task
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug "$slug" >/dev/null; sleep 1
  task="$K3DM_WORKTREE_ROOT/v9.9.9/$slug"
  mkdir -p "$task/${path%/*}"
  printf 'change\n' >"$task/$path"
  git -C "$task" add -f "$path" a.txt; git -C "$task" commit -qm change
  run dispatch land --slug "$slug" --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]; [[ "$output" == *"instruction-file: $path"* ]]
}

@test "codex dispatch: status marks memory-bank changes out of scope" {
  export STUB_EDITS=memory-bank/x.md
  export STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null; sleep 1
  run dispatch status
  [ "$status" -eq 0 ]; [[ "$output" == *"out-of-scope: memory-bank/x.md"* ]]
}

@test "codex dispatch: land refuses running, out-of-scope, and dirty tasks" {
  export STUB_SLEEP=5 STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null
  run dispatch land --slug one --no-test; [ "$status" -eq 2 ]
  sleep 6
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" add a.txt; git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" commit -m edit >/dev/null
  printf 'out\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/one/b.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" add b.txt; git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" commit -m out >/dev/null
  run dispatch land --slug one --no-test; [ "$status" -eq 2 ]
  [[ "$output" == *"out of scope"* && "$output" != *instruction-file* ]] || { echo "$output"; return 1; }
  printf 'dirty\n' >>"$K3DM_WORKTREE_ROOT/v9.9.9/one/a.txt"
  run dispatch land --slug one --no-test; [ "$status" -eq 2 ]
}

@test "codex dispatch: prune removes landed current and earlier release tasks and branch-only leftovers" {
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.8"
  git -C "$FIXTURE" branch task/v9.9.9/current
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/current" task/v9.9.9/current >/dev/null
  git -C "$FIXTURE" checkout -b k3d-manager-v9.9.8 >/dev/null
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.8
  git -C "$FIXTURE" checkout k3d-manager-v9.9.9 >/dev/null
  git -C "$FIXTURE" fetch -q origin k3d-manager-v9.9.8:refs/remotes/origin/k3d-manager-v9.9.8
  git -C "$FIXTURE" branch task/v9.9.8/older origin/k3d-manager-v9.9.8
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.8/older" task/v9.9.8/older >/dev/null
  git -C "$FIXTURE" branch task/v9.9.9/orphan
  run dispatch prune
  [ "$status" -eq 0 ]; [[ "$output" == *"would prune: v9.9.9/current"* ]]; [[ "$output" == *"would prune: v9.9.8/older"* ]]; [[ "$output" == *"would prune: v9.9.9/orphan"* ]]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/current" ]; [ -d "$K3DM_WORKTREE_ROOT/v9.9.8/older" ]
  git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/orphan
  run dispatch prune --yes
  [ "$status" -eq 0 ]; [[ "$output" == *"pruned: 3 kept: 0"* ]]
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/current" ]; [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.8/older" ]
  run ! git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/current
  run ! git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.8/older
  run ! git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/orphan
}

@test "codex dispatch: prune keeps unsafe tasks and preserves run research data" {
  git -C "$FIXTURE" branch task/v9.9.9/dirty
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/dirty" task/v9.9.9/dirty >/dev/null
  printf 'dirty\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/dirty/a.txt"
  git -C "$FIXTURE" checkout -b task/v9.9.9/ahead
  printf 'ahead\n' >"$FIXTURE/ahead.txt"; git -C "$FIXTURE" add ahead.txt; git -C "$FIXTURE" commit -m ahead >/dev/null
  git -C "$FIXTURE" checkout k3d-manager-v9.9.9 >/dev/null
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
  git -C "$FIXTURE" branch task/v9.9.9/running
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.9/ahead.run" "$K3DM_WORKTREE_ROOT/v9.9.9/running.run"
  printf 'not-json\n' >"$K3DM_WORKTREE_ROOT/ledger.jsonl"
  printf 'metrics\n' >"$K3DM_WORKTREE_ROOT/metrics.log"
  printf 'research\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/ahead.run/codex.log"
  printf '%s\n' "$$" >"$K3DM_WORKTREE_ROOT/v9.9.9/running.run/pid"
  before="$(find "$K3DM_WORKTREE_ROOT" -name '*.run' -type f -print | sort | xargs shasum)"
  run dispatch prune
  [ "$status" -eq 0 ]; [[ "$output" == *"keep: v9.9.9/ahead (unapplied commits)"* ]]; [[ "$output" == *"keep: v9.9.9/dirty (uncommitted changes)"* ]]; [[ "$output" == *"keep: v9.9.9/running (worker running)"* ]]
  [[ "$output" == *"pruned: 0 kept: 3"* ]]
  run dispatch prune --yes
  [ "$status" -eq 0 ]; [[ "$output" == *"pruned: 0 kept: 3"* ]]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/dirty" ]; git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/ahead
  [ "$before" = "$(find "$K3DM_WORKTREE_ROOT" -name '*.run' -type f -print | sort | xargs shasum)" ]
  [ "$(<"$K3DM_WORKTREE_ROOT/ledger.jsonl")" = not-json ]; [ "$(<"$K3DM_WORKTREE_ROOT/metrics.log")" = metrics ]
}

@test "codex dispatch: prune rejects unknown options" {
  run dispatch prune --force
  [ "$status" -eq 2 ]; [[ "$output" == *"unknown prune option"* ]]
}

@test "codex dispatch: prune accepts an empty candidates list" {
  run dispatch prune --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"pruned: 0 kept: 0"* ]]
}

@test "codex dispatch: prune uses the archive tag after release branch deletion" {
  git -C "$FIXTURE" branch task/v9.9.9/archived
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/archived" task/v9.9.9/archived >/dev/null
  git -C "$FIXTURE" branch task/v9.9.9/ahead
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" task/v9.9.9/ahead >/dev/null
  printf 'ahead\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/ahead/ahead.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" add ahead.txt
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" -c user.name=Task -c user.email=task@example.com commit -qm ahead
  git -C "$FIXTURE" branch task/v9.9.9/dirty
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/dirty" task/v9.9.9/dirty >/dev/null
  printf 'dirty\n' >>"$K3DM_WORKTREE_ROOT/v9.9.9/dirty/a.txt"
  git -C "$FIXTURE" tag archive/k3d-manager-v9.9.9 k3d-manager-v9.9.9
  git -C "$FIXTURE" push -q origin :k3d-manager-v9.9.9
  git -C "$FIXTURE" update-ref -d refs/remotes/origin/k3d-manager-v9.9.9
  run dispatch prune --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"pruned: v9.9.9/archived"* ]]
  [[ "$output" == *"keep: v9.9.9/ahead (unapplied commits)"* ]]
  [[ "$output" == *"keep: v9.9.9/dirty (uncommitted changes)"* ]]
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/archived" ]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" ]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/dirty" ]
}

@test "codex dispatch: prune keeps a task when git cannot compare its commits" {
  git -C "$FIXTURE" branch task/v9.9.9/ahead
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" task/v9.9.9/ahead >/dev/null
  printf 'ahead\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/ahead/ahead.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" add ahead.txt
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" -c user.name=Task -c user.email=task@example.com commit -qm ahead
  git -C "$FIXTURE" tag archive/k3d-manager-v9.9.9 "$(git -C "$FIXTURE" rev-parse 'k3d-manager-v9.9.9^{tree}')"
  git -C "$FIXTURE" push -q origin :k3d-manager-v9.9.9
  git -C "$FIXTURE" update-ref -d refs/remotes/origin/k3d-manager-v9.9.9
  run ! git -C "$FIXTURE" cherry archive/k3d-manager-v9.9.9 task/v9.9.9/ahead
  run dispatch prune --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"keep: v9.9.9/ahead (its commits could not be compared)"* ]] || { echo "$output"; return 1; }
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/ahead" ]
  git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/ahead
}

@test "codex dispatch: prune keeps a task without a release branch or archive" {
  git -C "$FIXTURE" branch task/v9.9.9/no-ref
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/no-ref" task/v9.9.9/no-ref >/dev/null
  git -C "$FIXTURE" push -q origin :k3d-manager-v9.9.9
  git -C "$FIXTURE" update-ref -d refs/remotes/origin/k3d-manager-v9.9.9
  run dispatch prune --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"keep: v9.9.9/no-ref (no release branch)"* ]]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/no-ref" ]
}

@test "codex dispatch: status uses the archive tag without printing git errors" {
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug archived-status >/dev/null
  sleep 1
  git -C "$FIXTURE" tag archive/k3d-manager-v9.9.9 k3d-manager-v9.9.9
  git -C "$FIXTURE" push -q origin :k3d-manager-v9.9.9
  git -C "$FIXTURE" update-ref -d refs/remotes/origin/k3d-manager-v9.9.9
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/archived-status" commit -q --allow-empty -m archived-task-work
  run dispatch status archived-status
  [ "$status" -eq 0 ]
  [[ "$output" != *"unknown revision"* && "$output" != *"fatal:"* ]]
  [[ "$output" == *"archived-task-work"* ]]
  [[ "$output" == *"task: archived-status"* ]]
}

@test "codex dispatch: status reads the target branch in the repository of the task" {
  local other="$BATS_TEST_TMPDIR/other" task="$K3DM_WORKTREE_ROOT/v9.9.9/elsewhere"
  git init -q "$other"
  git -C "$other" config user.name fixture; git -C "$other" config user.email fixture@example.invalid
  git -C "$other" commit -q --allow-empty -m other-base
  mkdir -p "$task.run"
  git -C "$other" rev-parse HEAD >"$task.run/base"
  git -C "$other" commit -q --allow-empty -m other-branch-tip
  git -C "$other" update-ref refs/remotes/origin/v0.0.2 HEAD
  git -C "$other" worktree add -q -b task/v9.9.9/elsewhere "$task"
  git -C "$task" commit -q --allow-empty -m other-task-work
  printf 'v0.0.2\n' >"$task.run/target"; printf 'other\n' >"$task.run/repo-name"; printf '0\n' >"$task.run/exit"
  run dispatch status elsewhere
  [ "$status" -eq 0 ]
  [[ "$output" == *"other-task-work"* ]]
  [[ "$output" != *"other-branch-tip"* ]]
}

@test "codex dispatch: a folder row matches children by literal prefix" {
  make_spec v9.9.9-folder 'listed/'
  dispatch start --spec docs/plans/v9.9.9-folder.md --slug folder >/dev/null
  sleep 1
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.9/folder/listed/sub"
  printf 'in scope\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/folder/listed/sub/file.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/folder" add listed/sub/file.txt
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/folder" commit -qm folder-file
  run dispatch land --slug folder --no-test
  [ "$status" -eq 0 ]
  [[ "$output" == *"landed: folder"* ]]
}

@test "codex dispatch: folder rows exclude neighbours and empty roots" {
  make_spec v9.9.9-folder 'dir/'
  dispatch start --spec docs/plans/v9.9.9-folder.md --slug neighbour >/dev/null
  sleep 1
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.9/neighbour/dir2"
  printf 'out of scope\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/neighbour/dir2/file.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/neighbour" add dir2/file.txt
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/neighbour" commit -qm neighbour
  run dispatch land --slug neighbour --no-test
  [ "$status" -eq 2 ]
  [[ "$output" == *"out of scope"* ]]
}

@test "codex dispatch: folder rows are literal and slash-only rows match nothing" {
  make_spec v9.9.9-literal 'wild*/' '/' './'
  dispatch start --spec docs/plans/v9.9.9-literal.md --slug literal >/dev/null
  sleep 1
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.9/literal/wildcard"
  printf 'out of scope\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/literal/wildcard/file.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/literal" add wildcard/file.txt
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/literal" commit -qm literal-folder
  run dispatch land --slug literal --no-test
  [ "$status" -eq 2 ]
  [[ "$output" == *"out of scope"* ]]
}

@test "codex dispatch: scope uses the recorded spec, not a root markdown file" {
  export STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  run dispatch start --spec docs/plans/v9.9.9-demo.md; [ "$status" -eq 0 ]; sleep 1
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/demo" ]
  [ "$(<"$K3DM_WORKTREE_ROOT/v9.9.9/demo.run/spec")" = docs/plans/v9.9.9-demo.md ]
  run dispatch status demo
  [ "$status" -eq 0 ]; [[ "$output" == *"scope: in-scope"* ]]
}

@test "codex dispatch: memory-bank is out of scope even when the spec lists it" {
  printf '| `memory-bank/x.md` |\n' >>"$FIXTURE/docs/plans/v9.9.9-demo.md"
  git -C "$FIXTURE" commit -qam "list memory-bank"; git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
  export STUB_EDITS=memory-bank/x.md STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null; sleep 1
  run dispatch status one
  [[ "$output" == *"out-of-scope: memory-bank/x.md"* ]]
}

@test "codex dispatch: edited spec cannot widen scope" {
  export STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null; sleep 1
  printf '| `b.txt` |\n' >>"$K3DM_WORKTREE_ROOT/v9.9.9/one/docs/plans/v9.9.9-demo.md"
  printf 'edited\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/one/b.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" add a.txt b.txt docs/plans/v9.9.9-demo.md
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" commit -m widen >/dev/null
  run dispatch status one
  [[ "$output" == *"out-of-scope: b.txt"* ]]
  [[ "$output" == *"out-of-scope: docs/plans/v9.9.9-demo.md"* ]]
  run dispatch land --slug one --no-test
  [ "$status" -eq 2 ]
}

@test "codex dispatch: scope ignores commits pushed after dispatch" {
  export STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null; sleep 1
  printf 'release change\n' >"$FIXTURE/release.txt"
  git -C "$FIXTURE" add release.txt; git -C "$FIXTURE" commit -m release-change >/dev/null
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
  git -C "$FIXTURE" fetch -q origin k3d-manager-v9.9.9:refs/remotes/origin/k3d-manager-v9.9.9
  run dispatch status one
  [[ "$output" != *"release.txt"* ]]
}

@test "codex dispatch: ledger records scope refusal and valid JSON" {
  export STUB_EDITS=b.txt STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug one >/dev/null; sleep 1
  printf 'out of scope\n' >"$K3DM_WORKTREE_ROOT/v9.9.9/one/b.txt"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" add b.txt; git -C "$K3DM_WORKTREE_ROOT/v9.9.9/one" commit -m out >/dev/null
  run dispatch land --slug one --no-test
  [ "$status" -eq 2 ]
  grep -q '"event":"land_refused"' "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  while IFS= read -r line; do jq -e . >/dev/null <<<"$line"; done <"$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "codex dispatch: instruction files require explicit land authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  [[ "$K3DM_DISPATCH_PUSHGATEWAY_URL" == http://127.0.0.1:9 ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  sed -i.bak '/| `a.txt` |/a\
| `AGENTS.md` |' "$FIXTURE/docs/plans/v9.9.9-demo.md"
  rm -f "$FIXTURE/docs/plans/v9.9.9-demo.md.bak"
  git -C "$FIXTURE" add docs/plans/v9.9.9-demo.md; git -C "$FIXTURE" commit -qm list-instruction-file
  git -C "$FIXTURE" push origin k3d-manager-v9.9.9 >/dev/null
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug protected >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/protected" before
  printf 'new instruction\n' >"$task/AGENTS.md"
  git -C "$task" add AGENTS.md a.txt; git -C "$task" commit -qm protected
  before="$(git -C "$FIXTURE" rev-parse k3d-manager-v9.9.9)"
  run dispatch land --slug protected --no-test
  [ "$status" -eq 2 ]
  [[ "$output" == *'instruction-file: AGENTS.md'* ]]
  run dispatch land --slug protected --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]
  [[ "$output" == *'instruction-file: AGENTS.md'* && "$output" == *'+new instruction'* ]]
  [ "$(git -C "$FIXTURE" rev-parse k3d-manager-v9.9.9)" = "$before" ]
  jq -e -s 'any(.[]; .slug=="protected" and .event=="land_refused" and .reason=="scope" and .detail=="instruction-files")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  if jq -e -s 'any(.[]; .slug=="protected" and .event=="land")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null; then false; fi
  run dispatch land --slug protected --no-test --allow-out-of-scope --allow-instruction-files
  [ "$status" -eq 0 ]
  jq -e -s 'any(.[]; .slug=="protected" and .event=="land" and (.instruction_files|index("AGENTS.md")))' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

@test "codex dispatch: instruction path patterns cover nested names and uncommitted files" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/pattern.argv" STUB_ENV="$BATS_TEST_TMPDIR/pattern.env"
  local path slug task
  for path in scripts/lib/foundation/CLAUDE.md .claude/hooks/x.sh .github/copilot-instructions.md nested/.envrc nested/.mcp.json; do
    slug="pattern-$RANDOM"
    dispatch start --spec docs/plans/v9.9.9-demo.md --slug "$slug" >/dev/null; sleep 1
    task="$K3DM_WORKTREE_ROOT/v9.9.9/$slug"
    mkdir -p "$task/${path%/*}" 2>/dev/null || true
    printf 'protected change\n' >"$task/$path"
    git -C "$task" add "$path" a.txt; git -C "$task" commit -qm protected
    run dispatch land --slug "$slug" --no-test --allow-out-of-scope
    [ "$status" -eq 2 ]
    [[ "$output" == *"instruction-file: $path"* ]]
  done
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug untracked >/dev/null; sleep 1
  task="$K3DM_WORKTREE_ROOT/v9.9.9/untracked"
  git -C "$task" add a.txt; git -C "$task" commit -qm baseline-edit
  mkdir -p "$task/nested"
  printf 'tracked marker\n' >"$task/nested/AGENTS.md"
  git -C "$task" add nested/AGENTS.md; git -C "$task" commit -qm tracked-instruction
  printf 'uncommitted marker\n' >>"$task/nested/AGENTS.md"
  printf 'untracked marker\n' >"$task/nested/CLAUDE.md"
  run dispatch land --slug untracked --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]
  [[ "$output" == *'instruction-file: nested/AGENTS.md'* && "$output" == *'+uncommitted marker'* ]]
  [[ "$output" == *'instruction-file: nested/CLAUDE.md'* && "$output" == *'+untracked marker'* ]]
}

@test "codex dispatch: memory-bank activeContext requires instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ig-active >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ig-active"
  printf 'change\n' >"$task/memory-bank/activeContext.md"
  git -C "$task" add -f memory-bank/activeContext.md a.txt; git -C "$task" commit -qm change
  run dispatch land --slug ig-active --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]; [[ "$output" == *'instruction-file: memory-bank/activeContext.md'* ]] || { echo "$output"; return 1; }
  run dispatch land --slug ig-active --no-test --allow-out-of-scope --allow-instruction-files
  [ "$status" -eq 0 ]
}

@test "codex dispatch: memory-bank progress requires instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  instruction_change_refused ig-progress memory-bank/progress.md
}

@test "codex dispatch: process rules require instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  instruction_change_refused ig-rules docs/process/rules.md
}

@test "codex dispatch: urgent bug loader requires instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  instruction_change_refused ig-urgent scripts/lib/urgent_bugs.py
}

@test "codex dispatch: hermes initializer requires instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  instruction_change_refused ig-hermes-init scripts/lib/hermes/__init__.py
}

@test "codex dispatch: prior art loader requires instruction authorization" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  instruction_change_refused ig-prior-art scripts/lib/hermes/prior_art.py
}

@test "codex dispatch: rename of guarded file remains guarded" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  printf 'baseline instruction\n' >"$FIXTURE/CLAUDE.md"
  git -C "$FIXTURE" add CLAUDE.md; git -C "$FIXTURE" commit -qm baseline-instruction
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.9
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ig-rename >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ig-rename"
  git -C "$task" mv CLAUDE.md notes.md
  git -C "$task" commit -qm rename
  run dispatch land --slug ig-rename --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]; [[ "$output" == *'instruction-file: CLAUDE.md'* ]]
}

@test "codex dispatch: non-ASCII guarded path is printed without quotes" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/guard.argv" STUB_ENV="$BATS_TEST_TMPDIR/guard.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ig-unicode >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ig-unicode"
  mkdir -p "$task/memory-bank"; printf 'change\n' >"$task/memory-bank/é.md"
  git -C "$task" add -f memory-bank/é.md; git -C "$task" commit -qm change
  run dispatch land --slug ig-unicode --no-test --allow-out-of-scope
  [ "$status" -eq 2 ]; [[ "$output" == *'instruction-file: memory-bank/é.md'* ]]
}

@test "codex dispatch: similar paths are not guarded" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/similar.argv" STUB_ENV="$BATS_TEST_TMPDIR/similar.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ig-similar-rules >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ig-similar-rules"
  mkdir -p "$task/docs/process"; printf 'change\n' >"$task/docs/process/rules-notes.md"
  git -C "$task" add docs/process/rules-notes.md a.txt; git -C "$task" commit -qm change
  run dispatch land --slug ig-similar-rules --no-test --allow-out-of-scope
  [ "$status" -eq 0 ]
}

@test "codex dispatch: nested memory-bank path is not guarded" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR/worktrees" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/similar-nested.argv" STUB_ENV="$BATS_TEST_TMPDIR/similar-nested.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ig-similar-nested >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ig-similar-nested"
  mkdir -p "$task/nested/memory-bank"; printf 'change\n' >"$task/nested/memory-bank/x.md"
  git -C "$task" add nested/memory-bank/x.md a.txt; git -C "$task" commit -qm change
  run dispatch land --slug ig-similar-nested --no-test --allow-out-of-scope
  [ "$status" -eq 0 ]
}

@test "codex dispatch: ordinary scope rules remain unchanged" {
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR/fixture" ]]
  export STUB_ARGV="$BATS_TEST_TMPDIR/scope.argv" STUB_ENV="$BATS_TEST_TMPDIR/scope.env"
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug ordinary >/dev/null; sleep 1
  local task="$K3DM_WORKTREE_ROOT/v9.9.9/ordinary"
  printf 'changed\n' >"$task/a.txt"
  git -C "$task" add a.txt; git -C "$task" commit -qm ordinary
  run dispatch land --slug ordinary --no-test
  [ "$status" -eq 0 ]
  git -C "$FIXTURE" push origin k3d-manager-v9.9.9 >/dev/null
  dispatch start --spec docs/plans/v9.9.9-demo.md --slug extra >/dev/null; sleep 1
  task="$K3DM_WORKTREE_ROOT/v9.9.9/extra"
  printf 'out of scope\n' >"$task/extra.txt"
  git -C "$task" add extra.txt a.txt; git -C "$task" commit -qm extra
  run dispatch land --slug extra --no-test
  [ "$status" -eq 2 ]
  run dispatch land --slug extra --no-test --allow-out-of-scope --superseding ordinary
  [ "$status" -eq 0 ]
}

