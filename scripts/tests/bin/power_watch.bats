#!/usr/bin/env bats

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../../../bin/k3dm-power-watch"
  export HOME="$BATS_TEST_TMPDIR/home" K3DM_POWER_HOST=testhost
  export K3DM_POWER_STATE="$BATS_TEST_TMPDIR/state/state" K3DM_IOREG_BIN="$BATS_TEST_TMPDIR/ioreg"
  export K3DM_SLACK_NOTIFY_BIN="$BATS_TEST_TMPDIR/slack" K3DM_IMESSAGE_NOTIFY_BIN="$BATS_TEST_TMPDIR/imessage"
  export K3DM_PMSET_BIN="$BATS_TEST_TMPDIR/pmset" PATH="$BATS_TEST_TMPDIR:$PATH"
  export TEST_DIR="$BATS_TEST_TMPDIR" K3DM_POWER_PROFILE=stationary
  mkdir -p "$HOME"
  [[ "$HOME" == "$BATS_TEST_TMPDIR/"* ]] || false
  [[ "$K3DM_POWER_STATE" == "$BATS_TEST_TMPDIR/"* ]] || false
  [[ "$K3DM_PMSET_BIN" == "$BATS_TEST_TMPDIR/"* ]] || false
  cat > "$K3DM_IOREG_BIN" <<'STUB'
#!/usr/bin/env bash
[[ ! -f "$TEST_DIR/ioreg-fail" ]] || { echo 'ioreg: noise' >&2; exit 1; }
cat "$TEST_DIR/fixture"
STUB
  cat > "$K3DM_SLACK_NOTIFY_BIN" <<'STUB'
#!/usr/bin/env bash
cat >> "$TEST_DIR/slack.log"
echo --- >> "$TEST_DIR/slack.log"
echo https://hooks.slack.invalid/CANARY
echo https://hooks.slack.invalid/CANARY >&2
[[ ! -f "$TEST_DIR/slack-fail" ]]
STUB
  cat > "$K3DM_IMESSAGE_NOTIFY_BIN" <<'STUB'
#!/usr/bin/env bash
cat >> "$TEST_DIR/imessage.log"
echo IMSG-CANARY
echo IMSG-CANARY >&2
[[ ! -f "$TEST_DIR/imessage-fail" ]]
STUB
  cat > "$K3DM_PMSET_BIN" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_DIR/pmset.log"
[[ ! -f "$TEST_DIR/pmset-fail" ]] || { echo 'sudo: a password is required' >&2; exit 1; }
STUB
  cat > "$BATS_TEST_TMPDIR/sudo" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TEST_DIR/sudo.log"
[[ "$*" != '-n true' ]] || exit 0
[[ "${1:-}" != -n ]] || shift
exec "$@"
STUB
  cat > "$BATS_TEST_TMPDIR/security" <<'STUB'
#!/usr/bin/env bash
echo called >> "$TEST_DIR/security.log"
exit 1
STUB
  chmod +x "$K3DM_IOREG_BIN" "$K3DM_SLACK_NOTIFY_BIN" "$K3DM_IMESSAGE_NOTIFY_BIN" "$K3DM_PMSET_BIN" "$BATS_TEST_TMPDIR/sudo" "$BATS_TEST_TMPDIR/security"
  [[ "$(command -v sudo)" == "$BATS_TEST_TMPDIR/"* ]] || false
  touch "$TEST_DIR/slack.log" "$TEST_DIR/imessage.log" "$TEST_DIR/pmset.log" "$TEST_DIR/sudo.log"
}

# Real ioreg output captured on m4, macOS 26.5.2, 2026-12-10; values edited for sequences.
fixture() {
  local connected="$1" capacity="$2" charging="${3:-No}"
  printf '      "CurrentCapacity" = %s\n      "ExternalConnected" = %s\n' "$capacity" "$connected" > "$TEST_DIR/fixture"
  if [ "$connected" = Yes ]; then printf '      "FullyCharged" = No\n' >> "$TEST_DIR/fixture"; fi
  printf '      "IsCharging" = %s\n' "$charging" >> "$TEST_DIR/fixture"
}
new_fixture() {
  local connected="$1" capacity="$2"
  # Real ioreg output captured on m4, macOS 27.3.1, 2026-12-26; values edited for sequences.
  cat > "$TEST_DIR/fixture" <<EOF
+-o AppleSmartBattery  <class AppleSmartBattery, id 0x100000845, registered, matched, active>
  | {
  |   "ExternalConnected" = $connected
  |   "CurrentCapacity" = $capacity
  |   "BatteryData" = {"CurrentCapacity"=$capacity,"AppleRawMaxCapacity"=4528,"AppleRawCurrentCapacity"=3510,"DesignCapacity"=4629}
  | }
EOF
}
tick() { fixture "$1" "$2" "${3:-No}"; run "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT"; [ "$status" -eq 0 ]; }
slack_count() { [ "$(grep -c '^---$' "$TEST_DIR/slack.log" || true)" -eq "$1" ]; }
text_count() { [ "$(wc -l < "$TEST_DIR/imessage.log" | tr -d ' ')" -eq "$1" ]; }
state_has() { grep -q "$1" "$K3DM_POWER_STATE"; }
reset_logs() { : > "$TEST_DIR/slack.log"; : > "$TEST_DIR/imessage.log"; : > "$TEST_DIR/pmset.log"; : > "$TEST_DIR/sudo.log"; }

