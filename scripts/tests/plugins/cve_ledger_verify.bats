#!/usr/bin/env bats

# The stub keeps events and the ledger as files and answers like the API server: an empty `data` is left out of a
# read object, `create` refuses a second object, `replace` refuses a resourceVersion that is not the stored one but
# overwrites without a word when there is none, and a merge patch changes the event.

setup() {
  T="$BATS_TEST_TMPDIR"
  REAL_JQ="$(command -v jq)"
  mkdir -p "$T/bin" "$T/tmp"
  cat >"$T/bin/jq" <<EOF
#!/bin/sh
for _jq_arg do
  [ "\${#_jq_arg}" -le 131072 ] || { echo "argument too long" >>"$T/long"; exit 91; }
done
exec "$REAL_JQ" "\$@"
EOF
  chmod +x "$T/bin/jq"
  export PATH="$T/bin:$PATH" TMPDIR="$T/tmp"
  VERIFIER="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh"
  SCANNER="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/app-cve-scan.sh"
  sed '/^_load_access$/,$d' "$VERIFIER" >"$T/functions.sh"
  . "$T/functions.sh"
  LEDGER="$T/ledger.json" CALLS="$T/calls" EVENTS="$T/events.json"
  : >"$CALLS"
  printf '{"items":[]}\n' >"$EVENTS"
  APP_SERVICES="shopping-cart-frontend shopping-cart-order"
  _app() { return 1; }
  _notify_post() { return 0; }
  _hub() { _stub_api "$@"; }
}

_other_writer() { :; }

_stub_api() {
  local rv arg
  for arg in "$@"; do [ "${#arg}" -le 131072 ] || echo "argument too long" >>"$T/long"; done
  printf '%s\n' "$*" >>"$CALLS"
  case "$*" in
    *'get configmap cve-ledger-'*)
      [ ! -f "$T/read-fails" ] || return 1
      [ -f "$LEDGER" ] || return 0
      "$REAL_JQ" 'if .data == {} then del(.data) else . end' "$LEDGER" ;;
    *'create -f '*)
      _other_writer create
      if [ -f "$LEDGER" ]; then echo 'Error from server (AlreadyExists): configmaps already exists' >&2; return 1; fi
      "$REAL_JQ" '.metadata.resourceVersion="1"' "$5" >"$LEDGER" ;;
    *'replace -f '*)
      [ ! -f "$T/replace-fails" ] || { echo 'Error from server (Forbidden): no conflict here' >&2; return 1; }
      _other_writer replace
      rv="$("$REAL_JQ" -r '.metadata.resourceVersion' "$LEDGER")"
      if [ "$("$REAL_JQ" -r --arg rv "$rv" '.metadata.resourceVersion // $rv' "$5")" != "$rv" ]; then
        echo 'Error from server (Conflict): the object has been modified' >&2; return 1
      fi
      "$REAL_JQ" --arg rv "$((rv + 1))" '.metadata.resourceVersion=$rv' "$5" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER" ;;
    *'patch configmap '*)
      [ "$(cat "$T/patch-fails" 2>/dev/null)" != "$5" ] || return 1
      "$REAL_JQ" --arg n "$5" --argjson p "$9" '(.items[]|select(.metadata.name==$n)) |= (. * $p)' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS" ;;
    *'delete configmap '*)
      "$REAL_JQ" --arg n "$5" '.items |= map(select(.metadata.name!=$n))' "$EVENTS" >"$EVENTS.next" && mv "$EVENTS.next" "$EVENTS" ;;
    *'get configmaps '*jsonpath*) "$REAL_JQ" -r '.items[]|"\(.data.state)|\(.data.security_verification_state // "")|\(.metadata.name)"' "$EVENTS" ;;
    *'get configmaps '*'-l k3dm.k3d.io/cve-remediation-event=true'*) cat "$EVENTS" ;;
    *'get configmaps '*) if [ -f "$LEDGER" ]; then "$REAL_JQ" --slurpfile l "$LEDGER" '.items += $l' "$EVENTS"; else cat "$EVENTS"; fi ;;
    *'get configmap '*) "$REAL_JQ" -e --arg n "$5" '.items[]|select(.metadata.name==$n)' "$EVENTS" ;;
    *) return 1 ;;
  esac
}

