#!/usr/bin/env bats

setup() {
  root=$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)
  fixture="$BATS_TEST_TMPDIR/repo"
  rm -rf "$fixture"
  mkdir -p "$fixture/scripts/ci" "$fixture/scripts/etc/agent" "$fixture/scripts/lib" "$fixture/scripts/etc" "$fixture/.githooks"
  [ "$fixture" != "$root" ]
  cp "$root/scripts/ci/check-commit-emails" "$fixture/scripts/ci/"
  chmod +x "$fixture/scripts/ci/check-commit-emails"
  cp "$root/.githooks/pre-push" "$fixture/.githooks/"
  cp "$root/.githooks/pre-commit" "$fixture/.githooks/"
  cp "$root/scripts/check-hidden-text.py" "$fixture/scripts/check-hidden-text.py"
  cp "$root/scripts/lib/hidden_text.py" "$fixture/scripts/lib/hidden_text.py"
  mkdir -p "$fixture/scripts/etc/agent"
  cp "$root/scripts/check-secret-argv.py" "$fixture/scripts/check-secret-argv.py"
  cp "$root/scripts/lib/secret_argv.py" "$fixture/scripts/lib/secret_argv.py"
  : > "$fixture/scripts/etc/agent/secret-argv-allowlist"
  cp "$root/scripts/ci/fast_gate.sh" "$fixture/scripts/ci/"
  printf '#!/usr/bin/env bash\n_agent_audit() { return 0; }\n_agent_lint() { return 0; }\n' > "$fixture/scripts/lib/agent_rigor.sh"
  : > "$fixture/scripts/lib/system.sh"
  : > "$fixture/scripts/etc/agent/hardcoded-ip-allowlist"
  cat > "$fixture/scripts/etc/commit-email-allowlist" <<'EOF'
[author]
^[^@[:space:]]+@gmail\.com$
^[^@[:space:]]+@users\.noreply\.github\.com$
[committer]
^[^@[:space:]]+@gmail\.com$
^[^@[:space:]]+@users\.noreply\.github\.com$
^noreply@github\.com$
[tagger]
^[^@[:space:]]+@gmail\.com$
^[^@[:space:]]+@users\.noreply\.github\.com$
^noreply@github\.com$
EOF
  git -C "$fixture" init -q
  git -C "$fixture" config user.name Fixture
  git -C "$fixture" config user.email someone@gmail.com
  printf 'base\n' > "$fixture/file"
  git -C "$fixture" add file scripts/etc/agent/secret-argv-allowlist
  git -C "$fixture" commit -qm base
  base=$(git -C "$fixture" rev-parse HEAD)
}

make_commit() {
  local author="$1" committer="$2" name="$3"
  printf '%s\n' "$name" >> "$fixture/file"
  git -C "$fixture" -c core.hooksPath=/dev/null -c user.email="$committer" commit -qam "$name" --author="Fixture <$author>"
}

@test "ident allows Gmail and GitHub noreply committer but refuses author merge address" {
  run env GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=1+x@users.noreply.github.com \
    GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=noreply@github.com \
    bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 0 ]
  run env GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=noreply@github.com \
    GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=someone@gmail.com \
    bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'author email noreply@github.com'* && "$output" == *'Fix:'* ]]
}

@test "ident accepts uppercase Gmail author email after normalization" {
  run env GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=Someone@GMAIL.COM \
    GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=someone@gmail.com \
    bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 0 ]
}

@test "commits checks author and committer throughout range" {
  make_commit disallowed@example.org someone@gmail.com bad-author
  short=$(git -C "$fixture" rev-parse --short HEAD)
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --commits "$2..HEAD"' _ "$fixture" "$base"
  [ "$status" -eq 1 ]
  [[ "$output" == *"author email disallowed@example.org"* && "$output" == *"($short)"* ]]
  git -C "$fixture" reset --hard -q "$base"
  make_commit someone@gmail.com disallowed@example.org bad-committer
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --commits "$2..HEAD"' _ "$fixture" "$base"
  [ "$status" -eq 1 ]
  [[ "$output" == *'committer email disallowed@example.org'* ]]
}

@test "commits checks a disallowed non-tip commit and names its short sha" {
  make_commit disallowed@example.org someone@gmail.com bad-before-tip
  bad_sha=$(git -C "$fixture" rev-parse --short HEAD)
  make_commit someone@gmail.com someone@gmail.com allowed-tip
  [ "$(git -C "$fixture" rev-parse HEAD)" != "$bad_sha" ]
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --commits "$2..HEAD"' _ "$fixture" "$base"
  [ "$status" -eq 1 ]
  [[ "$output" == *'author email disallowed@example.org'* && "$output" == *"($bad_sha)"* ]]
}

