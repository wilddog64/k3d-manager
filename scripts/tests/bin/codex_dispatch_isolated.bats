#!/usr/bin/env bats

bats_require_minimum_version 1.5.0
load codex_dispatch_helpers

setup() {
  export HOME="$BATS_TEST_TMPDIR/home" K3DM_WORKTREE_ROOT="$BATS_TEST_TMPDIR/worktrees"
  export K3DM_DISPATCH_PUSHGATEWAY_URL=http://127.0.0.1:9 K3DM_DISPATCH_PRIOR_ART=0
  export FIXTURE="$BATS_TEST_TMPDIR/manager" ORIGIN="$BATS_TEST_TMPDIR/manager.git"
  export PROJECT="$BATS_TEST_TMPDIR/security-checks" PORIGIN="$BATS_TEST_TMPDIR/security-checks.git"
  export K3DM_CLONE_TOOLS_LIST="$BATS_TEST_TMPDIR/clone-tools.list"
  export K3DM_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects.list" K3DM_ISOLATED_PROJECTS_LIST="$BATS_TEST_TMPDIR/projects-isolated.list"
  mkdir -p "$HOME/.config/k3d-manager" "$K3DM_WORKTREE_ROOT"
  git init --bare "$ORIGIN" >/dev/null
  git clone "$ORIGIN" "$FIXTURE" >/dev/null
  git -C "$FIXTURE" checkout -b k3d-manager-v9.9.9 >/dev/null
  git -C "$FIXTURE" config user.email test@example.com; git -C "$FIXTURE" config user.name Test
  mkdir -p "$FIXTURE/docs/plans" "$FIXTURE/scripts/ci"; printf '# test\n' >"$FIXTURE/README.md"
  printf '#!/bin/sh\nexit 0\n' >"$FIXTURE/scripts/ci/fast_gate.sh"; chmod +x "$FIXTURE/scripts/ci/fast_gate.sh"
  git -C "$FIXTURE" add .; git -C "$FIXTURE" commit -m manager >/dev/null; git -C "$FIXTURE" push -u origin k3d-manager-v9.9.9 >/dev/null
  git init --bare "$PORIGIN" >/dev/null
  git clone "$PORIGIN" "$PROJECT" >/dev/null
  git -C "$PROJECT" checkout -b protected >/dev/null
  git -C "$PROJECT" config user.email test@example.com; git -C "$PROJECT" config user.name Test
  printf 'old-restricted-text\n' >"$PROJECT/a.txt"; git -C "$PROJECT" add .; git -C "$PROJECT" commit -m old >/dev/null
  mkdir -p "$PROJECT/docs/plans"; printf 'file-marker-value\n' >"$PROJECT/a.txt"
  printf 'tools/\n' >"$PROJECT/.gitignore"
  cat >"$PROJECT/docs/plans/isolation.md" <<'EOF'
# Isolation fixture

**Intent approved:** operator, 2026-12-30

## Files

| File |
|---|
| `a.txt` |
| `docs/plans/isolation.md` |
EOF
  git -C "$PROJECT" add .; git -C "$PROJECT" commit -m base >/dev/null; git -C "$PROJECT" push -u origin protected >/dev/null
  git -C "$PROJECT" tag v0.0.0; git -C "$PROJECT" push origin v0.0.0 >/dev/null
  give_operator_yes "$PROJECT/docs/plans/isolation.md" security-checks:docs/plans/isolation.md
  printf 'k3d-manager|%s|wilddog64/k3d-manager|branch|main\nsecurity-checks|%s|wilddog64/security-checks|tag|protected\n' "$FIXTURE" "$PROJECT" >"$K3DM_PROJECTS_LIST"
  printf 'security-checks\n' >"$K3DM_ISOLATED_PROJECTS_LIST"
  : >"$K3DM_CLONE_TOOLS_LIST"
  printf 'unique-marker-that-is-absent\n' >"$HOME/.config/k3d-manager/isolated-markers.list"; chmod 600 "$HOME/.config/k3d-manager/isolated-markers.list"
  export STUB_ARGV="$BATS_TEST_TMPDIR/argv" STUB_ENV="$BATS_TEST_TMPDIR/env"
  export K3DM_DISPATCH_ENV_KEEP="STUB_ARGV STUB_ENV"
  export K3DM_CODEX_BIN="$BATS_TEST_TMPDIR/codex"
  cat >"$K3DM_CODEX_BIN" <<EOF
#!/usr/bin/env bash
# Real forms: codex-cli 0.180.0, M4, macOS, 2026-12-30. Any other form of the sandbox call is an error, as in the real tool.
if [[ "\$1" == sandbox ]]; then
  [[ "\$2 \$3 \$4 \$6 \$8" == "--permission-profile iso -C -c -c" && "\$7" == 'default_permissions="iso"' && "\${10}" == -- ]] || { echo "error: wrong form"; exit 2; }
  [[ "\${GIT_CONFIG_GLOBAL:-}" == /dev/null && "\${GIT_CONFIG_NOSYSTEM:-}" == 1 ]] || { echo "unable to access gitconfig"; exit 128; }
  printf 'probe\n' >>"$BATS_TEST_TMPDIR/order"; printf '%s\n' "\$9" >>"$BATS_TEST_TMPDIR/probe-profile"; printf '%s\n' "\${16}" >"$BATS_TEST_TMPDIR/probe-root"
  mode="\$(cat "$BATS_TEST_TMPDIR/probe-mode" 2>/dev/null || true)"
  [[ "\$mode" != hang ]] || { sleep 30; exit 0; }
  [[ "\$mode" != code ]] || rc=7
  for name in registered_file registered_git worktree_root home clone_git_write; do
    if [[ "\$mode" == "\$name" ]]; then echo "readable \$name"; else echo "denied \$name"; fi
  done
  [[ "\$mode" == short ]] || echo 'probe complete'
  [[ "\$mode" != extra ]] || echo 'one line more'
  exit "\${rc:-0}"
fi
printf 'worker\n' >>"$BATS_TEST_TMPDIR/order"
printf '%s|%s\n' "\${GIT_CONFIG_GLOBAL:-}" "\${GIT_CONFIG_NOSYSTEM:-}" >>"$BATS_TEST_TMPDIR/worker-git"
for arg in "\$@"; do case "\$arg" in permissions.iso*) printf '%s\n' "\$arg" >>"$BATS_TEST_TMPDIR/worker-profile" ;; esac; done
printf '%s\\n' "\$*" >>"\$STUB_ARGV"
printf 'session id: 01a122dd-71c3-7763-87f0-3de505f10168\\n'
exit 0
EOF
  chmod +x "$K3DM_CODEX_BIN"
}