_digest() { printf 'sha256:%064d' 0 | tr 0 "$1"; }

# _event <name> [jq change]: adds one applied, verified event with two targets, one of them listed twice.
_event() {
  local filter="${2:-.}"
  "$REAL_JQ" --arg n "$1" --arg d "$(_digest a)" '.items += [{metadata:{name:$n,creationTimestamp:"2026-01-01T00:00:00Z"},data:{service:"shopping-cart-frontend",state:"applied",reason:"deployed",applied_at:"2026-01-01T00:00:00Z",security_verification_state:"verified_eliminated",security_ledger:"pending",security_verified_digest:$d,security_scanned_at:"2026-01-01T12:00:00Z",security_verified_at:"2026-01-02T00:00:00Z","event.json":({id:"req-1",cluster:"ubuntu-hostinger"}|tojson),"targets.json":([{id:"CVE-A"},{id:"CVE-A"},{id:"CVE-B"}]|tojson)}} | '"$filter"']' "$EVENTS" >"$EVENTS.next"
  mv "$EVENTS.next" "$EVENTS"
}
_event_key() { "$REAL_JQ" -r --arg n "$1" --arg k "$2" '.items[]|select(.metadata.name==$n)|.data[$k] // "none"' "$EVENTS"; }
_register() { "$REAL_JQ" -r '(.data["register.json"] // "{}" | fromjson) | '"$1" "$LEDGER"; }
_calls() { grep -c -- "$1" "$CALLS" || true; }
_new_ledger() {
  local register="${1:-}" returns="${2:-}"
  [ -n "$register" ] || register='{}'
  [ -n "$returns" ] || returns='{}'
  "$REAL_JQ" -n --argjson r "$register" --argjson b "$returns" '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:"cve-ledger-shopping-cart-frontend",resourceVersion:"7"},data:{"register.json":($r|tojson),"reintroduced.json":($b|tojson)}}' >"$LEDGER"
}
_add_filter() {
  printf '%s\n' '($old[0] + $change[0] | tojson) as $json | $cm[0] | .data[$key] = $json' >"$T/add.jq"
}

@test "ledger: verified_eliminated registers each target once with digest, scan time and request id" {
  _event event-1
  _register_pending_ledgers
  [ "$(_register 'keys|join(",")')" = CVE-A,CVE-B ]
  [ "$(_register '.["CVE-A"]|[.cluster,.fixed_by,.request_id,.verified_digest,.scanned_at,.verified_at]|join("|")')" = "ubuntu-hostinger|event-1|req-1|$(_digest a)|2026-01-01T12:00:00Z|2026-01-02T00:00:00Z" ]
  [ "$(_event_key event-1 security_ledger)" = written ]
  [ "$(_calls 'create -f')" -eq 1 ]
  [ "$("$REAL_JQ" -r '.metadata.labels|to_entries|map("\(.key)=\(.value)")|sort|join(",")' "$LEDGER")" = "k3dm.k3d.io/cve-ledger-service=shopping-cart-frontend,k3dm.k3d.io/cve-ledger=true" ]
  rm "$LEDGER"
  _other_writer() { [ "$1" != create ] || _new_ledger '{"CVE-Z":{"cluster":"ubuntu-hostinger"}}'; }
  _event event-2
  _register_pending_ledgers
  [ "$(_register 'keys|join(",")')" = CVE-A,CVE-B,CVE-Z ]
  [ -z "$(ls -A "$T/tmp")" ]
}

@test "ledger: still_detected, inconclusive, scan_failed and pending_scan register nothing" {
  local state
  for state in still_detected inconclusive scan_failed pending_scan verified_eliminated; do
    _event "event-$state" '.data |= (del(.security_ledger) | .security_verification_state="open")'
    _security_patch "event-$state" "$state" reason true
  done
  for state in still_detected inconclusive scan_failed pending_scan; do
    [ "$(_event_key "event-$state" security_ledger)" = none ]
  done
  [ "$(_event_key event-verified_eliminated security_ledger)" = pending ]
  for state in still_detected inconclusive scan_failed pending_scan; do
    _event "queued-$state" ".data.security_verification_state=\"$state\""
    _event_key "queued-$state" metadata >/dev/null
    _stub_api -n platform-ops get configmap "queued-$state" >"$T/one.json"
    run _ledger_register "$T/one.json"
    [ "$status" -eq 2 ]
  done
  [ ! -f "$LEDGER" ]
  _register_pending_ledgers
  [ "$(_register '[.[].fixed_by]|unique|join(",")')" = "" ]
  [ "$(_register 'length')" -eq 2 ]
  [ "$(_event_key queued-still_detected security_ledger)" = pending ]
}

