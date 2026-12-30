#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

setup() {
  unset K3DM_TEST_LOCK K3DM_TEST_LOCK_BIN K3DM_TEST_LOCK_DIR K3DM_TEST_LOCK_WAIT K3DM_TEST_LOCK_HELD K3DM_FAST_GATE_LOCKED
  export K3DM_DISPATCH_PRIOR_ART=0
  export K3DM_AGY_USAGE_CMD=""
  export HOME="$BATS_TEST_TMPDIR/home" K3DM_WORKTREE_ROOT="$BATS_TEST_TMPDIR/worktrees"
  export K3DM_DISPATCH_PUSHGATEWAY_URL=http://127.0.0.1:9
  mkdir -p "$HOME" "$K3DM_WORKTREE_ROOT"
  export FIXTURE="$BATS_TEST_TMPDIR/manager" ORIGIN="$BATS_TEST_TMPDIR/manager.git"
  export DIRUSED="$BATS_TEST_TMPDIR/dirused" DORIGIN="$BATS_TEST_TMPDIR/dirused.git"
  export K3DM_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects.list"
  git init --bare "$ORIGIN" >/dev/null
  git clone "$ORIGIN" "$FIXTURE" >/dev/null
  git -C "$FIXTURE" checkout -b k3d-manager-v1.44.2 >/dev/null
  git -C "$FIXTURE" config user.email test@example.com
  git -C "$FIXTURE" config user.name Test
  mkdir -p "$FIXTURE/docs/plans" "$FIXTURE/scripts/ci" "$FIXTURE/memory-bank"
  printf 'base\n' >"$FIXTURE/a.txt"
  printf '#!/bin/sh\nexit 0\n' >"$FIXTURE/scripts/ci/fast_gate.sh"
  printf '# Spec\n\n**Intent approved:** operator, 2026-11-17\n\n## Files\n\n| File |\n|---|\n| `a.txt` |\n' >"$FIXTURE/docs/plans/v1.44.2-demo.md"
  git -C "$FIXTURE" add .
  git -C "$FIXTURE" commit -m base >/dev/null
  git -C "$FIXTURE" push -u origin k3d-manager-v1.44.2 >/dev/null
  git init --bare "$DORIGIN" >/dev/null
  git clone "$DORIGIN" "$DIRUSED" >/dev/null
  git -C "$DIRUSED" config user.email test@example.com
  git -C "$DIRUSED" config user.name Test
  git -C "$DIRUSED" checkout -b feat >/dev/null
  printf 'base\n' >"$DIRUSED/a.txt"
  git -C "$DIRUSED" add .; git -C "$DIRUSED" commit -m base >/dev/null
  git -C "$DIRUSED" push -u origin feat >/dev/null
  git -C "$DIRUSED" tag v0.0.4; git -C "$DIRUSED" push origin v0.0.4 >/dev/null
  printf 'k3d-manager|%s|wilddog64/k3d-manager|branch|main\ndirused|%s|wilddog64/dirused|tag|main\n' "$FIXTURE" "$DIRUSED" >"$K3DM_PROJECTS_LIST"
  [ -d "$FIXTURE/.git" ] && [ -d "$DIRUSED/.git" ] && [ -f "$K3DM_PROJECTS_LIST" ]
  export K3DM_CODEX_BIN="$BATS_TEST_TMPDIR/codex"
  cat >"$K3DM_CODEX_BIN" <<'EOF'
#!/bin/sh
printf 'session id: 01a122dd-71c3-7763-87f0-3de505f10168\n'
EOF
  chmod +x "$K3DM_CODEX_BIN"
}

dispatch() { approve_start "$@" || return 1; (cd "$FIXTURE" && "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" "$@"); }

project_spec() {
  mkdir -p "$DIRUSED/docs/plans"
  cat >"$DIRUSED/docs/plans/dirused-demo.md" <<'EOF'
# Project task

**Intent approved:** operator, 2026-12-21

## Files

| File | Change |
|---|---|
| `a.txt` | edit |
EOF
  git -C "$DIRUSED" add docs/plans/dirused-demo.md
  git -C "$DIRUSED" commit -m 'add project spec' >/dev/null
  git -C "$DIRUSED" push origin feat >/dev/null
}

@test "T1 project spec snapshots pushed blob and records qualified path" {
  project_spec
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t1
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run cat "$K3DM_WORKTREE_ROOT/v0.0.5/t1.run/spec"
  [ "$output" = dirused:docs/plans/dirused-demo.md ]
  cmp "$DIRUSED/docs/plans/dirused-demo.md" "$K3DM_WORKTREE_ROOT/v0.0.5/t1.run/spec.md"
  [ "$(cat "$K3DM_WORKTREE_ROOT/v0.0.5/t1.run/spec-base")" = "$(git -C "$DIRUSED" rev-parse origin/feat)" ]
  jq -e -s 'any(.[]; .slug=="t1" and .spec=="dirused:docs/plans/dirused-demo.md")' "$K3DM_WORKTREE_ROOT/ledger.jsonl"
}