@test "clone-tools cleans ignored files before command and restores the registered tool" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug clone-clean
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/clone-clean" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/clone-clean.run" digest
  mkdir -p "$PROJECT/tools"; printf '#!/bin/sh\necho registered\n' >"$PROJECT/tools/gitleaks"; chmod 755 "$PROJECT/tools/gitleaks"
  digest="$(shasum -a 256 "$PROJECT/tools/gitleaks" | awk '{print $1}')"
  printf 'security-checks|tools/gitleaks|%s\n' "$digest" >"$K3DM_CLONE_TOOLS_LIST"
  mkdir -p "$task/tools"; printf '#!/bin/sh\necho worker-ran >>"%s"\n' "$BATS_TEST_TMPDIR/worker-tool" >"$task/tools/gitleaks"
  printf 'echo worker-ignored-ran >>"%s"\n' "$BATS_TEST_TMPDIR/worker-ignored" >"$task/ignored.sh"
  printf 'ignored.sh\n' >>"$task/.git/info/exclude"
  run dispatch_isolated clone-tools --slug clone-clean --version v0.0.1 -- sh -c 'sh ./ignored.sh 2>/dev/null; ./tools/gitleaks; exit 7'
  [ "$status" -eq 7 ] || { echo "$output"; return 1; }
  [[ "$output" == *$'\nregistered'* ]]
  [ ! -e "$BATS_TEST_TMPDIR/worker-tool" ]; [ ! -e "$BATS_TEST_TMPDIR/worker-ignored" ]
  [ ! -e "$task/ignored.sh" ]; [ "$(cat "$task/tools/gitleaks")" = "$(cat "$PROJECT/tools/gitleaks")" ]
  [[ "$output" == *'removed: ignored.sh'* && "$output" == *'restored: tools/gitleaks'* ]]
  [ -f "$run_dir/isolation" ]
}

@test "clone-tools refuses a symlink tool path without cleaning any ignored files" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug clone-symlink
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/clone-symlink"
  mkdir -p "$PROJECT/tools" "$task/tools"; printf 'tool\n' >"$PROJECT/tools/gitleaks"
  printf 'security-checks|tools/gitleaks|%s\n' "$(shasum -a 256 "$PROJECT/tools/gitleaks" | awk '{print $1}')" >"$K3DM_CLONE_TOOLS_LIST"
  printf 'stay\n' >"$task/keep-me"; printf 'keep-me\n' >>"$task/.git/info/exclude"
  rm -rf "$task/tools"; ln -s "$BATS_TEST_TMPDIR/outside" "$task/tools"
  run dispatch_isolated clone-tools --slug clone-symlink --version v0.0.1
  [ "$status" -eq 2 ]; [[ "$output" == *'symbolic link on tool path'* ]]
  [ -f "$task/keep-me" ]; [ -L "$task/tools" ]; [ ! -e "$BATS_TEST_TMPDIR/outside" ]
}

@test "clone-tools removes a link that git ignores and leaves what it points to" {
  run start_isolated clone-link
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/clone-link" out="$BATS_TEST_TMPDIR/outside"
  mkdir -p "$out" "$task/cache"; printf 'mine\n' >"$out/file"
  ln -s "$out" "$task/link"; ln -s "$out" "$task/cache/link"
  printf 'link\ncache/\n' >>"$task/.git/info/exclude"
  run dispatch_isolated clone-tools --slug clone-link --version v0.0.1
  [ "$status" -eq 0 ]; [[ "$output" == *'removed: cache/, link'* && "$output" == *'restored: (none)'* ]]
  [ ! -L "$task/link" ]; [ ! -e "$task/cache" ]; [ "$(cat "$out/file")" = mine ]
  printf 'x\n' >"$task/link"
  commit_in_clone "$task" text
  [ ! -e "$task/link" ]
}

