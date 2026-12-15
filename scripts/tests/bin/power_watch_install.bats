#!/usr/bin/env bats

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home" PATH="$BATS_TEST_TMPDIR/bin:$PATH" CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$HOME" "$BATS_TEST_TMPDIR/bin"
  [[ "$HOME" == "$BATS_TEST_TMPDIR/"* ]] || false
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >> "$CALLS"\n' > "$BATS_TEST_TMPDIR/bin/launchctl"
  chmod +x "$BATS_TEST_TMPDIR/bin/launchctl"
}

@test "power-watch: install target renders the plist and refuses a bad profile" {
  local plist="$HOME/Library/LaunchAgents/com.k3d-manager.power-watch.plist" profile
  run make -s -C "$REPO" install-power-watch PROFILE=stationary K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  python3 - "$plist" "$REPO" "$HOME" stationary <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: p = plistlib.load(f)
assert p['Label'] == 'com.k3d-manager.power-watch'
assert p['StartInterval'] == 60 and p['RunAtLoad'] is True
assert p['EnvironmentVariables']['K3DM_POWER_PROFILE'] == sys.argv[4]
assert p['EnvironmentVariables']['PATH'] == '/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin'
assert p['ProgramArguments'] == [sys.argv[2] + '/bin/k3dm-power-watch']
assert p['StandardOutPath'] == sys.argv[3] + '/.local/share/k3d-manager/logs/power-watch.log'
assert p['StandardErrorPath'] == p['StandardOutPath']
PY
  if command -v plutil >/dev/null 2>&1; then plutil -lint "$plist"; fi
  [ ! -e "$CALLS" ]
  run make -s -C "$REPO" uninstall-power-watch K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  [ ! -e "$plist" ]
  [ ! -e "$CALLS" ]
  run make -s -C "$REPO" install-power-watch K3DM_AGENT_LOAD=0
  [ "$status" -ne 0 ]
  [[ "$output" == *'usage: make install-power-watch PROFILE=stationary|mobile|off'* ]] || false
  [ ! -e "$plist" ]
  [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
  for profile in bogus '' '%' 'stationary mobile' "stationary ; touch $BATS_TEST_TMPDIR/pwned"; do
    run make -s -C "$REPO" install-power-watch "PROFILE=$profile" K3DM_AGENT_LOAD=0
    [ "$status" -ne 0 ]
    [[ "$output" == *'usage: make install-power-watch PROFILE=stationary|mobile|off'* ]] || false
    [ ! -e "$plist" ]
    [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
  done
  run make -s -C "$REPO" install-power-watch PROFILE=mobile K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  python3 - "$plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: p = plistlib.load(f)
assert p['EnvironmentVariables']['K3DM_POWER_PROFILE'] == 'mobile'
PY
  run make -s -C "$REPO" install-power-watch PROFILE=off K3DM_AGENT_LOAD=0
  [ "$status" -eq 0 ]
  python3 - "$plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f: p = plistlib.load(f)
assert p['EnvironmentVariables']['K3DM_POWER_PROFILE'] == 'off'
PY
  [ ! -e "$CALLS" ]
}
