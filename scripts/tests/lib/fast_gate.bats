#!/usr/bin/env bats

setup() {
  export K3DM_TEST_LOCK=0
  root=$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)
  fixture="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$fixture/scripts/ci" "$fixture/scripts/etc/fast-gate" "$fixture/scripts/tests/lib"
  [ "$fixture" != "$root" ]
  cp "$root/scripts/ci/fast_gate.sh" "$fixture/scripts/ci/"
  cp "$root/scripts/tests/tripwire.sh" "$fixture/scripts/tests/"
  printf '%s\n' scripts/tests/lib/static.bats > "$fixture/scripts/etc/fast-gate/static.list"
  printf '#!/usr/bin/env bats\n@test "static" { true; }\n' > "$fixture/scripts/tests/lib/static.bats"
  git -C "$fixture" init -q
  git -C "$fixture" config user.email gate-fixture@localhost
  git -C "$fixture" config user.name Test
  printf 'old\n' > "$fixture/thing.txt"
  for name in one two; do printf '#!/usr/bin/env bats\n# thing.txt\n@test "%s" { true; }\n' "$name" > "$fixture/scripts/tests/lib/$name.bats"; done
  printf '#!/usr/bin/env bats\n@test "unrelated" { true; }\n' > "$fixture/scripts/tests/lib/unrelated.bats"
  git -C "$fixture" add .
  git -C "$fixture" commit -qm base
  base=$(git -C "$fixture" rev-parse HEAD)
}

_add_doc_links_checker() {
  cp "$root/scripts/check-doc-links.py" "$fixture/scripts/"
}

@test "fast gate: a nested markdown change selects tests by full path only" {
  _add_doc_links_checker
  mkdir -p "$fixture/docs/sub"
  printf 'doc\n' > "$fixture/docs/sub/thing.md"
  printf '#!/usr/bin/env bats\n# thing.md\n@test "bare name" { touch bare-ran; }\n' > "$fixture/scripts/tests/lib/bare.bats"
  printf '#!/usr/bin/env bats\n# docs/sub/thing.md\n@test "full path" { touch full-ran; }\n' > "$fixture/scripts/tests/lib/full.bats"
  git -C "$fixture" add scripts/tests/lib/bare.bats scripts/tests/lib/full.bats
  git -C "$fixture" commit -qm reader-fixtures
  base=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" add docs/sub/thing.md
  git -C "$fixture" commit -qm nested-doc
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/full.bats'* && "$output" != *'bare.bats'* ]]
  [[ "$output" == *'PASS doc-links (1 files)'* ]]
}

@test "fast gate: a top-level markdown change selects only its table entries" {
  _add_doc_links_checker
  printf 'README.md scripts/tests/lib/readme_reader.bats\n' > "$fixture/scripts/etc/fast-gate/doc-tests.list"
  printf 'doc\n' > "$fixture/README.md"
  printf '#!/usr/bin/env bats\n@test "reader" { touch reader-ran; }\n' > "$fixture/scripts/tests/lib/readme_reader.bats"
  printf '#!/usr/bin/env bats\n# README.md\n@test "unlisted mention" { true; }\n' > "$fixture/scripts/tests/lib/unlisted.bats"
  git -C "$fixture" add scripts/tests/lib/readme_reader.bats scripts/tests/lib/unlisted.bats
  git -C "$fixture" commit -qm reader-fixtures
  base=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" add README.md
  git -C "$fixture" commit -qm readme
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/readme_reader.bats'* && "$output" != *'unlisted.bats'* ]]
  [[ "$output" == *'PASS doc-links (1 files)'* ]]
}

@test "fast gate: a nested doc listed in the table selects its test" {
  _add_doc_links_checker
  mkdir -p "$fixture/docs/sub"
  printf 'docs/sub/joined.md scripts/tests/lib/joiner.bats\n' > "$fixture/scripts/etc/fast-gate/doc-tests.list"
  printf 'doc\n' > "$fixture/docs/sub/joined.md"
  printf '#!/usr/bin/env bats\n@test "joined reader" { true; }\n' > "$fixture/scripts/tests/lib/joiner.bats"
  git -C "$fixture" add scripts/tests/lib/joiner.bats scripts/etc/fast-gate/doc-tests.list
  git -C "$fixture" commit -qm reader-fixture
  base=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" add docs/sub/joined.md
  git -C "$fixture" commit -qm joined-doc
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/joiner.bats'* ]]
  [[ "$output" == *'PASS doc-links (1 files)'* ]]
}

@test "fast gate: invalid doc-tests entries fail whether or not the doc changed" {
  printf 'absent.md scripts/tests/lib/missing.bats\n' > "$fixture/scripts/etc/fast-gate/doc-tests.list"
  printf 'change\n' >> "$fixture/thing.txt"
  git -C "$fixture" add thing.txt scripts/etc/fast-gate/doc-tests.list
  git -C "$fixture" commit -qm missing-entry
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/missing.bats 0s (doc-tests entry missing)'* ]]

  base=$(git -C "$fixture" rev-parse HEAD)
  mkdir -p "$fixture/scripts/tests/host"
  printf '#!/usr/bin/env bats\n@test "host" { true; }\n' > "$fixture/scripts/tests/host/probe.bats"
  printf 'absent.md scripts/tests/host/probe.bats\n' > "$fixture/scripts/etc/fast-gate/doc-tests.list"
  git -C "$fixture" add scripts/tests/host/probe.bats scripts/etc/fast-gate/doc-tests.list
  git -C "$fixture" commit -qm host-entry
  printf 'change\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam unrelated-change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/host/probe.bats 0s (doc-tests entry not a test)'* ]]
}

@test "fast gate: a code change still selects tests by bare file name" {
  printf '#!/usr/bin/env bash\n: ok\n' > "$fixture/scripts/lib-thing.sh"
  printf '#!/usr/bin/env bats\n# lib-thing.sh\n@test "code mention" { true; }\n' > "$fixture/scripts/tests/lib/code.bats"
  git -C "$fixture" add scripts/lib-thing.sh scripts/tests/lib/code.bats
  git -C "$fixture" commit -qm code-change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/code.bats'* ]]
}

@test "fast gate: no doc-tests table behaves as an empty table" {
  printf 'change\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam ordinary-change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
}

