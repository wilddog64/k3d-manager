#!/usr/bin/env bats

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home" XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
  mkdir -p "$HOME" "$XDG_CONFIG_HOME/k3d-manager"
  printf 'hub\n' > "$XDG_CONFIG_HOME/k3d-manager/machine-role"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\n' "$BATS_TEST_TMPDIR/calls" > "$BATS_TEST_TMPDIR/bin/kubectl"
  chmod +x "$BATS_TEST_TMPDIR/bin/kubectl"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "hub heartbeat install renders a minute LaunchAgent and uninstall removes it" {
  local plist="$HOME/Library/LaunchAgents/com.k3d-manager.hub-heartbeat.plist"
  run make -s -C "$REPO" install-hub-heartbeat K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  python3 - "$plist" "$REPO" "$HOME" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as stream: item = plistlib.load(stream)
assert item['Label'] == 'com.k3d-manager.hub-heartbeat'
assert item['StartInterval'] == 60 and item['RunAtLoad'] is True
assert item['ProgramArguments'] == [sys.argv[2] + '/bin/k3dm-hub-heartbeat']
assert item['StandardOutPath'] == sys.argv[3] + '/.local/share/k3d-manager/logs/hub-heartbeat.log'
assert item['StandardErrorPath'] == item['StandardOutPath']
PY
  run make -s -C "$REPO" uninstall-hub-heartbeat K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  [ ! -e "$plist" ]
}

@test "hub heartbeat installer refuses every non-hub role even with local override" {
  printf 'worker\n' > "$XDG_CONFIG_HOME/k3d-manager/machine-role"
  run make -s -C "$REPO" install-hub-heartbeat K3DM_AGENT_LOAD=0 K3DM_ALLOW_LOCAL_HUB=1
  [ "$status" -ne 0 ]
  [[ "$output" == *'machine role must be hub'* ]]
  [ ! -e "$HOME/Library/LaunchAgents/com.k3d-manager.hub-heartbeat.plist" ]
}

@test "hub-watch uses only ubuntu-hostinger and refuses a missing context" {
  run "$REPO/bin/k3dm-hub-watch" apply
  [ "$status" -eq 1 ]
  [[ "$output" == *'required context ubuntu-hostinger is unavailable'* ]]
  printf '#!/bin/sh\nif [ "$*" = "config get-contexts -o name" ]; then printf "ubuntu-hostinger\\n"; else printf "%%s\\n" "$*" >> "%s"; fi\n' \
    "$BATS_TEST_TMPDIR/calls" > "$BATS_TEST_TMPDIR/bin/kubectl"
  chmod +x "$BATS_TEST_TMPDIR/bin/kubectl"
  run "$REPO/bin/k3dm-hub-watch" apply
  [ "$status" -eq 0 ]
  grep -F -- '--context ubuntu-hostinger -n monitoring apply -f' "$BATS_TEST_TMPDIR/calls"
  run "$REPO/bin/k3dm-hub-watch" status
  [ "$status" -eq 0 ]
  run "$REPO/bin/k3dm-hub-watch" remove
  [ "$status" -eq 0 ]
  run "$REPO/bin/k3dm-hub-watch" apply extra
  [ "$status" -eq 2 ]
}
