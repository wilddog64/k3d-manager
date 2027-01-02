#!/usr/bin/env bats

@test "roadmap does not say Remote Login stays off" {
  local repo
  repo="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  run grep -q 'Remote Login stays off' "$repo/docs/roadmap.md"
  [ "$status" -eq 1 ]
}

@test "web console sshd suite does not name the roadmap" {
  local suite="$BATS_TEST_DIRNAME/web_console_sshd.bats"
  run grep -q 'docs/roadmap.md' "$suite"
  [ "$status" -eq 1 ]
}
