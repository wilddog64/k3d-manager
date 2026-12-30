#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2030,SC2031

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

dispatch() { approve_start "$@" || return 1; (cd "$FIXTURE" && "${TEST_DISPATCH_SCRIPT:-$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch}" "$@"); }

make_spec() {
  local name="$1" path
  shift
  cat >"$FIXTURE/docs/plans/$name.md" <<EOF
# $name

**Intent approved:** operator, 2026-11-28

## Files

| File | Change |
|---|---|
EOF
  for path in "$@"; do printf '| `%s` | edit |\n' "$path" >>"$FIXTURE/docs/plans/$name.md"; done
  git -C "$FIXTURE" add "docs/plans/$name.md"
  git -C "$FIXTURE" commit -qm "$name spec"
  git -C "$FIXTURE" push >/dev/null
}

prepare_stub() {
  export STUB_EDITS=a.txt STUB_ARGV="$BATS_TEST_TMPDIR/stub.argv" STUB_ENV="$BATS_TEST_TMPDIR/stub.env"
}

start_task() {
  local slug="$1" spec="$2"
  shift 2
  prepare_stub
  dispatch start --spec "$spec" --slug "$slug" "$@" >/dev/null
  sleep 1
}

assert_task_created() {
  local slug="$1"
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/$slug" ]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/$slug.run" ]
  jq -e -s --arg slug "$slug" 'any(.[]; .slug == $slug and .event == "start")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

assert_task_absent() {
  local slug="$1"
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/$slug" ]
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/$slug.run" ]
  run git -C "$FIXTURE" show-ref --verify --quiet "refs/heads/task/v9.9.9/$slug"
  [ "$status" -ne 0 ]
  run jq -e -s --arg slug "$slug" 'any(.[]; .slug == $slug and .event == "start")' "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  [ "$status" -ne 0 ]
}