@test "fast gate: every real doc-tests row names an existing doc and test" {
  while IFS=' ' read -r doc test _ || [[ -n "$doc" ]]; do
    [[ -z "$doc" || "$doc" == \#* ]] && continue
    [ -f "$doc" ]
    [ -f "$test" ]
  done < "$root/scripts/etc/fast-gate/doc-tests.list"
}

@test "fast gate: refuses a preexisting local fixture identity commit" {
  [ "$fixture" != "$root" ]
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" config user.email test@example.invalid
  git -C "$fixture" commit -qam fixture-identity
  local commit
  commit=$(git -C "$fixture" rev-parse --short HEAD)
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$commit fixture-identity"* ]]
  [[ "$output" == *'git config --local --remove-section user'* ]]
  [[ "$output" != *'PASS scripts/tests/'* ]]
}

@test "fast gate: refuses a fixture-domain committer email" {
  [ "$fixture" != "$root" ]
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" -c user.email=gate-fixture@localhost commit -qam committer-fixture \
    --author='Gate Fixture <gate-fixture@localhost>'
  git -C "$fixture" -c user.email=gate@example.com commit --amend --no-edit -q
  local commit
  commit=$(git -C "$fixture" rev-parse --short HEAD)
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *"$commit committer-fixture"* ]]
  [[ "$output" == *'git config --local --remove-section user'* ]]
  [[ "$output" != *'PASS scripts/tests/'* ]]
}

@test "fast gate: refuses local core.bare true before running suites" {
  [ "$fixture" != "$root" ]
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam ordinary-change
  git -C "$fixture" config core.bare true
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *'local core.bare is true'* ]]
  [[ "$output" != *'PASS scripts/tests/'* ]]
}

@test "fast gate: ignores fixture-domain commits already on base" {
  [ "$fixture" != "$root" ]
  printf 'base fixture\n' >> "$fixture/thing.txt"
  git -C "$fixture" -c user.email=test@example.invalid commit -qam old-fixture-identity
  base=$(git -C "$fixture" rev-parse HEAD)
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam ordinary-change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
}

@test "fast gate: selects named tests and static suite only" {
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/one.bats'* && "$output" == *'PASS scripts/tests/lib/two.bats'* ]]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* && "$output" != *unrelated.bats* && "$output" == *TOTAL* ]]
  [[ "$output" != *'ok 1 '* && "$output" == *'SLOWEST scripts/tests/lib/'* ]]
}

@test "fast gate: excludes host suites and removes caller BASE from workers" {
  mkdir -p "$fixture/scripts/tests/host"
  printf '#!/usr/bin/env bats\n# thing.txt\n@test "host probe" { touch %s; }\n' "$fixture/host-ran" > "$fixture/scripts/tests/host/probe.bats"
  git -C "$fixture" add scripts/tests/host/probe.bats
  git -C "$fixture" commit -qm host-probe
  base=$(git -C "$fixture" rev-parse HEAD^)
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" add thing.txt
  git -C "$fixture" commit -qm change-and-host-file
  run env BASE=deadbeef bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" != *'scripts/tests/host/'* ]]
  [ ! -e "$fixture/host-ran" ]
  run bats "$fixture/scripts/tests/host/probe.bats"
  [ "$status" -eq 0 ]
  [ -e "$fixture/host-ran" ]
  rm -f "$fixture/host-ran"

  printf '#!/usr/bin/env bats\n@test "base is absent" { [ -z "${BASE+x}" ]; }\n' > "$fixture/scripts/tests/lib/base-env.bats"
  git -C "$fixture" add scripts/tests/lib/base-env.bats
  git -C "$fixture" commit -qm base-env-test
  base=$(git -C "$fixture" rev-parse HEAD^)
  printf 'another\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam trigger-base-env
  run env BASE=deadbeef bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/base-env.bats'* ]]
}

@test "fast gate: managed venv python leads PATH and supplies suite modules" {
  local scratch="$BATS_TEST_TMPDIR/scratch" caller_bin="$BATS_TEST_TMPDIR/caller-bin"
  mkdir -p "$scratch/home" "$scratch/data/k3d-manager/venv/bin" "$caller_bin"
  cat > "$caller_bin/python3" <<'PYTHON'
#!/bin/sh
echo caller-python >&2
exit 1
PYTHON
  cat > "$scratch/data/k3d-manager/venv/bin/python3" <<'PYTHON'
#!/bin/sh
if [ "$1" = -c ] && [ "$2" = 'import yaml' ]; then exit 0; fi
echo managed-python
PYTHON
  chmod +x "$caller_bin/python3" "$scratch/data/k3d-manager/venv/bin/python3"
  cp "$scratch/data/k3d-manager/venv/bin/python3" "$scratch/python3.before"
  cat > "$fixture/scripts/tests/lib/static.bats" <<'BATS'
#!/usr/bin/env bats
@test "fast gate uses managed python" {
  [[ "$HOME" == "$EXPECTED_HOME" ]]
  [[ "$XDG_DATA_HOME" == "$EXPECTED_DATA" ]]
  [[ "$(command -v python3)" == "$XDG_DATA_HOME/k3d-manager/venv/bin/python3" ]]
  python3 -c 'import yaml'
}
BATS
  run bash -c 'cd "$1" && HOME="$2/home" XDG_DATA_HOME="$2/data" EXPECTED_HOME="$2/home" EXPECTED_DATA="$2/data" PATH="$3:$PATH" /bin/bash scripts/ci/fast_gate.sh "$4"' _ \
    "$fixture" "$scratch" "$caller_bin" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
  cmp "$scratch/python3.before" "$scratch/data/k3d-manager/venv/bin/python3"
  [ ! -e "$scratch/data/k3d-manager/venv/pyvenv.cfg" ]
}

@test "fast gate: without managed venv leaves caller PATH unchanged and creates nothing" {
  local scratch="$BATS_TEST_TMPDIR/scratch" caller_bin="$BATS_TEST_TMPDIR/caller-bin"
  mkdir -p "$scratch/home" "$scratch/data" "$caller_bin"
  cat > "$caller_bin/python3" <<'PYTHON'
#!/bin/sh
echo caller-python
exit 0
PYTHON
  chmod +x "$caller_bin/python3"
  cat > "$fixture/scripts/tests/lib/static.bats" <<'BATS'
#!/usr/bin/env bats
@test "fast gate preserves caller python" {
  [[ "$HOME" == "$EXPECTED_HOME" ]]
  [[ "$XDG_DATA_HOME" == "$EXPECTED_DATA" ]]
  [[ "$(command -v python3)" == "$PATH_PREFIX/python3" ]]
  [ ! -e "$XDG_DATA_HOME/k3d-manager/venv" ]
}
BATS
  run bash -c 'cd "$1" && HOME="$2/home" XDG_DATA_HOME="$2/data" EXPECTED_HOME="$2/home" EXPECTED_DATA="$2/data" PATH_PREFIX="$3" PATH="$3:$PATH" /bin/bash scripts/ci/fast_gate.sh "$4"' _ \
    "$fixture" "$scratch" "$caller_bin" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
  [ ! -e "$scratch/data/k3d-manager/venv" ]
}

