#!/usr/bin/env bats

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  PROBE="${PEP_PROBE:-$ROOT/bin/public-endpoint-probe}"
  BASH_UNDER_TEST="${BASH_UNDER_TEST:-bash}"
  SHIM="$BATS_TEST_TMPDIR/shim"; LOG="$BATS_TEST_TMPDIR/log"; CFG="$BATS_TEST_TMPDIR/config.yml"
  mkdir -p "$SHIM" "$LOG"
  export LOG PATH="$SHIM:$PATH"
  printf '#!/bin/sh\necho "$@" >> "$LOG/sleeps"\n' > "$SHIM/sleep"
  cat > "$SHIM/curl" <<'STUB'
#!/bin/sh
# Real curl 8.7.1, host m4, 2026-12-12: an address that never answers prints 000 and exits 28.
for a in "$@"; do url="$a"; done
h="${url#https://}"; h="${h%/}"
echo "$*" >> "$LOG/args"
n=$(( $(cat "$LOG/n.$h" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$LOG/n.$h"
. "$LOG/behave"
STUB
  chmod +x "$SHIM/sleep" "$SHIM/curl"
  [ "$(command -v curl)" = "$SHIM/curl" ]
  [ "$(command -v sleep)" = "$SHIM/sleep" ]
}

_hosts() {
  echo "ingress:" > "$CFG"
  local h
  for h in "$@"; do printf '  - hostname: %s\n    service: x\n' "$h" >> "$CFG"; done
}

_probe() { run "$BASH_UNDER_TEST" "$PROBE" --config "$CFG" "$@"; }

@test "all hosts are requested at the same time in every round" {
  _hosts h1.test h2.test h3.test h4.test h5.test h6.test h7.test h8.test h9.test
  cat > "$LOG/behave" <<'B'
: > "$LOG/up.$n.$h"; i=0
while [ "$(ls "$LOG" | grep -c "^up\.$n\.")" -lt 9 ]; do
  i=$((i + 1))
  if [ -e "$LOG/late" ] || [ "$i" -gt 100 ]; then : > "$LOG/late"; printf 000; exit 28; fi
  /bin/sleep 0.05
done
printf 200
B
  _probe --json
  [ ! -e "$LOG/late" ]
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$LOG/args" | tr -d ' ')" = 45 ]
}

@test "default time budget is five rounds of three seconds plus four pauses of two" {
  _hosts h1.test h2.test
  echo 'printf 200' > "$LOG/behave"
  _probe --json
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG/n.h1.test")" = 5 ]
  [ "$(grep -c -- '--max-time 3 ' "$LOG/args")" = 10 ]
  [ "$(wc -l < "$LOG/args" | tr -d ' ')" = 10 ]
  [ "$(tr '\n' ' ' < "$LOG/sleeps")" = "2 2 2 2 " ]
}

@test "each result stays with its host when answers arrive in reverse order" {
  _hosts h1.test h2.test h3.test
  cat > "$LOG/behave" <<'B'
case "$h" in h1.test) /bin/sleep 0.6; printf 200;; h2.test) /bin/sleep 0.3; printf 502;; *) printf 403;; esac
B
  _probe --samples 2 --min-ok 2 --json
  [ "$status" -eq 1 ]
  [ "$output" = '{"verdict":"single-service","samples":2,"min_ok":2,"hosts":[{"host":"h1.test","ok":2,"total":2,"codes":["200","200"],"healthy":true,"answer":"page","redirects":0},{"host":"h2.test","ok":0,"total":2,"codes":["502","502"],"healthy":false,"answer":"down","redirects":0},{"host":"h3.test","ok":2,"total":2,"codes":["403","403"],"healthy":true,"answer":"login","redirects":0}]}' ]
}

@test "a failed, silent or cut short request is one 000 and all hosts failing is edge-down" {
  _hosts h1.test h2.test h3.test h4.test
  cat > "$LOG/behave" <<'B'
case "$h" in h1.test) printf 000; exit 28;; h2.test) exit 6;; h3.test) printf 200; exit 28;; *) exit 0;; esac
B
  _probe --samples 2 --min-ok 1 --json
  [ "$status" -eq 2 ]
  [ "$output" = '{"verdict":"edge-down","samples":2,"min_ok":1,"hosts":[{"host":"h1.test","ok":0,"total":2,"codes":["000","000"],"healthy":false,"answer":"down","redirects":0},{"host":"h2.test","ok":0,"total":2,"codes":["000","000"],"healthy":false,"answer":"down","redirects":0},{"host":"h3.test","ok":0,"total":2,"codes":["000","000"],"healthy":false,"answer":"down","redirects":0},{"host":"h4.test","ok":0,"total":2,"codes":["000","000"],"healthy":false,"answer":"down","redirects":0}]}' ]
}

@test "a request that never reports is a probe failure, not an outage" {
  _hosts h1.test h2.test
  cat > "$LOG/behave" <<'B'
if [ "$h" = h2.test ]; then kill -9 $(ps -o ppid= -p "$PPID") "$PPID"; exit 1; fi
printf 200
B
  _probe --samples 1 --min-ok 1 --json
  [ "$status" -eq 3 ]
  [[ "$output" == *"of 2 requests reported"* ]] || false
  [[ "$output" != *verdict* ]] || false
}

@test "three good answers out of five are healthy and two are not" {
  _hosts h1.test h2.test
  cat > "$LOG/behave" <<'B'
case "$h.$n" in h1.test.[135]|h2.test.[24]) printf 302;; *) printf 503;; esac
B
  _probe --json
  [ "$status" -eq 1 ]
  [[ "$output" == *'"host":"h1.test","ok":3,"total":5,"codes":["302","503","302","503","302"],"healthy":true'* ]] || false
  [[ "$output" == *'"host":"h2.test","ok":2,"total":5,"codes":["503","302","503","302","503"],"healthy":false'* ]] || false
}