@test "clone-tools refuses missing or mismatched registered tools and a live worker" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug clone-refuse
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/clone-refuse" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/clone-refuse.run"
  printf 'security-checks|tools/gitleaks|%064d\n' 1 >"$K3DM_CLONE_TOOLS_LIST"
  mkdir -p "$PROJECT/tools"; printf 'wrong\n' >"$PROJECT/tools/gitleaks"
  mkdir -p "$task/tools"; printf 'worker\n' >"$task/tools/gitleaks"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  [ "$status" -eq 2 ]; [ ! -e "$task/tools/gitleaks" ]
  rm "$PROJECT/tools/gitleaks"
  printf 'security-checks|tools/gitleaks|%064d\n' 0 >"$K3DM_CLONE_TOOLS_LIST"
  mkdir -p "$task/tools"
  printf 'worker\n' >"$task/tools/gitleaks"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  [ "$status" -eq 2 ]; [ ! -e "$task/tools/gitleaks" ]
  printf 'security-checks|tools/gitleaks|%064d\n' 1 >"$K3DM_CLONE_TOOLS_LIST"
  sleep 30 & local live_pid=$!
  printf '%s\n' "$live_pid" >"$run_dir/pid"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  kill "$live_pid" 2>/dev/null || true
  [ "$status" -eq 2 ]; [[ "$output" == *'worker that may still run'* ]]; [ ! -e "$task/tools/gitleaks" ]
  mv "$run_dir/exit" "$run_dir/exit.old"; printf '99999999\n' >"$run_dir/pid"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  [ "$status" -eq 2 ]; [[ "$output" == *'worker that may still run'* ]]
  printf '0\n' >"$run_dir/exit"
  rm "$run_dir/pid"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  [ "$status" -eq 2 ]; [[ "$output" == *'worker that may still run'* ]]
  printf '99999999\n' >"$run_dir/pid"
  mkdir -p "$task/tools"; printf 'worker\n' >"$task/tools/gitleaks"
  rm "$run_dir/isolation"
  run dispatch_isolated clone-tools --slug clone-refuse --version v0.0.1
  [ "$status" -eq 2 ]; [[ "$output" == *'requires an isolated run'* ]]; [ -e "$task/tools/gitleaks" ]
}

@test "isolated pre-commit restores the registered tool before running the trusted hook" {
  mkdir -p "$PROJECT/tools" "$PROJECT/.githooks"
  printf '#!/bin/sh\nprintf "registered\\n" >>"%s"\n' "$BATS_TEST_TMPDIR/tool-ran" >"$PROJECT/tools/gitleaks"
  chmod 755 "$PROJECT/tools/gitleaks"
  printf '#!/bin/sh\n./tools/gitleaks\necho trusted >>"%s"\n' "$BATS_TEST_TMPDIR/hook-ran" >"$PROJECT/.githooks/pre-commit"
  chmod 755 "$PROJECT/.githooks/pre-commit"
  git -C "$PROJECT" add .; git -C "$PROJECT" commit -m trusted-tool >/dev/null; git -C "$PROJECT" push origin protected >/dev/null 2>&1
  git -C "$PROJECT" config core.hooksPath .githooks
  local digest task
  digest="$(shasum -a 256 "$PROJECT/tools/gitleaks" | awk '{print $1}')"
  printf 'security-checks|tools/gitleaks|%s\n' "$digest" >"$K3DM_CLONE_TOOLS_LIST"
  run start_isolated trusted-tool
  [ "$status" -eq 0 ]; workers_ended
  task="$K3DM_WORKTREE_ROOT/v0.0.1/trusted-tool"
  mkdir -p "$task/tools"
  printf '#!/bin/sh\necho worker >>"%s"\n' "$BATS_TEST_TMPDIR/tool-ran" >"$task/tools/gitleaks"
  commit_in_clone "$task" changed
  [ "$(cat "$BATS_TEST_TMPDIR/tool-ran")" = registered ]
  [ "$(cat "$BATS_TEST_TMPDIR/hook-ran")" = trusted ]
}