@test "ledger: a write conflict re-reads and decides again, keeping the other writer's change" {
  _new_ledger
  _event event-1
  _other_writer() {
    [ "$1" = replace ] && [ ! -f "$T/moved" ] || return 0
    : >"$T/moved"
    "$REAL_JQ" '.metadata.resourceVersion="8" | .data["register.json"]=({"CVE-A":{cluster:"ubuntu-hostinger",verified_at:"2026-02-01T00:00:00Z",request_id:"newer"},"CVE-C":{cluster:"ubuntu-hostinger",verified_at:"2026-01-01T00:00:00Z"}}|tojson)' "$LEDGER" >"$LEDGER.o" && mv "$LEDGER.o" "$LEDGER"
  }
  _register_pending_ledgers
  [ "$(_calls 'replace -f')" -eq 2 ]
  [ "$(_register 'keys|join(",")')" = CVE-A,CVE-B,CVE-C ]
  [ "$(_register '.["CVE-A"].request_id')" = newer ]
  : >"$CALLS"
  _other_writer() {
    [ "$1" = replace ] || return 0
    "$REAL_JQ" '.metadata.resourceVersion|=(tonumber+1|tostring)' "$LEDGER" >"$LEDGER.o" && mv "$LEDGER.o" "$LEDGER"
  }
  _add_filter; printf '{"CVE-D":{}}\n' >"$T/change"
  run _ledger_write shopping-cart-frontend register.json "$T/add.jq" "$T/change"
  [ "$status" -ne 0 ]
  [[ "$output" == *'third write conflict'* ]] || false
  [ "$(_calls 'replace -f')" -eq 3 ]
  [ "$(_register 'has("CVE-D")')" = false ]
}

@test "ledger: a read error writes nothing; an empty read creates the ledger" {
  _add_filter; printf '{"CVE-A":{}}\n' >"$T/change"
  : >"$T/read-fails"
  run _ledger_write shopping-cart-frontend register.json "$T/add.jq" "$T/change"
  [ "$status" -ne 0 ]
  [ "$(_calls 'create -f')" -eq 0 ]
  [ "$(_calls 'replace -f')" -eq 0 ]
  rm "$T/read-fails"
  _ledger_write shopping-cart-frontend register.json "$T/add.jq" "$T/change"
  [ "$(_calls 'create -f')" -eq 1 ]
  [ "$(_register 'has("CVE-A")')" = true ]
  : >"$CALLS"
  _ledger_write shopping-cart-frontend register.json "$T/add.jq" "$T/change"
  [ "$(_calls 'replace -f')" -eq 0 ]
}

@test "ledger: every old verified event is marked pending before the loop, also beyond the fifth" {
  local i
  for i in 1 2 3 4 5 6 7; do _event "event-$i" "del(.data.security_ledger) | .data.security_verified_at=\"2026-01-0$((8 - i))T00:00:00Z\""; done
  _event event-done '.data.security_ledger="written"'
  _register_pending_ledgers
  [ "$(grep -c 'patch configmap event-.*"security_ledger":"pending"' "$CALLS")" -eq 7 ]
  [ "$(_calls 'patch configmap event-done')" -eq 0 ]
  [ "$(sed -n '/patch configmap/=' "$CALLS" | sed -n 7p)" -lt "$(sed -n '/get configmap event-/=' "$CALLS" | head -1)" ]
  [ "$(_calls 'get configmap event-')" -eq 5 ]
  [ "$(_event_key event-7 security_ledger)" = written ]
  [ "$(_event_key event-1 security_ledger)" = pending ]
  [ "$(_event_key event-2 security_ledger)" = pending ]
}

