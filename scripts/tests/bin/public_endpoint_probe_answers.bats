#!/usr/bin/env bats

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  PROBE="${PEP_PROBE:-$ROOT/bin/public-endpoint-probe}"
  BASH_UNDER_TEST="${BASH_UNDER_TEST:-bash}"
  SHIM="$BATS_TEST_TMPDIR/shim"; LOG="$BATS_TEST_TMPDIR/log"; CFG="$BATS_TEST_TMPDIR/config.yml"
  mkdir -p "$SHIM" "$LOG"
  export LOG PATH="$SHIM:$PATH"
  cat > "$SHIM/curl" <<'STUB'
#!/bin/sh
url=""; follow=0
for a in "$@"; do [ "$a" = -L ] && follow=1; case "$a" in https://*) url="$a";; esac; done
h="${url#https://}"; h="${h%/}"
echo "$*" >> "$LOG/args"
if [ "$follow" -eq 1 ]; then . "$LOG/follow"; else
  n=$(( $(cat "$LOG/n.$h" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$LOG/n.$h"
  . "$LOG/sample"
fi
STUB
  chmod +x "$SHIM/curl"
  [ "$(command -v curl)" = "$SHIM/curl" ]
}
_hosts() { echo ingress: > "$CFG"; for h in "$@"; do printf '  - hostname: %s\n    service: x\n' "$h" >> "$CFG"; done; }
_probe() { run "$BASH_UNDER_TEST" "$PROBE" --config "$CFG" "$@"; }

@test "1 a site that redirects forever is down and named" {
  _hosts loop.test page.test
  echo 'printf 302' > "$LOG/sample"
  cat > "$LOG/follow" <<'STUB'
if [ "$h" = loop.test ]; then printf '302 5'; exit 47; fi
printf '200 1'
STUB
  _probe --samples 1 --min-ok 1 --interval 0 --json
  [ "$status" -eq 1 ]
  [ "$output" = '{"verdict":"single-service","samples":1,"min_ok":1,"hosts":[{"host":"loop.test","ok":1,"total":1,"codes":["302"],"healthy":false,"answer":"redirect-loop","redirects":5},{"host":"page.test","ok":1,"total":1,"codes":["302"],"healthy":true,"answer":"redirect-page","redirects":1}]}' ]
  _probe --samples 1 --min-ok 1 --interval 0
  [ "$status" -eq 1 ]
  [[ "$output" == *'FAIL loop.test'*'redirect-loop'* ]]
}

@test "2 every answer has its own label and only a loop changes health" {
  _hosts page.test login.test rpage.test rlogin.test loop.test broken-exit.test broken-404.test broken-503.test broken-empty.test last-page.test last-redirect.test last-ok-page.test last-ok-sample.test down.test
  cat > "$LOG/sample" <<'STUB'
case "$h.$n" in
  page.test.*) printf 200;;
  redirect.test.*) printf 302;;
  broken-exit.test.*|broken-404.test.*|broken-503.test.*|broken-empty.test.*) printf 302;;
  last-ok-page.test.4) printf 200;; last-ok-page.test.5) printf 500;;
  last-ok-sample.test.[123]) printf 200;; last-ok-sample.test.[45]) printf 502;;
  login.test.*|last-ok-page.test.1|last-ok-page.test.2|last-ok-page.test.3) printf 401;;
  rpage.test.*|rlogin.test.*|loop.test.*|last-page.test.*|last-redirect.test.1|last-redirect.test.2|last-redirect.test.3) printf 302;;
  last-redirect.test.4) printf 000;; last-redirect.test.5) printf 503;;
  down.test.1|down.test.2|down.test.3|down.test.4|down.test.5) printf 503;;
  *) printf 502;;
esac
STUB
  cat > "$LOG/follow" <<'STUB'
case "$h" in
 rpage.test|last-redirect.test) printf '200 1';;
 rlogin.test) printf '403 1';;
 loop.test) printf '302 5'; exit 47;;
 broken-exit.test) printf '200 1'; exit 28;;
 broken-404.test) printf '404 1';;
 broken-503.test) printf '503 1';;
 broken-empty.test) exit 0;;
 last-page.test) printf '200 1' ;;
