#!/usr/bin/env bats

setup() {
  sed '/^_load_access$/,$d' "$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh" >"$BATS_TEST_TMPDIR/functions.sh"
  . "$BATS_TEST_TMPDIR/functions.sh"
  patch_log="$BATS_TEST_TMPDIR/patches"
  event_json='{"data":{"state":"applied","service":"shopping-cart-frontend","applied_at":"2026-12-18T00:00:00Z","created_at":"2026-12-17T00:00:00Z","to_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","event.json":"{\"requested_at\":\"2026-12-17T00:00:00Z\",\"image_repository\":\"ghcr.io/wilddog64/shopping-cart-frontend\"}","targets.json":"[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"1.0\"}]","rescan_status":"ok","rescan_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","rescan_at":"2026-12-18T01:00:00Z","rescan_db_updated_at":"2026-12-18T00:00:00Z","rescan_os":"debian 13","rescan_os_pkg_results":"1","rescan_remaining.json":"[]"}}'
  _hub() {
    case "$*" in
      *'get configmap event -o json'*) printf '%s\n' "$event_json";;
      *'patch configmap'*) printf '%s\n' "$*" >>"$patch_log";;
      *) return 1;;
    esac
  }
  _app() { printf '%s\n' '{"spec":{"template":{"spec":{"containers":[{"image":"repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]}}}}'; }
}

@test "rescan verify: all targets absent from a full scan of the digest is verified_eliminated" {
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'verified_eliminated' "$patch_log"
  grep -q 'security_verified_digest' "$patch_log"
}

@test "rescan verify: another digest or pre-request scan stays pending" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data.rescan_digest="sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"')"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'pending_scan' "$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data.rescan_digest=.data.to_digest | .data.rescan_at="2026-12-16T23:59:59Z"')"
  : >"$patch_log"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'pending_scan' "$patch_log"
}

@test "rescan verify: unusable targets and stale evidence are inconclusive" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data["targets.json"]="[]"')"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'targets_empty' "$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data["targets.json"]="[{\"id\":\"CVE-2026-1234\"}]" | .data.rescan_db_updated_at="2026-12-01T00:00:00Z"')"
  : >"$patch_log"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'stale_db' "$patch_log"
}

@test "rescan verify: deadline failure alerts without touching deployment state" {
  event_json="$(printf '%s' "$event_json" | jq -c 'del(.data.rescan_status)')"
  VERIFY_NOW=1797724799 _verify_security event
  grep -q 'pending_scan' "$patch_log"
  : >"$patch_log"
  VERIFY_NOW=1797724800 _verify_security event
  grep -q 'scan_failed' "$patch_log"
  : >"$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data.rescan_status="failed" | .data.rescan_reason="execution"')"
  VERIFY_NOW=1797724800 _verify_security event
  grep -q 'scan_error:execution' "$patch_log"
  : >"$patch_log"
  VERIFY_NOW=1797900000 _verify_security event
  grep -q 'scan_failed' "$patch_log"
  run grep -q '"state"' "$patch_log"
  [ "$status" -eq 1 ]
}

@test "rescan verify: package at unchanged version remains detected" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data["rescan_remaining.json"]="[{\"id\":\"CVE-2026-9999\",\"why\":\"package_unchanged\"}]"')"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'still_detected' "$patch_log"
}

@test "rescan verify: malformed and truncated target lists are inconclusive" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data["targets.json"]="{}"')"
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'targets_malformed' "$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data["targets.json"]="[{\"id\":\"CVE-2026-1234\"}]" | .data.targets_truncated="true"')"
  : >"$patch_log"
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'target_list_truncated' "$patch_log"
}

@test "rescan verify: unreadable identity never verifies and valid identity is its control" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data.service="unknown-service"')"
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'event_unreadable' "$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data.service="shopping-cart-frontend"')"
  : >"$patch_log"
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'verified_eliminated' "$patch_log"
}

@test "rescan verify: moved workload is inconclusive and read errors leave the event unchanged" {
  _app() { printf '%s\n' '{"spec":{"template":{"spec":{"containers":[{"image":"repo@sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}]}}}}'; }
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'superseded_before_scan' "$patch_log"
  : >"$patch_log"
  _app() { return 1; }
  VERIFY_NOW=1797697627 _verify_security event
  run test -s "$patch_log"
  [ "$status" -eq 1 ]
}