make_open_task_with_revision() {
  local slug="$1" revision="$2" run_dir spec=docs/plans/v9.9.9-a.md
  run_dir="$K3DM_WORKTREE_ROOT/v9.9.8/$slug.run"
  [ "$(git -C "$FIXTURE" rev-parse --show-toplevel)" = "$(cd "$FIXTURE" && pwd -P)" ]
  case "$K3DM_WORKTREE_ROOT" in "$BATS_TEST_TMPDIR"/*) ;; *) return 1 ;; esac
  mkdir -p "$run_dir"
  printf '%s\n' "$spec" >"$run_dir/spec"
  printf '%s\n' "$FIXTURE" >"$run_dir/repo"
  printf '%s\n' k3d-manager-v9.9.8 >"$run_dir/target"
  printf '%s\n' k3d-manager >"$run_dir/repo-name"
  printf '%s\n' "$revision" >"$run_dir/base"
  cp "$FIXTURE/$spec" "$run_dir/spec.md"
  shasum -a 256 "$run_dir/spec.md" | awk '{print $1}' >"$run_dir/spec-sha256"
  jq -nc --arg slug "$slug" '{ts:1,event:"start",version:"v9.9.8",slug:$slug,repo:"k3d-manager",run:1}' >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

record_event() {
  local event="$1" slug="$2" repo="${3:-k3d-manager}"
  jq -nc --arg event "$event" --arg slug "$slug" --arg repo "$repo" \
    '{ts:1,event:$event,version:"v9.9.9",slug:$slug,repo:$repo}' >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

setup_project_repo() {
  local origin="$BATS_TEST_TMPDIR/project-origin.git"
  export PROJECT_REPO="$BATS_TEST_TMPDIR/project-repo"
  git init --bare "$origin" >/dev/null
  git clone "$origin" "$PROJECT_REPO" >/dev/null
  git -C "$PROJECT_REPO" checkout -b project-work >/dev/null
  git -C "$PROJECT_REPO" config user.email project@example.com
  git -C "$PROJECT_REPO" config user.name Project
  printf 'project file\n' >"$PROJECT_REPO/a.txt"
  git -C "$PROJECT_REPO" add a.txt
  git -C "$PROJECT_REPO" commit -qm base
  git -C "$PROJECT_REPO" push -u origin project-work >/dev/null
  export K3DM_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects.list"
  printf 'k3d-manager|%s|wilddog64/k3d-manager|branch|main\nproject-x|%s|org/project-x|tag|main\n' \
    "$FIXTURE" "$PROJECT_REPO" >"$K3DM_PROJECTS_LIST"
}

@test "open same-file build dispatch refuses before creating a task" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task overlap-a docs/plans/v9.9.9-a.md
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug overlap-b
  [ "$status" -eq 2 ]
  [[ "$output" == *"refused: a.txt is in open dispatch v9.9.9/overlap-a"* ]]
  [[ "$output" == *"see docs/process/rules.md#dispatch-wip-limit"* ]]
  assert_task_absent overlap-b
}

@test "positive control: open A on X allows B on Y" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b docs/note.md
  start_task positive-a docs/plans/v9.9.9-a.md
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug positive-b
  [ "$status" -eq 0 ]
  assert_task_created positive-b
}

@test "landed A does not block B on X" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task landed-a docs/plans/v9.9.9-a.md
  record_event land landed-a
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug landed-b
  [ "$status" -eq 0 ]
  assert_task_created landed-b
}

@test "abandoned A does not block B on X" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task abandoned-a docs/plans/v9.9.9-a.md
  run dispatch abandon --slug abandoned-a --version v9.9.9 --yes
  [ "$status" -eq 0 ]
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug abandoned-b
  [ "$status" -eq 0 ]
  assert_task_created abandoned-b
}

@test "restarted slug uses the latest start and still blocks B on X" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task restarted-a docs/plans/v9.9.9-a.md
  record_event abandon restarted-a
  record_event start restarted-a
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug restarted-b
  [ "$status" -eq 2 ]
  [[ "$output" == *"refused: a.txt is in open dispatch v9.9.9/restarted-a"* ]]
  assert_task_absent restarted-b
}

@test "review role on A start does not block B on X" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task review-start-a docs/plans/v9.9.9-a.md --parent parent --role review
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug review-start-b
  [ "$status" -eq 0 ]
  assert_task_created review-start-b
}

@test "review role attached by link does not block B on X" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task review-link-a docs/plans/v9.9.9-a.md
  run dispatch link --slug review-link-a --version v9.9.9 --parent parent --role review
  [ "$status" -eq 0 ]
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug review-link-b
  [ "$status" -eq 0 ]
  assert_task_created review-link-b
}

@test "open project task does not block k3d-manager pool" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  setup_project_repo
  start_task project-other-a docs/plans/v9.9.9-a.md --project project-x --branch project-work
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug project-other-b
  [ "$status" -eq 0 ]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/project-other-b" ]
}

@test "open --repo task without project does not block k3d-manager pool" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  setup_project_repo
  start_task repo-other-a docs/plans/v9.9.9-a.md --repo "$PROJECT_REPO" --branch project-work
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug repo-other-b
  [ "$status" -eq 0 ]
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/repo-other-b" ]
}

@test "unreadable open spec refuses B with land-or-abandon guidance" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task unreadable-a docs/plans/v9.9.9-a.md
  local run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/unreadable-a.run"
  rm -f "$run_dir/spec.md" "$run_dir/spec-sha256" "$run_dir/spec-base" "$run_dir/base"
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug unreadable-b
  [ "$status" -eq 2 ]
  [[ "$output" == *"refused: open dispatch v9.9.9/unreadable-a has no readable spec; land or abandon it"* ]]
  assert_task_absent unreadable-b
}

@test "open task with missing run directory is skipped" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  start_task missing-run-a docs/plans/v9.9.9-a.md
  rm -rf "$K3DM_WORKTREE_ROOT/v9.9.9/missing-run-a.run"
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug missing-run-b
  [ "$status" -eq 0 ]
  assert_task_created missing-run-b
}

@test "deleted open release branch uses its archive tag and does not block another task" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b docs/note.md
  git -C "$FIXTURE" branch k3d-manager-v9.9.8 k3d-manager-v9.9.9
  git -C "$FIXTURE" push -q origin k3d-manager-v9.9.8
  git -C "$FIXTURE" tag archive/k3d-manager-v9.9.8 k3d-manager-v9.9.8
  git -C "$FIXTURE" push -q origin :k3d-manager-v9.9.8
  git -C "$FIXTURE" update-ref -d refs/remotes/origin/k3d-manager-v9.9.8
  make_open_task_with_revision archived-task missing-base
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug new-task
  [ "$status" -eq 0 ]
  assert_task_created new-task
}

@test "open task without any readable branch tag or base names the blocking task" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b docs/note.md
  make_open_task_with_revision missing-ref-task missing-base
  [ -f "$K3DM_WORKTREE_ROOT/v9.9.8/missing-ref-task.run/spec.md" ]
  jq -e 'select(.slug=="missing-ref-task")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug new-task
  [ "$status" -eq 2 ] || { echo "$output"; return 1; }
  [[ "$output" == *"v9.9.8/missing-ref-task"* ]]
  assert_task_absent new-task
}

@test "project overlap reads the start-time spec snapshot against its target base" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  setup_project_repo
  start_task project-snapshot-a docs/plans/v9.9.9-a.md --project project-x --branch project-work
  local run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/project-snapshot-a.run" base
  base="$(cat "$run_dir/base")"
  [ -s "$run_dir/spec.md" ]
  [ "$(cat "$run_dir/spec-sha256")" = "$(shasum -a 256 "$run_dir/spec.md" | awk '{print $1}')" ]
  git -C "$PROJECT_REPO" cat-file -e "$base^{commit}"
  run git -C "$FIXTURE" cat-file -e "$base^{commit}"
  [ "$status" -ne 0 ]
  run dispatch start --project project-x --branch project-work --spec docs/plans/v9.9.9-b.md --slug project-snapshot-b
  [ "$status" -eq 2 ]
  [[ "$output" == *"refused: a.txt is in open dispatch v0.0.1/project-snapshot-a"* ]]
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/project-snapshot-b" ]
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/project-snapshot-b.run" ]
}

@test "multiple overlap refusal lines are sorted by path and end with the rules link" {
  make_spec v9.9.9-a docs/note.md a.txt
  make_spec v9.9.9-b docs/note.md a.txt
  start_task sorted-a docs/plans/v9.9.9-a.md
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug sorted-b
  [ "$status" -eq 2 ]
  local first second refusal_lines
  refusal_lines="$(printf '%s\n' "$output" | sed -n '/^refused:/p')"
  first="$(printf '%s\n' "$refusal_lines" | sed -n '1p')"
  second="$(printf '%s\n' "$refusal_lines" | sed -n '2p')"
  [[ "$first" == "refused: a.txt is in open dispatch v9.9.9/sorted-a; land or abandon it, or fold this work into it" ]]
  [[ "$second" == "refused: docs/note.md is in open dispatch v9.9.9/sorted-a; land or abandon it, or fold this work into it" ]]
  [[ "$(printf '%s\n' "$output" | tail -n 1)" == "see docs/process/rules.md#dispatch-wip-limit" ]]
  assert_task_absent sorted-b
}

@test "overlap override records reason and related task" {
  make_spec v9.9.9-a a.txt
  make_spec v9.9.9-b a.txt
  export STUB_EDITS=a.txt STUB_ARGV="$BATS_TEST_TMPDIR/a.argv" STUB_ENV="$BATS_TEST_TMPDIR/a.env"
  dispatch start --spec docs/plans/v9.9.9-a.md --slug override-a >/dev/null
  sleep 1
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug override-b --allow-overlap "P1 release blocker"
  [ "$status" -eq 0 ]
  jq -e -s 'map(select(.event == "start" and .slug == "override-b"))[0].overlap_override == {"reason":"P1 release blocker","with":["v9.9.9/override-a"]}' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

@test "overlap override rejects empty and overlong reasons" {
  make_spec v9.9.9-b a.txt
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug invalid-empty --allow-overlap ''
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid --allow-overlap reason"* ]]
  local long_reason
  long_reason="$(printf '%201s' '' | tr ' ' x)"
  run dispatch start --spec docs/plans/v9.9.9-b.md --slug invalid-long --allow-overlap "$long_reason"
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid --allow-overlap reason"* ]]
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/invalid-empty.run" ]
  [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/invalid-long.run" ]
}
