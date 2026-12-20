#!/usr/bin/env bats

setup() {
  load ../test_helpers
}

@test "require_timeout names coreutils when timeout is missing" {
  local empty="$BATS_TEST_TMPDIR/empty" stub="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$empty" "$stub"
  [[ "$empty" == "$BATS_TEST_TMPDIR/"* && "$stub" == "$BATS_TEST_TMPDIR/"* ]]
  printf '#!/bin/sh\nexit 0\n' > "$stub/timeout"
  chmod +x "$stub/timeout"
  local PATH="$empty"
  run require_timeout
  [ "$status" -eq 1 ]
  [[ "$output" == *'install coreutils'* ]]
  PATH="$stub"
  run require_timeout
  [ "$status" -eq 0 ]
}

@test "tree_snapshot sees new bytes with the old size and time, and a new mode" {
  local root="$BATS_TEST_TMPDIR/same" before
  mkdir -p "$root"
  printf 'one' > "$root/file"
  chmod 600 "$root/file"
  touch -t 202601010000.00 "$root/file"
  before="$(tree_snapshot "$root")"
  printf 'two' > "$root/file"
  touch -t 202601010000.00 "$root/file"
  [ "$before" != "$(tree_snapshot "$root")" ]
  printf 'one' > "$root/file"
  touch -t 202601010000.00 "$root/file"
  [ "$before" = "$(tree_snapshot "$root")" ]
  chmod 700 "$root/file"
  [ "$before" != "$(tree_snapshot "$root")" ]
}

@test "tree_snapshot changes when a file inside changes" {
  local root="$BATS_TEST_TMPDIR/tree" before after
  [[ "$root" == "$BATS_TEST_TMPDIR/"* ]]
  mkdir -p "$root/nested"
  printf 'one' > "$root/nested/file"
  before="$(tree_snapshot "$root")"
  after="$(tree_snapshot "$root")"
  [ "$before" = "$after" ]
  printf 'longer content' > "$root/nested/file"
  after="$(tree_snapshot "$root")"
  [ "$before" != "$after" ]
  before="$after"
  touch "$root/nested/added"
  after="$(tree_snapshot "$root")"
  [ "$before" != "$after" ]
  [ "$(tree_snapshot "$root/missing")" = absent ]
  [ "$(tree_snapshot "$root/nested/file")" != absent ]
  ln -s missing "$root/broken"
  before="$(tree_snapshot "$root")"
  ln -sfn another "$root/broken"
  [ "$before" != "$(tree_snapshot "$root")" ]
  [ "$(tree_snapshot "$root/broken")" != absent ]
}
