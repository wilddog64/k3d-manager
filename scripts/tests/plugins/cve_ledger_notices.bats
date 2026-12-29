#!/usr/bin/env bats

setup() {
  T="$BATS_TEST_TMPDIR"; REAL_JQ="$(command -v jq)"
  mkdir -p "$T/bin" "$T/tmp"
  cat >"$T/bin/jq" <<EOF
#!/bin/sh
for _arg do [ "\${#_arg}" -le 131072 ] || exit 91; done
exec "$REAL_JQ" "\$@"
EOF
  chmod +x "$T/bin/jq"; export PATH="$T/bin:$PATH" TMPDIR="$T/tmp"
  VERIFIER="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh"
  sed '/^_load_access$/,$d' "$VERIFIER" >"$T/functions.sh"; . "$T/functions.sh"
  EVENTS="$T/events.json"; LEDGER="$T/ledger.json"; POSTS="$T/posts"; CALLS="$T/calls" EXTRA_LEDGER=""
  printf '{"items":[]}\n' >"$EVENTS"; : >"$POSTS"; : >"$CALLS"
  export APP_SERVICES="shopping-cart-frontend" APP_ARGOCD_NAME_PREFIX=ubuntu-hostinger
  export CVE_REMEDIATION_NOTIFY=all K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/x
  _notify_posts=0
  _hub() { _stub_api "$@"; }
  _notify_post() { [ "${POST_FAIL:-0}" = 0 ] || return 1; printf '%s\n' "$2" >>"$POSTS"; return 0; }
}

_stub_api() {
  printf '%s\n' "$*" >>"$CALLS"
  case "$*" in
    *'get configmaps '*jsonpath*) "$REAL_JQ" -r '.items[]|"\(.data.state)|\(.data.security_verification_state // "")|\(.metadata.name)"' "$EVENTS" ;;
    *'get configmaps '*'-l k3dm.k3d.io/cve-remediation-event=true'* ) cat "$EVENTS" ;;
    *'get configmaps '*'-l k3dm.k3d.io/cve-ledger=true'* ) "$REAL_JQ" -s '{items:[.[]|if .data=={} then del(.data) else . end]}' "$LEDGER" $EXTRA_LEDGER ;;
    *'get configmap cve-ledger-'*) [ ! -f "$LEDGER" ] || "$REAL_JQ" 'if .data=={} then del(.data) else . end' "$LEDGER" ;;
    *'replace -f '* )
      rv="$("$REAL_JQ" -r '.metadata.resourceVersion' "$LEDGER")"
      [ "$("$REAL_JQ" -r --arg rv "$rv" '.metadata.resourceVersion // $rv' "$5")" = "$rv" ] || { echo 'Error from server (Conflict)' >&2; return 1; }
      "$REAL_JQ" --arg rv "$((rv+1))" '.metadata.resourceVersion=$rv' "$5" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER" ;;
    *'patch configmap '* )
      "$REAL_JQ" --arg n "$5" --argjson p "$9" '(.items[]|select(.metadata.name==$n)) |= (. * $p)' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS" ;;
    * ) return 1 ;;
  esac
}

_event() {
  local state="${1:-verified_eliminated}" remaining="${2:-}" name="${3:-event-1}"
  "$REAL_JQ" --arg s "$state" --arg rem "$remaining" --arg n "$name" '.items += [{metadata:{name:$n},data:{created_at:"2026-01-01T00:00:00Z",service:"shopping-cart-frontend",state:"applied",applied_at:"2026-01-01T00:00:00Z",to_digest:"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",security_verification_state:$s,security_verification_reason:"targets_remaining",security_notify_pending:"true",security_remaining_target_ids:$rem}}]' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS"
}

_new_ledger() {
  local returns="${1:-}" register="${2:-}"
  [ -n "$returns" ] || returns='{}'; [ -n "$register" ] || register='{}'
  "$REAL_JQ" -n --argjson r "$returns" --argjson g "$register" '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-frontend",namespace:"platform-ops",resourceVersion:"1",labels:{"k3dm.k3d.io/cve-ledger":"true","k3dm.k3d.io/cve-ledger-service":"shopping-cart-frontend"}},data:{"reintroduced.json":($r|tojson),"register.json":($g|tojson)}}' >"$LEDGER"
}