@test "rescan verify: terminal results are not reevaluated and patches do not alter deployment keys" {
  event_json="$(printf '%s' "$event_json" | jq -c '.data.security_verification_state="verified_eliminated" | .data["rescan_remaining.json"]="[{\"id\":\"CVE-2026-1234\"}]"')"
  VERIFY_NOW=1797697627 _verify_security event
  run test -s "$patch_log"
  [ "$status" -eq 1 ]
  event_json="$(printf '%s' "$event_json" | jq -c 'del(.data.security_verification_state) | .data.rescan_status="failed" | .data.rescan_reason="execution"')"
  VERIFY_NOW=1797900000 _verify_security event
  sed 's/.* -p //' "$patch_log" | jq -e '.data | has("security_verification_state") and (has("state")|not) and (has("reason")|not) and (has("applied_at")|not) and (has("notify_pending")|not)'
}

@test "rescan verify: garbage collection preserves pending scans and alerts" {
  gc_json='{"items":[{"data":{"service":"shopping-cart-frontend","state":"applied","security_verification_state":"pending_scan","created_at":"2026-12-20T09:04:00Z"},"metadata":{"name":"a-pending"}},{"data":{"service":"shopping-cart-frontend","state":"failed","security_notify_pending":"true","created_at":"2026-12-20T09:03:00Z"},"metadata":{"name":"b-alert"}},{"data":{"service":"shopping-cart-frontend","state":"failed","created_at":"2026-12-20T09:01:00Z"},"metadata":{"name":"c-terminal"}},{"data":{"service":"shopping-cart-frontend","state":"failed","created_at":"2026-12-20T09:02:00Z"},"metadata":{"name":"d-terminal"}}]}'
  deleted="$BATS_TEST_TMPDIR/deleted"
  _hub() {
    case "$*" in
      *'get configmaps '*) printf '%s\n' "$gc_json";;
      *'delete configmap'*) printf '%s\n' "${*: -1}" >>"$deleted";;
      *) return 1;;
    esac
  }
  REMEDIATION_EVENT_KEEP_PER_SERVICE=1 _gc_events
  grep -q '^c-terminal$' "$deleted"
  run grep -E 'a-pending|b-alert' "$deleted"
  [ "$status" -eq 1 ]
}

@test "rescan verify: event cap and zero time budget bound selection" {
  called=0
  _hub() { printf '%s\n' 'applied||event-1' 'applied||event-2' 'applied||event-3' 'applied||event-4' 'applied||event-5' 'applied||event-6'; }
  _verify_security() { called=$((called+1)); }
  _notify_security_events() { :; }
  VERIFY_SECURITY_MAX_EVENTS=5 VERIFY_SECURITY_BUDGET_SECONDS=60 _verify_security_events
  [ "$called" -eq 5 ]
  called=0
  VERIFY_SECURITY_BUDGET_SECONDS=0 _verify_security_events
  [ "$called" -eq 0 ]
}

@test "rescan verify: failure alert is skipped in off mode and posted once when enabled" {
  notify_json='{"items":[{"metadata":{"name":"alert-one"},"data":{"security_notify_pending":"true","service":"shopping-cart-frontend","security_verification_reason":"no_scan_within_deadline","to_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","applied_at":"2026-12-18T00:00:00Z"}}]}'
  notify_patches="$BATS_TEST_TMPDIR/notify-patches"
  posts=0
  _hub() { case "$*" in *'get configmaps '*) printf '%s\n' "$notify_json";; *'patch configmap'*) printf '%s\n' "$*" >>"$notify_patches";; *) return 1;; esac; }
  _notify_post() { posts=$((posts+1)); return 0; }
  CVE_REMEDIATION_NOTIFY=off _notify_security_events
  grep -q 'security_notify_pending.*skipped' "$notify_patches"
  : >"$notify_patches"
  CVE_REMEDIATION_NOTIFY=failures K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/secret _notify_security_events
  [ "$posts" -eq 1 ]
  grep -q 'security_notify_pending.*sent' "$notify_patches"
}


@test "rescan verify: unknown database date, end-of-life OS, empty OS and malformed result are inconclusive" {
  local field value reason db_epoch
  while IFS='|' read -r field value reason; do
    event_json="$(printf '%s' "$event_json" | jq -c --arg f "$field" --arg v "$value" '.data[$f]=$v')"
    : >"$patch_log"
    VERIFY_NOW=1797697627 _verify_security event
    grep -q "$reason" "$patch_log"
    run grep -q 'verified_eliminated' "$patch_log"
    [ "$status" -eq 1 ]
    event_json='{"data":{"state":"applied","service":"shopping-cart-frontend","applied_at":"2026-12-18T00:00:00Z","created_at":"2026-12-17T00:00:00Z","to_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","event.json":"{\"requested_at\":\"2026-12-17T00:00:00Z\",\"image_repository\":\"ghcr.io/wilddog64/shopping-cart-frontend\"}","targets.json":"[{\"id\":\"CVE-2026-1234\",\"package\":\"pkg\",\"installed_version\":\"1.0\"}]","rescan_status":"ok","rescan_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","rescan_at":"2026-12-18T01:00:00Z","rescan_db_updated_at":"2026-12-18T00:00:00Z","rescan_os":"debian 13","rescan_os_pkg_results":"1","rescan_remaining.json":"[]"}}'
  done <<'CASES'
rescan_db_updated_at||db_age_unknown
rescan_os_eosl|true|os_unsupported
rescan_os||os_unsupported
rescan_os_pkg_results|0|os_unsupported
rescan_remaining.json|{}|scan_result_malformed
CASES
  db_epoch="$(_event_epoch 2026-12-18T00:00:00Z)"
  : >"$patch_log"
  VERIFY_NOW=$((db_epoch+259200)) _verify_security event
  grep -q 'verified_eliminated' "$patch_log"
  : >"$patch_log"
  VERIFY_NOW=$((db_epoch+259201)) _verify_security event
  grep -q 'stale_db' "$patch_log"
}

