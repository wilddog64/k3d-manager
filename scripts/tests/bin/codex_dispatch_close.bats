#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

make_review_run() {
  local slug="$1" code="${2:-0}" role="${3-review}" exit_event="${4:-codex_exit}"
  mkdir -p "$K3DM_WORKTREE_ROOT/v9.9.9"
  git -C "$FIXTURE" branch "task/v9.9.9/$slug"
  git -C "$FIXTURE" worktree add "$K3DM_WORKTREE_ROOT/v9.9.9/$slug" "task/v9.9.9/$slug" >/dev/null
  if [[ -n "$role" ]]; then
    printf '{"ts":1,"event":"start","version":"v9.9.9","slug":"%s","repo":"k3d-manager","role":"%s","parent":"parent","run":1}\n' "$slug" "$role" >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
  else
    printf '{"ts":1,"event":"start","version":"v9.9.9","slug":"%s","repo":"k3d-manager","run":1}\n' "$slug" >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
  fi
  printf '{"ts":2,"event":"%s","version":"v9.9.9","slug":"%s","repo":"k3d-manager","exit":%s,"run":1}\n' "$exit_event" "$slug" "$code" >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

append_event() {
  printf '{"ts":3,"event":"%s","version":"v9.9.9","slug":"%s","repo":"k3d-manager"}\n' "$1" "$2" >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "close refuses a primary run (N1)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run primary 0 ""
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch close --slug primary --yes
  [ "$status" -ne 0 ]; [[ "$output" == *"not a review run"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/primary" ]
  git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/primary
}

@test "close refuses a build and a verify role (N1)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run build 0 build; make_review_run verify 0 verify
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  for slug in build verify; do
    run dispatch close --slug "$slug" --yes
    [ "$status" -ne 0 ]; [[ "$output" == *"not a review run"* ]] || false
  done
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "close refuses a review run with nonzero, absent, or superseded exit (N2)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run failed 1; make_review_run absent 0; make_review_run resumed 0
  sed '/"event":"codex_exit".*"slug":"absent"/d' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >"$BATS_TEST_TMPDIR/ledger"
  cp "$BATS_TEST_TMPDIR/ledger" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  append_event resume resumed
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  for slug in failed absent resumed; do
    run dispatch close --slug "$slug" --yes
    [ "$status" -ne 0 ]; [[ "$output" == *"has not finished with exit 0"* ]] || false
  done
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "close refuses landed abandoned and closed runs (N3)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  for slug in land abandon close; do make_review_run "$slug"; append_event "$slug" "$slug"; done
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  for slug in land abandon close; do
    run dispatch close --slug "$slug" --yes
    [ "$status" -ne 0 ]; [[ "$output" == *"already closed"* ]] || false
  done
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "close without yes changes nothing (N4)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run preview
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch close --slug preview
  [ "$status" -eq 2 ]; [[ "$output" == *"would record: close v9.9.9/preview"* ]] || false
  run dispatch close --slug preview --remove
  [ "$status" -eq 2 ]; [[ "$output" == *"would remove:"* ]] || false
  [[ "$output" == *"would delete branch: task/v9.9.9/preview"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/preview" ]
  git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/preview
}

@test "close yes records event and keeps worktree (M1)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run kept
  run dispatch close --slug kept --yes
  [ "$status" -eq 0 ]; [[ "$output" == *"closed: kept"* ]] || false
  [ "$(wc -l <"$K3DM_WORKTREE_ROOT/ledger.jsonl" | tr -d ' ')" -eq 3 ]
  jq -e 'select(.event == "close" and .role == "review" and .removed == false and .version == "v9.9.9" and .slug == "kept" and .repo == "k3d-manager")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
  [ -d "$K3DM_WORKTREE_ROOT/v9.9.9/kept" ]
  git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/kept
}

@test "close yes remove deletes a clean worktree and branch (M2)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run removed
  run dispatch close --slug removed --yes --remove
  [ "$status" -eq 0 ]; [ ! -e "$K3DM_WORKTREE_ROOT/v9.9.9/removed" ]
  run git -C "$FIXTURE" show-ref --verify --quiet refs/heads/task/v9.9.9/removed
  [ "$status" -ne 0 ]
  jq -e 'select(.event == "close" and .removed == true)' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

@test "close yes remove refuses dirty worktree (N5)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run dirty
  touch "$K3DM_WORKTREE_ROOT/v9.9.9/dirty/untracked"
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch close --slug dirty --yes --remove
  [ "$status" -ne 0 ]; [[ "$output" == *"uncommitted changes"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
  [ -f "$K3DM_WORKTREE_ROOT/v9.9.9/dirty/untracked" ]
}

@test "closed run leaves open and abandon refuses it (M3)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run done
  run dispatch open
  [[ "$output" == *"v9.9.9 done"* ]] || false
  run dispatch close --slug done --yes
  [ "$status" -eq 0 ]
  run dispatch open
  [[ "$output" != *"v9.9.9 done"* ]] || false
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch abandon --slug done --yes
  [ "$status" -ne 0 ]; [[ "$output" == *"already closed"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "abandon still records abandon (N6)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run abandoner 0 ""
  run dispatch abandon --slug abandoner --yes
  [ "$status" -eq 0 ]
  [ "$(jq -s '[.[] | select(.event == "abandon")] | length' "$K3DM_WORKTREE_ROOT/ledger.jsonl")" -eq 1 ]
  [ "$(jq -s '[.[] | select(.event == "close")] | length' "$K3DM_WORKTREE_ROOT/ledger.jsonl")" -eq 0 ]
}

@test "close accepts agent exit zero (M1)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run agent 0 review agent_exit
  run dispatch close --slug agent --yes
  [ "$status" -eq 0 ]
  jq -e 'select(.event == "close" and .slug == "agent")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null
}

@test "close refuses agent exit one (N2)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run agent 1 review agent_exit
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch close --slug agent --yes
  [ "$status" -ne 0 ]; [[ "$output" == *"has not finished with exit 0"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "gate status reports closed stall and no next action (M3)" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run gate
  run dispatch gate-status --slug gate --version v9.9.9 --json
  [ "$status" -eq 0 ]; [ "$(printf '%s' "$output" | jq -r .next_action)" != none ]
  run dispatch close --slug gate --yes
  [ "$status" -eq 0 ]
  run dispatch gate-status --slug gate --version v9.9.9 --json
  [ "$status" -eq 0 ]; [ "$(printf '%s' "$output" | jq -r .stall)" = closed ]
  [ "$(printf '%s' "$output" | jq -r .next_action)" = none ]
}

@test "close uses last nonempty linked role and rejects boolean exit" {
  [[ "$K3DM_WORKTREE_ROOT" == "$BATS_TEST_TMPDIR"* ]] || false
  [[ "$FIXTURE" == "$BATS_TEST_TMPDIR"* ]] || false
  make_review_run linked 0 build
  printf '{"ts":3,"event":"link","version":"v9.9.9","slug":"linked","role":"review","parent":"parent"}\n' >>"$K3DM_WORKTREE_ROOT/ledger.jsonl"
  run dispatch close --slug linked --yes
  [ "$status" -eq 0 ]
  make_review_run boolean false review
  cp "$K3DM_WORKTREE_ROOT/ledger.jsonl" "$BATS_TEST_TMPDIR/before"
  run dispatch close --slug boolean --yes
  [ "$status" -eq 2 ]; [[ "$output" == *"has not finished with exit 0"* ]] || false
  cmp "$BATS_TEST_TMPDIR/before" "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}