@test "ledger: a failed write keeps security_ledger pending, retries, ends failed after 5, and gc keeps only pending events" {
  local before attempt i
  _new_ledger
  _event event-1
  before="$("$REAL_JQ" -cS '.items[0].data|del(.security_ledger,.security_ledger_attempts)' "$EVENTS")"
  : >"$T/replace-fails"
  for attempt in 1 2 3 4; do
    _verify_security_events
    [ "$(_event_key event-1 security_ledger)" = pending ]
    [ "$(_event_key event-1 security_ledger_attempts)" = "$attempt" ]
  done
  _verify_security_events
  [ "$(_event_key event-1 security_ledger)" = failed ]
  [ "$(_event_key event-1 security_ledger_attempts)" = 5 ]
  : >"$CALLS"
  _verify_security_events
  [ "$(_calls 'replace -f')" -eq 0 ]
  [ "$("$REAL_JQ" -cS '.items[0].data|del(.security_ledger,.security_ledger_attempts)' "$EVENTS")" = "$before" ]

  printf '{"items":[]}\n' >"$EVENTS"
  for i in 1 2 3 4 5 6; do _event "old-$i" 'del(.data.security_ledger)'; done
  _register_pending_ledgers
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  [ "$("$REAL_JQ" '.items|length' "$EVENTS")" -eq 6 ]

  rm "$T/replace-fails"
  printf '{"items":[]}\n' >"$EVENTS"
  for i in pending written failed; do _event "event-$i" ".data.state=\"failed\" | .data.security_ledger=\"$i\""; done
  _event event-newest '.data.state="failed" | .data.security_ledger="written" | .metadata.creationTimestamp="2026-03-01T00:00:00Z" | .data.applied_at="2026-03-01T00:00:00Z"'
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  [ "$("$REAL_JQ" -r '[.items[].metadata.name]|sort|join(",")' "$EVENTS")" = event-newest,event-pending ]
  [ "$(_calls 'delete configmap cve-ledger')" -eq 0 ]
  [ -f "$LEDGER" ]
}

@test "ledger: an event without a usable service or target list is skipped, not tried again" {
  _event no-targets '.data["targets.json"]="[]"'
  _event broken-targets '.data["targets.json"]="not json"'
  _event strange-service '.data.service="somebody-else"'
  _event good
  _register_pending_ledgers
  [ "$(_event_key no-targets security_ledger)" = skipped ]
  [ "$(_event_key broken-targets security_ledger)" = skipped ]
  [ "$(_event_key strange-service security_ledger)" = skipped ]
  [ "$(_event_key good security_ledger)" = written ]
}

@test "ledger: a newer fix replaces the entry and closes an open return; an older retried fix does not" {
  _new_ledger '{"CVE-A":{"cluster":"ubuntu-hostinger","verified_at":"2026-01-01T00:00:00Z","request_id":"r0"}}' '{"CVE-A":{"state":"reintroduced","detected_at":"2026-01-02T12:00:00Z"}}'
  _event newer '.data.security_verified_at="2026-01-03T00:00:00Z"'
  _register_pending_ledgers
  [ "$(_register '.["CVE-A"].fixed_by')" = newer ]
  [ "$("$REAL_JQ" -r '(.data["register.json"]|fromjson["CVE-A"].verified_at) > (.data["reintroduced.json"]|fromjson["CVE-A"].detected_at)' "$LEDGER")" = true ]
  _event equal-larger '.data.security_verified_at="2026-01-03T00:00:00Z" | .data["event.json"]="{\"id\":\"req-2\"}"'
  _register_pending_ledgers
  [ "$(_register '.["CVE-A"].fixed_by')" = equal-larger ]
  _event equal-smaller '.data.security_verified_at="2026-01-03T00:00:00Z" | .data["event.json"]="{\"id\":\"req-0\"}"'
  _event older
  _register_pending_ledgers
  [ "$(_event_key older security_ledger)" = written ]
  [ "$(_register '.["CVE-A"].fixed_by')" = equal-larger ]
  [ "$(_register '.["CVE-A"].cluster')" = ubuntu-hostinger ]
}