@test "isolated commit refuses missing, wrong and mismatched tool entries" {
  mkdir -p "$PROJECT/tools" "$PROJECT/.githooks"
  printf '#!/bin/sh\necho trusted-tool-ran >>"%s"\n' "$BATS_TEST_TMPDIR/commit-tool-ran" >"$PROJECT/tools/gitleaks"; chmod 755 "$PROJECT/tools/gitleaks"
  # The hook lets a missing tool pass, so that only clone-tools can refuse the commit.
  printf '#!/bin/sh\n[ ! -e tools/gitleaks ] || sh tools/gitleaks\n' >"$PROJECT/.githooks/pre-commit"; chmod 755 "$PROJECT/.githooks/pre-commit"
  git -C "$PROJECT" add .; git -C "$PROJECT" commit -m listed-tool >/dev/null; git -C "$PROJECT" push origin protected >/dev/null 2>&1
  git -C "$PROJECT" config core.hooksPath .githooks
  local digest task base
  digest="$(shasum -a 256 "$PROJECT/tools/gitleaks" | awk '{print $1}')"
  printf 'security-checks|tools/gitleaks|%s\n' "$digest" >"$K3DM_CLONE_TOOLS_LIST"
  run start_isolated refused-tool-commit
  [ "$status" -eq 0 ]; workers_ended
  task="$K3DM_WORKTREE_ROOT/v0.0.1/refused-tool-commit"; base="$(git -C "$task" rev-parse HEAD)"
  # Without an identity git refuses before the hook runs (Linux), and the refusal proves nothing.
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  mkdir -p "$task/tools"; printf '#!/bin/sh\necho worker-tool-ran >>"%s"\n' "$BATS_TEST_TMPDIR/commit-tool-ran" >"$task/tools/gitleaks"
  printf 'change\n' >"$task/a.txt"; git -C "$task" add a.txt
  printf 'security-checks|tools/gitleaks|%064d\n' 1 >"$K3DM_CLONE_TOOLS_LIST"
  run git -C "$task" commit -m bad-digest
  [[ "$output" == *'clone-tools refused: '*'registered tool sha256 mismatch'* ]]
  [ "$status" -ne 0 ]; [ "$(git -C "$task" rev-parse HEAD)" = "$base" ]; [ ! -e "$BATS_TEST_TMPDIR/commit-tool-ran" ]
  rm "$PROJECT/tools/gitleaks"
  printf 'security-checks|tools/gitleaks|%s\n' "$digest" >"$K3DM_CLONE_TOOLS_LIST"
  mkdir -p "$task/tools"; printf 'worker\n' >"$task/tools/gitleaks"
  run git -C "$task" commit -m missing-registered-tool
  [[ "$output" == *'clone-tools refused: '*'registered tool missing'* ]]
  [ "$status" -ne 0 ]; [ "$(git -C "$task" rev-parse HEAD)" = "$base" ]; [ ! -e "$BATS_TEST_TMPDIR/commit-tool-ran" ]
  mkdir -p "$task/tools"; printf 'worker\n' >"$task/tools/gitleaks"; rm "$K3DM_CLONE_TOOLS_LIST"
  run git -C "$task" commit -m missing-list
  [[ "$output" == *'clone-tools refused: '*'No such file'* ]]
  [ "$status" -ne 0 ]; [ "$(git -C "$task" rev-parse HEAD)" = "$base" ]
  [ ! -e "$BATS_TEST_TMPDIR/commit-tool-ran" ]; [ ! -e "$task/tools/gitleaks" ]
  mkdir -p "$task/tools"; printf 'worker\n' >"$task/tools/gitleaks"; printf 'invalid-list-entry\n' >"$K3DM_CLONE_TOOLS_LIST"
  run git -C "$task" commit -m malformed-list
  [[ "$output" == *'clone-tools refused: '*'invalid clone-tools list line'* ]]
  [ ! -e "$task/tools/gitleaks" ]
  [ "$status" -ne 0 ]; [ "$(git -C "$task" rev-parse HEAD)" = "$base" ]; [ ! -e "$BATS_TEST_TMPDIR/commit-tool-ran" ]
}

dispatch_isolated() {
  (cd "$FIXTURE" && "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch" "$@")
}

@test "listed project start makes a one-commit, one-branch clone with no remote and isolated worker args" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-start
  [ "$status" -eq 0 ] || echo "dispatch-output: $output" >&2
  workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-start" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-start.run"
  [ -f "$run_dir/isolation" ]
  [ "$(git -C "$task" rev-list --count HEAD)" -eq 1 ]
  [ "$(git -C "$task" rev-parse --is-shallow-repository)" = true ]
  [ "$(git -C "$task" branch --list | wc -l | tr -d ' ')" -eq 1 ]
  [ -z "$(git -C "$task" remote)" ]
  [[ "$(cat "$STUB_ARGV")" != *'--sandbox'* && "$(cat "$STUB_ARGV")" != *'--add-dir'* ]]
  [[ "$(cat "$STUB_ARGV")" == *'default_permissions="iso"'* ]]
}

@test "probe failure, network, wrong agent, missing markers and marker hits all refuse start" {
  echo home >"$BATS_TEST_TMPDIR/probe-mode"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug probe-fails
  [ "$status" -eq 2 ]; [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/probe-fails" ]
  rm "$BATS_TEST_TMPDIR/probe-mode"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug network --network
  [ "$status" -eq 2 ]; [[ "$output" == *'--network is refused'* ]]
  run dispatch_isolated start --project security-checks --branch protected --agent agy --spec security-checks:docs/plans/isolation.md --slug agy
  [ "$status" -eq 2 ]; [[ "$output" == *'requires --agent codex'* ]]
  rm "$HOME/.config/k3d-manager/isolated-markers.list"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug no-markers
  [ "$status" -eq 2 ]
  printf '\nfile-marker-value\n' >"$HOME/.config/k3d-manager/isolated-markers.list"; chmod 600 "$HOME/.config/k3d-manager/isolated-markers.list"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug marker-hit
  [ "$status" -eq 2 ]; [[ "$output" == *'a.txt'* && "$output" == *'line 2'* && "$output" != *'base'* ]]
}

@test "missing or invalid isolation list fails closed and listed project without --project refuses" {
  rm "$K3DM_ISOLATED_PROJECTS_LIST"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug missing-list
  [ "$status" -eq 2 ]
  printf 'unregistered\n' >"$K3DM_ISOLATED_PROJECTS_LIST"
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug wrong-list
  [ "$status" -eq 2 ]
  printf 'security-checks\n' >"$K3DM_ISOLATED_PROJECTS_LIST"
  run dispatch_isolated start --repo "$PROJECT" --branch protected --spec security-checks:docs/plans/isolation.md --slug implicit-project
  [ "$status" -eq 2 ]
  [[ "$output" == *'requires --project'* ]] || { echo "why: $output"; return 1; }
  run bash -c 'cd "$1" && "$2" start --spec docs/plans/isolation.md --slug from-inside' _ "$PROJECT" "$BATS_TEST_DIRNAME/../../../bin/k3dm-codex-dispatch"
  [ "$status" -eq 2 ]
  [[ "$output" == *'requires --project'* ]] || { echo "why: $output"; return 1; }
}

@test "resume rereads isolation configuration and refuses a run without its isolation record" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-resume
  [ "$status" -eq 0 ]; workers_ended
  local run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-resume.run" task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-resume"
  printf 'continue\n' >"$BATS_TEST_TMPDIR/resume.md"
  run dispatch_isolated resume --slug isolated-resume --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 0 ]; workers_ended
  [ "$(grep -c 'default_permissions="iso"' "$STUB_ARGV")" -eq 2 ]
  rm "$run_dir/isolation"
  run dispatch_isolated resume --slug isolated-resume --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 2 ]; [[ "$output" == *'missing its isolation record; abandon and start again'* ]]
  [ -d "$task" ]
}