@test "fast gate: failing tests fail the gate" {
  printf '#!/usr/bin/env bats\n@test "failure" { false; }\n' > "$fixture/scripts/tests/lib/static.bats"
  git -C "$fixture" commit -qam change
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/static.bats'*'not ok 1 failure'* ]]
}

@test "fast gate: pre-push rejects lint failure and preserves main guard" {
  mkdir -p "$fixture/.githooks"
  cp "${TEST_PRE_PUSH:-$root/.githooks/pre-push}" "$fixture/.githooks/pre-push"
  cp "$root/scripts/tests/lib/bats_negation_lint.bats" "$fixture/scripts/tests/lib/"
  printf '%s\n' scripts/tests/lib/bats_negation_lint.bats > "$fixture/scripts/etc/fast-gate/static.list"
  git -C "$fixture" add .
  git -C "$fixture" commit -qm hook
  git init --bare -q "$BATS_TEST_TMPDIR/remote.git"
  git -C "$fixture" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/topic
  git -C "$fixture" config core.hooksPath .githooks
  printf '  %s grep x file\n' '!' >> "$fixture/scripts/tests/lib/one.bats"
  git -C "$fixture" commit -qam broken
  run git -C "$fixture" push origin HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/bats_negation_lint.bats'* ]]
  run git -C "$fixture" push origin HEAD:refs/heads/main
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to push'* ]]
  run env K3DM_SKIP_FAST_GATE=1 git -C "$fixture" push origin HEAD:refs/heads/topic
  [ "$status" -eq 0 ]
  [[ "$output" == *'fast gate skipped'* ]]
}

_setup_pre_push_cloud_requests_fixture() {
  [ "$fixture" != "$root" ]
  mkdir -p "$fixture/.githooks"
  cp "${TEST_PRE_PUSH:-$root/.githooks/pre-push}" "$fixture/.githooks/pre-push"
  git -C "$fixture" checkout -qb topic
  printf '#!/usr/bin/env bats\n@test "unrelated" { false; }\n' > "$fixture/scripts/tests/lib/unrelated.bats"
  git -C "$fixture" add .githooks/pre-push scripts/tests/lib/unrelated.bats
  git -C "$fixture" commit -qm hook-and-unrelated
  git init --bare -q "$BATS_TEST_TMPDIR/remote.git"
  git -C "$fixture" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  [ "$(git -C "$fixture" remote get-url origin)" = "$BATS_TEST_TMPDIR/remote.git" ]
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/topic
  git -C "$fixture" config core.hooksPath .githooks
  printf '#!/usr/bin/env bats\n# thing.txt\n@test "one" { false; }\n' > "$fixture/scripts/tests/lib/one.bats"
  git -C "$fixture" commit -qam broken-one
}

@test "pre-push recognizes known deploy/hub and promote tags but gates mixed and unknown refs" {
  _setup_pre_push_cloud_requests_fixture
  [ "$(git -C "$fixture" remote get-url origin)" = "$BATS_TEST_TMPDIR/remote.git" ]
  local sha tagsha
  sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/rel
  [[ "$(git -C "$fixture" for-each-ref --count=1 --contains HEAD refs/remotes/origin/)" == *refs/remotes/origin/rel* ]]

  run git -C "$fixture" push origin "$sha:refs/heads/deploy/hub"
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [[ "$output" != *'TOTAL'* && "$output" != *'FAIL scripts/tests/'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$sha" ]

  printf 'next\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam next
  tagsha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" tag -a hub-promote/20261201T000000Z -m promote "$tagsha"
  run git -C "$fixture" push origin "$tagsha:refs/heads/deploy/hub" refs/tags/hub-promote/20261201T000000Z
  [ "$status" -eq 0 ]
  [[ "$output" == *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]

  printf 'combined\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam combined
  tagsha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" tag -a hub-promote/20261201T000002Z -m promote "$tagsha"
  local request_sha
  request_sha=$(_make_cloud_request_commit "" req-with-promote)
  run git -C "$fixture" push origin "$tagsha:refs/heads/deploy/hub" refs/tags/hub-promote/20261201T000002Z "$request_sha:refs/heads/cloud-requests"
  [ "$status" -eq 0 ]
  [[ "$output" == *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]

  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub-x
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]

  run git -C "$fixture" push origin "$sha:refs/heads/deploy/hub" HEAD:refs/heads/main
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to push'* ]]
  run git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/main
  [ "$status" -ne 0 ]

  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]

  run git -C "$fixture" push origin :refs/heads/deploy/hub
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]

  git -C "$fixture" commit --allow-empty -qm 'a b refs/heads/deploy/hub c'
  run git -C "$fixture" push origin 'HEAD^{/a b refs/heads/deploy/hub c}:refs/heads/topic'
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  run git -C "$fixture" push origin 'HEAD^{/a b refs/heads/deploy/hub c}:refs/heads/main'
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to push'* ]]
}

_make_cloud_request_commit() {
  local parent="${1:-}" name="$2"
  local idx="$BATS_TEST_TMPDIR/cloud-index-$name"
  local blob tree
  blob=$(printf '{"id":"%s"}\n' "$name" | git -C "$fixture" hash-object -w --stdin)
  rm -f "$idx"
  if [[ -n "$parent" ]]; then
    GIT_INDEX_FILE="$idx" git -C "$fixture" read-tree "$parent"
  else
    GIT_INDEX_FILE="$idx" git -C "$fixture" read-tree --empty
  fi
  GIT_INDEX_FILE="$idx" git -C "$fixture" update-index --add --cacheinfo "100644,$blob,requests/$name.json"
  tree=$(GIT_INDEX_FILE="$idx" git -C "$fixture" write-tree)
  rm -f "$idx"
  if [[ -n "$parent" ]]; then
    git -C "$fixture" commit-tree "$tree" -p "$parent" -m "cloud request $name"
  else
    git -C "$fixture" commit-tree "$tree" -m "cloud request $name"
  fi
}

_setup_known_pre_push_fixture() {
  _setup_pre_push_cloud_requests_fixture
  [ "$(git -C "$fixture" remote get-url origin)" = "$BATS_TEST_TMPDIR/remote.git" ]
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/rel
  [[ "$(git -C "$fixture" for-each-ref --count=1 --contains HEAD refs/remotes/origin/)" == *refs/remotes/origin/rel* ]]
}

_assert_gate_failed() {
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
}

@test "P5: hub-promote tag mixed with refs/tags/v1 runs the gate" {
  _setup_known_pre_push_fixture
  local sha
  sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" tag -a hub-promote/20261202T000001Z -m promote "$sha"
  git -C "$fixture" tag -a v1 -m version-one "$sha"
  run git -C "$fixture" push origin refs/tags/hub-promote/20261202T000001Z refs/tags/v1
  [ "$status" -ne 0 ]
  _assert_gate_failed
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" ls-remote --tags origin 'refs/tags/hub-promote/*')" ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" ls-remote --tags origin refs/tags/v1)" ]
}