@test "rescan verify: a missing deployment is workload_missing" {
  _app() { printf ''; return 0; }
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'workload_missing' "$patch_log"
  _app() { printf '%s\n' '{"spec":{"template":{"spec":{"containers":[{"image":"repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]}}}}'; }
  : >"$patch_log"
  VERIFY_NOW=1797697627 _verify_security event
  grep -q 'verified_eliminated' "$patch_log"
}

@test "rescan verify: selection takes only applied events without a terminal result" {
  selected="$BATS_TEST_TMPDIR/selected"
  : >"$selected"
  _hub() { printf '%s\n' 'applied||one' 'applied|pending_scan|two' 'applied|verified_eliminated|three' 'applied|still_detected|four' 'applied|scan_failed|five' 'applied|inconclusive|six' 'promotion_requested||seven'; }
  _verify_security() { printf '%s\n' "$1" >>"$selected"; }
  _notify_security_events() { :; }
  _verify_security_events
  [ "$(cat "$selected")" = "$(printf 'one\ntwo')" ]
}

@test "rescan verify: scan_failed queues the alert and the same run posts it" {
  patches="$BATS_TEST_TMPDIR/state-patches"
  posts="$BATS_TEST_TMPDIR/posts"
  : >"$patches"; : >"$posts"
  event_json="$(printf '%s' "$event_json" | jq -c 'del(.data.rescan_status)')"
  _hub() {
    case "$*" in
      *'get configmap event -o json'*) printf '%s\n' "$event_json";;
      *'get configmaps '*jsonpath*) printf 'applied||event\n';;
      *'get configmaps '*'-o json'*) printf '%s\n' "{\"items\":[{\"metadata\":{\"name\":\"event\"},\"data\":$(printf '%s' "$event_json" | jq -c '.data')}]}";;
      *'patch configmap'*) printf '%s\n' "$*" >>"$patches"; patch="${9}"; event_json="$(printf '%s' "$event_json" | jq -c --argjson p "$patch" '.data += $p.data')";;
      *) return 1;;
    esac
  }
  _app() { printf '%s\n' '{"spec":{"template":{"spec":{"containers":[{"image":"repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]}}}}'; }
  _notify_post() { printf '%s\n' "$1 $2" >>"$posts"; return 0; }
  VERIFY_NOW=1797724800 CVE_REMEDIATION_NOTIFY=failures K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/secret _verify_security_events
  grep -q 'security_notify_pending.*true' "$patches"
  [ "$(wc -l <"$posts" | tr -d ' ')" -eq 1 ]
  [ "$(printf '%s' "$event_json" | jq -r '.data.security_notify_pending')" = sent ]
  [ -n "$(printf '%s' "$event_json" | jq -r '.data.security_notified_at')" ]
  _verify_security_events
  [ "$(wc -l <"$posts" | tr -d ' ')" -eq 1 ]
}

@test "rescan verify: a failing Slack post is retried five times and then given up" {
  notify_json='{"items":[{"metadata":{"name":"alert-one"},"data":{"security_notify_pending":"true","service":"shopping-cart-frontend","security_verification_reason":"no_scan_within_deadline","to_digest":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","applied_at":"2026-12-18T00:00:00Z"}}]}'
  notify_patches="$BATS_TEST_TMPDIR/notify-patches"; : >"$notify_patches"; posts=0
  _hub() { case "$*" in *'get configmaps '*) printf '%s\n' "$notify_json";; *'patch configmap'*) printf '%s\n' "$*" >>"$notify_patches"; patch="${9}"; notify_json="$(printf '%s' "$notify_json" | jq -c --argjson p "$patch" '.items[0].data += $p.data')";; *) return 1;; esac; }
  _notify_post() { posts=$((posts+1)); return 1; }
  export K3DM_SLACK_WEBHOOK_URL=https://hooks.slack.test/secret CVE_REMEDIATION_NOTIFY=failures
  local i pending
  for i in 1 2 3 4; do
    _notify_security_events
    pending="$(printf '%s' "$notify_json" | jq -r '.items[0].data.security_notify_pending')"
    [ "$pending" = true ]
  done
  _notify_security_events
  [ "$(printf '%s' "$notify_json" | jq -r '.items[0].data.security_notify_pending')" = failed ]
  [ "$posts" -eq 5 ]
  _notify_security_events
  [ "$posts" -eq 5 ]
  run grep -q 'security_notified_at' "$notify_patches"
  [ "$status" -eq 1 ]
  run grep -qF "$K3DM_SLACK_WEBHOOK_URL" "$notify_patches"
  [ "$status" -eq 1 ]
  run _notify_security_events
  [ "$status" -eq 0 ]
  run grep -qF "$K3DM_SLACK_WEBHOOK_URL" <<<"$output"
  [ "$status" -eq 1 ]
}