@test "ledger: hostile ids, digests, names and a broken stored key are dropped, blanked or refused" {
  _event event-1 '.metadata.name=("x"*64) | .data.security_verified_digest="sha256:bad" | .data.security_scanned_at="2026-01-01 00:00" | .data["event.json"]=({id:"BAD ID"}|tojson) | .data["targets.json"]=([{id:"CVE-A"},{id:"bad\"id"},{id:("Z"*65)},{id:"CVE\u0001"},{id:"CVE-N\n"},{id:7}]|tojson)'
  _register_pending_ledgers
  [ "$(_register 'keys|join(",")')" = CVE-A ]
  [ "$(_register '.["CVE-A"]|[.cluster,.fixed_by,.request_id,.verified_digest,.scanned_at,.verified_at]|join("|")')" = 'ubuntu-hostinger|||||2026-01-02T00:00:00Z' ]
  local broken
  for broken in '[]' '"text"' 'not json'; do
    printf '{"items":[]}\n' >"$EVENTS"; _event event-2
    "$REAL_JQ" --arg b "$broken" '.data["register.json"]=$b' "$LEDGER" >"$LEDGER.o" && mv "$LEDGER.o" "$LEDGER"
    : >"$CALLS"
    _register_pending_ledgers
    [ "$(_calls 'replace -f')" -eq 0 ]
    [ "$("$REAL_JQ" -r '.data["register.json"]' "$LEDGER")" = "$broken" ]
    [ "$(_event_key event-2 security_ledger)" = pending ]
  done
  run _ledger_write 'Bad/Service' register.json /dev/null /dev/null
  [ "$status" -ne 0 ]
}

@test "ledger: over 500 entries drops the oldest closed entry first and never a protected one" {
  local full
  full="$("$REAL_JQ" -cn 'reduce range(100;600) as $i ({}; .["CVE-\($i)"]={cluster:"c",verified_at:"2026-01-01T00:00:00Z"}) | .["CVE-100"].verified_at="2025-01-01T00:00:00Z" | .["CVE-300"].verified_at="2025-06-01T00:00:00Z"')"
  _new_ledger "$(printf '%s' "$full" | "$REAL_JQ" -c 'del(.["CVE-599"])')" '{"CVE-100":{"state":"reintroduced","detected_at":"2026-01-01T06:00:00Z"}}'
  _event five-hundred '.data["targets.json"]="[{\"id\":\"CVE-599\"}]"'
  _register_pending_ledgers
  [ "$(_register length)" -eq 500 ]
  [ "$(_register 'has("CVE-300")')" = true ]
  _event one-more '.data["targets.json"]="[{\"id\":\"CVE-NEW\"}]"'
  _register_pending_ledgers
  [ "$(_register length)" -eq 500 ]
  [ "$(_register '[has("CVE-100"),has("CVE-300"),has("CVE-NEW")]|map(tostring)|join(",")')" = true,false,true ]
  _new_ledger "$full" "$(printf '%s' "$full" | "$REAL_JQ" -c 'map_values({state:"reintroduced",detected_at:"2026-02-01T00:00:00Z"}) + {"CVE-NEW":{detected_at:"2026-02-01T00:00:00Z"}}')"
  _event overflow '.data["targets.json"]="[{\"id\":\"CVE-NEW\"}]"'
  run _register_pending_ledgers
  [[ "$output" == *LEDGER_OVERFLOW* ]] || false
  [ "$(_register length)" -eq 500 ]
  [ "$(_register '[has("CVE-100"),has("CVE-NEW")]|map(tostring)|join(",")')" = false,true ]
}