@test "P6: deploy/hubx is a near-miss and runs the gate" {
  _setup_pre_push_cloud_requests_fixture
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hubx
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hubx 2>/dev/null)" ]
}

@test "P6: heads/hub-promote/x is a near-miss and runs the gate" {
  _setup_pre_push_cloud_requests_fixture
  run git -C "$fixture" push origin HEAD:refs/heads/hub-promote/x
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/hub-promote/x 2>/dev/null)" ]
}

@test "P6: tags/hub-promote-x/1 is a near-miss and runs the gate" {
  _setup_pre_push_cloud_requests_fixture
  git -C "$fixture" tag -a hub-promote-x/1 -m near-miss HEAD
  run git -C "$fixture" push origin refs/tags/hub-promote-x/1
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" ls-remote --tags origin refs/tags/hub-promote-x/1)" ]
}

@test "P6: local deploy/hub branch pushed to topic runs the gate" {
  _setup_pre_push_cloud_requests_fixture
  git -C "$fixture" branch deploy/hub HEAD
  local topic_before
  topic_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  run git -C "$fixture" push origin deploy/hub:refs/heads/topic
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$topic_before" ]
}

@test "P6: local hub-promote tag pushed to topic runs the gate" {
  _setup_pre_push_cloud_requests_fixture
  git -C "$fixture" tag -a hub-promote/x -m promote HEAD
  local topic_before
  topic_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  run git -C "$fixture" push origin refs/tags/hub-promote/x:refs/heads/topic
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$topic_before" ]
}

@test "P9: deleting a remote hub-promote tag skips the gate" {
  _setup_known_pre_push_fixture
  local sha tagref
  sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$sha:refs/heads/deploy/hub"
  git -C "$fixture" tag -a hub-promote/delete-me -m promote "$sha"
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin refs/tags/hub-promote/delete-me
  tagref=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/tags/hub-promote/delete-me)
  run git -C "$fixture" push origin :refs/tags/hub-promote/delete-me
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" ls-remote --tags origin refs/tags/hub-promote/delete-me)" ]
  [ -n "$tagref" ]
}

@test "P9: topic deletion mixed with a known deploy/hub move runs the gate" {
  _setup_known_pre_push_fixture
  local old topic_before sha
  old=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$old:refs/heads/deploy/hub"
  git -C "$BATS_TEST_TMPDIR/remote.git" update-ref refs/heads/topic "$old"
  git -C "$fixture" fetch -q origin
  printf 'p9\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam p9-known-move
  sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$sha:refs/heads/rel"
  git -C "$fixture" fetch -q origin
  topic_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  old=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)
  run git -C "$fixture" push origin :refs/heads/topic "$sha:refs/heads/deploy/hub"
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$topic_before" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$old" ]
}

@test "P10: local-only deploy/hub commits with other-remote refs fall back to the gate" {
  _setup_pre_push_cloud_requests_fixture
  local sha target existing
  sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" update-ref refs/remotes/fork/x "$sha"
  git -C "$fixture" update-ref refs/remotes/origin-x/x "$sha"
  [ "$(git -C "$fixture" rev-parse refs/remotes/fork/x)" = "$sha" ]
  [ "$(git -C "$fixture" rev-parse refs/remotes/origin-x/x)" = "$sha" ]
  [ -z "$(git -C "$fixture" for-each-ref --count=1 --contains "$sha" refs/remotes/origin/)" ]
  [ -z "$(git -C "$fixture" for-each-ref --points-at "$sha" 'refs/tags/hub-promote/*')" ]

  target=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$target" ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null)" ]

  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$target:refs/heads/deploy/hub"
  existing=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$existing" ]
}

@test "P11: only a local hub-promote tag target is known when no origin branch contains it" {
  _setup_pre_push_cloud_requests_fixture
  local control_tree control_sha control_before skip_sha
  control_tree=$(git -C "$fixture" mktree </dev/null)
  control_sha=$(printf '%s\n' control | git -C "$fixture" commit-tree "$control_tree")
  git -C "$fixture" tag v1 "$control_sha"
  [ -z "$(git -C "$fixture" merge-base "$control_sha" HEAD 2>/dev/null)" ]
  control_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  run git -C "$fixture" push origin "$control_sha:refs/heads/deploy/hub"
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$control_before" ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null)" ]

  skip_sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" tag -a hub-promote/20261201T000000Z -m promote "$skip_sha"
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$skip_sha" ]
}

@test "P12a: a commit on an unfetched origin branch is unknown until fetch" {
  _setup_pre_push_cloud_requests_fixture
  local sha remote_before
  sha=$(git -C "$fixture" rev-parse HEAD)
  git --git-dir="$BATS_TEST_TMPDIR/remote.git" fetch "$fixture" HEAD:refs/heads/other
  [ -z "$(git -C "$fixture" rev-parse --verify refs/remotes/origin/other 2>/dev/null)" ]
  remote_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/other)
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ -z "$(git -C "$fixture" rev-parse --verify refs/remotes/origin/other 2>/dev/null)" ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null)" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/other)" = "$remote_before" ]

  git -C "$fixture" fetch -q origin
  [[ "$(git -C "$fixture" for-each-ref --count=1 --contains "$sha" refs/remotes/origin/)" == *refs/remotes/origin/other* ]]
  remote_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null || true)
  run git -C "$fixture" push origin HEAD:refs/heads/deploy/hub
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ -z "$remote_before" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$sha" ]
}