@test "rescan verify: the script runs the security phase after the notices and before garbage collection" {
  script="$BATS_TEST_DIRNAME/../../etc/argocd/platform-ops/cve-remediation-verify.sh"
  stub="$BATS_TEST_TMPDIR/kubectl"; state="$BATS_TEST_TMPDIR/event.json"; log="$BATS_TEST_TMPDIR/patches"
  printf '%s\n' "$event_json" >"$state"; : >"$log"
  cat >"$stub" <<'SH'
#!/bin/sh
case "$*" in
  *'get secret cluster-ubuntu-hostinger -o jsonpath={.data.server}'*) printf '%s' "$TEST_SERVER_B64";;
  *'get secret cluster-ubuntu-hostinger -o jsonpath={.data.config}'*) printf '%s' "$TEST_CONFIG_B64";;
  *'get configmaps '*"jsonpath={range .items[*]}{.data.state} {.metadata.name}"*) printf 'applied event\n';;
  *'get configmaps '*"jsonpath={range .items[*]}{.data.state}|{.data.security_verification_state}"*) printf 'applied||event\n';;
  *'get configmaps '*'-o json'*) cat "$EVENT_STATE";;
  *'get configmap event -o json'*) cat "$EVENT_STATE";;
  *'get deploy frontend'*'-o json'*) printf '%s\n' '{"spec":{"template":{"spec":{"containers":[{"image":"repo@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]}}}}';;
  *'patch configmap event '*)
    printf '%s\n' "$*" >>"$PATCH_LOG"
    patch="$9"
    jq --argjson p "$patch" '.data += $p.data' "$EVENT_STATE" >"$EVENT_STATE.tmp" && mv "$EVENT_STATE.tmp" "$EVENT_STATE"
    ;;
  *) exit 0;;
esac
SH
  chmod +x "$stub"
  run env PATH="$BATS_TEST_TMPDIR:$PATH" KUBECTL_BIN="$stub" EVENT_STATE="$state" PATCH_LOG="$log" \
    TEST_SERVER_B64="$(printf '%s' 'https://192.0.2.1:6443' | base64)" \
    TEST_CONFIG_B64="$(printf '%s' '{"bearerToken":"test-token"}' | base64)" \
    APP_KUBECONFIG_TMPDIR="$BATS_TEST_TMPDIR" VERIFY_NOW=1797697627 /bin/sh "$script"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.data.security_verification_state' "$state")" = verified_eliminated ]
  [ -s "$log" ]
}

@test "rescan verify: a pending reason is written once" {
  event_json="$(printf '%s' "$event_json" | jq -c 'del(.data.rescan_status)')"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'waiting_for_scan' "$patch_log"
  event_json="$(printf '%s' "$event_json" | jq -c '.data.security_verification_state="pending_scan" | .data.security_verification_reason="waiting_for_scan"')"
  : >"$patch_log"
  VERIFY_NOW=1797555600 _verify_security event
  run test -s "$patch_log"
  [ "$status" -eq 1 ]
  event_json="$(printf '%s' "$event_json" | jq -c '.data.rescan_status="failed" | .data.rescan_reason="timeout"')"
  VERIFY_NOW=1797555600 _verify_security event
  grep -q 'last_scan_failed:timeout' "$patch_log"
}


@test "rescan verify: skipped alert does not write a sent timestamp" {
  notify_json='{"items":[{"metadata":{"name":"alert-skipped"},"data":{"security_notify_pending":"true","service":"shopping-cart-frontend"}}]}'
  notify_patches="$BATS_TEST_TMPDIR/skipped-patches"; : >"$notify_patches"
  _hub() { case "$*" in *'get configmaps '*) printf '%s\n' "$notify_json";; *'patch configmap'*) printf '%s\n' "$9" >>"$notify_patches";; *) return 1;; esac; }
  CVE_REMEDIATION_NOTIFY=off _notify_security_events
  grep -q '"security_notify_pending":"skipped"' "$notify_patches"
  run grep -q 'security_notified_at' "$notify_patches"
  [ "$status" -eq 1 ]
}
