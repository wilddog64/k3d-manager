# test_project_legacy_open_history fails from 2026-12-17 UTC: fixed commit dates fall out of the real-clock 30-day window

**Status:** LANDED — `35722737` (in the plans-line-luna land, correction round 1); verified by Claude 2026-12-16: pre-fix (base test) red, mutants DB-N1 (pin removed) and DB-N2 (legacy bugs_dir ignored) red, file 165/165 green; evidence ~/.local/share/k3d-manager/evidence/2026-12-16-plans-line-luna-verify.txt
**Fix commit:** 35722737
**Priority:** P1 (proposed; Neon classifies) — red on the release branch head and on every land or CI run that collects `scripts/tests/bin/test_vectordb_bug_metrics.py`; no workaround except deselecting the test, which needs the operator
**Classified:** P1 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-16 — agrees: "deterministically fails on the release branch head and blocks every CI or land run collecting `test_vectordb_bug_metrics.py` with no allowed workaround"
**Introduced by:** `0c27b830` (v1.45.0, the test was added there)
**Should have been caught by:** review (a test with fixed commit dates asserted against a window computed from the real clock)
**Introducing change reviewed:** unknown
**Prior art:** docs/plans/v1.43.14-bug-open-history-from-git.md (0.739) — read: the plan that added the 30-day history, not a report of this failure; next four 0.72x hits are unrelated dashboard bugs. Exact-slug and identifier passes (`test_project_legacy_open_history`, `date bomb`): none.

## What happened

On m4, 2026-12-16 17:30 PST (2026-12-17 01:30 UTC), while verifying dispatch `plans-line-luna`, the focused pytest run
gave `1 failed, 213 passed`. The failure also reproduces on the release branch head `ff8f1f0e` with no worker change:

```
$ env -i HOME=... PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin python3 -m pytest -q \
    scripts/tests/bin/test_vectordb_bug_metrics.py::test_project_legacy_open_history
E   assert 'priority="P2",date="2026-11-17"} 0' in 'k3dm_bug_open_history{repo="dirused",priority="P0",date="2026-11-18"} 0\n...date="2026-12-17"} 0\n...'
1 failed
```

The test (`scripts/tests/bin/test_vectordb_bug_metrics.py:1973-2006`) commits its fixtures at fixed dates
2026-11-17 and 2026-11-18, calls `metrics._publish_registry_bugs(root, "HEAD")`, and asserts rows for those two dates.
`_publish_registry_bugs` reaches `_bug_open_history(root, docs_ref, repo=name, bugs_dir=bugs_dir)`
(`bin/k3dm-vectordb-metrics:1329`) without `now`, so the window is the 30 days ending today by the real clock
(`:191`, `:197-198`). From 2026-12-17 UTC the window starts at 2026-11-18 and the 11-17 row no longer exists; from
12-18 UTC the 11-18 rows go too. The worker passed the same test earlier on 12-16 UTC, which is why its report shows 0
failures.

Every other open-history test passes `now=` explicitly (for example `:1708`), so only this one is affected.

## Fix spec (rev 1, 2026-12-16, Claude)

**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch` · **Release:** v1.51.0 (bug fix; no plan slot)
**Intent approved:** operator, 2026-12-16
**Intent approval words:** "approved" (DB-E1 as written)
**Approval:** operator 2026-12-16, "go with your recommendation (a)": the pin rides in dispatch `plans-line-luna` as correction round 1 (same file, one dispatch per file); this bug is fixed by that land

### Change

Test-only. In `test_project_legacy_open_history`, pin the clock that the history window uses: wrap
`metrics._bug_open_history` with `monkeypatch.setattr` so a call without `now` gets
`now=datetime(2026, 11, 20, 12, 0, tzinfo=timezone.utc)` (an explicit `now` from the caller still wins). Keep every
existing assertion unchanged. No production change.

### What NOT to do

- Do not change `bin/k3dm-vectordb-metrics` (the real clock is correct in production).
- Do not delete, loosen or re-date the assertions, and do not freeze `datetime` for the whole module (other code in
  `_publish_registry_bugs` reads the clock too).
- Do not touch any other test.

### Files

| File | Change |
|---|---|
| `scripts/tests/bin/test_vectordb_bug_metrics.py` | the pin inside `test_project_legacy_open_history` only |

### Contract readers

None: no shared contract changes (test-only).

### Tests (each by this name)

1. `test_project_legacy_open_history` (existing, now clock-pinned): passes today and with the pinned window.

### Acceptance

```yaml
must:
  - id: DB-1
    text: The legacy open-history test gives the same result on any calendar date.
must_not:
  - id: DB-N1
    text: The test depends on today's date.   # red on pre-fix today (2026-12-17 UTC); mutant: remove the pin -> red
  - id: DB-N2
    text: The pin hides a real regression in the legacy history rows.   # mutant: legacy bugs_dir ignored in _publish_registry_bugs (P2 on 11-18 becomes 0) -> red with the pin in place
evidence:
  - id: DB-E1
    proves: [DB-1, DB-N1, DB-N2]
    kind: offline
    intent: "On my Mac, Claude shows the bug-history test now passes no matter what today's date is, and still fails if the history it checks is actually wrong."
    command: by Claude on m4 - pytest scripts/tests/bin/test_vectordb_bug_metrics.py (bash env -i), pre-fix red, both mutants
interface:
  - scripts/tests/bin/test_vectordb_bug_metrics.py::test_project_legacy_open_history
```

### Dispatch conflict (for the operator)

`plans-line-luna` (exited, not landed) also edits `scripts/tests/bin/test_vectordb_bug_metrics.py`, and only one open
dispatch may hold a file. That land is blocked by this same failure, so a separate dispatch cannot start until
plans-line lands, and plans-line cannot land until this is fixed. Options are in the operator card.