@test "P12b: prune makes deleted tracking refs unknown, while stale refs remain permissive" {
  _setup_pre_push_cloud_requests_fixture
  local pruned_sha pruned_before stale_sha stale_before
  printf 'pruned\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam pruned-origin
  pruned_sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$pruned_sha:refs/heads/gone"
  git -C "$fixture" fetch -q origin
  [[ "$(git -C "$fixture" for-each-ref --count=1 --contains "$pruned_sha" refs/remotes/origin/)" == *refs/remotes/origin/gone* ]]
  git --git-dir="$BATS_TEST_TMPDIR/remote.git" update-ref -d refs/heads/gone
  git -C "$fixture" fetch --prune -q origin
  [ -z "$(git -C "$fixture" rev-parse --verify refs/remotes/origin/gone 2>/dev/null)" ]
  pruned_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null || true)
  run git -C "$fixture" push origin "$pruned_sha:refs/heads/deploy/hub"
  [ "$status" -ne 0 ]; _assert_gate_failed
  [ -z "$pruned_before" ]
  [ -z "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null)" ]

  printf 'stale\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam stale-origin
  stale_sha=$(git -C "$fixture" rev-parse HEAD)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$stale_sha:refs/heads/gone2"
  git -C "$fixture" fetch -q origin
  git --git-dir="$BATS_TEST_TMPDIR/remote.git" update-ref -d refs/heads/gone2
  [ -n "$(git -C "$fixture" rev-parse --verify refs/remotes/origin/gone2)" ]
  stale_before=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/deploy/hub 2>/dev/null || true)
  run git -C "$fixture" push origin "$stale_sha:refs/heads/deploy/hub"
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ -z "$stale_before" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/deploy/hub)" = "$stale_sha" ]
}

@test "P13: malformed and absent local object names fall through without exiting 129" {
  _setup_pre_push_cloud_requests_fixture
  local fixture_real hook absent_sha
  fixture_real=$(cd "$fixture" && pwd -P)
  [ "$fixture_real" != "$root" ]
  hook="$fixture_real/.githooks/pre-push"
  absent_sha=1111111111111111111111111111111111111111
  cat > "$fixture_real/scripts/ci/fast_gate.sh" <<'GATE'
#!/usr/bin/env bash
printf 'FAST_GATE_RAN\n' >> "$FAST_GATE_LOG"
exit 0
GATE
  chmod +x "$fixture_real/scripts/ci/fast_gate.sh"
  export FAST_GATE_LOG="$BATS_TEST_TMPDIR/fast-gate-ran.log"
  : > "$FAST_GATE_LOG"
  [ "$(cd "$fixture_real" && pwd -P)" = "$fixture_real" ]
  run bash -c 'cd "$1" && printf "%s\n" "refs/heads/x zzzz refs/heads/deploy/hub 0000000000000000000000000000000000000000" | "$2" origin "$3"' _ "$fixture_real" "$hook" "$BATS_TEST_TMPDIR/remote.git"
  [ "$status" -ne 129 ]
  [[ "$output" != *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ "$(wc -l < "$FAST_GATE_LOG" | tr -d ' ')" -eq 1 ]
  run bash -c 'cd "$1" && printf "%s\n" "refs/heads/x $2 refs/heads/deploy/hub 0000000000000000000000000000000000000000" | "$3" origin "$4"' _ "$fixture_real" "$absent_sha" "$hook" "$BATS_TEST_TMPDIR/remote.git"
  [ "$status" -ne 129 ]
  [[ "$output" != *'fast gate skipped for deploy/hub and hub-promote tags (promote refs)'* ]]
  [ "$(wc -l < "$FAST_GATE_LOG" | tr -d ' ')" -eq 2 ]
}

@test "fast gate: pre-push skips fast gate for cloud-requests with unrelated remote tip" {
  _setup_pre_push_cloud_requests_fixture
  local req1 req2
  req1=$(_make_cloud_request_commit "" req1)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$req1:refs/heads/cloud-requests"
  run git -C "$fixture" merge-base HEAD "$req1"
  [ "$status" -ne 0 ]
  req2=$(_make_cloud_request_commit "$req1" req2)

  # Positive control: pushing the code branch still runs fast_gate.sh and fails on broken one.bats.
  run git -C "$fixture" push origin HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]

  run git -C "$fixture" push origin "$req2:refs/heads/cloud-requests"
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for refs/heads/cloud-requests (data branch)'* ]]
  [[ "$output" != *'PASS scripts/tests/'* ]]
  [[ "$output" != *'FAIL scripts/tests/'* ]]
  [[ "$output" != *'TOTAL'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/cloud-requests)" = "$req2" ]
}

@test "fast gate: pre-push skips fast gate for new cloud-requests remote ref" {
  _setup_pre_push_cloud_requests_fixture
  run git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/cloud-requests
  [ "$status" -ne 0 ]
  local req1
  req1=$(_make_cloud_request_commit "" req1)

  # Positive control: pushing the code branch runs fast_gate.sh and fails on broken one.bats.
  run git -C "$fixture" push origin HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]

  run git -C "$fixture" push origin "$req1:refs/heads/cloud-requests"
  [ "$status" -eq 0 ]
  [[ "$output" == *'pre-push: fast gate skipped for refs/heads/cloud-requests (data branch)'* ]]
  [[ "$output" != *'PASS scripts/tests/'* ]]
  [[ "$output" != *'FAIL scripts/tests/'* ]]
  [[ "$output" != *'TOTAL'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/cloud-requests)" = "$req1" ]
}

@test "fast gate: pre-push runs gate for code branch with cloud-requests and keeps main guard" {
  _setup_pre_push_cloud_requests_fixture
  local topic_base req1 req2
  topic_base=$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)
  req1=$(_make_cloud_request_commit "" req1)
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin "$req1:refs/heads/cloud-requests"
  req2=$(_make_cloud_request_commit "$req1" req2)

  # Combined push with broken one.bats still runs fast_gate.sh and fails.
  run git -C "$fixture" push origin "$req2:refs/heads/cloud-requests" HEAD:refs/heads/topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'fast gate skipped for refs/heads/cloud-requests'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$topic_base" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/cloud-requests)" = "$req1" ]

  # Combined push with a new code branch (all-zero remote SHA) still runs fast_gate.sh and fails.
  run git -C "$fixture" push origin "$req2:refs/heads/cloud-requests" HEAD:refs/heads/new-topic
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'fast gate skipped for refs/heads/cloud-requests'* ]]

  # Main guard refuses non-main ref to main alone and alongside cloud-requests.
  run git -C "$fixture" push origin HEAD:refs/heads/main
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to push'* ]]
  run git -C "$fixture" push origin "$req2:refs/heads/cloud-requests" HEAD:refs/heads/main
  [ "$status" -ne 0 ]
  [[ "$output" == *'refusing to push'* ]]
  run git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse --verify refs/heads/main
  [ "$status" -ne 0 ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/cloud-requests)" = "$req1" ]

  # Fixing one.bats lets the combined push pass with topic's remote tip as base (unrelated.bats is not run).
  printf '#!/usr/bin/env bats\n# thing.txt\n@test "one fixed" { true; }\n' > "$fixture/scripts/tests/lib/one.bats"
  git -C "$fixture" commit -qam fix-one
  run git -C "$fixture" push origin "$req2:refs/heads/cloud-requests" HEAD:refs/heads/topic
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/one.bats'* ]]
  [[ "$output" != *'unrelated.bats'* ]]
  [[ "$output" != *'fast gate skipped for refs/heads/cloud-requests'* ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/topic)" = "$(git -C "$fixture" rev-parse HEAD)" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/remote.git" rev-parse refs/heads/cloud-requests)" = "$req2" ]
}

