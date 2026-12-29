#!/bin/sh
# notify.sh — send email and/or PagerDuty alert from inside the CVE scan CronJob.
#
# Usage:
#   notify.sh info    "Title" "Message body"
#   notify.sh warning "Title" "Message body"
#   notify.sh critical "Title" "Message body"
#
# Severity mapping:
#   info     → email only
#   warning  → email + PagerDuty trigger
#   critical → email + PagerDuty trigger
#
# Credentials (all optional — missing = skip that channel):
#   SENDGRID_API_KEY       — SendGrid v3 API key
#   NOTIFICATION_EMAIL     — recipient email address
#   NOTIFICATION_FROM      — sender email address (default: argocd-cve@k3d-manager)
#   PAGERDUTY_ROUTING_KEY  — PagerDuty Events API v2 routing/integration key

set -eu

umask 077
work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT
_sendgrid_key="${SENDGRID_API_KEY:-}"
_pagerduty_key="${PAGERDUTY_ROUTING_KEY:-}"
unset SENDGRID_API_KEY PAGERDUTY_ROUTING_KEY
SEVERITY="${1:-info}"
TITLE="${2:-[k3d-manager] notification}"
MESSAGE="${3:-no message}"
_log() { echo "[notify] $*"; }
if ! command -v curl >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  [ -z "$_sendgrid_key" ] || [ -z "${NOTIFICATION_EMAIL:-}" ] || _log "Email not sent: curl or jq is missing"
  [ "$SEVERITY" = info ] || [ -z "$_pagerduty_key" ] || _log "PagerDuty not sent: curl or jq is missing"
  exit 0
fi
NOTIFICATION_FROM="${NOTIFICATION_FROM:-argocd-cve@k3d-manager}"

if [ -n "$_sendgrid_key" ] && [ -n "${NOTIFICATION_EMAIL:-}" ]; then
  printf 'Authorization: Bearer %s\n' "$_sendgrid_key" > "$work/sendgrid_hdr"
  _PAYLOAD="$(jq -cn --arg email "$NOTIFICATION_EMAIL" --arg from "$NOTIFICATION_FROM" --arg title "$TITLE" --arg message "$MESSAGE" \
    '{personalizations:[{to:[{email:$email}]}],from:{email:$from},subject:("[k3d-manager] " + $title),content:[{type:"text/plain",value:$message}]}')"
  _STATUS="$(printf '%s' "$_PAYLOAD" | curl -s -o /dev/null -w "%{http_code}" -X POST "https://api.sendgrid.com/v3/mail/send" \
    --header "@$work/sendgrid_hdr" -H "Content-Type: application/json" --data-binary @- 2>/dev/null)" || _STATUS="000"
  if [ "$_STATUS" = "202" ]; then _log "Email sent to ${NOTIFICATION_EMAIL} (${SEVERITY})"; else _log "Email failed: HTTP ${_STATUS}"; fi
else
  _log "Email skipped: SENDGRID_API_KEY or NOTIFICATION_EMAIL not set"
fi

if [ "${SEVERITY}" != "info" ] && [ -n "$_pagerduty_key" ]; then
  _PD_SEVERITY="warning"
  [ "${SEVERITY}" = "critical" ] && _PD_SEVERITY="critical"
  printf '%s' "$_pagerduty_key" | jq -Rsc --arg title "$TITLE" --arg message "$MESSAGE" --arg severity "$_PD_SEVERITY" \
    '{routing_key:.,event_action:"trigger",payload:{summary:$title,source:"k3d-manager-oci",severity:$severity,custom_details:{message:$message}}}' > "$work/pd_body"
  _PD_STATUS="$(curl -s -o /dev/null -w "%{http_code}" -X POST "https://events.pagerduty.com/v2/enqueue" \
    -H "Content-Type: application/json" --data-binary "@$work/pd_body" 2>/dev/null)" || _PD_STATUS="000"
  if [ "$_PD_STATUS" = "202" ]; then _log "PagerDuty triggered (${_PD_SEVERITY})"; else _log "PagerDuty failed: HTTP ${_PD_STATUS}"; fi
elif [ "${SEVERITY}" != "info" ]; then
  _log "PagerDuty skipped: PAGERDUTY_ROUTING_KEY not set"
fi
