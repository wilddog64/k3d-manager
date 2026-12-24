#!/usr/bin/env bats

setup() {
  local root
  root="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$root/.githooks" "$root/scripts/lib"
  cp "$BATS_TEST_DIRNAME/../../../.githooks/pre-commit" "$root/.githooks/pre-commit"
  cp "$BATS_TEST_DIRNAME/../../../scripts/check-hidden-text.py" "$root/scripts/check-hidden-text.py"
  cp "$BATS_TEST_DIRNAME/../../../scripts/lib/hidden_text.py" "$root/scripts/lib/hidden_text.py"
  mkdir -p "$root/scripts/etc/agent"
  cp "$BATS_TEST_DIRNAME/../../../scripts/check-secret-argv.py" "$root/scripts/check-secret-argv.py"
  cp "$BATS_TEST_DIRNAME/../../../scripts/lib/secret_argv.py" "$root/scripts/lib/secret_argv.py"
  : > "$root/scripts/etc/agent/secret-argv-allowlist"
  printf '_agent_audit() { return 0; }\n_agent_lint() { return 0; }\n' >"$root/scripts/lib/agent_rigor.sh"
  printf '#!/bin/sh\n' >"$root/scripts/lib/system.sh"
  git -C "$root" init -q
  git -C "$root" config core.hooksPath "$root/.githooks"
  [ "$(git -C "$root" config --get core.hooksPath)" = "$root/.githooks" ]
  [ -f "$root/scripts/lib/agent_rigor.sh" ]
  grep -q '_agent_lint' "$root/scripts/lib/agent_rigor.sh"
  git -C "$root" config user.email test@example.invalid
  git -C "$root" config user.name Test
  printf 'clean seed\n' >"$root/seed.txt"
  git -C "$root" add .
  run git -C "$root" commit -qm seed
  [ "$status" -eq 0 ]
  export PRECOMMIT_HIDDEN_ROOT="$root"
}

write_hidden() {
  python3 - "$PRECOMMIT_HIDDEN_ROOT/hidden.txt" <<'PY'
from pathlib import Path
import sys
Path(sys.argv[1]).write_text("hidden" + chr(0x200B) + "\n", encoding="utf-8")
PY
  git -C "$PRECOMMIT_HIDDEN_ROOT" add hidden.txt
}

@test "14a pre-commit refuses a hidden character" {
  write_hidden
  run git -C "$PRECOMMIT_HIDDEN_ROOT" commit -qm hidden
  [ "$status" -ne 0 ]
}

@test "14b K3DM_SKIP_HIDDEN_TEXT=1 still refuses a hidden character" {
  write_hidden
  run env K3DM_SKIP_HIDDEN_TEXT=1 git -C "$PRECOMMIT_HIDDEN_ROOT" commit -qm hidden
  [ "$status" -ne 0 ]
}

@test "14c pre-commit accepts the clean control" {
  printf 'visible text\n' >"$PRECOMMIT_HIDDEN_ROOT/clean.txt"
  git -C "$PRECOMMIT_HIDDEN_ROOT" add clean.txt
  run git -C "$PRECOMMIT_HIDDEN_ROOT" commit -qm clean
  [ "$status" -eq 0 ]
}
