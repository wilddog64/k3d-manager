# Hermes stops saving incident evidence after three outages, because it never sees one end

**Status:** LANDED — `3ed550a2`, 2026-12-14 (Luna; checked by Claude, five planted faults caught); live once the hub is updated
**Priority:** P2
**Introduced by:** e04a6aac (v1.50.0, incident investigation child A2)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Fable)
**Waiting on:** live check — since 2026-12-14 (the next two real outages each save their own evidence)
**Prior art:** none by exact slug; semantic search not run (no hub context on m4)
**Triage:** fix now → v1.50.0 (P2, fixed as found)
**Parent:** `docs/plans/v1.50.0-autonomous-incident-investigation.md` (enabling work: children B and C build on it)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Intent approval words:** "Yes for all" (2026-12-14, to Claude's numbered list: the checks for the capture fix, B and C including the new redirect alert; an endless redirect counts as down with that alert; Hermes may read from Hostinger whether Kubernetes answers and how many apps are not ready, up to three times per outage)
**Intent approved:** operator, 2026-12-14

## Symptom

Six separate outages one day apart give three captures, then nothing (`docs/assets/2026-12-14-incident-bc-proofs.txt`, item 4).
A new outage also keeps the first outage's `incident_id`. The manual `incident-capture` command is not affected.

## Root cause

`capture_advisory` (`scripts/lib/hermes/incident_capture.py`) calls a reading healthy only when `data.verdict == "ok"`. The
real sensor returns a healthy record with empty `data` (`scripts/lib/hermes/sensors.py:572`), so every healthy reading
counts as "unknown": `ok_since` is never set, the 3600 s cooldown never starts, and the budget of three is never reset.
The module's tests use a hand-made healthy record that does carry the verdict, so they passed.

## Change

1. `scripts/lib/hermes/sensors.py`, `reachability`: the `ok` branch returns
   `record("reachability", "healthy", "public endpoints healthy", data={"verdict": "ok"})`. Nothing else changes.
2. `scripts/tests/hermes/test_hermes.py`: the assertion that the healthy record's `data == {}` becomes
   `== {"verdict": "ok"}`, with the comment `# agent-audit: allow assert-removed the healthy record now carries its verdict`.

## Tests (in `scripts/tests/hermes/test_incident_capture.py`)

Both use the real `sensors.reachability` with a fake runner that returns probe JSON. Never hand-build the record.

1. `test_separate_outages_each_get_their_own_capture`: six outages one day apart, each a failing reading at +0 and healthy
   ones at +300, +600 and +7200 s. Every failing reading returns `captured`, and the six `incident_id` values differ.
2. `test_healthy_reading_from_the_real_sensor_starts_the_cooldown`: one failure, then one healthy reading: `ok_since` equals
   the healthy reading's time. A failure 3599 s after it keeps the same `incident_id`; in a second run, a failure 3600 s
   after it has a new one.

## Contract readers

Readers of the `reachability` record's `data` (grep 2026-12-14): `incident_capture.capture_advisory` (the fix);
`bin/k3dm-hermes` `_capture_sources` (builds the same `ok` value from the status; no change) and the manual command
(`trigger.verdict` becomes `ok` instead of null; allowed by `build_bundle`); `repairs.py:152-171` (reads only failing
verdicts and `failed_hosts`; no change); `repairs._records_digest` (one constant value more; an offer made before the update and
approved after it is refused once and offered again).

## Files

- `scripts/lib/hermes/sensors.py`
- `scripts/tests/hermes/test_hermes.py`
- `scripts/tests/hermes/test_incident_capture.py`

## Acceptance

```yaml
must:
  - id: M1
    text: each separate outage gets its own captures and its own incident name, also after more than three outages
must_not:
  - id: N1
    text: a healthy reading from the real sensor must not be counted as unknown   # tests 1 and 2, red on e04a6aac
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Tests replay six separate outages through the real check. Each one saves its own evidence, where today's code stops after three. This uses made-up outages and does not show a real one on the hub."
interface:
  - "reachability record, healthy: data.verdict is ok"
```

## Definition of Done

Both tests green and red on the unfixed `sensors.py`; `scripts/tests/hermes/` green; `make lint-python` green. The coordinator adds the CHANGELOG line after landing (the file is in another open dispatch).

## What NOT to Do

Do not loosen the rule in `capture_advisory`; do not change the budget, the cooldown or any other sensor.