@test "land imports exactly one commit on the recorded base and removes only the landed clone" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-land
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-land" base
  base="$(cat "$K3DM_WORKTREE_ROOT/v0.0.1/isolated-land.run/base")"
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  printf 'landed\n' >"$task/a.txt"; git -C "$task" add a.txt; git -C "$task" commit -m landed >/dev/null
  [ "$(git -C "$task" rev-parse HEAD^)" = "$base" ]
  run dispatch_isolated land --slug isolated-land --no-test
  [ "$status" -eq 0 ]; [ ! -e "$task" ]
  [ "$(cat "$PROJECT/a.txt")" = landed ]
  run git -C "$PROJECT" show-ref --verify --quiet refs/heads/task/v0.0.1/isolated-land
  [ "$status" -ne 0 ]
  [ -f "$K3DM_WORKTREE_ROOT/v0.0.1/isolated-land.run/landed" ]
}

@test "land rejects multiple commits and keeps the clone for retry" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-multi
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-multi"
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  printf 'one\n' >"$task/a.txt"; git -C "$task" add a.txt; git -C "$task" commit -m one >/dev/null
  printf 'two\n' >"$task/a.txt"; git -C "$task" add a.txt; git -C "$task" commit -m two >/dev/null
  run dispatch_isolated land --slug isolated-multi --no-test
  [ "$status" -eq 2 ]; [ -d "$task" ]
  [[ "$output" == *'must contain exactly one new commit'* ]] || { echo "why: $output"; return 1; }
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/isolated-multi.run/land" ]
}

@test "land rejects a single commit with another parent and keeps the clone" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-parent
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-parent"
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  git -C "$task" checkout --orphan replacement >/dev/null 2>&1
  git -C "$task" rm -rf . >/dev/null 2>&1 || true
  printf 'replacement\n' >"$task/a.txt"; git -C "$task" add a.txt; git -C "$task" commit -m replacement >/dev/null
  run dispatch_isolated land --slug isolated-parent --no-test
  [ "$status" -eq 2 ]; [ -d "$task" ]
  [[ "$output" == *'parent differs from recorded base'* ]] || { echo "why: $output"; return 1; }
  [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/isolated-parent.run/land" ]
}

@test "close and prune keep an isolated clone with changes that are not landed" {
  run dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug isolated-kept --parent some-build --role review
  [ "$status" -eq 0 ] || { echo "start: $output"; return 1; }
  workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-kept" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/isolated-kept.run"
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  printf 'change\n' >"$task/a.txt"; git -C "$task" add a.txt; git -C "$task" commit -m change >/dev/null
  run dispatch_isolated close --slug isolated-kept --yes --remove
  [ "$status" -eq 2 ]; [ -d "$task" ]
  [[ "$output" == *'changes that are not landed'* ]] || { echo "why: $output"; return 1; }
  cp "$run_dir/base" "$BATS_TEST_TMPDIR/base"; printf '%040d\n' 1 >"$run_dir/base"
  run dispatch_isolated close --slug isolated-kept --yes --remove
  [ "$status" -eq 2 ]; [ -d "$task" ]
  [[ "$output" == *'cannot be compared with its base'* ]] || { echo "why: $output"; return 1; }
  cp "$BATS_TEST_TMPDIR/base" "$run_dir/base"
  run dispatch_isolated prune --yes
  [ "$status" -eq 0 ]; [ -d "$task" ]; [[ "$output" == *'keep: v0.0.1/isolated-kept'* ]]
  run dispatch_isolated abandon --slug isolated-kept --yes
  [ "$status" -eq 0 ]; [ ! -e "$task" ]
}