@test "fast gate: reports a missing yamllint" {
  mkdir -p "$fixture/.github/workflows" "$BATS_TEST_TMPDIR/path"
  printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/path/bats"
  chmod +x "$BATS_TEST_TMPDIR/path/bats"
  printf 'name: example\n' > "$fixture/.github/workflows/example.yml"
  git -C "$fixture" add .github/workflows/example.yml
  git -C "$fixture" commit -qm workflow
  run bash -c 'cd "$1" && PATH="$3:/usr/bin:/bin:/usr/sbin:/sbin" /bin/bash scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base" "$BATS_TEST_TMPDIR/path"
  [ "$status" -eq 0 ]
  [[ "$output" == *'SKIP yamllint 0s'* ]]
}

@test "fast gate: shellcheck uses CI error severity" {
  command -v shellcheck >/dev/null 2>&1 || skip "shellcheck unavailable"
  cat > "$fixture/info.sh" <<'SH'
#!/bin/bash
echo '$HOME'
SH
  run shellcheck "$fixture/info.sh"
  [ "$status" -ne 0 ]; [[ "$output" == *SC2016* ]]
  git -C "$fixture" add info.sh
  git -C "$fixture" commit -qm info
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]; [[ "$output" == *'PASS shellcheck info.sh'* ]]
  printf '#!/bin/bash\nif then\n' > "$fixture/error.sh"
  git -C "$fixture" add error.sh
  git -C "$fixture" commit -qm error
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]; [[ "$output" == *'FAIL shellcheck error.sh'* ]]
}

@test "fast gate: parallel and serial results preserve selection order" {
  for name in three four five six seven; do
    printf '#!/usr/bin/env bats\n# thing.txt\n@test "%s" { true; }\n' "$name" > "$fixture/scripts/tests/lib/$name.bats"
  done
  git -C "$fixture" add scripts/tests/lib
  printf 'new\n' >> "$fixture/thing.txt"
  git -C "$fixture" commit -qam change
  run bash -c 'cd "$1" && FAST_GATE_JOBS=1 scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  serial=$(printf '%s\n' "$output" | sed -n 's/^PASS \(.*\) [0-9][0-9]*s$/\1/p')
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  parallel=$(printf '%s\n' "$output" | sed -n 's/^PASS \(.*\) [0-9][0-9]*s$/\1/p')
  [ "$serial" = "$parallel" ]
  [ "$(printf '%s\n' "$parallel" | wc -l | tr -d ' ')" -eq 8 ]
}

@test "fast gate: workers preserve SIGINT disposition at default and one job" {
  cat > "$fixture/scripts/tests/lib/signal.bats" <<'BATS'
#!/usr/bin/env bats
@test "SIGINT is not ignored" {
  python3 -c 'import signal; assert signal.getsignal(signal.SIGINT) != signal.SIG_IGN'
}
BATS
  git -C "$fixture" add scripts/tests/lib/signal.bats
  git -C "$fixture" commit -qm signal
  for jobs in 1 4; do
    if [ "$jobs" -eq 1 ]; then
      run bash -c 'cd "$1" && FAST_GATE_JOBS=1 scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
    else
      run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
    fi
    [ "$status" -eq 0 ]; [[ "$output" == *'PASS scripts/tests/lib/signal.bats'* ]]
  done
}

@test "fast gate: without promtool deselects marked tests and runs the rest" {
  local python
  python=$(python3 -c 'import sys; print(sys.executable)')
  if ! "$python" -m pytest --version >/dev/null 2>&1 && [[ -x "$HOME/.pyenv/shims/python3" ]]; then
    python="$HOME/.pyenv/shims/python3"
  fi
  "$python" -m pytest --version >/dev/null 2>&1 || skip "pytest unavailable"
  mkdir -p "$fixture/scripts/tests/bin" "$BATS_TEST_TMPDIR/path"
  cat > "$fixture/scripts/tests/bin/test_dashboard_queries.py" <<'PYTEST'
import pytest
@pytest.mark.external
def test_requires_promtool():
    assert False

def test_panel_count():
    assert True
PYTEST
  printf '#!/bin/sh\nexit 0\n' > "$BATS_TEST_TMPDIR/path/bats"
  chmod +x "$BATS_TEST_TMPDIR/path/bats"
  git -C "$fixture" add scripts/tests/bin/test_dashboard_queries.py
  git -C "$fixture" commit -qm pytest
  run bash -c 'cd "$1" && PATH="$3:/usr/bin:/bin:/usr/sbin:/sbin" PYTEST="$4 -m pytest" /bin/bash scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base" "$BATS_TEST_TMPDIR/path" "$python"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/bin/test_dashboard_queries.py'* ]]
  [[ "$output" == *'SKIP scripts/tests/bin/test_dashboard_queries.py promtool tests (promtool not installed): scripts/tests/bin/test_dashboard_queries.py::test_requires_promtool'* ]]
}

@test "fast gate: tree-mutating suite finishes before parallel tree copies" {
  mkdir -p "$fixture/scripts/tests/bin"
  cat > "$fixture/scripts/tests/bin/ask_bash_scope.bats" <<'BATS'
#!/usr/bin/env bats
@test "temporary tree file" {
  touch tree-copy-marker
  sleep 1
  rm tree-copy-marker
}
BATS
  cat > "$fixture/scripts/tests/bin/machine_setup_acceptance.bats" <<'BATS'
#!/usr/bin/env bats
@test "tree copy" {
  [ ! -e tree-copy-marker ]
}
BATS
  git -C "$fixture" add scripts/tests/bin
  git -C "$fixture" commit -qm suites
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/bin/ask_bash_scope.bats'* && "$output" == *'PASS scripts/tests/bin/machine_setup_acceptance.bats'* ]]
}

