# The end of a critical alert is told up to two hours late

**Status:** OPEN — captured 2027-01-01
**Priority:** P3 (proposed; the start of an alert comes after five minutes)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
**Waiting on:** spec — since 2027-01-01
**Prior art:** `docs/bugs/2026-10-08-sms-critical-no-resolved-notification-and-untested-notify-behaviour.md` (by hand) — there the end was not told at all; here it is told late; `make find-similar-docs` had no credential, not searched

## What happened

Live check HC-E2, 2027-01-01: the test alerts ended within minutes, and the mail of the end left two hours after the first mail (the operator's mailbox). Until then the operator must think that the fault is still there.

## Cause

The route `severity = critical` in `scripts/etc/prometheus/alertmanager.yaml.tmpl` has no times of its own, so it takes those of the top: `group_interval: 2h`. Alertmanager tells a change of a group, an end or a further alert, only once in that time. So a second critical alert that joins the same group (same name, cluster and namespace) also waits up to two hours (read from the settings, not tested). The route `delivery = urgent` has `5m`.

## Direction

`group_interval: 5m` for the critical route, for the hub and for Hostinger; `repeat_interval` stays at 24h. A test with the times. The sentence about the wait in `docs/howto/hub-offsite-watch.md` changes too. Then the operator applies the settings on both clusters.
