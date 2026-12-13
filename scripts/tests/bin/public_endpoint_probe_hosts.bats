#!/usr/bin/env bats
ROOT="${BATS_TEST_DIRNAME}/../../.."
@test "public-endpoint-probe lists each hostname once" {
  local dir="${BATS_TEST_TMPDIR}/stub" fixture="${BATS_TEST_TMPDIR}/config.yml"
  [[ "$dir" == "${BATS_TEST_TMPDIR}/stub" && "$fixture" == "${BATS_TEST_TMPDIR}/config.yml" ]]
  mkdir -p "$dir"
  cat > "$dir/curl" <<'STUB'
#!/bin/bash
# Stub output: HTTP 200; host m4, 2026-12-11 (read-only public probe).
printf '%s\n' "${!#}" >> "$PEP_CALLS"
printf 200
STUB
  chmod +x "$dir/curl"
  printf 'ingress:\n  - hostname: a.example\n  - hostname: b.example\n  - hostname: a.example\n' > "$fixture"
  export PEP_CALLS="${BATS_TEST_TMPDIR}/calls" PATH="$dir:$PATH"
  run bash "$ROOT/bin/public-endpoint-probe" --config "$fixture" --samples 1 --min-ok 1
  [ "$status" -eq 0 ]
  [ "$(sort "$PEP_CALLS")" = "$(printf 'https://a.example/\nhttps://b.example/')" ]
  : > "$PEP_CALLS"
  run bash "$ROOT/bin/public-endpoint-probe" --config "$ROOT/scripts/etc/cloudflared/config.yml" --samples 1 --min-ok 1
  [ "$status" -eq 0 ]
  local expected
  expected="$(sed -nE 's/^[[:space:]]*-[[:space:]]*hostname:[[:space:]]*(.*)$/https:\/\/\1\//p' "$ROOT/scripts/etc/cloudflared/config.yml" | awk '!seen[$0]++')"
  [ "$(sort "$PEP_CALLS")" = "$(sort <<<"$expected")" ]
}