_notice() { "$REAL_JQ" -r --arg id "${2:-CVE-2026-1234}" --arg k "$1" '(.data["notices.json"] // "{}" | fromjson)[$id][$k] // "none"' "$LEDGER"; }
_posts() { wc -l <"$POSTS" | tr -d ' '; }
# _ledger_edit <key> <jq change of that key>
_ledger_edit() { "$REAL_JQ" --arg k "$1" '.data[$k]=((.data[$k] // "{}")|fromjson|'"$2"'|tojson)' "$LEDGER" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER"; }

_return() {
  _new_ledger '{"CVE-2026-1234":{"cluster":"ubuntu-hostinger","state":"reintroduced","detected_at":"2026-12-01T00:00:00Z","report_at":"2026-12-01T00:00:00Z","fixed_by":"event-fix","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","back_in_digest":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}}' '{"CVE-2026-1234":{"cluster":"ubuntu-hostinger","fixed_by":"event-fix","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-11-30T00:00:00Z"}}'
}

@test "security notices: each terminal result posts per mode" {
  local state mode expected
  for state in verified_eliminated still_detected inconclusive scan_failed; do
    for mode in all failures off; do
      printf '{"items":[]}\n' >"$EVENTS"; : >"$POSTS"; _event "$state" CVE-X
      "$REAL_JQ" 'del(.items[0].data.security_notify_pending)' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS"
      _security_patch event-1 "$state" reason true
      CVE_REMEDIATION_NOTIFY="$mode" K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/x _notify_posts=0 _notify_security_events
      expected=1
      [ "$mode" = off ] && expected=0
      [ "$mode" = failures ] && [ "$state" = verified_eliminated ] && expected=0
      [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq "$expected" ]
      [ "$("$REAL_JQ" -r '.items[0].data.security_notify_pending' "$EVENTS")" = "$(if [ "$expected" -eq 1 ]; then echo sent; else echo skipped; fi)" ]
      if [ "$expected" -eq 1 ]; then
        case "$state" in
          verified_eliminated) grep -q 'targeted CVEs gone: shopping-cart-frontend' "$POSTS" || false ;;
          still_detected) grep -q 'targeted CVEs still present: shopping-cart-frontend' "$POSTS" && grep -q 'still present: CVE-X' "$POSTS" || false ;;
          inconclusive) grep -q 'CVE re-scan inconclusive: shopping-cart-frontend' "$POSTS" || false ;;
          scan_failed) grep -q 'CVE re-scan failed: shopping-cart-frontend' "$POSTS" || false ;;
        esac
      fi
    done
  done
}

@test "reintroduction notices: one message per return, none for drift, retried while pending, a new one after closure and a new return" {
  export CVE_REMEDIATION_NOTIFY=all K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/x
  _return; _notify_posts=0; POST_FAIL=1; _notify_reintroductions
  [ "$("$REAL_JQ" -r '(.data["notices.json"]|fromjson)["CVE-2026-1234"].status' "$LEDGER")" = pending ]
  POST_FAIL=0; _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 1 ]
  _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 1 ]
  grep -q 'fixed by: event-fix' "$POSTS" || false
  _ledger_edit reintroduced.json '. + {"CVE-DRIFT":(.["CVE-2026-1234"]|.state="drift")}'
  _ledger_edit register.json '. + {"CVE-DRIFT":.["CVE-2026-1234"]}'
  _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 1 ]
  _new_ledger '{"CVE-2026-1234":{"cluster":"ubuntu-hostinger","state":"reintroduced","detected_at":"2026-12-03T00:00:00Z","report_at":"2026-12-03T00:00:00Z","fixed_by":"event-fix-2","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","back_in_digest":"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"}}' '{"CVE-2026-1234":{"cluster":"ubuntu-hostinger","fixed_by":"event-fix-2","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","verified_at":"2026-12-02T00:00:00Z"}}'
  _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 2 ]
}

@test "reintroduction notices: re-scan results and returns share five posts, the sixth goes in the next run" {
  _return; local i
  for i in 1 2 3; do _event "still_detected" CVE-X "event-$i"; done
  "$REAL_JQ" '.data["reintroduced.json"]=(.data["reintroduced.json"]|fromjson|. + {"CVE-X":{"cluster":"ubuntu-hostinger","state":"reintroduced","detected_at":"2026-12-04T00:00:00Z","report_at":"2026-12-04T00:00:00Z","fixed_by":"event-fix","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","back_in_digest":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},"CVE-Y":{"cluster":"ubuntu-hostinger","state":"reintroduced","detected_at":"2026-12-05T00:00:00Z","report_at":"2026-12-05T00:00:00Z","fixed_by":"event-fix","verified_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","back_in_digest":"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"}}|tojson) | .data["register.json"]=(.data["register.json"]|fromjson|. + {"CVE-X":{"cluster":"ubuntu-hostinger","verified_at":"2026-12-03T00:00:00Z"},"CVE-Y":{"cluster":"ubuntu-hostinger","verified_at":"2026-12-03T00:00:00Z"}}|tojson)' "$LEDGER" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER"
  CVE_REMEDIATION_NOTIFY=all K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/x; _notify_posts=0
  _notify_security_events; _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 5 ]
  _notify_posts=0; _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 6 ]
}