@test 'power-watch: stationary notifies once when unplugged' {
 tick Yes 78; tick No 78; slack_count 1; [[ "$output" != *CANARY* ]] || false
 grep -q 'testhost was unplugged (78%)' "$TEST_DIR/slack.log"; tick No 78; slack_count 1
}
@test 'power-watch: stationary thresholds fire once each at exact boundaries' {
 tick Yes 60; slack_count 0; tick No 60; slack_count 1; tick No 51; slack_count 1; tick No 50; slack_count 2
 tick No 45; slack_count 2; tick No 21; slack_count 2; tick No 20; slack_count 3; tick No 16; slack_count 3
 tick No 15; slack_count 4; text_count 1; tick No 11; slack_count 4; tick No 10; slack_count 5; tick No 9; slack_count 5
 grep -q 'about to shut down' "$TEST_DIR/slack.log"
}
@test 'power-watch: a jump sends one notice for the lowest threshold' {
 tick Yes 80; tick No 8; slack_count 2; text_count 1; state_has 'notified=10 texted=yes'
}
@test 'power-watch: plugged back in notifies and resets thresholds' {
 tick Yes 40; tick No 40; slack_count 2; tick Yes 40; grep -q 'plugged back in (40%)' "$TEST_DIR/slack.log"
 tick No 49; slack_count 5
}
@test 'power-watch: mobile only notices at 10 percent, every discharge' {
 export K3DM_POWER_PROFILE=mobile
 tick Yes 80; tick No 80; tick No 50; tick No 20; tick No 15; tick No 11; slack_count 0; text_count 0
 tick No 10; slack_count 1; tick Yes 10; tick No 10; slack_count 2; text_count 0
}
@test 'power-watch: off, unset and unknown profiles never notify' {
 for profile in off unset bogus; do
   rm -f "$K3DM_POWER_STATE"; reset_logs
   if [ "$profile" = unset ]; then unset K3DM_POWER_PROFILE; else export K3DM_POWER_PROFILE="$profile"; fi
   tick Yes 80; tick No 80; tick No 10; slack_count 0; text_count 0
   if [ "$profile" = unset ]; then [ "$output" = 'k3dm-power-watch: K3DM_POWER_PROFILE not set; treating as off' ]; fi
   if [ "$profile" = bogus ]; then [ "$output" = "k3dm-power-watch: unknown K3DM_POWER_PROFILE 'bogus'; treating as off" ]; fi
 done
 export K3DM_POWER_PROFILE=stationary; rm -f "$K3DM_POWER_STATE"; reset_logs
 tick Yes 80; tick No 80; tick No 10; slack_count 2; text_count 1
}
@test 'power-watch: failed send is retried without repeats or leaks' {
 tick Yes 80; tick No 60; touch "$TEST_DIR/slack-fail"; tick No 49
 [ "$output" = 'k3dm-power-watch: Slack notice failed; will retry' ]; state_has 'plugged=no notified=none'
 rm "$TEST_DIR/slack-fail"; tick No 49; slack_count 3; [ ! -e "$TEST_DIR/security.log" ]
}
@test 'power-watch: desktop, failed ioreg and unparsable output are quiet' {
 : > "$TEST_DIR/fixture"; run "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT"; [ "$status" -eq 0 ]; [ -z "$output" ]; [ ! -e "$K3DM_POWER_STATE" ]
 touch "$TEST_DIR/ioreg-fail"; tick Yes 80; [ "$output" = 'k3dm-power-watch: cannot read battery state' ]; rm "$TEST_DIR/ioreg-fail"
 printf '"CurrentCapacity" = 80\n' > "$TEST_DIR/fixture"; run "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT"; [ "$status" -eq 0 ]; [ "$output" = 'k3dm-power-watch: cannot parse battery state' ]
 tick Yes 101; [ "$output" = 'k3dm-power-watch: cannot parse battery state' ]; [ ! -e "$K3DM_POWER_STATE" ]; slack_count 0
}
@test 'power-watch: state file is private and corrupt state is safe' {
 umask 022; tick Yes 80
 [ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$(dirname "$K3DM_POWER_STATE")")" = 0o700 ]
 [ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$K3DM_POWER_STATE")" = 0o600 ]
 mkdir "$TEST_DIR/existing"; chmod 755 "$TEST_DIR/existing"; export K3DM_POWER_STATE="$TEST_DIR/existing/state"; tick Yes 80
 [ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$TEST_DIR/existing")" = 0o755 ]
 [ "$(python3 -c 'import os,stat,sys; print(oct(stat.S_IMODE(os.stat(sys.argv[1]).st_mode)))' "$K3DM_POWER_STATE")" = 0o600 ]
 echo corrupt > "$K3DM_POWER_STATE"; tick No 80; slack_count 1; state_has 'plugged=no notified=none texted=no lpm=no percent=80'
}
@test 'power-watch: real captures parse' {
 for pair in 'Yes 77 Yes' 'Yes 37 Yes' 'Yes 80 No' 'No 100 No'; do
   set -- $pair; fixture "$1" "$2" "$3"; run "${K3DM_POWER_WATCH_BASH:-bash}" -c 'source "$1" && _pw_parse' _ "$SCRIPT" < "$TEST_DIR/fixture"
   [ "$status" -eq 0 ]; if [ "$1" = Yes ]; then [ "$output" = "yes $2" ]; else [ "$output" = "no $2" ]; fi
 done
}
@test 'power-watch: macOS 27.3 capture parses' {
  new_fixture Yes 80
  run "${K3DM_POWER_WATCH_BASH:-bash}" -c 'source "$1" && _pw_parse' _ "$SCRIPT" < "$TEST_DIR/fixture"
  [ "$status" -eq 0 ]; [ "$output" = 'yes 80' ]
}
@test 'power-watch: macOS 27.3 Yes to No sends one notice and 15 percent sends one text' {
  new_fixture Yes 80
  run "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT"
  [ "$status" -eq 0 ]; [ -z "$output" ]; state_has 'plugged=yes'
  new_fixture No 15
  run "${K3DM_POWER_WATCH_BASH:-bash}" "$SCRIPT"
  [ "$status" -eq 0 ]; slack_count 2; text_count 1
}
@test 'power-watch: only own property lines count and malformed own values still count' {
  cat > "$TEST_DIR/fixture" <<'EOF'
  |   "ExternalConnected" = Yes
  |   "CurrentCapacity" = 80
  |   "BatteryData" = {"CurrentCapacity"=7}
  |   "Description" = "CurrentCapacity ExternalConnected"
EOF
  run "${K3DM_POWER_WATCH_BASH:-bash}" -c 'source "$1" && _pw_parse' _ "$SCRIPT" < "$TEST_DIR/fixture"
  [ "$status" -eq 0 ]; [ "$output" = 'yes 80' ]
  cat >> "$TEST_DIR/fixture" <<'EOF'
  |   "CurrentCapacity" = invalid
EOF
  run "${K3DM_POWER_WATCH_BASH:-bash}" -c 'source "$1" && _pw_parse' _ "$SCRIPT" < "$TEST_DIR/fixture"
  [ "$status" -ne 0 ]
}
@test 'power-watch: duplicate, missing and out-of-range own properties reject in both forms' {
  for form in old new; do
    if [ "$form" = old ]; then
      printf ' "ExternalConnected" = Yes\n "CurrentCapacity" = 80\n' > "$TEST_DIR/fixture"
    else
      printf ' | "ExternalConnected" = Yes\n | "CurrentCapacity" = 80\n' > "$TEST_DIR/fixture"
    fi
    for invalid in duplicate-plug duplicate-capacity missing-plug missing-capacity high invalid-plug; do
      cp "$TEST_DIR/fixture" "$TEST_DIR/base"
      case "$invalid" in
        duplicate-plug) printf ' | "ExternalConnected" = No\n' >> "$TEST_DIR/fixture" ;;
        duplicate-capacity) printf ' | "CurrentCapacity" = 80\n' >> "$TEST_DIR/fixture" ;;
        missing-plug) sed '/ExternalConnected/d' "$TEST_DIR/base" > "$TEST_DIR/fixture" ;;
        missing-capacity) sed '/CurrentCapacity/d' "$TEST_DIR/base" > "$TEST_DIR/fixture" ;;
        high) sed 's/CurrentCapacity" = 80/CurrentCapacity" = 101/' "$TEST_DIR/base" > "$TEST_DIR/fixture" ;;
        invalid-plug) sed 's/ExternalConnected" = Yes/ExternalConnected" = Maybe/' "$TEST_DIR/base" > "$TEST_DIR/fixture" ;;
      esac
      run "${K3DM_POWER_WATCH_BASH:-bash}" -c 'source "$1" && _pw_parse' _ "$SCRIPT" < "$TEST_DIR/fixture"
      [ "$status" -ne 0 ]
      cp "$TEST_DIR/base" "$TEST_DIR/fixture"
    done
  done
}
@test 'power-watch: charge-limit drain while plugged in is not an unplug' {
 for n in 80 79 60 50 49; do tick Yes "$n" No; done; slack_count 0; state_has 'plugged=yes'
 tick No 49 No; slack_count 2
}
@test 'power-watch: stationary texts once at 15 percent and retries a failed text' {
 tick Yes 80; tick No 30; tick No 16; touch "$TEST_DIR/imessage-fail"; tick No 15
 [ "$output" = 'k3dm-power-watch: iMessage failed; will retry' ]; state_has 'texted=no'; slack_count 4
 rm "$TEST_DIR/imessage-fail"; tick No 14; text_count 2; slack_count 4; tick No 8; text_count 2
 grep -q 'testhost battery 15% and unplugged' "$TEST_DIR/imessage.log"; tick Yes 14; tick No 14; text_count 3
}
@test 'power-watch: stationary Low Power Mode on at 15 and off at 60 on AC' {
 tick Yes 80; tick No 20; tick No 15; tick No 12; tick Yes 30; tick Yes 59; tick Yes 60; tick Yes 70
 [ "$(cat "$TEST_DIR/pmset.log")" = "$(printf '%s\n' '-a lowpowermode 1' '-c lowpowermode 0')" ]
 grep -Fq -- "-n $K3DM_PMSET_BIN -a lowpowermode 1" "$TEST_DIR/sudo.log"; grep -Fq -- "-n $K3DM_PMSET_BIN -c lowpowermode 0" "$TEST_DIR/sudo.log"
 grep -q 'charged to 60%' "$TEST_DIR/slack.log"
 rm -f "$K3DM_POWER_STATE"; reset_logs; tick Yes 80; tick No 20; touch "$TEST_DIR/pmset-fail"; tick No 15
 [ "$output" = 'k3dm-power-watch: Low Power Mode change failed; will retry' ]; state_has 'lpm=no'; rm "$TEST_DIR/pmset-fail"; tick No 15; state_has 'lpm=yes'
 reset_logs; tick Yes 70; [ "$(grep -E 'plugged back in|charged to' "$TEST_DIR/slack.log")" = "$(printf '%s\n' ':white_check_mark: testhost plugged back in (70%)' ':battery: testhost charged to 70% - Low Power Mode off')" ]; state_has 'plugged=yes notified=none texted=no lpm=no'
 rm -f "$K3DM_POWER_STATE"; reset_logs; export K3DM_POWER_PROFILE=mobile
 tick Yes 80; tick No 15; tick Yes 70; [ ! -s "$TEST_DIR/pmset.log" ]; [ ! -s "$TEST_DIR/sudo.log" ]
}
@test 'power-watch: a failed Slack threshold notice does not block the text or Low Power Mode' {
 tick Yes 80; tick No 30; touch "$TEST_DIR/slack-fail"; tick No 15
 [ "$output" = 'k3dm-power-watch: Slack notice failed; will retry' ]; text_count 1; grep -q -- '-a lowpowermode 1' "$TEST_DIR/pmset.log"; state_has 'notified=50 texted=yes lpm=yes'
 rm "$TEST_DIR/slack-fail"; tick No 15; text_count 1; [ "$(wc -l < "$TEST_DIR/pmset.log" | tr -d ' ')" -eq 1 ]; slack_count 4
 rm -f "$K3DM_POWER_STATE"; reset_logs; tick Yes 80; tick No 30; touch "$TEST_DIR/imessage-fail"; tick No 15
 [ "$output" = 'k3dm-power-watch: iMessage failed; will retry' ]; slack_count 3; grep -q -- '-a lowpowermode 1' "$TEST_DIR/pmset.log"
}