@test "T2 same path reads project blob while bare path reads manager document" {
  project_spec
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t2
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  cmp "$DIRUSED/docs/plans/dirused-demo.md" "$K3DM_WORKTREE_ROOT/v0.0.5/t2.run/spec.md"
  run dispatch start --spec docs/plans/v1.44.2-demo.md --slug t2-manager
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(cat "$K3DM_WORKTREE_ROOT/v1.44.2/t2-manager.run/spec")" = docs/plans/v1.44.2-demo.md ]
}

refused() {
  local want="$1"; shift
  run dispatch start "$@" --slug tr
  [ "$status" -eq 2 ] || { echo "status $status: $output"; return 1; }
  [[ "$output" == *"$want"* ]] || { echo "missing text: $want"; echo "$output"; return 1; }
  [[ "$output" != *k3dm-spec.* ]] || { echo "temporary path in output: $output"; return 1; }
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.5/tr" ] || { echo "worktree created"; return 1; }
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.5/tr.run" ] || { echo "run folder created"; return 1; }
  if [ -f "$K3DM_WORKTREE_ROOT/ledger.jsonl" ] && jq -e -s 'any(.[]; .slug=="tr")' "$K3DM_WORKTREE_ROOT/ledger.jsonl" >/dev/null; then echo "ledger row written"; return 1; fi
}

PS=dirused:docs/plans/dirused-demo.md

@test "T3 malformed and mismatched project spec forms refuse before creating task" {
  refused "--spec project 'nope' differs from --project 'dirused'" --project dirused --branch feat --spec nope:docs/plans/x.md || return 1
  refused "--spec PROJECT:PATH requires --project PROJECT (not k3d-manager)" --branch feat --spec dirused:docs/plans/x.md || return 1
  refused "--spec PROJECT:PATH requires --project PROJECT (not k3d-manager)" --project dirused --branch feat --spec k3d-manager:docs/plans/x.md || return 1
  refused "--spec path must be docs/plans/NAME.md or docs/bugs/NAME.md: ../x.md" --project dirused --branch feat --spec dirused:../x.md || return 1
  refused "--spec path must be docs/plans/NAME.md or docs/bugs/NAME.md: docs/plans/a/b.md" --project dirused --branch feat --spec dirused:docs/plans/a/b.md || return 1
  refused "--spec path must be docs/plans/NAME.md or docs/bugs/NAME.md: README.md" --project dirused --branch feat --spec dirused:README.md
}

@test "T3b document not on origin/feat is refused" {
  refused "spec is not a normal file on origin/feat: docs/plans/missing.md" --project dirused --branch feat --spec dirused:docs/plans/missing.md
}

@test "T3c link on origin/feat is refused" {
  project_spec
  ln -s dirused-demo.md "$DIRUSED/docs/plans/link.md"
  git -C "$DIRUSED" add docs/plans/link.md; git -C "$DIRUSED" commit -m link >/dev/null; git -C "$DIRUSED" push origin feat >/dev/null
  [ "$(git -C "$DIRUSED" ls-tree origin/feat docs/plans/link.md | cut -c1-6)" = 120000 ]
  refused "spec is not a normal file on origin/feat: docs/plans/link.md" --project dirused --branch feat --spec dirused:docs/plans/link.md
}

@test "T3d executable document on origin/feat is refused" {
  project_spec
  git -C "$DIRUSED" update-index --chmod=+x docs/plans/dirused-demo.md; git -C "$DIRUSED" commit -m exec >/dev/null; git -C "$DIRUSED" push origin feat >/dev/null
  [ "$(git -C "$DIRUSED" ls-tree origin/feat docs/plans/dirused-demo.md | cut -c1-6)" = 100755 ]
  refused "spec is not a normal file on origin/feat: docs/plans/dirused-demo.md" --project dirused --branch feat --spec "$PS"
}

@test "T3e committed but not pushed change is refused" {
  project_spec
  printf 'local only\n' >>"$DIRUSED/docs/plans/dirused-demo.md"
  git -C "$DIRUSED" commit -am unpushed >/dev/null
  [ "$(git -C "$DIRUSED" rev-parse HEAD)" != "$(git -C "$DIRUSED" rev-parse origin/feat)" ]
  refused "spec in the project checkout differs from origin/feat; commit and push it" --project dirused --branch feat --spec "$PS"
}

@test "T3f uncommitted change in the checkout is refused" {
  project_spec
  printf 'edit\n' >>"$DIRUSED/docs/plans/dirused-demo.md"
  refused "spec in the project checkout differs from origin/feat; commit and push it" --project dirused --branch feat --spec "$PS"
}

@test "T3g link in the checkout to a file with the same bytes is refused" {
  project_spec
  cp "$DIRUSED/docs/plans/dirused-demo.md" "$BATS_TEST_TMPDIR/same.md"
  rm "$DIRUSED/docs/plans/dirused-demo.md"; ln -s "$BATS_TEST_TMPDIR/same.md" "$DIRUSED/docs/plans/dirused-demo.md"
  [ "$(git -C "$DIRUSED" hash-object "$DIRUSED/docs/plans/dirused-demo.md")" = "$(git -C "$DIRUSED" rev-parse origin/feat:docs/plans/dirused-demo.md)" ]
  refused "spec in the project checkout differs from origin/feat; commit and push it" --project dirused --branch feat --spec "$PS"
}

