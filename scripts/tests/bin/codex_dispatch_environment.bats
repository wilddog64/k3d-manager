#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

# Each dispatcher starts from a clean environment with made-up credentials, so a red test cannot
# print a real one. The stubs record names only.
dispatch_in_session() {
  local name
  local -a session=()
  export FAKE_API_TOKEN=made-up-credential CLAUDE_CODE_MESSAGING_TOKEN=made-up SSH_AUTH_SOCK=/made-up KUBECONFIG=/made-up
  export STUB_ARGV="$BATS_TEST_TMPDIR/stub.argv" STUB_ENV="$BATS_TEST_TMPDIR/stub.env" AGY_ARGV="$BATS_TEST_TMPDIR/agy.argv"
  while IFS= read -r name; do session+=("$name=${!name}"); done < <(compgen -e | grep -E \
    '^((K3DM|STUB|AGY|METRICS)_[A-Z_]*|HOME|PATH|TMPDIR|CODEX_HOME|FAKE_API_TOKEN|CLAUDE_CODE_MESSAGING_TOKEN|SSH_AUTH_SOCK|KUBECONFIG)$')
  (cd "$FIXTURE" && env -i "${session[@]}" "${DISPATCHER:-$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch}" "$@")
}

record_names_of() {
  mv "$1" "$1.real"
  printf '#!/usr/bin/env bash\nenv | cut -d= -f1 | sort >"%s/names.${1:-none}"\nexec "%s.real" "$@"\n' "$BATS_TEST_TMPDIR" "$1" >"$1"
  chmod +x "$1"
}

wait_for_worker() {
  local run_dir="$K3DM_WORKTREE_ROOT/v9.9.9/$1.run" _
  for _ in {1..100}; do
    if [[ -f "$run_dir/exit" && -f "$run_dir/pid" ]] && ! kill -0 "$(<"$run_dir/pid")" 2>/dev/null; then return 0; fi
    sleep 0.1
  done
  echo "worker did not finish: $1" >&2
  return 1
}

names_are_clean() {
  local name file="$BATS_TEST_TMPDIR/names.$1"
  shift
  [[ -s "$file" ]] || { echo "no names recorded in $file"; return 1; }
  for name in HOME PATH "$@"; do
    grep -qx "$name" "$file" || { echo "missing: $name"; return 1; }
  done
  if grep -xE 'FAKE_API_TOKEN|CLAUDE_CODE_MESSAGING_TOKEN|SSH_AUTH_SOCK|KUBECONFIG' "$file"; then return 1; fi
  rm "$file"
}

codex_start_and_resume() {
  local slug="$1"
  shift
  record_names_of "$K3DM_CODEX_BIN"
  dispatch_in_session start --spec docs/plans/v9.9.9-demo.md --slug "$slug" "$@" >/dev/null
  wait_for_worker "$slug"
  names_are_clean exec K3DM_REPO_ROOT
  printf 'follow up\n' >"$BATS_TEST_TMPDIR/p.md"
  dispatch_in_session resume --slug "$slug" --prompt-file "$BATS_TEST_TMPDIR/p.md" --reason correction >/dev/null
  wait_for_worker "$slug"
  names_are_clean exec K3DM_REPO_ROOT
  grep -q 'exec resume' "$STUB_ARGV"
}

finished_task() {
  dispatch_in_session start --spec docs/plans/v9.9.9-demo.md --slug "$1" >/dev/null
  wait_for_worker "$1"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/$1" commit -qam reviewed-change
}

record_names_in_gate() {
  printf '#!/usr/bin/env bash\nenv | cut -d= -f1 | sort >"%s/names.gate"\n' "$BATS_TEST_TMPDIR" >"$K3DM_WORKTREE_ROOT/v9.9.9/$1/scripts/ci/fast_gate.sh"
  git -C "$K3DM_WORKTREE_ROOT/v9.9.9/$1" commit -qam gate-records-names
}

@test "clean environment: codex start and resume" { codex_start_and_resume plain; }
@test "clean environment: codex start and resume with a model" { codex_start_and_resume model --model gpt-test; }
@test "clean environment: codex start and resume with network" { codex_start_and_resume net --network; }
@test "clean environment: codex start and resume with network and a model" { codex_start_and_resume both --network --model gpt-test; }