@test "reintroduction notices: no new post after 90 s, and a post that ends after 90 s is still recorded" {
  export CVE_REMEDIATION_NOTIFY=all K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/x
  _return; export VERIFY_JOB_START=1; _notify_posts=0
  echo 92 >"$T/now"
  date() { case "$*" in +%s) cat "$T/now" ;; *) command date "$@" ;; esac; }
  _notify_reintroductions
  [ ! -s "$POSTS" ]
  [ ! -s "$LEDGER.next" ]
  echo 89 >"$T/now"
  _notify_post() { printf '%s\n' "$2" >>"$POSTS"; echo 92 >"$T/now"; return 0; }
  _notify_posts=0; _notify_reintroductions
  [ "$(wc -l <"$POSTS" | tr -d ' ')" -eq 1 ]
  [ "$("$REAL_JQ" -r '(.data["notices.json"]|fromjson)["CVE-2026-1234"].status' "$LEDGER")" = sent ]
}

@test "security notices: five posts in one run, none after 90 s, the rest goes in the next run" {
  local i
  for i in 1 2 3 4 5 6; do _event still_detected CVE-X "event-$i"; done
  export VERIFY_JOB_START=1
  date() { case "$*" in +%s) cat "$T/now" ;; *) command date "$@" ;; esac; }
  echo 92 >"$T/now"
  _notify_security_events
  [ "$(_posts)" -eq 0 ]
  echo 89 >"$T/now"
  _notify_security_events
  [ "$(_posts)" -eq 5 ]
  [ "$("$REAL_JQ" '[.items[]|select(.data.security_notify_pending=="true")]|length' "$EVENTS")" -eq 1 ]
  _notify_posts=0; _notify_security_events
  [ "$(_posts)" -eq 6 ]
}

@test "reintroduction notices: a ledger whose label does not fit its name posts nothing, since nothing could be recorded" {
  local label
  for label in 'Bad/Service' shopping-cart-order ''; do
    _return
    "$REAL_JQ" --arg l "$label" '.metadata.labels["k3dm.k3d.io/cve-ledger-service"]=$l' "$LEDGER" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER"
    _notify_reintroductions
    [ "$(_posts)" -eq 0 ]
  done
  _return; _ledger_edit reintroduced.json '{"bad id":.["CVE-2026-1234"]}'; _ledger_edit register.json '{"bad id":.["CVE-2026-1234"]}'
  _notify_reintroductions
  [ "$(_posts)" -eq 0 ]
  _return; _notify_reintroductions
  [ "$(_posts)" -eq 1 ]
}

@test "reintroduction notices: the fix in the message is the one of the register, and a broken count of attempts does no harm" {
  _return
  _ledger_edit register.json '.["CVE-2026-1234"].fixed_by="later-fix"'
  _ledger_edit notices.json '{"CVE-2026-1234":{"status":"pending","attempts":1.5,"detected_at":"2026-12-01T00:00:00Z"}}'
  _notify_reintroductions
  [ "$("$REAL_JQ" -r '.text|split("\n")[1]' "$POSTS")" = "fixed by: later-fix" ]
  [ "$(_notice status)|$(_notice attempts)" = "sent|2" ]
}

@test "reintroduction notices: another cluster's entry and an object without the ledger label post nothing" {
  _return; _ledger_edit reintroduced.json '.["CVE-2026-1234"].cluster="other-cluster"'
  _notify_reintroductions
  [ "$(_posts)" -eq 0 ]
  [ "$(_notice status)" = none ]
  _return; "$REAL_JQ" 'del(.metadata.labels["k3dm.k3d.io/cve-ledger"])' "$LEDGER" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER"
  _notify_reintroductions
  [ "$(_posts)" -eq 0 ]
  _return
  _notify_reintroductions
  [ "$(_posts)" -eq 1 ]
}