@test "nonlisted project keeps the worktree start path" {
  printf 'k3d-manager|%s|wilddog64/k3d-manager|branch|main\nordinary|%s|wilddog64/ordinary|tag|protected\n' "$FIXTURE" "$PROJECT" >"$K3DM_PROJECTS_LIST"
  : >"$K3DM_ISOLATED_PROJECTS_LIST"
  give_operator_yes "$PROJECT/docs/plans/isolation.md" ordinary:docs/plans/isolation.md
  run dispatch_isolated start --project ordinary --branch protected --spec ordinary:docs/plans/isolation.md --slug ordinary --model m1
  [ "$status" -eq 0 ]
  [ ! -f "$K3DM_WORKTREE_ROOT/v0.0.1/ordinary.run/isolation" ]
  workers_ended
  [ -d "$PROJECT/.git/worktrees/ordinary" ]
  [ "$(cat "$BATS_TEST_TMPDIR/order")" = worker ]
  [ "$(cat "$BATS_TEST_TMPDIR/worker-git")" = '|' ]
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/ordinary" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/ordinary.run"
  [ "$(sed -n 1p "$STUB_ARGV")" = "exec --ignore-rules -c approval_policy=\"never\" -m m1 --sandbox workspace-write -C $task --add-dir $run_dir/state -o $run_dir/last-message.md -" ]
  printf 'go on\n' >"$BATS_TEST_TMPDIR/resume.md"
  run dispatch_isolated resume --slug ordinary --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 0 ]; workers_ended
  [ "$(sed -n 2p "$STUB_ARGV")" = "exec resume --ignore-rules -c approval_policy=\"never\" -m m1 -c sandbox_mode=\"workspace-write\" -c sandbox_workspace_write.writable_roots=[\"$run_dir/state\"] -o $run_dir/last-message-2.md 01a122dd-71c3-7763-87f0-3de505f10168 -" ]
  run dispatch_isolated clone-tools --slug ordinary --version v0.0.1
  [ "$status" -eq 2 ]; [[ "$output" == *'requires an isolated run'* ]]
}

start_isolated() {
  dispatch_isolated start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug "$1" "${@:2}"
}

commit_in_clone() {
  git -C "$1" config user.email test@example.com; git -C "$1" config user.name Test
  printf '%s\n' "$2" >"$1/a.txt"; git -C "$1" add a.txt; git -C "$1" commit -m "$2" >/dev/null
}

@test "isolated: the probe comes first, probe and worker have one profile, and the old text is not in the clone" {
  run start_isolated order
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/order" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/order.run"
  [ "$(cat "$BATS_TEST_TMPDIR/order")" = $'probe\nworker' ]
  [ "$(cat "$BATS_TEST_TMPDIR/probe-profile")" = "$(cat "$BATS_TEST_TMPDIR/worker-profile")" ]
  [ "$(cat "$BATS_TEST_TMPDIR/worker-profile")" = "permissions.iso.filesystem={\":minimal\"=\"read\",\":project_roots\"={\".\"=\"write\"},\"$run_dir/state\"=\"write\",\"$run_dir/spec.md\"=\"read\",\"/opt/homebrew\"=\"read\",\"/Library/Developer/CommandLineTools\"=\"read\"}" ]
  [ "$(cat "$BATS_TEST_TMPDIR/worker-git")" = '/dev/null|1' ]
  [ "$(cat "$BATS_TEST_TMPDIR/probe-root")" = "$K3DM_WORKTREE_ROOT" ]
  run git -C "$task" log --all -p --format=%B
  [[ "$output" != *old-restricted-text* && "$output" == *file-marker-value* ]]
  run git -C "$PROJECT" log --all -p --format=%B
  [[ "$output" == *old-restricted-text* ]]
  [ -z "$(git -C "$task" status --porcelain)" ]
}

@test "isolated: every wrong answer of the probe stops the start and no worker is called" {
  local mode
  export K3DM_DISPATCH_PROBE_SECONDS=2
  for mode in registered_file registered_git worktree_root home clone_git_write short extra code hang; do
    echo "$mode" >"$BATS_TEST_TMPDIR/probe-mode"
    run start_isolated "p-$mode"
    [ "$status" -eq 2 ] || { echo "mode $mode: $output"; return 1; }
    [[ "$output" == *'probe failed'* ]] || { echo "mode $mode: $output"; return 1; }
    [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/p-$mode" ]; [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/p-$mode.run" ]
  done
  run grep -c worker "$BATS_TEST_TMPDIR/order"
  [ "$output" = 0 ]
  rm "$BATS_TEST_TMPDIR/probe-mode"
  run start_isolated p-right
  [ "$status" -eq 0 ]; workers_ended
}

@test "isolated: a wrong list stops a project that is not on it too" {
  printf 'k3d-manager|%s|wilddog64/k3d-manager|branch|main\nordinary|%s|wilddog64/ordinary|tag|protected\n' "$FIXTURE" "$PROJECT" >"$K3DM_PROJECTS_LIST"
  give_operator_yes "$PROJECT/docs/plans/isolation.md" ordinary:docs/plans/isolation.md
  : >"$K3DM_ISOLATED_PROJECTS_LIST"
  run dispatch_isolated start --project ordinary --branch protected --spec ordinary:docs/plans/isolation.md --slug fine
  [ "$status" -eq 0 ]; workers_ended
  printf 'go on\n' >"$BATS_TEST_TMPDIR/resume.md"
  rm "$K3DM_ISOLATED_PROJECTS_LIST"
  run dispatch_isolated start --project ordinary --branch protected --spec ordinary:docs/plans/isolation.md --slug refused
  [ "$status" -eq 2 ]
  run dispatch_isolated resume --slug fine --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 2 ]
  [ "$(cat "$BATS_TEST_TMPDIR/order")" = worker ]
}

