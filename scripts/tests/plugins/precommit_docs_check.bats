#!/usr/bin/env bats

setup() {
  ROOT="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$ROOT/.githooks" "$ROOT/scripts/lib/webhook" "$ROOT/scripts/lib" "$ROOT/scripts/etc/agent" "$ROOT/docs" "$ROOT/bin"
  cp "$BATS_TEST_DIRNAME/../../docs-regen.py" "$ROOT/scripts/docs-regen.py"
  cp "$BATS_TEST_DIRNAME/../../../.githooks/pre-commit" "$ROOT/.githooks/pre-commit"
  mkdir -p "$ROOT/scripts/lib"
  cp "$BATS_TEST_DIRNAME/../../../scripts/check-hidden-text.py" "$ROOT/scripts/check-hidden-text.py"
  cp "$BATS_TEST_DIRNAME/../../../scripts/lib/hidden_text.py" "$ROOT/scripts/lib/hidden_text.py"
  mkdir -p "$ROOT/scripts/etc/agent"
  cp "$BATS_TEST_DIRNAME/../../../scripts/check-secret-argv.py" "$ROOT/scripts/check-secret-argv.py"
  cp "$BATS_TEST_DIRNAME/../../../scripts/lib/secret_argv.py" "$ROOT/scripts/lib/secret_argv.py"
  : > "$ROOT/scripts/etc/agent/secret-argv-allowlist"
  printf '_agent_audit() { return 0; }\n_agent_lint() { return 0; }\n' > "$ROOT/scripts/lib/agent_rigor.sh"
  : > "$ROOT/scripts/lib/system.sh"
  : > "$ROOT/scripts/etc/agent/hardcoded-ip-allowlist"
  printf 'MAKE_TARGETS = {}\n' > "$ROOT/scripts/lib/webhook/make_targets.py"
  printf 'x = 1\n' > "$ROOT/scripts/lib/webhook/a.py"
  printf '_POST_ROUTES = {}\n_GET_ROUTES = {}\n' > "$ROOT/bin/k3dm-webhook"
  cat > "$ROOT/docs/generated.md" <<'EOF'
<!-- generated:webhook-monolith-size -->
stale
<!-- /generated:webhook-monolith-size -->
EOF
  git -C "$ROOT" init -q
  git -C "$ROOT" config core.hooksPath /dev/null
  git -C "$ROOT" config user.email test@example.invalid
  git -C "$ROOT" config user.name test
  git -C "$ROOT" add .
  python3 "$ROOT/scripts/docs-regen.py" --root "$ROOT"
  git -C "$ROOT" add docs/generated.md
  git -C "$ROOT" commit -qm initial
  [ "$ROOT" != "$PWD" ]
}

@test "pre-commit docs-check blocks a staged doc whose covers glob matches nothing" {
  printf '# Covered doc\n\n<!-- covers: missing/** -->\n' > "$ROOT/docs/covered.md"
  git -C "$ROOT" add docs/covered.md
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"matches no tracked file"* ]]

  git -C "$ROOT" reset -q --hard HEAD
  printf '# Covered doc\n\n<!-- covers: scripts/lib/webhook/a.py -->\n' > "$ROOT/docs/covered.md"
  git -C "$ROOT" add docs/covered.md
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 0 ]
}

@test "pre-commit docs-check blocks a stale block when a source or generated doc is staged" {
  printf '\n# changed\n' >> "$ROOT/bin/k3dm-webhook"
  git -C "$ROOT" add bin/k3dm-webhook
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"make docs-regen"* ]]

  git -C "$ROOT" reset -q --hard HEAD
  printf '<!-- generated:webhook-monolith-size -->\nstale edit\n<!-- /generated:webhook-monolith-size -->\n' > "$ROOT/docs/generated.md"
  git -C "$ROOT" add docs/generated.md
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"make docs-regen"* ]]

  git -C "$ROOT" reset -q --hard HEAD
  printf '\n# size change\n' >> "$ROOT/bin/k3dm-webhook"
  git -C "$ROOT" add bin/k3dm-webhook
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"make docs-regen"* ]]
}

@test "pre-commit docs-check skips unrelated commits and honours the bypass" {
  printf 'unrelated\n' > "$ROOT/notes.txt"
  git -C "$ROOT" add notes.txt
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 0 ]

  git -C "$ROOT" reset -q --hard HEAD
  printf '\n# source change\n' >> "$ROOT/bin/k3dm-webhook"
  git -C "$ROOT" add bin/k3dm-webhook
  run env K3DM_SKIP_DOCS_CHECK=1 bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 0 ]
  run bash -c 'cd "$1" && bash .githooks/pre-commit' _ "$ROOT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"make docs-regen"* ]]
}