@test "CI step checks a new branch's first push against origin/main" {
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  workflow="${CI_WORKFLOW_PATH:-$root/.github/workflows/ci.yml}"
  run "$(k3dm_python_yaml)" - "$workflow" <<'PY'
import sys
import yaml

with open(sys.argv[1], encoding="utf-8") as workflow:
    steps = yaml.safe_load(workflow)["jobs"]["lint"]["steps"]
matches = [step for step in steps
           if step.get("name") == "Check commit email allowlist"]
assert len(matches) == 1, "expected exactly one commit email check step"
print(matches[0]["run"])
PY
  [ "$status" -eq 0 ]
  step_text="$output"

  make_commit old@example.com someone@gmail.com old-main-commit
  main_tip=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" update-ref refs/remotes/origin/main "$main_tip"

  make_commit someone@example.com someone@gmail.com bad-branch-commit
  bad_sha=$(git -C "$fixture" rev-parse --short HEAD)
  make_commit someone@gmail.com someone@gmail.com allowed-branch-tip
  tip=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" update-ref refs/remotes/origin/k3d-manager-v9.9.9 "$tip"
  run env EVENT_NAME=push \
    PUSH_BEFORE_SHA=0000000000000000000000000000000000000000 \
    PUSH_SHA="$tip" bash -c "cd \"\$1\" && $step_text" _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'someone@example.com'* && "$output" == *"($bad_sha)"* ]]
  [[ "$output" != *'old@example.com'* ]]

  git -C "$fixture" checkout -q -b clean-branch "$main_tip"
  make_commit someone@gmail.com someone@gmail.com clean-branch-tip
  clean_tip=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" update-ref refs/remotes/origin/k3d-manager-v9.9.9 "$clean_tip"
  run env EVENT_NAME=push \
    PUSH_BEFORE_SHA=0000000000000000000000000000000000000000 \
    PUSH_SHA="$clean_tip" bash -c "cd \"\$1\" && $step_text" _ "$fixture"
  [ "$status" -eq 0 ]

  git -C "$fixture" update-ref -d refs/remotes/origin/main
  run env EVENT_NAME=push \
    PUSH_BEFORE_SHA=0000000000000000000000000000000000000000 \
    PUSH_SHA="$clean_tip" bash -c "cd \"\$1\" && $step_text" _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'origin/main missing'* ]]
}

@test "pre-commit refuses disallowed author forms and accepts an allowed identity" {
  git -C "$fixture" config core.hooksPath .githooks
  printf 'hook test\n' >> "$fixture/file"
  git -C "$fixture" add file
  run git -C "$fixture" -c user.email=someone@gmail.com commit -m allowed --author='Fixture <disallowed@example.org>'
  [ "$status" -ne 0 ]
  [[ "$output" == *'author email disallowed@example.org'* ]]
  run env GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=disallowed@example.org \
    git -C "$fixture" -c user.email=someone@gmail.com commit -m env-disallowed
  [ "$status" -ne 0 ]
  [[ "$output" == *'author email disallowed@example.org'* ]]
  run git -C "$fixture" -c user.email=disallowed@example.org commit -m bad-committer --author='Fixture <someone@gmail.com>'
  [ "$status" -ne 0 ]
  [[ "$output" == *'committer email disallowed@example.org'* ]]
  run git -C "$fixture" -c user.email=someone@gmail.com commit -m allowed --author='Fixture <someone@gmail.com>'
  [ "$status" -eq 0 ]
}

@test "new annotated tag checks tagger and accepts GitHub merge email" {
  git -C "$fixture" -c user.name=Fixture -c user.email=disallowed@example.org tag -a bad-tag -m bad "$base"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --tag refs/tags/bad-tag' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'tagger email disallowed@example.org'* ]]
  git -C "$fixture" -c user.name=Fixture -c user.email=noreply@github.com tag -a good-tag -m good "$base"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --tag refs/tags/good-tag' _ "$fixture"
  [ "$status" -eq 0 ]
}

@test "malformed allowlists fail closed and missing allowlist skips" {
  printf 'unanchored@example.org\n' > "$fixture/scripts/etc/commit-email-allowlist"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'malformed allowlist'* ]]
  cat > "$fixture/scripts/etc/commit-email-allowlist" <<'EOF'
[author]
[^@[:space:]]+@gmail\.com$
[committer]
^[^@[:space:]]+@gmail\.com$
[tagger]
^[^@[:space:]]+@gmail\.com$
EOF
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'malformed allowlist'* ]]
  cat > "$fixture/scripts/etc/commit-email-allowlist" <<'EOF'
[author]
^[^@[:space:]]+@gmail\.com
[committer]
^[^@[:space:]]+@gmail\.com$
[tagger]
^[^@[:space:]]+@gmail\.com$
EOF
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'malformed allowlist'* ]]
  printf '[author]\n^x$\n[committer]\n' > "$fixture/scripts/etc/commit-email-allowlist"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 1 ]
  [[ "$output" == *'empty [committer] section'* ]]
  rm "$fixture/scripts/etc/commit-email-allowlist"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 0 ]
  [[ "$output" == *'no allowlist in this repository, skipped'* ]]
}