@test "isolated: markers in a name, in the commit message, and a bad marker list stop the start without the text" {
  local list="$HOME/.config/k3d-manager/isolated-markers.list"
  printf 'x\n' >"$PROJECT/a file näme.txt"; printf 'hidden-in-odd-name\n' >"$PROJECT/zweite dätei.txt"
  git -C "$PROJECT" add .; git -C "$PROJECT" commit -m 'words-of-message here' >/dev/null; git -C "$PROJECT" push origin protected >/dev/null
  local marker
  for marker in 'file näme' hidden-in-odd-name words-of-message; do
    printf '%s\n' "$marker" >"$list"
    run start_isolated marker
    [ "$status" -eq 2 ] || { echo "$marker: $output"; return 1; }
    [[ "$output" == *'line 1'* && "$output" != *"$marker"* ]] || { echo "$marker: $output"; return 1; }
  done
  printf '\n  \n' >"$list"; run start_isolated blank; [ "$status" -eq 2 ]
  printf 'absent\n' >"$list"; chmod 644 "$list"; run start_isolated open; [ "$status" -eq 2 ]
  [ ! -e "$BATS_TEST_TMPDIR/order" ]
  chmod 600 "$list"; run start_isolated clean; [ "$status" -eq 0 ]; workers_ended
}

@test "isolated: a resume probes again, allows a deleted file and one commit, and stops for a new marker" {
  run start_isolated again
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/again" list="$HOME/.config/k3d-manager/isolated-markers.list"
  printf 'go on\n' >"$BATS_TEST_TMPDIR/resume.md"
  rm "$task/a.txt"
  run dispatch_isolated resume --slug again --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  workers_ended
  commit_in_clone "$task" once
  run dispatch_isolated resume --slug again --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  workers_ended
  [ "$(cat "$BATS_TEST_TMPDIR/order")" = $'probe\nworker\nprobe\nworker\nprobe\nworker' ]
  [ "$(sort -u "$BATS_TEST_TMPDIR/worker-profile" | wc -l | tr -d ' ')" = 1 ]
  printf 'file-marker-value\n' >"$list"
  run dispatch_isolated resume --slug again --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 2 ]
  printf 'absent\n' >"$list"; echo home >"$BATS_TEST_TMPDIR/probe-mode"
  run dispatch_isolated resume --slug again --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 2 ]; [ -d "$task" ]; [ -z "$(git -C "$task" status --porcelain)" ]
  [ "$(grep -c worker "$BATS_TEST_TMPDIR/order")" = 3 ]
}

@test "isolated: a landing on a moved target works after a failed one, and the checkout stays complete" {
  run start_isolated moved
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/moved" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/moved.run" tip
  commit_in_clone "$task" landed-text; tip="$(git -C "$task" rev-parse HEAD)"
  printf 'other\n' >"$PROJECT/other.txt"; git -C "$PROJECT" add other.txt; git -C "$PROJECT" commit -m other >/dev/null; git -C "$PROJECT" push origin protected >/dev/null 2>&1
  run dispatch_isolated land --slug moved --test 'test -f other.txt && false'
  [ "$status" -ne 0 ]; [ ! -e "$run_dir/land" ]; [ "$(git -C "$task" rev-parse HEAD)" = "$tip" ]
  run git -C "$PROJECT" show-ref --verify --quiet refs/heads/task/v0.0.1/moved
  [ "$status" -ne 0 ]
  [ "$(cat "$PROJECT/a.txt")" = file-marker-value ]
  run dispatch_isolated land --slug moved --test 'test -f other.txt && grep -q landed-text a.txt'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [ ! -e "$task" ]; [ ! -e "$run_dir/land" ]
  [ "$(cat "$PROJECT/a.txt")" = landed-text ]; [ -f "$PROJECT/other.txt" ]
  [ "$(git -C "$PROJECT" rev-parse --is-shallow-repository)" = false ]
  [ "$(git -C "$PROJECT" rev-list --count HEAD)" = 4 ]
}

@test "isolated: changes without a commit stay at close and prune, also when the base is lost" {
  run start_isolated dirty --parent some-build --role review
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/dirty" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/dirty.run"
  git -C "$FIXTURE" branch k3d-manager-v0.0.1; git -C "$FIXTURE" push origin k3d-manager-v0.0.1 >/dev/null 2>&1
  printf 'work\n' >"$task/a.txt"
  run dispatch_isolated prune --yes
  [[ "$output" == *'keep: v0.0.1/dirty (uncommitted changes)'* ]]; [ "$(cat "$task/a.txt")" = work ]
  run dispatch_isolated close --slug dirty --yes --remove
  [ "$status" -eq 2 ]; [[ "$output" == *'uncommitted changes'* ]]; [ "$(cat "$task/a.txt")" = work ]
  commit_in_clone "$task" work; : >"$run_dir/base"
  run dispatch_isolated prune --yes
  [[ "$output" == *'keep: v0.0.1/dirty (missing recorded base)'* ]]; [ -d "$task" ]
  run dispatch_isolated close --slug dirty --yes --remove
  [ "$status" -eq 2 ]; [[ "$output" == *'no recorded base'* ]]; [ -d "$task" ]
}

