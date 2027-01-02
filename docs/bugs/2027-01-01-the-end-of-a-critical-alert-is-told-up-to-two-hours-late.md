# The end of a critical alert is told up to two hours late

**Status:** LIVE-VERIFIED — 2027-01-02 (`a5bd6499`); CE-E1 and CE-E2 passed
**Fix commit:** `a5bd6499`
**Live evidence:** 2027-01-02 · run ce-e2-hostinger-20270102 · env ubuntu-hostinger · scenario end-of-critical-alert · commit a5bd6499 · proves fix
**Priority:** P3 (proposed; the start of an alert comes after five minutes)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** patch → v1.52.2 — operator, 2027-01-01 ("ok, let's release v1.52.1, and get v1.52.2 started" to "Do you want these four bugs in v1.52.2?")
**Intent approval words:** "approved" to "Do you approve the checks CE-E1 and CE-E2, so that Luna can build the repair for the late end of a critical alert?"; the question showed the code of the checks
**Intent approved:** operator, 2027-01-02
**Branch:** `k3d-manager-v1.52.2`
**Prior art:** `docs/bugs/2026-10-08-sms-critical-no-resolved-notification-and-untested-notify-behaviour.md` (by hand) — there the end was not told at all; here it is told late; `make find-similar-docs` had no credential, not searched

## What happened

Live check HC-E2, 2027-01-01: the test alerts ended within minutes, and the mail of the end left two hours after the first mail (the operator's mailbox). Until then the operator must think that the fault is still there.

## Cause

The route `severity = critical` in `scripts/etc/prometheus/alertmanager.yaml.tmpl` has no times of its own, so it takes those of the top: `group_interval: 2h`. Alertmanager tells a change of a group, an end or a further alert, only once in that time. So a second critical alert that joins the same group (same name, cluster and namespace) also waits up to two hours (read from the settings, not tested). The route `delivery = urgent` has `5m`.

## Change

The route `severity = critical` to `sms-critical` in `scripts/etc/prometheus/alertmanager.yaml.tmpl` gets `group_interval: 5m`, and nothing else: `group_wait` (5m) and `repeat_interval` (24h) stay those of the top. Hub and Hostinger use the same file. The route for the critical alerts of the ACG sandbox (`platform-warning`) and all warning routes stay.

What the operator notices: the end of a critical alert, and a second critical alert of the same kind, come after at most about 5 minutes, not 2 hours. An alert that goes on and off gives more messages than today, at most one in 5 minutes.

## Tests

| Test | File | Planted mistake that turns it red |
|---|---|---|
| T1 the route has exactly `group_interval: 5m`, no `group_wait`, no `repeat_interval`; the top stays 5m, 2h, 24h; the ACG route and the warning routes stay as they are | `test_alertmanager_urgent_delivery.py` (today line 38 demands that the route has no times) | 5m at the top; 5m on the ACG route |
| T2 the same by `yq`, beside "has no group_wait" | `alertmanager_urgent_delivery.bats` | the line is removed |

That an end is sent once the time has passed is proven by the tests of today with short times (`test_alertmanager_notify_behaviour.py`, `test_critical_alert_sends_to_text_and_mail_and_resolves`); they stay green.

## Contract readers

- The template is rendered by `_observability_apply_alertmanager_config` (`scripts/plugins/observability.sh`), started by `make alertmanager-config` on the hub, with `CONTEXT=ubuntu-hostinger` for Hostinger. No change there. Nothing is live before the operator runs both.
- `docs/howto/hub-offsite-watch.md:72` names the wait: changes with it.

## Acceptance

```yaml
must:
  - the end of a critical alert, and a further alert of the same group, is told after at most about five minutes, on the hub and on Hostinger
must_not:
  - the first message of a critical alert comes later than today
  - a critical alert that goes on is repeated more often than every 24 hours
  - another route changes its times
evidence:
  - id: CE-E1
    kind: offline
    proves: must 1 and all must_not in the settings, by T1 and T2, red on the settings before; the delivery tests stay green
    intent: Only the waiting time for the end of a critical alert changes, from two hours to five minutes.
  - id: CE-E2
    kind: live
    proves: must 1 on Hostinger; the operator applies the settings on both clusters, one marked test alert starts and ends, and the mail of the end leaves at most 10 minutes after the end
    intent: After a marked test alert, the mail that says "it is over" reaches you within about ten minutes.
interface:
  - none
```

Way back: the settings of the commit before, by the same command.

## Files

| File | Change |
|---|---|
| `scripts/etc/prometheus/alertmanager.yaml.tmpl` | one line |
| `scripts/tests/observability/test_alertmanager_urgent_delivery.py` | T1 |
| `scripts/tests/plugins/alertmanager_urgent_delivery.bats` | T2 |
| `docs/howto/hub-offsite-watch.md` | line 72: up to 5 minutes for a critical alert, up to 6 hours for a warning |

## Rules for the worker

- Read the files of the table first. LF line endings, no new comments in the code beyond one line where a reader would ask why, no other change.
- Run the Python file and the bats file (bash 5, and with `/bin/bash` 3.2 first on PATH). Where Docker is missing, say which tests were skipped. An assertion `[[ ]]` that is not the last line of a bats test ends with `|| false`.
- Commit message: `fix(alerts): the end of a critical alert is told after five minutes`. Report the commit.

## What not to do

- Do NOT touch a live cluster, `memory-bank/` or a file outside the table.
- Do NOT create a pull request, and do NOT skip hooks (`--no-verify`).

## Result of CE-E1, 2027-01-02

T1 and T2 pass and are red without the new line. Seven planted mistakes are caught (the line removed; 5m at the top, on the ACG route, on the route for failed jobs, on the warning route; another first wait or repeat for critical alerts). Claude added the check of the route for failed jobs. The delivery tests with a real Alertmanager in Docker ran on the M4 before the landing: 31 passed. In the landing itself Docker is not available, so they were skipped there.

## Live check CE-E2, 2027-01-02

The operator applied the settings on the hub and on Hostinger at `3da84f53`; `amtool config show` gives `group_interval: 5m` for the critical route on both. With the operator's yes, Claude sent one marked critical test alert inside the Alertmanager of Hostinger. Its first message left after 5 minutes. The alert was ended at 15:06:56Z, and the message of its end left by 15:11:28Z, 4.5 minutes later. The operator saw both mails; the text message of the start came within minutes too. No message failed.

For the next test with `amtool alert add`: give `--start` too. With only `--end`, the alert shows the end time as its start.