@test "pre-push refuses a disallowed non-tip commit and names its short sha" {
  make_commit disallowed@example.org someone@gmail.com bad-before-tip
  bad_sha=$(git -C "$fixture" rev-parse --short HEAD)
  make_commit someone@gmail.com someone@gmail.com allowed-tip
  local_sha=$(git -C "$fixture" rev-parse HEAD)
  zero=$(printf '%040d' 0)
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" refs/heads/topic "$2" refs/heads/topic "$3" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push "$4" "$4"' \
    _ "$fixture" "$local_sha" "$zero" "https://example.org/repo"
  [ "$status" -eq 1 ]
  [[ "$output" == *'author email disallowed@example.org'* && "$output" == *"($bad_sha)"* ]]
}

@test "pre-push refuses disallowed new commit even when fast gate is skipped" {
  make_commit someone@gmail.com disallowed@example.org bad-push
  local_sha=$(git -C "$fixture" rev-parse HEAD)
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" refs/heads/topic "$2" refs/heads/topic "$3" | K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' _ "$fixture" "$local_sha" "$(printf '%040d' 0)"
  [ "$status" -eq 1 ]
  [[ "$output" == *'committer email disallowed@example.org'* ]]
}

@test "pre-push refuses a disallowed commit added to an existing branch" {
  make_commit someone@gmail.com disallowed@example.org existing-branch-bad
  local_sha=$(git -C "$fixture" rev-parse HEAD)
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" refs/heads/topic "$2" refs/heads/topic "$3" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' \
    _ "$fixture" "$local_sha" "$base"
  [ "$status" -eq 1 ]
  [[ "$output" == *'committer email disallowed@example.org'* ]]
}

@test "pre-push checks each ref including a force-push with an unavailable remote tip" {
  make_commit someone@gmail.com someone@gmail.com allowed-ref
  allowed_sha=$(git -C "$fixture" rev-parse HEAD)
  make_commit someone@gmail.com disallowed@example.org bad-second-ref
  bad_sha=$(git -C "$fixture" rev-parse HEAD)
  zero=$(printf '%040d' 0)
  missing_remote=ffffffffffffffffffffffffffffffffffffffff
  run bash -c 'cd "$1" && printf "%s %s %s %s\n%s %s %s %s\n" \
    refs/heads/first "$2" refs/heads/first "$4" \
    refs/heads/second "$3" refs/heads/second "$5" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' \
    _ "$fixture" "$allowed_sha" "$bad_sha" "$zero" "$missing_remote"
  [ "$status" -eq 1 ]
  [[ "$output" == *'committer email disallowed@example.org'* && "$output" == *"$(git -C "$fixture" rev-parse --short "$bad_sha")"* ]]
}

@test "pre-push lets allowed pushes and deletions through the email check" {
  allowed_sha=$(git -C "$fixture" rev-parse HEAD)
  zero=$(printf '%040d' 0)
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" refs/heads/topic "$2" refs/heads/topic "$3" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' \
    _ "$fixture" "$allowed_sha" "$zero"
  [ "$status" -eq 0 ]
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" "(delete)" "$2" refs/heads/topic "$3" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' \
    _ "$fixture" "$zero" "$allowed_sha"
  [ "$status" -eq 0 ]
}

@test "pre-push does not recheck already-published disallowed commits" {
  make_commit someone@gmail.com disallowed@example.org published-bad
  bad_sha=$(git -C "$fixture" rev-parse HEAD)
  [ "$fixture" != "$root" ]
  git -C "$fixture" update-ref refs/remotes/origin/topic "$bad_sha"
  zero=$(printf '%040d' 0)
  run bash -c 'cd "$1" && printf "%s %s %s %s\n" refs/heads/topic "$2" refs/heads/topic "$3" | \
    K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push https://example.org/repo https://example.org/repo' \
    _ "$fixture" "$bad_sha" "$zero"
  [ "$status" -eq 0 ]
  [[ "$output" != *'commit-email check:'* ]]
}

@test "pre-push skips disallowed commits on cloud-requests, hub-promote, and known deploy/hub" {
  make_commit someone@gmail.com disallowed@example.org skipped-refs
  bad_sha=$(git -C "$fixture" rev-parse HEAD)
  zero=$(printf '%040d' 0)
  git -C "$fixture" update-ref refs/remotes/origin/deploy/hub "$bad_sha"
  for ref in refs/heads/cloud-requests refs/tags/hub-promote/test refs/heads/deploy/hub; do
    run bash -c 'cd "$1" && printf "%s %s %s %s\n" "$2" "$3" "$2" "$4" | \
      K3DM_SKIP_FAST_GATE=1 bash .githooks/pre-push origin https://example.org/repo' \
      _ "$fixture" "$ref" "$bad_sha" "$zero"
    [ "$status" -eq 0 ]
    [[ "$output" != *'commit-email check:'* ]]
  done
}

@test "missing allowlist in copied hook repository is skipped" {
  rm "$fixture/scripts/etc/commit-email-allowlist"
  run bash -c 'cd "$1" && scripts/ci/check-commit-emails --ident' _ "$fixture"
  [ "$status" -eq 0 ]
  [[ "$output" == *'no allowlist in this repository, skipped'* ]]
}