with_hooks() {
  mkdir "$PROJECT/.githooks"
  printf '#!/bin/sh\necho trusted >>"%s"\n' "$BATS_TEST_TMPDIR/hook-ran" >"$PROJECT/.githooks/pre-commit"; chmod +x "$PROJECT/.githooks/pre-commit"
  git -C "$PROJECT" add .; git -C "$PROJECT" commit -m hooks >/dev/null; git -C "$PROJECT" push origin protected >/dev/null 2>&1
  git -C "$PROJECT" config core.hooksPath .githooks
}

@test "isolated: a hook that the worker changed never runs, and the hook of the base does" {
  with_hooks
  run start_isolated hooks
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/hooks"
  [ "$(git -C "$task" config --local core.hooksPath)" = "$K3DM_WORKTREE_ROOT/v0.0.1/hooks.run/hooks" ]
  printf '#!/bin/sh\necho worker >>"%s"\n' "$BATS_TEST_TMPDIR/hook-ran" >"$task/.githooks/pre-commit"
  printf 'ignored worker file\n' >"$task/ignored-note"
  (cd "$task" && printf 'ignored-note\n' >>"$(git rev-parse --git-path info/exclude)")
  commit_in_clone "$task" text
  [ "$(cat "$BATS_TEST_TMPDIR/hook-ran")" = trusted ]
  [ ! -e "$task/ignored-note" ]
  git -C "$PROJECT" config core.hooksPath "$BATS_TEST_TMPDIR/hooks"
  run start_isolated absolute
  [ "$status" -eq 2 ]; [ ! -e "$K3DM_WORKTREE_ROOT/v0.0.1/absolute" ]
}

@test "isolated: a commit with a changed or new hook is not landed, in any spelling and with every allowance" {
  with_hooks
  run start_isolated badhook
  [ "$status" -eq 0 ]; workers_ended
  local task="$K3DM_WORKTREE_ROOT/v0.0.1/badhook" run_dir="$K3DM_WORKTREE_ROOT/v0.0.1/badhook.run" base name blob
  base="$(cat "$run_dir/base")"
  git -C "$task" config user.email test@example.com; git -C "$task" config user.name Test
  blob="$(printf '#!/bin/sh\necho worker >>"%s"\n' "$BATS_TEST_TMPDIR/hook-ran" | git -C "$task" hash-object -w --stdin)"
  for name in .githooks/pre-commit .githooks/pre-rebase .GitHooks/pre-rebase; do
    git -C "$task" reset --hard "$base" >/dev/null
    git -C "$task" update-index --add --cacheinfo "100755,$blob,$name"
    git -C "$task" commit -m "$name" >/dev/null; git -C "$task" reset --hard >/dev/null
    rm -f "$BATS_TEST_TMPDIR/hook-ran"
    run dispatch_isolated land --slug badhook --no-test --allow-out-of-scope --allow-instruction-files
    [ "$status" -eq 2 ] || { echo "$name: $output"; return 1; }
    [[ "$output" == *'changes the hooks directory'* ]] || { echo "$name: $output"; return 1; }
    [ ! -e "$BATS_TEST_TMPDIR/hook-ran" ]; [ ! -e "$run_dir/land" ]; [ -d "$task" ]
  done
  git -C "$task" reset --hard "$base" >/dev/null; commit_in_clone "$task" fine
  run dispatch_isolated land --slug badhook --no-test
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "isolated: a project taken off the list is still checked again at resume" {
  run start_isolated delisted
  [ "$status" -eq 0 ]; workers_ended
  printf 'go on\n' >"$BATS_TEST_TMPDIR/resume.md"; : >"$K3DM_ISOLATED_PROJECTS_LIST"
  echo home >"$BATS_TEST_TMPDIR/probe-mode"
  run dispatch_isolated resume --slug delisted --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 2 ]; [[ "$output" == *'probe failed'* ]]
  rm "$BATS_TEST_TMPDIR/probe-mode"
  run dispatch_isolated resume --slug delisted --prompt-file "$BATS_TEST_TMPDIR/resume.md" --reason correction
  [ "$status" -eq 0 ]; workers_ended
  [ "$(cat "$BATS_TEST_TMPDIR/order")" = $'probe\nworker\nprobe\nprobe\nworker' ]
}

@test "isolated: without the helper file no project of another repository starts" {
  local root="$BATS_TEST_TMPDIR/broken"; mkdir -p "$root"
  cp -R "$BATS_TEST_DIRNAME/../../../bin" "$root/bin"; mkdir "$root/scripts"
  cp -R "$BATS_TEST_DIRNAME/../../../scripts/lib" "$BATS_TEST_DIRNAME/../../../scripts/etc" "$root/scripts/"
  rm "$root/scripts/lib/dispatch_isolation.sh"
  run bash -c 'cd "$1" && "$2/bin/k3dm-codex-dispatch" start --project security-checks --branch protected --spec security-checks:docs/plans/isolation.md --slug nolib' _ "$FIXTURE" "$root"
  [ "$status" -eq 2 ]; [[ "$output" == *'isolation'* ]]; [ ! -e "$BATS_TEST_TMPDIR/order" ]
}