esac
STUB
  _probe --samples 5 --min-ok 3 --interval 0 --json
  [ "$status" -eq 1 ]
  expected='{"verdict":"single-service","samples":5,"min_ok":3,"hosts":[{"host":"page.test","ok":5,"total":5,"codes":["200","200","200","200","200"],"healthy":true,"answer":"page","redirects":0},{"host":"login.test","ok":5,"total":5,"codes":["401","401","401","401","401"],"healthy":true,"answer":"login","redirects":0},{"host":"rpage.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-page","redirects":1},{"host":"rlogin.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-login","redirects":1},{"host":"loop.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":false,"answer":"redirect-loop","redirects":5},{"host":"broken-exit.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-broken","redirects":1},{"host":"broken-404.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-broken","redirects":1},{"host":"broken-503.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-broken","redirects":1},{"host":"broken-empty.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-broken","redirects":0},{"host":"last-page.test","ok":5,"total":5,"codes":["302","302","302","302","302"],"healthy":true,"answer":"redirect-page","redirects":1},{"host":"last-redirect.test","ok":3,"total":5,"codes":["302","302","302","000","503"],"healthy":true,"answer":"redirect-page","redirects":1},{"host":"last-ok-page.test","ok":4,"total":5,"codes":["401","401","401","200","500"],"healthy":true,"answer":"page","redirects":0},{"host":"last-ok-sample.test","ok":3,"total":5,"codes":["200","200","200","502","502"],"healthy":true,"answer":"page","redirects":0},{"host":"down.test","ok":0,"total":5,"codes":["503","503","503","503","503"],"healthy":false,"answer":"down","redirects":0}]}'
  [ "$output" = "$expected" ]
}

@test "3 only healthy redirecting sites get the exact extra request" {
  _hosts redirect.test page.test login.test down.test rare-redirect.test
  cat > "$LOG/sample" <<'STUB'
case "$h.$n" in page.test.*) printf 200;;
  redirect.test.*) printf 302;; login.test.*) printf 401;; down.test.*) printf 503;; rare-redirect.test.[12]) printf 302;; *) printf 503;; esac
STUB
  echo "printf '200 1'" > "$LOG/follow"
  _probe --samples 5 --min-ok 3 --interval 0 --json
  [ "$status" -eq 1 ]
  [ "$(grep -F -- '-s -L --max-redirs 5 --proto =https --proto-redir =https --max-time 5 -o /dev/null -w %{http_code} %{num_redirects} -- https://redirect.test/' "$LOG/args" | wc -l | tr -d ' ')" -eq 1 ]
  [ "$(grep -c -- ' -- https://' "$LOG/args")" -eq 26 ]
  [ "$(grep -c -- '-L ' "$LOG/args")" -eq 1 ]
}

@test "4 three redirect follow requests run at the same time" {
  _hosts a.test b.test c.test
  echo 'printf 302' > "$LOG/sample"
  cat > "$LOG/follow" <<'STUB'
: > "$LOG/started.$h"
i=0
while [ "$(find "$LOG" -name 'started.*' | wc -l | tr -d ' ')" -lt 3 ]; do
  i=$((i + 1)); [ "$i" -lt 100 ] || exit 28
  /bin/sleep 0.01
done
printf '200 1'
STUB
  _probe --samples 1 --min-ok 1 --interval 0 --json
  [ "$status" -eq 0 ]
  [ "$(find "$LOG" -name 'started.*' | wc -l | tr -d ' ')" -eq 3 ]
  [ "$(printf '%s' "$output" | grep -o '"answer":"redirect-page","redirects":1' | wc -l | tr -d ' ')" -eq 3 ]
}

@test "5 all sites looping is edge-down" {
  _hosts a.test b.test
  echo 'printf 302' > "$LOG/sample"
  printf "printf '302 5'; exit 47\n" > "$LOG/follow"
  _probe --samples 1 --min-ok 1 --interval 0 --json
  [ "$status" -eq 2 ]
  [ "$output" = '{"verdict":"edge-down","samples":1,"min_ok":1,"hosts":[{"host":"a.test","ok":1,"total":1,"codes":["302"],"healthy":false,"answer":"redirect-loop","redirects":5},{"host":"b.test","ok":1,"total":1,"codes":["302"],"healthy":false,"answer":"redirect-loop","redirects":5}]}' ]
}

@test "6 a lost extra answer stops the probe with no stdout" {
  _hosts a.test
  echo 'printf 302' > "$LOG/sample"
  cat > "$LOG/follow" <<'STUB'
kill -9 "$(ps -o ppid= -p "$PPID")" "$PPID"
exit 1
STUB
  run "$BASH_UNDER_TEST" -c 'probe=$1; shift; "$probe" "$@" >"$LOG/stdout" 2>"$LOG/stderr"; exit $?' _ "$PROBE" --config "$CFG" --samples 1 --min-ok 1 --interval 0 --json
  [ "$status" -eq 3 ]
  [ ! -s "$LOG/stdout" ]
}
