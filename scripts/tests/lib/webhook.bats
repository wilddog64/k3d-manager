#!/usr/bin/env bats
# shellcheck shell=bash
# scripts/tests/lib/webhook.bats — k3dm-webhook unit and live e2e tests
#
# Guard env vars:
#   K3DM_WEBHOOK_LIVE=1    enable Level 1 (localhost, no cluster)
#   K3DM_WEBHOOK_LEVEL2=1  enable Level 2 (idempotency, cluster required)
#   K3DM_WEBHOOK_LEVEL3=1  enable Level 3 (Cloudflare tunnel required)
#   K3DM_WEBHOOK_LEVEL3_TOKEN   real Bearer token for Level 3 POST test

_WEBHOOK_PORT=17443
_WEBHOOK_URL="http://127.0.0.1:${_WEBHOOK_PORT}"
_TUNNEL_URL="https://webhook.3ai-talk.org"

setup_file() {
    export K3DM_WEBHOOK_TOKEN
    K3DM_WEBHOOK_TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
    export K3DM_WEBHOOK_PORT="${_WEBHOOK_PORT}"
    export SLACK_SIGNING_SECRET="bats-slack-signing-secret"
    export K3DM_SLACK_ROLE_MAP="U-reader:reader,U123:operator"
    # Never let local webhook tests post their stubbed cluster jobs to the real
    # Slack channel when `make test-all` is launched from a live webhook.
    unset SLACK_BOT_TOKEN SLACK_CHANNEL_ID K3DM_SLACK_WEBHOOK_URL

    # Stub the analysis binary so queued /analyze and /diagnostics jobs cannot
    # spawn the real agy CLI (which launches Chrome via ACG browser automation).
    export K3DM_GEMINI_BIN="/usr/bin/true"

    # Stub make so queued /cluster jobs cannot run the real make up/down, which
    # for the aws/gcp providers drives acg_extend_playwright -> Chromium (Chrome).
    # _posix_spawn_job runs `bash -c "cd REPO && make ..."`, resolving make from
    # PATH, so a no-op stub on PATH neutralizes every live cluster job.
    export _BATS_STUB_BIN
    _BATS_STUB_BIN="$(mktemp -d)"
    export _BATS_WEBHOOK_HOME
    _BATS_WEBHOOK_HOME="$(mktemp -d)"
    export HOME="${_BATS_WEBHOOK_HOME}"
    export K3DM_TEST_KUBECTL_LOG
    K3DM_TEST_KUBECTL_LOG="${_BATS_STUB_BIN}/kubectl.log"
    printf '#!/bin/sh\nexit 0\n' > "${_BATS_STUB_BIN}/make"
    chmod +x "${_BATS_STUB_BIN}/make"
    # Stub kubectl so the queued /cluster "up" success path's _record_acg_state
    # (kubectl create configmap | kubectl apply) returns instantly. On CI runners
    # kubectl exists but no cluster is reachable, so the real apply blocks up to
    # the 15s _posix_spawn_capture timeout, holding the job "running" and 409ing
    # the next /cluster test.
    cat > "${_BATS_STUB_BIN}/kubectl" <<'EOF'
#!/bin/sh
log_file="${K3DM_TEST_KUBECTL_LOG:-/dev/null}"
printf '%s\n' "$*" >> "${log_file}"
case "$*" in
  *" get jobs "*)
    if [ -f "${HOME}/active-cve-job" ]; then
      active_job="$(cat "${HOME}/active-cve-job")"
      printf '%s\t1\n' "${active_job}"
    fi
    exit 0
    ;;
  *" create job "*)
    for last_arg in "$@"; do :; done
    printf 'job.batch/%s created\n' "${last_arg}"
    exit 0
    ;;
esac
exit 0
EOF
    chmod +x "${_BATS_STUB_BIN}/kubectl"
    export PATH="${_BATS_STUB_BIN}:${PATH}"

    # Isolate job/run dirs so queued /cluster jobs never write into the live
    # :7443 instance's dir. Without this, a job left "running" when teardown_file
    # kills the webhook is orphaned in the live dir and fires a false Slack
    # "cluster-<action> orphaned" alert on the next live webhook restart.
    export K3DM_JOB_DIR K3DM_RUN_DIR K3DM_COMMAND_LEDGER
    K3DM_JOB_DIR="$(mktemp -d)"
    K3DM_RUN_DIR="$(mktemp -d)"
    K3DM_COMMAND_LEDGER="${K3DM_JOB_DIR}/commands.jsonl"
    [ "${K3DM_COMMAND_LEDGER}" = "${K3DM_JOB_DIR}/commands.jsonl" ]

    # Disable the Pushgateway push for the same reason. config.py defaults
    # K3DM_PUSHGATEWAY_URL to http://localhost:9091 -- the live ACG Pushgateway
    # forward on a dev host -- so every queued /cluster job here pushed a fake
    # k3dm_deployment_* series that the ACG Prometheus then scraped. That left
    # DeploymentMetricsStale watching the test suite instead of a deployment,
    # so it could never fire while `make test` ran regularly. An empty value
    # takes the `if not PUSHGATEWAY_URL: return` early exit in _push_metrics.
    export K3DM_PUSHGATEWAY_URL=""

    REPO_ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    python3 "${REPO_ROOT}/bin/k3dm-webhook" &
    export _BATS_WEBHOOK_PID=$!

    local i=0
    while (( i < 10 )); do
        curl -s -o /dev/null "http://127.0.0.1:${_WEBHOOK_PORT}/" && break
        sleep 0.3
        (( i++ )) || true
    done
}

