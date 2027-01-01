# The hub webhook gave no health answer for five hours overnight, then recovered

**Status:** LIVE-VERIFIED — `b87256fa` on `k3d-manager-v1.52.1`, 2026-12-29 (Luna; verified by Claude: WD-E1, 14 of 14 planted errors caught, red on the code before)
**Live evidence:** 2026-12-31 · run webhook-late-hub-20261231 · env hub-m5 · scenario webhook-answers-but-health-report-is-late · commit 055df245 · proves fix
**Live evidence detail:** The repair reached the hub in the evening of 2026-12-29. On 2026-12-30 Slack said once "k3dm webhook is up, but its health report is late, empty or not readable for 30+ min"; no "webhook DOWN" came after the repair (the last one is from before it). The webhook log of the hub has 140 lines "health report slow" of 2026-12-31 (UTC), which name the slow parts: products about 44 s and logins about 65 s. WD-E2 is shown.
**Fix commit:** b87256fa
**Priority:** P2 (proposed: Slack buttons can stop for hours; `make restart-webhook` is the workaround; it recovered)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-27 — agrees: "Intermittent five-hour webhook outage with unknown cause; recovered and workaround exists via restart, but needs incident capture."
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2026-12-29 ("yes") (was: carry → v1.52.0, groom 2026-12-27)
**Introduced by:** unknown
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Intent approved:** standing approval, 2026-12-29
**Intent approval words:** all four points hold: one commit undoes it; no live system is touched by the build; no new choice about access, secrets, money or data loss; it repairs this recorded bug
**Prior art:** `docs/bugs/2026-10-26-webhook-unresponsive-minimal-diagnosis-recovery.md` (closed, cause never found) — read; similarity search not run (Keychain locked)

## What happened

- 2026-12-20 23:47 PST, Slack: "Hermes: k3dm webhook DOWN (no health for 2 polls). Try: make restart-webhook"
- 2026-12-21 04:54 PST, Slack: "Hermes: k3dm webhook recovered"
- 2026-12-21 05:25 PST, Claude from m4: the public address answers 401, so it is reachable.

Nobody is known to have restarted it. The page comes from `scripts/lib/hermes/pager.py`: all webhook sensors must be `unknown` two times.

## Cause (found 2026-12-29, Claude, read-only, from the logs of the hub)

**The webhook was not down.** Times in UTC, 2026-12-21; the message said DOWN from 07:47 to 12:54.

| Measured | Result |
|---|---|
| `GET /` in the log of the webhook, 07:40 to 12:50 | 475 answers, each within 1 ms |
| `/api/v1/health`, before 07:30 | 18 to 24 s |
| `/api/v1/health`, 07:30 to 12:40 | 159 to 230 s, always status 200 |
| Time limit of Hermes for that answer | 90 s (`bin/k3dm-hermes:176`) |
| Sensors at `unknown` for the whole time | only `eso` and `data_layer`; each asks for that report |

`pager.health_events` and `repairs._unknown_webhook` take "both sensors unknown" as "the webhook is down" (`repairs` also wants "source unavailable" in both texts). A late answer looks the same. So the message was wrong,
and the repair R1 (restart the webhook) was offered for a program that worked. It is not rare: on 2026-12-22, 24, 27 and 28 single answers took more than 90 s too.

**Not known:** which part of the health report was slow. The parts run one after the other (only the endpoints among themselves in parallel), and the log has only the total. Part 3 below makes the next time tell it.

## Change

1. **`bin/k3dm-hermes`**, `_run_cycle`: when `eso` and `data_layer` are both `unknown`, ask the webhook once: `GET http://<webhook_host>/`, no token, time limit 5 s. Any HTTP answer, also 401 or 404,
   is an answer; a refused connection, a time-out or any other error is none. The result goes as `data["webhook_answers"]` (true or false) into both records, each time as a new dictionary, never by a change in place.
   The question stands **before** `if not withdraw_on_resolve: return`, so that the sample at an approval (`_sample`) has the same data as the offer; else each approval of R1 is refused as "sensor records changed". In every other case nothing is asked and nothing is added.
2. **`scripts/lib/hermes/repairs.py`**, `_unknown_webhook`, and **`scripts/lib/hermes/pager.py`**, `health_events`: down only when neither of the two records has `webhook_answers` equal to `True`. Missing counts as down, as today.
   - New, own key `webhook-late` in the pager: both unknown and the webhook answers, for `SENSOR_UNKNOWN_CYCLES` polls: `Hermes: k3dm webhook is up, but its health report is late, empty or not readable for 30+ min`; at the end `Hermes: k3dm webhook health report is back`.
   - The end message comes only when at least one of the two sensors is no longer `unknown`. While both are unknown and the webhook does not answer, the late page and its count stay as they are: no end message, no new page after one missed answer.
   - An offer of R1 that is still open is withdrawn at the first poll in which the webhook answers (`repairs.propose`; `_reading_matches` skips unknown sensors and would keep it).
   - A change from down to late sends the recovery of "down": it is true then.