@test "fast gate: linked worktree push isolates fixture git and guard detects repository changes" {
  mkdir -p "$fixture/.githooks"
  cp "${TEST_PRE_PUSH:-$root/.githooks/pre-push}" "$fixture/.githooks/pre-push"
  git init --bare -q "$BATS_TEST_TMPDIR/remote.git"
  git -C "$fixture" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  git -C "$fixture" config core.bare false
  cat > "$fixture/scripts/tests/lib/static.bats" <<'BATS'
#!/usr/bin/env bats
@test "fixture git environment" {
  [ -z "${GIT_DIR+x}${GIT_WORK_TREE+x}${GIT_INDEX_FILE+x}${GIT_COMMON_DIR+x}${GIT_OBJECT_DIRECTORY+x}${GIT_ALTERNATE_OBJECT_DIRECTORIES+x}${GIT_NAMESPACE+x}${GIT_PREFIX+x}" ]
  mkdir "$BATS_TEST_TMPDIR/probe"
  git -C "$BATS_TEST_TMPDIR/probe" init -q
  (cd "$BATS_TEST_TMPDIR/probe" && git config core.bare true)
  [ "$(git -C "$BATS_TEST_TMPDIR/probe" config core.bare)" = true ]
}
BATS
  git -C "$fixture" add .
  git -C "$fixture" commit -qm probe
  git -C "$fixture" -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/topic
  git -C "$fixture" config core.hooksPath .githooks
  git -C "$fixture" worktree add -qb linked "$BATS_TEST_TMPDIR/linked"
  [ "$(cd "$(git -C "$BATS_TEST_TMPDIR/linked" rev-parse --git-common-dir)" && pwd -P)" = "$(cd "$fixture/.git" && pwd -P)" ]
  git -C "$fixture" config --local --list > "$BATS_TEST_TMPDIR/config.before"
  git -C "$fixture" branch --list > "$BATS_TEST_TMPDIR/branches.before"
  git -C "$fixture" worktree list --porcelain > "$BATS_TEST_TMPDIR/worktrees.before"
  printf 'change\n' >> "$BATS_TEST_TMPDIR/linked/thing.txt"
  git -C "$BATS_TEST_TMPDIR/linked" commit -qam change
  # The commit advances the linked branch; capture the state immediately before push.
  git -C "$fixture" branch --list > "$BATS_TEST_TMPDIR/branches.before"
  git -C "$fixture" worktree list --porcelain > "$BATS_TEST_TMPDIR/worktrees.before"
  run git -C "$BATS_TEST_TMPDIR/linked" push origin HEAD:refs/heads/topic
  [ "$status" -eq 0 ]; [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
  [ "$(git -C "$fixture" config core.bare)" = false ]
  git -C "$fixture" config --local --list > "$BATS_TEST_TMPDIR/config.after"
  git -C "$fixture" branch --list > "$BATS_TEST_TMPDIR/branches.after"
  git -C "$fixture" worktree list --porcelain > "$BATS_TEST_TMPDIR/worktrees.after"
  cmp "$BATS_TEST_TMPDIR/config.before" "$BATS_TEST_TMPDIR/config.after"
  cmp "$BATS_TEST_TMPDIR/branches.before" "$BATS_TEST_TMPDIR/branches.after"
  cmp "$BATS_TEST_TMPDIR/worktrees.before" "$BATS_TEST_TMPDIR/worktrees.after"
  # Control: the hook's inherited worktree gitdir redirects an unqualified write.
  mkdir "$BATS_TEST_TMPDIR/control"
  git -C "$BATS_TEST_TMPDIR/control" init -q
  local gitdir
  gitdir=$(git -C "$BATS_TEST_TMPDIR/linked" rev-parse --absolute-git-dir)
  (cd "$BATS_TEST_TMPDIR/control" && GIT_DIR="$gitdir" git config core.bare true)
  [ "$(git --git-dir="$fixture/.git" config core.bare)" = true ]
  git --git-dir="$fixture/.git" config core.bare false
  # A suite that explicitly targets the pushed repository must trip the guard.
  cat > "$BATS_TEST_TMPDIR/linked/scripts/tests/lib/static.bats" <<BATS
#!/usr/bin/env bats
@test "mutate repository" { git -C "$fixture" config user.name Intruder; }
BATS
  run bash -c 'cd "$1" && scripts/ci/fast_gate.sh "$2"' _ "$BATS_TEST_TMPDIR/linked" "$base"
  [ "$status" -ne 0 ]; [[ "$output" == *'FAIL repository user changed'* ]]
}

@test "fast gate: timeout kills a hung suite and permits a short suite" {
  cat > "$fixture/scripts/tests/lib/static.bats" <<BATS
#!/usr/bin/env bats
@test "hung probe" { echo \$\$ > "$BATS_TEST_TMPDIR/probe.pid"; exec sleep 300; }
BATS
  run bash -c 'cd "$1" && FAST_GATE_SUITE_TIMEOUT=5 scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -ne 0 ]
  [[ "$output" == *'FAIL scripts/tests/lib/static.bats'*'timed out after 5s'* ]]
  run kill -0 "$(cat "$BATS_TEST_TMPDIR/probe.pid")"
  [ "$status" -ne 0 ]
  printf '#!/usr/bin/env bats\n@test "short probe" { sleep 1; }\n' > "$fixture/scripts/tests/lib/static.bats"
  run bash -c 'cd "$1" && FAST_GATE_SUITE_TIMEOUT=5 scripts/ci/fast_gate.sh "$2"' _ "$fixture" "$base"
  [ "$status" -eq 0 ]
  [[ "$output" == *'PASS scripts/tests/lib/static.bats'* ]]
}

@test "Y-N2/Y-M1: fast gate falls back to pytest-venv when earlier lookups fail" {
  local venv_home="$BATS_TEST_TMPDIR/venv_home"
  local venv_bin="$venv_home/.local/share/k3d-manager/pytest-venv/bin"
  local path_bin="$BATS_TEST_TMPDIR/no_pytest_path"
  mkdir -p "$venv_bin" "$path_bin" "$fixture/scripts/tests/bin"

  cat > "$path_bin/python3" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "-m" ] && [ "$2" = "pytest" ]; then
  exit 1
fi
exec /usr/bin/python3 "$@"
EOF
  chmod +x "$path_bin/python3"

  cat > "$venv_bin/python" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "-m" ] && [ "$2" = "pytest" ] && [ "$3" = "--version" ]; then
  echo "pytest 9.1.1"
  exit 0
fi
exit 0
EOF
  chmod +x "$venv_bin/python"

  printf '#!/bin/sh\nexit 0\n' > "$path_bin/bats"
  chmod +x "$path_bin/bats"

  cat > "$fixture/scripts/tests/bin/test_venv_lookup.py" <<'PYTEST'
def test_passes():
    assert True