@test "ledger: four full keys at maximum field length stay under 900000 bytes and no argument exceeds 131072 bytes" {
  local key fields
  _add_filter
  for key in register.json reintroduced.json notices.json timeline.json; do
    case "$key" in
      register.json) fields='["cluster","fixed_by","request_id","verified_digest","scanned_at","verified_at"]' ;;
      notices.json) fields='["detected_at","status","attempts","notified_at"]' ;;
      timeline.json) fields='["cluster","published","fix_first_seen","last_scan_without_fix","last_seen_at","cycle"]' ;;
      *) fields='["cluster","state","back_in_digest","report_at","detected_at","last_seen_at","fixed_by","verified_digest"]' ;;
    esac
    "$REAL_JQ" -n --arg d "$(_digest a)" --argjson f "$fields" '("a"*63) as $n | (reduce $f[] as $k ({}; .[$k]=(if ($k|endswith("digest")) then $d elif ($k|IN("cluster","fixed_by","request_id")) then $n elif ($k|IN("state","status","attempts","cycle")) then "reintroduced" else "2026-01-01T00:00:00Z" end))) as $e | reduce range(1000;1500) as $i ({}; .[("C"*60)+($i|tostring)]=$e)' >"$T/change"
    _ledger_write shopping-cart-frontend "$key" "$T/add.jq" "$T/change"
  done
  [ "$("$REAL_JQ" '[.data[]|fromjson|length]|add' "$LEDGER")" -eq 2000 ]
  [ "$("$REAL_JQ" '.data["register.json"]|length' "$LEDGER")" -gt 131072 ]
  _event event-1
  _register_pending_ledgers
  [ "$(_register 'has("CVE-A")')" = true ]
  [ "$(_register length)" -eq 500 ]
  [ "$("$REAL_JQ" '[.data|to_entries[]|(.key|length)+(.value|length)]|add' "$LEDGER")" -lt 900000 ]
  [ ! -f "$T/long" ]
}

@test "ledger: no new event and no new registration starts 90 s after the job start" {
  date() { case "$*" in +%s) cat "$T/now" ;; *) command date "$@" ;; esac; }
  _verify_security() { printf 'verify %s\n' "$1" >>"$CALLS"; }
  VERIFY_JOB_START=100
  _event open-event '.data |= del(.security_ledger,.security_verification_state)'
  _event event-1
  printf '190\n' >"$T/now"
  _verify_security_events
  [ "$(_calls '^verify ')" -eq 0 ]
  [ "$(_calls 'get configmap event-1')" -eq 0 ]
  [ "$(_event_key event-1 security_ledger)" = pending ]
  printf '189\n' >"$T/now"
  _verify_security_events
  [ "$(_calls '^verify open-event')" -eq 1 ]
  [ "$(_event_key event-1 security_ledger)" = written ]
}

@test "ledger: the verifier and the scanner write the ledger with the same text" {
  local verifier scanner
  verifier="$(sed -n '/^_ledger_write() {$/,/^}$/p' "$VERIFIER")"
  scanner="$(sed -n '/^_ledger_write() {$/,/^}$/p' "$SCANNER" | sed 's/_hub_kubectl/_hub/g')"
  [ "$(printf '%s\n' "$verifier" | wc -l)" -gt 30 ]
  [ "$verifier" = "$scanner" ]
}

@test "ledger: an event or an entry of another cluster is neither compared nor changed" {
  _new_ledger '{"CVE-A":{"cluster":"other-cluster","verified_at":"2025-01-01T00:00:00Z","fixed_by":"theirs"}}'
  _event theirs '.data["event.json"]="{\"id\":\"r\",\"cluster\":\"other-cluster\"}"'
  _register_pending_ledgers
  [ "$(_event_key theirs security_ledger)" = skipped ]
  [ "$(_register 'keys|join(",")')" = CVE-A ]
  _event ours
  _register_pending_ledgers
  [ "$(_event_key ours security_ledger)" = written ]
  [ "$(_register '[.["CVE-A"].fixed_by,.["CVE-A"].verified_at,.["CVE-B"].fixed_by]|join("|")')" = "theirs|2025-01-01T00:00:00Z|ours" ]
}

@test "ledger: a broken count of attempts does not stop the other events" {
  _new_ledger; : >"$T/replace-fails"
  _event event-1 '.data.security_ledger_attempts="1.5"'
  _event event-2 '.data.security_ledger_attempts="many"'
  _register_pending_ledgers
  [ "$(_event_key event-1 security_ledger_attempts)|$(_event_key event-2 security_ledger_attempts)" = "2|1" ]
}

@test "ledger: the clean-up never deletes a ledger, even one that looks like an old event" {
  local i
  _new_ledger
  "$REAL_JQ" '.data.service="shopping-cart-frontend"' "$LEDGER" >"$LEDGER.next" && mv "$LEDGER.next" "$LEDGER"
  for i in 1 2 3; do _event "event-$i" '.data.state="failed" | .data.security_ledger="written"'; done
  : >"$CALLS"
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  [ "$(_calls 'delete configmap event-')" -eq 2 ]
  [ "$(_calls 'delete configmap cve-ledger-')" -eq 0 ]
}