@test "clean environment: agy models, start and resume" {
  record_names_of "$K3DM_AGY_BIN"
  dispatch_in_session start --spec docs/plans/v9.9.9-demo.md --slug agy --agent agy >/dev/null
  wait_for_worker agy
  names_are_clean models
  names_are_clean --print K3DM_REPO_ROOT
  printf 'follow up\n' >"$BATS_TEST_TMPDIR/p.md"
  dispatch_in_session resume --slug agy --prompt-file "$BATS_TEST_TMPDIR/p.md" --reason correction >/dev/null
  wait_for_worker agy
  names_are_clean --print K3DM_REPO_ROOT
  grep -q -- '--conversation' "$AGY_ARGV"
}

@test "clean environment: land test with the lock, and the fast gate" {
  finished_task locked
  record_names_in_gate locked
  export K3DM_TEST_LOCK_DIR="$BATS_TEST_TMPDIR/lock"
  run dispatch_in_session land --slug locked --test "env | cut -d= -f1 | sort >'$BATS_TEST_TMPDIR/names.test'"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  names_are_clean test K3DM_REPO_ROOT
  names_are_clean gate K3DM_REPO_ROOT
}

@test "clean environment: land test without the lock" {
  finished_task unlocked
  export K3DM_TEST_LOCK=0
  run dispatch_in_session land --slug unlocked --test "env | cut -d= -f1 | sort >'$BATS_TEST_TMPDIR/names.test'"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  names_are_clean test K3DM_REPO_ROOT
}

@test "clean environment: the fast gate with --no-test" {
  finished_task gate
  record_names_in_gate gate
  run dispatch_in_session land --slug gate --no-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  names_are_clean gate K3DM_REPO_ROOT
}

@test "clean environment: a failing land test cannot print a credential" {
  finished_task printing
  export K3DM_FAKE_PLAIN=plain-control K3DM_TEST_LOCK=0
  # shellcheck disable=SC2016 # the land test expands them
  run dispatch_in_session land --slug printing --test 'echo "<$FAKE_API_TOKEN> $K3DM_FAKE_PLAIN"; exit 1'
  [ "$status" -ne 0 ]
  local found
  found="$(grep -rhF '<' "$K3DM_WORKTREE_ROOT/v9.9.9/printing.run" | grep -F plain-control | sort -u)"
  [ "$found" = "<> plain-control" ]
  run grep -rlF made-up-credential "$K3DM_WORKTREE_ROOT/v9.9.9/printing.run"
  [ "$status" -eq 1 ]
}

@test "clean environment: no start, resume or land without the program" {
  finished_task kept
  local root="$BATS_TEST_TMPDIR/dispatcher" command before
  mkdir -p "$root/bin"
  cp "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" "$root/bin/"
  ln -s "$BATS_TEST_DIRNAME/../../../scripts" "$root/scripts"
  printf 'follow up\n' >"$BATS_TEST_TMPDIR/p.md"
  before="$(s1_snapshot; git -C "$ORIGIN" rev-parse k3d-manager-v9.9.9)"
  export DISPATCHER="$root/bin/k3dm-codex-dispatch"
  for command in "start --spec docs/plans/v9.9.9-demo.md --slug new" "resume --slug kept --prompt-file $BATS_TEST_TMPDIR/p.md --reason correction" "land --slug kept --no-test"; do
    # shellcheck disable=SC2086 # split into arguments on purpose
    run dispatch_in_session $command
    [ "$status" -eq 2 ] || { echo "$command: $status $output"; false; }
    [[ "$output" == *"k3dm-clean-env not found"* ]] || { echo "$command: $output"; false; }
  done
  [ "$(s1_snapshot; git -C "$ORIGIN" rev-parse k3d-manager-v9.9.9)" = "$before" ]
  ln -s "$BATS_TEST_DIRNAME/../../../bin/k3dm-clean-env" "$root/bin/k3dm-clean-env"
  run dispatch_in_session land --slug kept --no-test
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}
