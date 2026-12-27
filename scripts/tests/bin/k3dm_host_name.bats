#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUBS"
  cat > "$STUBS/uname" <<'SH'
#!/bin/sh
echo Darwin
SH
  cat > "$STUBS/scutil" <<'SH'
#!/bin/sh
echo "${LOCAL_NAME-m5-air}"
SH
  cat > "$STUBS/hostname" <<'SH'
#!/bin/sh
echo "${HOST_NAME:-Mac.local}"
SH
  chmod +x "$STUBS"/*
}

@test "Mac LocalHostName wins over generic Mac hostname" {
  run env PATH="$STUBS:/usr/bin:/bin" LOCAL_NAME=m5-air HOST_NAME=Mac.local "$ROOT/bin/k3dm-host-name"
  [ "$status" -eq 0 ]
  [ "$output" = m5-air ]
}

@test "empty LocalHostName falls back to a validated short hostname" {
  run env PATH="$STUBS:/usr/bin:/bin" LOCAL_NAME= HOST_NAME=worker.example.test "$ROOT/bin/k3dm-host-name"
  [ "$status" -eq 0 ]
  [ "$output" = worker ]
  run env PATH="$STUBS:/usr/bin:/bin" LOCAL_NAME='bad host' HOST_NAME=Mac.local "$ROOT/bin/k3dm-host-name"
  [ "$status" -ne 0 ]
}

@test "Linux uses hostname and never asks scutil" {
  printf '#!/bin/sh\necho Linux\n' > "$STUBS/uname"
  printf '#!/bin/sh\necho asked >> "%s"\necho wrong\n' "$BATS_TEST_TMPDIR/scutil-calls" > "$STUBS/scutil"
  run env PATH="$STUBS:/usr/bin:/bin" HOST_NAME=node1.example.test "$ROOT/bin/k3dm-host-name"
  [ "$status" -eq 0 ]
  [ "$output" = node1 ]
  [ ! -e "$BATS_TEST_TMPDIR/scutil-calls" ]
}

@test "a failing scutil falls back to hostname" {
  printf '#!/bin/sh\nexit 1\n' > "$STUBS/scutil"
  run env PATH="$STUBS:/usr/bin:/bin" HOST_NAME=worker.example.test "$ROOT/bin/k3dm-host-name"
  [ "$status" -eq 0 ]
  [ "$output" = worker ]
}