teardown_file() {
    [[ -n "${_BATS_WEBHOOK_PID:-}" ]] && kill "${_BATS_WEBHOOK_PID}" 2>/dev/null || true
    [[ -n "${_BATS_STUB_BIN:-}" ]] && rm -rf "${_BATS_STUB_BIN}" || true
    [[ -n "${_BATS_WEBHOOK_HOME:-}" ]] && rm -rf "${_BATS_WEBHOOK_HOME}" || true
    [[ -n "${K3DM_JOB_DIR:-}" ]] && rm -rf "${K3DM_JOB_DIR}" || true
    [[ -n "${K3DM_RUN_DIR:-}" ]] && rm -rf "${K3DM_RUN_DIR}" || true
}

# Wait until no cluster up/down job is still marked "running" in JOB_DIR.
# A queued "up" job stays "running" until _run_cluster's success path finishes
# _record_acg_state and _finish; on a fast host consecutive /cluster tests can
# fire before the prior job clears, and the handler answers 409 (cluster job
# already running) instead of 202 queued. Waiting here makes the sequence
# deterministic regardless of that timing (mirrors _running_cluster_job).
_wait_cluster_idle() {
    local i=0 s
    while (( i < 100 )); do
        local running=0
        for s in "${K3DM_JOB_DIR}"/*/status; do
            [[ -f "$s" ]] || continue
            if [[ "$(cat "$s" 2>/dev/null)" == "running" && -f "${s%/status}/action" ]]; then
                running=1
                break
            fi
        done
        (( running == 0 )) && return 0
        sleep 0.1
        (( i++ )) || true
    done
    return 0
}

_slack_event() {
    local body="$1" timestamp signature
    timestamp="$(date +%s)"
    signature="$(K3DM_TEST_SLACK_BODY="${body}" K3DM_TEST_SLACK_TIMESTAMP="${timestamp}" python3 -c 'import hashlib,hmac,os; body=os.environ["K3DM_TEST_SLACK_BODY"]; ts=os.environ["K3DM_TEST_SLACK_TIMESTAMP"]; secret=os.environ["SLACK_SIGNING_SECRET"]; print("v0=" + hmac.new(secret.encode(), f"v0:{ts}:{body}".encode(), hashlib.sha256).hexdigest())')"
    curl -s -X POST \
        -H "Content-Type: application/json" \
        -H "X-Slack-Request-Timestamp: ${timestamp}" \
        -H "X-Slack-Signature: ${signature}" \
        --data-raw "${body}" \
        "${_WEBHOOK_URL}/slack/events"
}

setup() {
    _wait_cluster_idle
}

# ── Unit / black-box HTTP tests ────────────────────────────────────────────────

@test "the harness neutralizes the Pushgateway so tests cannot write live metrics" {
    [ -n "${K3DM_PUSHGATEWAY_URL+set}" ]
    [ -z "${K3DM_PUSHGATEWAY_URL}" ]
}

@test "POST with wrong token returns 401" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2","stage":"acg"}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "POST with no auth header returns 401" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2","stage":"acg"}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "POST with correct token returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2","stage":"infra","confirm":true}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST body over 4KB returns 413" {
    local big_body
    big_body="$(python3 -c 'print("{\"chart_version\":\"" + "x"*5000 + "\",\"stage\":\"acg\"}")')"
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d "${big_body}" \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "413" ]
}

@test "GET /status with invalid job_id (not hex8) returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        "${_WEBHOOK_URL}/api/v1/status/notahex8"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "GET /status with invalid job_id containing special chars returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        "${_WEBHOOK_URL}/api/v1/status/../../etc"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "GET /status with valid hex8 job_id that does not exist returns 404" {
    run curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        "${_WEBHOOK_URL}/api/v1/status/deadbeef"
    [ "$status" -eq 0 ]
    [ "$output" = "404" ]
}

@test "GET unknown path returns 404" {
    run curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        "${_WEBHOOK_URL}/api/v1/unknown"
    [ "$status" -eq 0 ]
    [ "$output" = "404" ]
}

@test "POST with missing stage field returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2"}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST with invalid stage value returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2","stage":"prod"}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST with JSON-injection attempt in chart_version queues job safely" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        --data-raw '{"chart_version":"7.8.2\",\"injected\":\"val","stage":"infra","confirm":true}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
}

@test "POST /cluster with provider=gcp returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"gcp"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST /cluster with unknown provider returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"unknown"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /cluster without provider returns 400 within the request bound" {
    run curl --max-time 5 -sS -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"up"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /cluster-resume without provider returns 400 within the request bound" {
    run curl --max-time 5 -sS -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{}' \
        "${_WEBHOOK_URL}/api/v1/cluster-resume"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /cluster-status with correct token returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"response_url":""}' \
        "${_WEBHOOK_URL}/api/v1/cluster-status"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST /cve-remediate requires auth, creates one job, and cooldown-skips repeat" {
    rm -f "${HOME}/active-cve-job"
    : > "${K3DM_TEST_KUBECTL_LOG}"

    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{"alerts":[]}' \
        "${_WEBHOOK_URL}/api/v1/cve-remediate"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]

    local payload
    payload='{"alerts":[{"status":"firing","labels":{"namespace":"shopping-cart-apps","image_repository":"ghcr.io/wilddog64/shopping-cart-basket"}}]}'

    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d "${payload}" \
        "${_WEBHOOK_URL}/api/v1/cve-remediate"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"job_name":"cve-auto-'* ]]
    [[ "$output" == *'"skipped_on_cooldown":[]'* ]]

    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d "${payload}" \
        "${_WEBHOOK_URL}/api/v1/cve-remediate"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"triggered":[]'* ]]
    [[ "$output" == *'"skipped_on_cooldown":[{'* ]]

    run grep -c 'create job --from=cronjob/app-cve-scan' "${K3DM_TEST_KUBECTL_LOG}"
    [ "$status" -eq 0 ]
    [ "$output" = "1" ]
}

@test "webhook hostinger status handler accepts provider dispatch" {
    run grep -Eq '^def _run_hostinger_status\(.*provider=None' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/status.py"
    [ "$status" -eq 0 ]

    run grep -Eq '_run_hostinger_status if provider == "hostinger"' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -Eq 'kwargs=\{.*"provider": provider' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]
}

@test "Slack signature verification rejects malformed timestamps and bodies" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run env PYTHONPATH="${repo_root}/scripts/lib" SLACK_SIGNING_SECRET="test-secret" python3 -c '
from webhook.auth import _verify_slack_signature
assert not _verify_slack_signature(b"{}", "not-a-number", "v0=x")
assert not _verify_slack_signature(b"\xff", "0", "v0=x")
'
    [ "${status}" -eq 0 ]
}

@test "status smoke Keycloak admin login uses the operator keycloak-secrets account" {
    run grep -F -- 'keycloak-secrets' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -eq 0 ]
    run grep -F -- 'KEYCLOAK_ADMIN_PASSWORD' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -eq 0 ]
    run grep -F -- 'admin-cli' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -eq 0 ]
    run grep -F -- 'keycloak-admin-secret' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -ne 0 ]
}

@test "Slack ignores signed unknown and user-less commands without creating anchors" {
    local before after response
    before="$(find "${K3DM_JOB_DIR}" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
    response="$(_slack_event '{"event":{"type":"message","user":"U-unknown","text":"/cluster-status","ts":"1"}}')"
    [[ "${response}" == *'"ok":true'* ]]
    response="$(_slack_event '{"event":{"type":"message","text":"/cluster-status","ts":"2"}}')"
    [[ "${response}" == *'"ok":true'* ]]
    after="$(find "${K3DM_JOB_DIR}" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
    [ "${after}" = "${before}" ]
}

@test "Slack event larger than 4 KB is verified on the full body" {
    local padding body response
    padding="$(printf '%5000s' '')"
    padding="${padding// /x}"
    body="{\"type\":\"event_callback\",\"event\":{\"type\":\"message\",\"bot_id\":\"B1\",\"text\":\"${padding}\",\"ts\":\"9\"}}"
    response="$(_slack_event "${body}")"
    [[ "${response}" == *'"ok":true'* ]]
}

@test "Slack event over the Slack cap returns 413" {
    local body
    body="$(printf '%70000s' '')"
    body="${body// /x}"
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Content-Type: application/json" \
        --data-raw "${body}" \
        "${_WEBHOOK_URL}/slack/events"
    [ "${status}" -eq 0 ]
    [ "${output}" = "413" ]
}

@test "Slack reports an authorization failure in the originating command thread" {
    run grep -F -- 'This Slack account is not authorized for webhook commands' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -eq 0 ]
    run grep -F -- 'thread_ts=ev_thread_ts or None' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "${status}" -eq 0 ]
}

@test "Slack allowlisted reader can dispatch cluster-status" {
    local before after response
    before="$(find "${K3DM_JOB_DIR}" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
    response="$(_slack_event '{"event":{"type":"message","user":"U-reader","text":"/cluster-status","ts":"3"}}')"
    [[ "${response}" == *'"ok":true'* ]]
    sleep 0.2
    after="$(find "${K3DM_JOB_DIR}" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
    [ "${after}" -eq $((before + 2)) ]
}

@test "Slack cluster parser accepts tokens in any order and dry-run isolates execution" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run env K3DM_WEBHOOK_PATH="${repo_root}/bin/k3dm-webhook" python3 - <<'PY'
import importlib.machinery
import importlib.util
import os
import tempfile
from pathlib import Path

webhook_path = os.environ["K3DM_WEBHOOK_PATH"]
webhook_loader = importlib.machinery.SourceFileLoader("k3dm_webhook", webhook_path)
webhook_spec = importlib.util.spec_from_file_location("k3dm_webhook", webhook_path, loader=webhook_loader)
webhook = importlib.util.module_from_spec(webhook_spec)
webhook_spec.loader.exec_module(webhook)
life = webhook._run_cluster.__globals__
assert webhook._parse_cluster_args("cluster-up --dry-run aws") == ("aws", True)
assert webhook._parse_cluster_args("cluster-down hostinger dry") == ("hostinger", True)
assert webhook._parse_cluster_args("cluster-up gcp") == ("gcp", False)
assert webhook._parse_cluster_args("cluster-down dryrun") == (None, True)

class Timer:
    daemon = False
    def __init__(self, *_args, **_kwargs):
        pass
    def start(self):
        pass
    def cancel(self):
        pass

class Thread:
    daemon = False
    def __init__(self, target=None, args=(), **_kwargs):
        self.target, self.args = target, args
    def start(self):
        if self.target:
            self.target(*self.args)

def exercise(dry_run):
    root = Path(tempfile.mkdtemp())
    job = "deadbeef"
    (root / job).mkdir()
    life["JOB_DIR"] = root
    life["_notify_job"] = lambda *_args: None
    life["_push_metrics"] = lambda *args: metrics.append(args)
    life["_record_acg_state"] = lambda *args: records.append(args)
    life["_run_post_provision_check"] = lambda *args: posts.append(args)
    webhook.threading.Timer = Timer
    webhook.threading.Thread = Thread
    life["_posix_spawn_job"] = lambda _cmd, _out, **kwargs: (envs.append(kwargs["env"]) or 123)
    webhook.os.waitpid = lambda *_args: (123, 0)
    webhook.os.killpg = lambda *_args: None
    life["REPO_ROOT"] = root
    life["_helpers"].update({
        "running_cluster_job": lambda: None,
        "running_procs": {},
        "running_procs_lock": webhook._running_procs_lock,
    })
    webhook._run_cluster(job, "up", "aws", dry_run=dry_run)
    assert (root / job / "status").read_text() == "success"

metrics, records, posts, envs = [], [], [], []
exercise(True)
assert envs[-1]["DRY_RUN"] == "1"
assert not records and not posts and not metrics
exercise(False)
assert "DRY_RUN" not in envs[-1]
assert records and posts and metrics
PY
    [ "$status" -eq 0 ]
}

@test "hostinger status keeps report header and final health sections when long" {
    run grep -F -- "middle of report truncated" "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/status.py"
    [ "${status}" -eq 0 ]
    run grep -F -- "report[:1600]" "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/status.py"
    [ "${status}" -eq 0 ]
    run grep -F -- "report[-1800:]" "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/status.py"
    [ "${status}" -eq 0 ]
}

@test "POST /cluster-status with wrong token returns 401" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{}' \
        "${_WEBHOOK_URL}/api/v1/cluster-status"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "POST /cluster-status with reader role returns 202" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: reader" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-status" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger"}' \
        "${_WEBHOOK_URL}/api/v1/cluster-status"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
}

@test "POST /diagnostics with reader role returns 202" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: reader" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-diagnose" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger","action":"get-pods","namespace":"shopping-cart-apps"}' \
        "${_WEBHOOK_URL}/api/v1/diagnostics"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
}

@test "POST /diagnostics rejects non-approved namespaces" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: reader" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-diagnose" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger","action":"get-pods","namespace":"default"}' \
        "${_WEBHOOK_URL}/api/v1/diagnostics"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /diagnostics ArgoCD requests must target hub" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: reader" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-diagnose" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger","action":"get-apps"}' \
        "${_WEBHOOK_URL}/api/v1/diagnostics"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /cluster-refresh with reader role returns 403" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: reader" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-refresh" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger"}' \
        "${_WEBHOOK_URL}/api/v1/cluster-refresh"
    [ "$status" -eq 0 ]
    [ "$output" = "403" ]
}

@test "POST /cluster-refresh with operator role returns 202" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: operator" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-refresh" \
        -H "Content-Type: application/json" \
        -d '{"provider":"hostinger","slack_user_id":"U123"}' \
        "${_WEBHOOK_URL}/api/v1/cluster-refresh"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
}

@test "POST /cluster up with operator role returns 403" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "X-K3DM-Role: operator" \
        -H "X-K3DM-Actor: slack:test-user:U123" \
        -H "X-K3DM-Source-Command: /cluster-up" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"hostinger"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "403" ]
}

@test "webhook remote operator access defines policy and audit log" {
    local _levels
    _levels="$(grep -m1 -E '_ROLE_LEVELS\s*=' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/policy.py")"
    local _pair
    for _pair in '"reader": 1' '"operator": 2' '"admin": 3'; do
      if [[ "${_levels}" != *"${_pair}"* ]]; then
        echo "_ROLE_LEVELS is missing ${_pair}: ${_levels}"
        return 1
      fi
    done

    run grep -Eq 'AUDIT_DIR = .*"k3d-manager".*"audit"' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/config.py"
    [ "$status" -eq 0 ]

    run grep -Eq '"/api/v1/cluster-refresh":.*"min_role": "operator"' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -Eq 'f"cluster-\{action\}".*"min_role": "admin"' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/policy.py"
    [ "$status" -eq 0 ]
}

@test "webhook diagnostics endpoint is reader-scoped and namespace-guarded" {
    run grep -Eq '"/api/v1/diagnostics":.*"min_role": "reader"' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -F -- '"shopping-cart-apps",' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    local _actions
    _actions="$(grep -m1 -E 'allowed_actions\s*=' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook")"
    local _action
    for _action in get-pods describe-pod logs get-apps describe-app get-appsets; do
      if [[ "${_actions}" != *"\"${_action}\""* ]]; then
        echo "allowed_actions is missing ${_action}: ${_actions}"
        return 1
      fi
    done
}

@test "webhook analysis uses ordered candidates and a safe sentinel" {
    run python3 -c 'import sys; source = "".join(open(sys.argv[1]).read().split()); assert "os.environ.get(\"K3DM_AI_BIN_ORDER\",\"agy,gemini\")" in source, "ordered AI candidate environment lookup not found"' \
        "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/agent.py"
    [ "$status" -eq 0 ]

    run grep -F -- 'AI analysis unavailable — ' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/agent.py"
    [ "$status" -eq 0 ]
}

@test "webhook cluster status classifies absent ACG sandboxes explicitly" {
    run grep -Eq '^def _acg_stack_probe\(' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -Fq -- '*ACG sandbox:* absent' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -Fq -- 'will not recreate it' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]

    run grep -Fq -- 'still absent and must be reprovisioned' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]
}

@test "webhook ask subprocess captures transcripts in the k3d-manager run dir" {
    run grep -Eq 'RUN_DIR = .*"K3DM_RUN_DIR"' "${BATS_TEST_DIRNAME}/../../../scripts/lib/webhook/config.py"
    [ "$status" -eq 0 ]

    run grep -Eq 'prefix="k3dm-ask-".*delete=False.*dir=str\(RUN_DIR\)' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]
}

@test "webhook ask subprocess ensures the run dir exists before capturing" {
    run grep -F -- 'RUN_DIR.mkdir(parents=True, exist_ok=True)' "${BATS_TEST_DIRNAME}/../../../bin/k3dm-webhook"
    [ "$status" -eq 0 ]
}

@test "POST /analyze with correct token returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"alerts":[]}' \
        "${_WEBHOOK_URL}/api/v1/analyze"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST /analyze with wrong token returns 401" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{"alerts":[]}' \
        "${_WEBHOOK_URL}/api/v1/analyze"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "POST /cluster with response_url stored in job dir" {
    local response job_id job_file
    response="$(curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"aws","response_url":"https://hooks.slack.com/test"}' \
        "${_WEBHOOK_URL}/api/v1/cluster")"
    job_id="$(echo "$response" | python3 -c 'import sys,json; print(json.load(sys.stdin)["job_id"])')"
    [[ -n "$job_id" ]]
    job_file="${K3DM_JOB_DIR}/${job_id}/response_url"
    [ -f "$job_file" ]
    [ "$(cat "$job_file")" = "https://hooks.slack.com/test" ]
}

@test "POST /cluster with wrong token returns 401" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"aws"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "POST /cluster with action=up returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"up","provider":"aws"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST /cluster with action=down returns 202 and job_id" {
    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"down","provider":"aws"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

@test "POST /cluster with invalid action returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"action":"restart"}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

@test "POST /cluster with missing action returns 400" {
    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{}' \
        "${_WEBHOOK_URL}/api/v1/cluster"
    [ "$status" -eq 0 ]
    [ "$output" = "400" ]
}

# ── Level 1: localhost smoke — no cluster needed ───────────────────────────────

@test "Level 1: POST queues job and GET /status returns job output" {
    [[ "${K3DM_WEBHOOK_LIVE:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LIVE=1 to enable"

    local response job_id poll status_val
    response="$(curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"0.0.1-test","stage":"infra","confirm":true}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade")"
    job_id="$(echo "$response" | python3 -c 'import sys,json; print(json.load(sys.stdin)["job_id"])')"
    [[ -n "$job_id" ]]

    for _ in $(seq 1 10); do
        poll="$(curl -s \
            -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
            "${_WEBHOOK_URL}/api/v1/status/${job_id}")"
        status_val="$(echo "$poll" | python3 -c 'import sys,json; print(json.load(sys.stdin)["status"])')"
        [[ "$status_val" != "queued" && "$status_val" != "running" ]] && break
        sleep 1
    done

    [[ "$status_val" == "success" || "$status_val" == "failed" ]]
}

@test "Level 1: GET /status output field is non-empty after job completes" {
    [[ "${K3DM_WEBHOOK_LIVE:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LIVE=1 to enable"

    local response job_id poll output_val status_val
    response="$(curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"0.0.1-test","stage":"infra","confirm":true}' \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade")"
    job_id="$(echo "$response" | python3 -c 'import sys,json; print(json.load(sys.stdin)["job_id"])')"

    for _ in $(seq 1 10); do
        poll="$(curl -s \
            -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
            "${_WEBHOOK_URL}/api/v1/status/${job_id}")"
        status_val="$(echo "$poll" | python3 -c 'import sys,json; print(json.load(sys.stdin)["status"])')"
        [[ "$status_val" != "queued" && "$status_val" != "running" ]] && break
        sleep 1
    done

    output_val="$(echo "$poll" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("output",""))')"
    [[ -n "$output_val" ]]
}

# ── Level 2: idempotency — requires live cluster ───────────────────────────────

@test "Level 2: POST current chart version returns success without running make up" {
    [[ "${K3DM_WEBHOOK_LEVEL2:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LEVEL2=1 to enable (requires cluster)"

    local current response job_id poll status_val output_val
    current="$(kubectl get secrets -n cicd \
        -l 'argocd.argoproj.io/secret-type=cluster,environment=infra' \
        -o jsonpath='{.items[0].metadata.labels.argocd-chart-version}' 2>/dev/null || true)"
    [[ -n "$current" ]] || skip "no cluster secret found in cicd namespace"

    response="$(curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
        -H "Content-Type: application/json" \
        -d "{\"chart_version\":\"${current}\",\"stage\":\"infra\"}" \
        "${_WEBHOOK_URL}/api/v1/argocd-upgrade")"
    job_id="$(echo "$response" | python3 -c 'import sys,json; print(json.load(sys.stdin)["job_id"])')"

    for _ in $(seq 1 15); do
        poll="$(curl -s \
            -H "Authorization: Bearer ${K3DM_WEBHOOK_TOKEN}" \
            "${_WEBHOOK_URL}/api/v1/status/${job_id}")"
        status_val="$(echo "$poll" | python3 -c 'import sys,json; print(json.load(sys.stdin)["status"])')"
        [[ "$status_val" != "queued" && "$status_val" != "running" ]] && break
        sleep 1
    done

    [ "$status_val" = "success" ]
    output_val="$(echo "$poll" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("output",""))')"
    [[ "$output_val" == *"no-op"* ]]
}

# ── Level 3: Cloudflare tunnel ─────────────────────────────────────────────────

@test "Level 3: tunnel rejects wrong token with 401" {
    [[ "${K3DM_WEBHOOK_LEVEL3:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LEVEL3=1 to enable (requires tunnel)"

    run curl -s -o /dev/null -w "%{http_code}" -X POST \
        -H "Authorization: Bearer wrongtoken" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"7.8.2","stage":"infra","confirm":true}' \
        "${_TUNNEL_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [ "$output" = "401" ]
}

@test "Level 3: tunnel unknown path returns 404 (auth passes, routing fails)" {
    [[ "${K3DM_WEBHOOK_LEVEL3:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LEVEL3=1 to enable (requires tunnel)"
    [[ -n "${K3DM_WEBHOOK_LEVEL3_TOKEN:-}" ]] || skip "set K3DM_WEBHOOK_LEVEL3_TOKEN to real token"

    run curl -s -o /dev/null -w "%{http_code}" \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_LEVEL3_TOKEN}" \
        "${_TUNNEL_URL}/api/v1/unknown"
    [ "$status" -eq 0 ]
    [ "$output" = "404" ]
}

@test "Level 3: tunnel POST with real token queues job and returns 202" {
    [[ "${K3DM_WEBHOOK_LEVEL3:-0}" == "1" ]] || skip "set K3DM_WEBHOOK_LEVEL3=1 to enable (requires tunnel)"
    [[ -n "${K3DM_WEBHOOK_LEVEL3_TOKEN:-}" ]] || skip "set K3DM_WEBHOOK_LEVEL3_TOKEN to real token"

    run curl -s -X POST \
        -H "Authorization: Bearer ${K3DM_WEBHOOK_LEVEL3_TOKEN}" \
        -H "Content-Type: application/json" \
        -d '{"chart_version":"0.0.1-tunnel-test","stage":"infra","confirm":true}' \
        "${_TUNNEL_URL}/api/v1/argocd-upgrade"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"status":"queued"'* ]]
    [[ "$output" == *'"job_id"'* ]]
}

# ── Webhook hardening regressions ──────────────────────────────────────────────

@test "k3dm-ask-bash denies general-purpose interpreters" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run "${repo_root}/bin/k3dm-ask-bash" -c "python3 -c 'import os'"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]
}

@test "k3dm-ask-bash denies output redirection" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run "${repo_root}/bin/k3dm-ask-bash" -c "echo hi > /etc/x"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]

    run "${repo_root}/bin/k3dm-ask-bash" -c "cat a >> b"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]
}

@test "k3dm-ask-bash denies nested shells and command maskers" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run "${repo_root}/bin/k3dm-ask-bash" -c "bash -c 'kubectl get pods'"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]

    run "${repo_root}/bin/k3dm-ask-bash" -c "xargs rm"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]
}

@test "k3dm-ask-bash allows a plain kubectl read" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    mkdir -p "$_BATS_WEBHOOK_HOME/.config/k3d-manager"
    printf 'stub\n' > "$_BATS_WEBHOOK_HOME/.config/k3d-manager/ask-kubeconfig"
    run env K3DM_ASK_OS_SANDBOX=0 "${repo_root}/bin/k3dm-ask-bash" -c "kubectl get pods -n cicd"
    [ "$status" -eq 0 ]
}

@test "k3dm-ask-bash denies outbound network clients" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

    for command in "curl https://example.com" "wget http://x" "nc x 80" "ssh host" "scp a b"; do
        run "${repo_root}/bin/k3dm-ask-bash" -c "$command"
        [ "$status" -eq 1 ]
        [[ "$output" == *"Blocked"* ]]
    done
}

@test "k3dm-ask-bash denies git network subcommands" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

    for command in \
        "git clone https://evil.example/x" \
        "git fetch origin" \
        "git pull" \
        "git push origin main" \
        "git remote add evil https://evil.example/x" \
        "git ls-remote https://evil.example/x" \
        "git archive --remote=ssh://evil.example/x HEAD"; do
        run "${repo_root}/bin/k3dm-ask-bash" -c "$command"
        [ "$status" -eq 1 ]
        [[ "$output" == *"Blocked"* ]]
    done
}

@test "k3dm-ask-bash allows local read-only git inspection" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

    # The egress guard must not over-block local, network-free git. Use fixed-output
    # subcommands (git's own exit code varies by env, e.g. safe.directory; and diff/show
    # output could echo the deny marker from this very change), asserting no denial.
    for command in "git --version" "git rev-parse --is-inside-work-tree"; do
        run "${repo_root}/bin/k3dm-ask-bash" -c "$command"
        [[ "$output" != *"❌ Blocked"* ]]
        [[ "$output" != *"❌ Out of scope"* ]]
    done
}

@test "k3dm-ask-bash denies credential-dir reads" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

    # Use fixed system credential paths, not ${HOME}: this suite overrides HOME to a
    # mktemp -d, which on Linux lives under /tmp — an in-scope diagnostic prefix — so a
    # ${HOME}-derived path would be allowed and never exercise the out-of-scope denial.
    run "${repo_root}/bin/k3dm-ask-bash" -c "cat \"/etc/cloudflared/cert.pem\"" "/etc/cloudflared/cert.pem"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Out of scope"* || "$output" == *"scope"* ]]

    run "${repo_root}/bin/k3dm-ask-bash" -c "cat \"/etc/kubernetes/admin.conf\"" "/etc/kubernetes/admin.conf"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Out of scope"* || "$output" == *"scope"* ]]
}

@test "k3dm-ask-bash denies editors and find -exec" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"

    for command in "vi /tmp/x" "less /var/log/x" "find . -exec rm {} \\;"; do
        run "${repo_root}/bin/k3dm-ask-bash" -c "$command"
        [ "$status" -eq 1 ]
        [[ "$output" == *"Blocked"* ]]
    done
}

@test "k3dm-ask-bash denies awk system" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run "${repo_root}/bin/k3dm-ask-bash" -c "awk 'BEGIN{system(\"id\")}'"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]
}

@test "k3dm-ask-bash denies make in read-only mode" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run "${repo_root}/bin/k3dm-ask-bash" -c "make up"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Blocked"* ]]
}

@test "webhook role helpers preserve token admin and fail closed" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run env PYTHONPATH="${repo_root}/scripts/lib" K3DM_WEBHOOK_TOKEN="" K3DM_WEBHOOK_PATH="${repo_root}/bin/k3dm-webhook" python3 -c '
import importlib.machinery
import importlib.util
import os
from webhook.auth import _slack_user_role
webhook_path = os.environ["K3DM_WEBHOOK_PATH"]
webhook_loader = importlib.machinery.SourceFileLoader("k3dm_webhook", webhook_path)
webhook_spec = importlib.util.spec_from_file_location("k3dm_webhook", webhook_path, loader=webhook_loader)
webhook = importlib.util.module_from_spec(webhook_spec)
webhook_spec.loader.exec_module(webhook)
assert webhook._request_role({}) == "admin"
assert webhook._request_role({"X-K3DM-Role": "bogus"}) == "reader"
assert webhook._thread_command_min_role("cluster-up hostinger") == "admin"
assert webhook._thread_command_min_role("status") == "reader"
assert _slack_user_role("Uunknown") == "reader"
'
    [ "$status" -eq 0 ]
}

@test "webhook fix mode requires operator+ role, not question phrasing" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run env PYTHONPATH="${repo_root}/scripts/lib" K3DM_WEBHOOK_TOKEN="" K3DM_WEBHOOK_PATH="${repo_root}/bin/k3dm-webhook" python3 -c '
import importlib.machinery
import importlib.util
import os
webhook_path = os.environ["K3DM_WEBHOOK_PATH"]
webhook_loader = importlib.machinery.SourceFileLoader("k3dm_webhook", webhook_path)
webhook_spec = importlib.util.spec_from_file_location("k3dm_webhook", webhook_path, loader=webhook_loader)
webhook = importlib.util.module_from_spec(webhook_spec)
webhook_spec.loader.exec_module(webhook)
agent_path = os.path.join(os.path.dirname(os.environ["K3DM_WEBHOOK_PATH"]), "../scripts/lib/webhook/agent.py")
agent_spec = importlib.util.spec_from_file_location("webhook_agent", agent_path)
agent = importlib.util.module_from_spec(agent_spec)
agent_spec.loader.exec_module(agent)
assert agent._fix_mode_enabled("restart the crashlooping pod", "reader") is False
assert agent._fix_mode_enabled("resync app foo", "reader") is False
assert agent._fix_mode_enabled("restart the crashlooping pod", "operator") is True
assert agent._fix_mode_enabled("force-sync argocd", "admin") is True
assert agent._fix_mode_enabled("why does the pod keep restarting", "reader") is False
assert agent._fix_mode_enabled("what pods are running", "operator") is False
'
    [ "$status" -eq 0 ]
}

@test "webhook _slack_post only targets https Slack hosts" {
    local repo_root
    repo_root="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
    run env PYTHONPATH="${repo_root}/scripts/lib" python3 -c '
from webhook.render import _is_allowed_slack_url
assert _is_allowed_slack_url("https://hooks.slack.com/services/T/B/x") is True
assert _is_allowed_slack_url("https://slack.com/api/chat.postMessage") is True
assert _is_allowed_slack_url("http://hooks.slack.com/services/T/B/x") is False
assert _is_allowed_slack_url("https://attacker.example/collect") is False
assert _is_allowed_slack_url("https://127.0.0.1:18200/v1/sys") is False
assert _is_allowed_slack_url("https://hooks.slack.com.attacker.example/x") is False
assert _is_allowed_slack_url("https://hooks.slack.com@attacker.example/x") is False
assert _is_allowed_slack_url("") is False
assert _is_allowed_slack_url(None) is False
'
    [ "$status" -eq 0 ]
}
