#!/usr/bin/env bats
# launchctl is a stub: "loaded" and "disabled" are files in a scratch HOME.
# print-disabled line format captured on m5-air, 2026-12-13: "com.k3d-manager.vault-failover" => disabled

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home" ST="$BATS_TEST_TMPDIR/st" K3DM_WATCHDOG_WAIT=0
  mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs" "$ST" "$BATS_TEST_TMPDIR/bin"
  L=com.k3d-manager.vault-failover
  cat > "$BATS_TEST_TMPDIR/bin/launchctl" <<'S'
#!/usr/bin/env bash
L=com.k3d-manager.vault-failover
echo "$*" >> "$ST/calls"
case "$1" in
  print) [[ "$2" == */$L && -f "$ST/loaded" ]] ;;
  print-disabled) if [[ -f "$ST/disabled" ]]; then printf '\t"%s" => disabled\n' "$L"; else printf '\t"%s" => enabled\n' "$L"; fi ;;
  enable) rm -f "$ST/disabled" ;;
  disable) touch "$ST/disabled" ;;
  bootstrap) [[ ! -f "$ST/broken" && ! -f "$ST/disabled" ]] && touch "$ST/loaded" ;;
  bootout) [[ -f "$ST/broken" ]] || rm -f "$ST/loaded" ;;
esac
S
  chmod +x "$BATS_TEST_TMPDIR/bin/launchctl"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -p "$XDG_CONFIG_HOME/k3d-manager"; echo hub > "$XDG_CONFIG_HOME/k3d-manager/machine-role"
  [[ "$HOME" == "$BATS_TEST_TMPDIR"/* ]]
}

install_plist() { touch "$HOME/Library/LaunchAgents/com.k3d-manager.vault-failover.plist"; }

@test "on starts a paused watchdog and says so" {
  install_plist; touch "$ST/disabled"
  run make -s -C "$REPO" vault-watchdog-on
  [ "$status" -eq 0 ]
  [ -f "$ST/loaded" ]
  [ ! -f "$ST/disabled" ]
  echo "$output" | grep -F "vault-watchdog: ON, checks"
}

@test "on twice changes nothing the second time" {
  install_plist; touch "$ST/loaded"
  run make -s -C "$REPO" vault-watchdog-on
  [ "$status" -eq 0 ]
  run grep -c '^bootstrap' "$ST/calls"
  [ "$output" = 0 ]
}

@test "off stops it, keeps it off after a login, and warns" {
  install_plist; touch "$ST/loaded"
  run make -s -C "$REPO" vault-watchdog-off
  [ "$status" -eq 0 ]
  [ ! -f "$ST/loaded" ]
  [ -f "$ST/disabled" ]
  echo "$output" | grep -F "OFF, nothing switches over"
}

@test "a start or stop that did not work fails" {
  install_plist; touch "$ST/broken"
  run make -s -C "$REPO" vault-watchdog-on
  [ "$status" -ne 0 ]
  echo "$output" | grep -F "FAILED, the watchdog did not start"
  touch "$ST/loaded"
  run make -s -C "$REPO" vault-watchdog-off
  [ "$status" -ne 0 ]
  echo "$output" | grep -F "still running"
}

@test "status changes nothing and shows the last result" {
  install_plist; touch "$ST/loaded"
  printf 'INFO: [vault] hub Vault healthy (profile=laptop); no failover needed\nrunning under bash\n' > "$HOME/Library/Logs/k3dm-vault-failover.log"
  run make -s -C "$REPO" vault-watchdog-status
  [ "$status" -eq 0 ]
  echo "$output" | grep -F "hub Vault healthy"
  run grep -cE '^(enable|disable|bootstrap|bootout)' "$ST/calls"
  [ "$output" = 0 ]
}

@test "status tells running-but-disabled apart from on" {
  install_plist; touch "$ST/loaded" "$ST/disabled"
  run make -s -C "$REPO" vault-watchdog-status
  echo "$output" | grep -F "OFF after the next login"
}

@test "a Mac that was the hub before and still has the file is refused before any change" {
  install_plist; echo console > "$XDG_CONFIG_HOME/k3d-manager/machine-role"
  for t in on off status; do
    run make -s -C "$REPO" "vault-watchdog-$t"
    [ "$status" -ne 0 ]
  done
  [ ! -f "$ST/calls" ]
}

@test "a hub without the watchdog installed is refused before any change" {
  for t in on off status; do
    run make -s -C "$REPO" "vault-watchdog-$t"
    [ "$status" -ne 0 ]
    echo "$output" | grep -F "run this on the hub"
  done
  [ ! -f "$ST/calls" ]
}