3. **`scripts/lib/webhook/smoke.py`**, `_smoke_test_services`: measures its parts with `time.monotonic` (`endpoints` with the check of the paused monitoring and of the Pushgateway, `products`, `eso`, `hub_eso`, `data_layer`, `logins`; together they are the total). When the total is over 60 s, one log line by `get_logger("webhook.smoke").warning` with the total and the seconds of each part:
   `health report slow total=161 endpoints=8 products=30 …`. Names and numbers only: no address, no detail text. The `quick` way logs nothing. The second `import time` inside the function goes.
4. **`docs/guides/hermes.md`**: the sentence "reads it as the webhook is down", the row of R1 (:72) and the table of the pager (:638, with the new message) get the new condition.

## Files

| File | Change |
|---|---|
| `bin/k3dm-hermes` | the question, the two records |
| `scripts/lib/hermes/pager.py` | down or late |
| `scripts/lib/hermes/repairs.py` | `_unknown_webhook` |
| `scripts/lib/webhook/smoke.py` | times of the parts |
| `scripts/tests/hermes/test_pager.py` | tests 1, 2 |
| `scripts/tests/hermes/test_repairs.py` | test 3 |
| `scripts/tests/hermes/test_hermes.py` | tests 4, 5 |
| `scripts/tests/hermes/conftest.py` | `K3DM_HERMES_WEBHOOK_HOST` is `127.0.0.1:9` for all tests, so that none asks a live webhook |
| `scripts/tests/bin/test_webhook_health_parts.py` | new, test 6 |
| `docs/guides/hermes.md` | three places |

The changelog line is written by Claude at the landing, so that builds can run side by side.

## Contract readers

- `data` of the records `eso` and `data_layer`: writers `scripts/lib/hermes/sensors.py`, now also `bin/k3dm-hermes`. Readers of `data`: the correlator, `repairs._records_digest` (the reason for the place of the question) and `_publish_status` with `vulnerability-inventory-exporter.yaml`, which ignores unknown keys. The worker checks the list by grep.
- `pager_open`, `pager_streaks`: written and read only in `pager.py`; one more key.
- `_unknown_webhook`: read by `_r1_precondition` and `_update_r1_debounce`.

## Tests

1. Both unknown and `webhook_answers` true: 20 polls, never DOWN; the late message once, at poll 6; the end message once. 2. False, and missing: DOWN at poll 2, as today (control). From down to late: the recovery once, no second DOWN. From late to down: DOWN at poll 2 of it and no "is back"; one missed answer in between: no message at all; a sensor that is known again: "is back" once. 3. `_unknown_webhook` and `_r1_precondition`: true with false or missing, false with true. `propose` with an open R1 and then an answer: the offer is gone at that poll; without an answer: `propose`, then `approve` with the real `_sample`: not refused.
4. By `_run_cycle`, once with `withdraw_on_resolve=False`: both records have the key, and the dictionary given in is unchanged. With a real local HTTP server in the test: answer 401, 404, 200 → true; closed port, and a server that accepts and stays silent → false, within 6 s (time limit as a parameter, short in the test). 5. Only one sensor unknown, or none: the server gets no question at `/`. 6. A part made slow by a fake clock: one line with total and all parts; 59 s: no line; `quick`: no line; an address, a token and a detail text put into the results are not in the line, and the line has only `health report slow` and `name=number`.

## Acceptance

```yaml
must:
  - a webhook that answers is never called down, however late its health report is
  - a webhook that does not answer is still called down after 2 polls
  - a slow health report leaves a line that names the slow part
must_not:
  - the restart of the webhook is offered while the webhook answers
  - a late health report stays unsaid for longer than the other sensors at unknown
  - an address, a token or a detail text stands in the new log line
evidence:
  - id: WD-E1
    kind: offline
    proves: all must and must_not, by tests 1 to 6
    intent: Hermes says "down" only when the webhook really does not answer, and no longer tells you to restart a program that works.
  - id: WD-E2
    kind: live
    proves: must 1 and 2 on the hub, read-only, after the deploy of v1.52.1; the third must when the next slow report comes
    intent: After the update the hub shows no false message, and the next slow report tells us its cause.
interface:
  - record data key webhook_answers (bool, only on eso and data_layer, only when both are unknown)
```