@test "T3h broken link in the checkout is refused" {
  project_spec
  rm "$DIRUSED/docs/plans/dirused-demo.md"; ln -s "$BATS_TEST_TMPDIR/nothing.md" "$DIRUSED/docs/plans/dirused-demo.md"
  [ -L "$DIRUSED/docs/plans/dirused-demo.md" ] && [ ! -e "$DIRUSED/docs/plans/dirused-demo.md" ]
  refused "spec in the project checkout differs from origin/feat; commit and push it" --project dirused --branch feat --spec "$PS"
}

@test "T4 project spec intent and Files checks use a temporary blob path only internally" {
  project_spec
  python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); p.write_text(p.read_text().replace("**Intent approved:**", "Intent missing:"))'  "$DIRUSED/docs/plans/dirused-demo.md"
  git -C "$DIRUSED" add .; git -C "$DIRUSED" commit -m bad-intent >/dev/null; git -C "$DIRUSED" push origin feat >/dev/null
  mkdir -p "$BATS_TEST_TMPDIR/tmp"; export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t4
  [ "$status" -eq 2 ]; [[ "$output" == *'dirused:docs/plans/dirused-demo.md'* && "$output" != *k3dm-spec.* ]]
  [ -z "$(find "$TMPDIR" -type f -print -quit)" ]
}

@test "T4b document without a Files path is refused with the qualified name" {
  project_spec
  python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); p.write_text(p.read_text().replace("| `a.txt` | edit |", "| none | edit |"))' "$DIRUSED/docs/plans/dirused-demo.md"
  git -C "$DIRUSED" commit -am no-files >/dev/null; git -C "$DIRUSED" push origin feat >/dev/null
  mkdir -p "$BATS_TEST_TMPDIR/tmp"; export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  refused "spec has no backticked path in its ## Files section: $PS" --project dirused --branch feat --spec "$PS" || return 1
  [ -z "$(find "$TMPDIR" -type f -print -quit)" ]
}

@test "T4c temporary copy is removed after a start that works" {
  project_spec
  mkdir -p "$BATS_TEST_TMPDIR/tmp"; export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  run dispatch start --project dirused --branch feat --spec "$PS" --slug t4c
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ -z "$(find "$TMPDIR" -name 'k3dm-spec.*' -print -quit)" ]
}

@test "T5 manager unpushed commit does not block project spec" {
  project_spec
  printf 'local
' >"$FIXTURE/local.txt"; git -C "$FIXTURE" add local.txt; git -C "$FIXTURE" commit -m local >/dev/null
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t5
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run dispatch start --spec docs/plans/v1.44.2-demo.md --slug t5-manager
  [ "$status" -eq 2 ]; [[ "$output" == *'HEAD is not pushed'* ]]
}

@test "T6 scope refuses a changed project spec itself" {
  project_spec
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t6
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  sleep 2; wt="$K3DM_WORKTREE_ROOT/v0.0.5/t6"
  printf 'change
' >>"$wt/docs/plans/dirused-demo.md"; git -C "$wt" add .; git -C "$wt" commit -m change-spec >/dev/null
  run dispatch land --slug t6 --test true
  [ "$status" -eq 2 ]; [[ "$output" == *'out-of-scope'* ]]
}

@test "T7 landing project task never changes same-path manager spec" {
  project_spec
  original="$(git -C "$FIXTURE" hash-object docs/plans/v1.44.2-demo.md)"
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t7
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  sleep 2; wt="$K3DM_WORKTREE_ROOT/v0.0.5/t7"; printf 'edit
' >>"$wt/a.txt"; git -C "$wt" add a.txt; git -C "$wt" commit -m edit >/dev/null
  run dispatch land --slug t7 --test true
  [ "$status" -eq 0 ] || { echo "$output"; false; }; [[ "$output" == *'spec is in dirused'* ]]
  [ "$(git -C "$FIXTURE" hash-object docs/plans/v1.44.2-demo.md)" = "$original" ]
}

@test "T8 project spec participates in overlap checks" {
  project_spec
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t8a
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t8b
  [ "$status" -eq 2 ] || { echo "rc=$status $output"; false; }; [[ "$output" == *'open dispatch'* ]] || { echo "$output"; false; }
}

@test "T9 checkout on another branch without spec uses origin blob" {
  project_spec
  git -C "$DIRUSED" checkout --orphan other >/dev/null 2>&1
  git -C "$DIRUSED" rm -rf . >/dev/null 2>&1 || true
  printf 'other
' >"$DIRUSED/a.txt"; git -C "$DIRUSED" add .; git -C "$DIRUSED" commit -m other >/dev/null
  run dispatch start --project dirused --branch feat --spec dirused:docs/plans/dirused-demo.md --slug t9
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  cmp <(git -C "$DIRUSED" show origin/feat:docs/plans/dirused-demo.md) "$K3DM_WORKTREE_ROOT/v0.0.5/t9.run/spec.md"
}