@test "reintroduction notices: the message names the fix, and the record keeps when it was sent" {
  _return
  CVE_REMEDIATION_GRAFANA_URL=https://grafana.test/d/x _notify_reintroductions
  [ "$("$REAL_JQ" -r .text "$POSTS")" = ":rotating_light: CVE back after a fix: CVE-2026-1234 in shopping-cart-frontend - action needed
fixed by: event-fix
fixed at: 2026-11-30T00:00:00Z
verified digest: sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
back in digest: sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
report time: 2026-12-01T00:00:00Z
detected: 2026-12-01T00:00:00Z
dashboard: https://grafana.test/d/x" ]
  [ "$(_notice status)|$(_notice attempts)|$(_notice detected_at)" = "sent|1|2026-12-01T00:00:00Z" ]
  [[ "$(_notice notified_at)" =~ ^20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || false
  [ -z "$(ls -A "$T/tmp")" ]
}

@test "reintroduction notices: five failed posts end in failed, off is skipped, and neither is sent later" {
  local i
  _return; POST_FAIL=1
  for i in 1 2 3 4; do _notify_reintroductions; [ "$(_notice status)|$(_notice attempts)" = "pending|$i" ]; done
  _notify_reintroductions
  [ "$(_notice status)|$(_notice attempts)" = "failed|5" ]
  POST_FAIL=0; _notify_reintroductions
  [ "$(_posts)" -eq 0 ]
  _return; CVE_REMEDIATION_NOTIFY=off _notify_reintroductions
  [ "$(_notice status)" = skipped ]
  _notify_reintroductions
  [ "$(_posts)" -eq 0 ]
  _return; CVE_REMEDIATION_NOTIFY=failures _notify_reintroductions
  [ "$(_posts)" -eq 1 ]
}

@test "reintroduction notices: a closed return, one without a fix and a broken neighbour do not post or stop the others" {
  _return
  _ledger_edit reintroduced.json '. + {"CVE-CLOSED":(.["CVE-2026-1234"]|.detected_at="2026-10-01T00:00:00Z"),"CVE-ORPHAN":.["CVE-2026-1234"],"CVE-BROKEN":"text"}'
  _ledger_edit register.json '. + {"CVE-CLOSED":.["CVE-2026-1234"]}'
  "$REAL_JQ" '.metadata.name="cve-ledger-broken" | .data["reintroduced.json"]="not json" | .data["register.json"]="[]"' "$LEDGER" >"$T/broken.json"
  EXTRA_LEDGER="$T/broken.json"
  _notify_reintroductions
  [ "$(_posts)" -eq 1 ]
  grep -q 'CVE back after a fix: CVE-2026-1234 ' "$POSTS"
}

@test "reintroduction notices: many returns in a full ledger do not copy the ledger for each return" {
  _return
  _ledger_edit reintroduced.json '.["CVE-2026-1234"] as $e | reduce range(1000;1500) as $i ({}; .["CVE-\($i)"]=$e)'
  _ledger_edit register.json '.["CVE-2026-1234"] as $e | reduce range(1000;1500) as $i ({}; .["CVE-\($i)"]=$e)'
  jq() { "$T/bin/jq" "$@" | tee "$(mktemp "$T/out.XXXXXX")"; return "${PIPESTATUS[0]}"; }
  _notify_reintroductions
  unset -f jq
  [ "$(_posts)" -eq 5 ]
  [ "$(cat "$T"/out.* | wc -c | tr -d ' ')" -lt 20000000 ]
  [ "$(wc -c "$T"/out.* | grep -v total | sort -n | tail -1 | awk '{print $1}')" -lt 1048576 ]
}

@test "security notices: the whole run sends results first, then returns, and a queued event without a result counts as failed" {
  _return
  _event still_detected CVE-X event-1
  "$REAL_JQ" '.items += [.items[0]|.metadata.name="event-old"|del(.data.security_verification_state)|.data.state="failed"]' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS"
  _app() { return 1; }
  _verify_security_events
  [ "$(_posts)" -eq 3 ]
  [ "$("$REAL_JQ" -r '.text|split("\n")[0]' "$POSTS" | tail -1)" = ":rotating_light: CVE back after a fix: CVE-2026-1234 in shopping-cart-frontend - action needed" ]
  [ "$("$REAL_JQ" -r '.text|split("\n")[0]' "$POSTS" | grep -c 'CVE re-scan failed')" -eq 1 ]
}

@test "reintroduction notices: notices stay bounded at 500, closed entries drop before pending" {
  _return
  _ledger_edit notices.json 'reduce range(100;600) as $i ({}; .["CVE-CLOSED-\($i)"]={status:"sent",attempts:1,detected_at:"2026-01-01T00:00:00Z"}) | .["CVE-CLOSED-300"].detected_at="2025-01-01T00:00:00Z" | .["CVE-PENDING"]={status:"pending",attempts:1,detected_at:"2024-01-01T00:00:00Z"} | del(.["CVE-CLOSED-599"]) | .["bad id"]={status:"sent"}'
  _notify_reintroductions
  [ "$("$REAL_JQ" '.data["notices.json"]|fromjson|length' "$LEDGER")" -eq 500 ]
  [ "$(_notice status CVE-PENDING)|$(_notice status)|$(_notice status CVE-CLOSED-300)|$(_notice status 'bad id')|$(_notice status CVE-CLOSED-100)" = "pending|sent|none|none|sent" ]
}