PYTEST
  git -C "$fixture" add scripts/tests/bin/test_venv_lookup.py
  git -C "$fixture" commit -qm "add test_venv_lookup.py"

  run bash -c 'cd "$1" && HOME="$3" PATH="$4:/usr/bin:/bin:/usr/sbin:/sbin" /bin/bash scripts/ci/fast_gate.sh "$2"' _ \
    "$fixture" "$base" "$venv_home" "$path_bin"
  [ "$status" -eq 0 ]
  [[ "$output" != *"SKIP pytest 0s (not installed)"* ]]
  [[ "$output" == *"PASS scripts/tests/bin/test_venv_lookup.py"* ]]
}

@test "Y-N1: fast gate earlier lookup takes precedence over pytest-venv" {
  local venv_home="$BATS_TEST_TMPDIR/venv_home_prec"
  local venv_bin="$venv_home/.local/share/k3d-manager/pytest-venv/bin"
  local path_bin="$BATS_TEST_TMPDIR/path_prec"
  mkdir -p "$venv_bin" "$path_bin" "$fixture/scripts/tests/bin"

  cat > "$path_bin/pytest" <<EOF
#!/usr/bin/env bash
: > "$BATS_TEST_TMPDIR/path-pytest-used"
exit 0
EOF
  chmod +x "$path_bin/pytest"

  cat > "$venv_bin/python" <<EOF
#!/usr/bin/env bash
: > "$BATS_TEST_TMPDIR/venv-python-used"
if [ "\$1" = "-m" ] && [ "\$2" = "pytest" ] && [ "\$3" = "--version" ]; then
  echo "pytest 9.1.1"
  exit 0
fi
exit 0
EOF
  chmod +x "$venv_bin/python"

  printf '#!/bin/sh\nexit 0\n' > "$path_bin/bats"
  chmod +x "$path_bin/bats"

  cat > "$fixture/scripts/tests/bin/test_venv_lookup.py" <<'PYTEST'
def test_passes():
    assert True
PYTEST
  git -C "$fixture" add scripts/tests/bin/test_venv_lookup.py
  git -C "$fixture" commit -qm "add test_venv_lookup.py"

  run bash -c 'cd "$1" && HOME="$3" PATH="$4:/usr/bin:/bin:/usr/sbin:/sbin" /bin/bash scripts/ci/fast_gate.sh "$2"' _ \
    "$fixture" "$base" "$venv_home" "$path_bin"
  [ "$status" -eq 0 ]
  [ -e "$BATS_TEST_TMPDIR/path-pytest-used" ]
  [ ! -e "$BATS_TEST_TMPDIR/venv-python-used" ]
}

@test "fast gate: retains failures before warning noise" {
  [[ "$fixture" != "$root" ]]
  mkdir -p "$BATS_TEST_TMPDIR/stub-bin" "$BATS_TEST_TMPDIR/worker"
  cat > "$BATS_TEST_TMPDIR/stub-bin/bats" <<'STUB'
#!/usr/bin/env bash
printf 'not ok 1 broken\n# failure detail\nThe following warnings were encountered during tests:\n'
for ((i=0; i<25; i++)); do printf 'BW02: warning %s\n' "$i"; done
exit 1
STUB
  chmod +x "$BATS_TEST_TMPDIR/stub-bin/bats"
  run env PATH="$BATS_TEST_TMPDIR/stub-bin:$PATH" bash "$fixture/scripts/ci/fast_gate.sh" --worker "$BATS_TEST_TMPDIR/worker" 1 bats fixture.bats
  [ "$status" -eq 0 ]
  run cat "$BATS_TEST_TMPDIR/worker/result.1"
  [[ "$output" == *'not ok 1 broken'* && "$output" == *'# failure detail'* ]]
  [[ "$output" != *BW02* && "$output" != *'warnings were encountered'* ]]
}

@test "fast gate: bounds bats diagnostics and preserves crash, timeout and pytest output" {
  [[ "$fixture" != "$root" ]]
  local stub="$BATS_TEST_TMPDIR/stub-bin" work="$BATS_TEST_TMPDIR/worker"
  mkdir -p "$stub" "$work"
  cat > "$stub/bats" <<'STUB'
#!/usr/bin/env bash
case "$MODE" in
  many)
    for ((i=1; i<=10; i++)); do
      printf 'not ok %s failure\n' "$i"
      for ((j=1; j<=20; j++)); do printf '# detail %s\n' "$j"; done
      printf 'ok boundary\n'
    done ;;
  crash)
    for ((i=1; i<=45; i++)); do printf 'crash %s\n' "$i"; done
    printf 'The following warnings were encountered during tests:\nBW02: warning\n  (from function foo)\n  from function bar\n  in test file baz\n' ;;
  timeout) printf 'not ok 1 waiting\n# detail\n'; sleep 5 ;;
esac
exit 1
STUB
  cat > "$stub/pytest" <<'STUB'
#!/usr/bin/env bash
for ((i=1; i<=25; i++)); do printf 'pytest %s\n' "$i"; done
exit 1
STUB
  chmod +x "$stub/bats" "$stub/pytest"
  run env MODE=many PATH="$stub:$PATH" bash "$fixture/scripts/ci/fast_gate.sh" --worker "$work" 1 bats fixture.bats
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$work/result.1" | tr -d ' ')" -eq 121 ]
  [ "$(grep -c '^# detail' "$work/result.1")" -eq 112 ]
  run env MODE=crash PATH="$stub:$PATH" bash "$fixture/scripts/ci/fast_gate.sh" --worker "$work" 2 bats fixture.bats
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$work/result.2" | tr -d ' ')" -eq 41 ]
  grep -qx 'crash 6' "$work/result.2"
  [ "$(grep -c 'BW02\|warnings were encountered\|from function\|in test file' "$work/result.2" || true)" -eq 0 ]
  # Simulate the timeout wrapper result: sandboxed ps cannot enumerate processes.
  cat > "$stub/perl" <<'STUB'
#!/usr/bin/env bash
printf 'not ok 1 waiting\n# detail\ntimed out after 1s\n'
exit 124
STUB
  chmod +x "$stub/perl"
  run env MODE=timeout FAST_GATE_SUITE_TIMEOUT=1 PATH="$stub:$PATH" bash "$fixture/scripts/ci/fast_gate.sh" --worker "$work" 3 bats fixture.bats
  [ "$status" -eq 0 ]
  grep -qx 'timed out after 1s' "$work/result.3"
  grep -qx 'not ok 1 waiting' "$work/result.3"
  rm "$stub/perl"
  run env PYTEST="$stub/pytest" PATH="$stub:$PATH" bash "$fixture/scripts/ci/fast_gate.sh" --worker "$work" 4 pytest fixture.py
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$work/result.4" | tr -d ' ')" -eq 21 ]
  grep -qx 'pytest 6' "$work/result.4"
}
