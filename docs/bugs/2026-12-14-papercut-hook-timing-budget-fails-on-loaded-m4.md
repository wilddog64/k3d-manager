# Paper-cut hook timing test fails on a loaded m4 and blocks lands

**Status:** OPEN — fix spec rev 2, 2026-12-19 (Claude; review `docs/reviews/2026-12-19-papercut-timing-neon.md`); intent approved 2026-12-19, dispatched
**Priority:** P1 — operator 2026-12-16 ("approved"): blocks every land and every push of the release branch from m4 (pre-push fast gate); was P3
**Waiting on:** fix running — since 2026-12-19
**Approval:** operator 2026-12-16, "approved": one-off `K3DM_PAPERCUT_BUDGET_MS=80` for the plans-line-luna land and for the push of `35722737`; fix spec next (budget the hook's own cost: subtract a bare `python3 -I -S -c pass` start measured in the same test)
**Branch:** k3d-manager-v1.51.0
**Implementer:** Luna; **Verifier:** Claude
**Intent approval words:** "yes" (operator, 2026-12-19, to "Do you approve this check for the speed test fix, so Luna can start building it?"; PT-E1)
**Intent approved:** operator, 2026-12-19
**Introduced by:** 9be208c4
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `make find-similar-docs` (not run: vector store unavailable, kube context missing); exact-slug glob — none above threshold

## Symptom

`scripts/tests/bin/test_papercut_hook.py::test_settings_templates_and_budget` asserts that the median of ten hook
process starts is under 40 ms (`budget_ms = 40.0`, line 273; assert at line 286). On m4 at load average about 5
(2026-12-14 19:05 PST; a `k3dm-dispatch-metrics` run at ~95% CPU), medians measured 40.1, 40.6, 40.9, 41.2 and
43.1 ms (the last under `nice -n 15`). The pre-fix base `8e92f5ce` fails the same way, so no code change is involved.
It refused two land attempts of `papercut-git-pattern-luna` (the CodeQL fix for release PR #173).

## Cause

The budget times whole Python process startup, which tracks machine load, with no headroom over the measured idle
cost (about 39–41 ms). `K3DM_PAPERCUT_BUDGET_MS` exists as an override but changing it in a land gate needs the
operator.

## Options (for triage)

- Keep the 40 ms intent but measure the best of N runs instead of the median, or subtract a baseline of a bare
  `python3 -I -S -c pass` start measured in the same test.
- Raise the default budget with a written reason.

## Recurrence

2026-12-16 18:0x-18:1x PST, m4: refused both land attempts of `plans-line-luna` (fast gate after rebase onto
`k3d-manager-v1.51.0`; the dispatch's own `--test` gate passed). Medians 45.2 ms (land under `nice -n 15`, load ~6.4,
`k3dm-dispatch-metrics` at ~95% CPU) and 50.5 ms (retry at normal priority after the metrics run exited, load ~5.7).
The fast gate runs `hub_deploy.bats` (148 s) in the same gate, so the timing test now cannot pass on m4 during a land.
Third and fourth refused lands overall; Claude proposes raising this to P2 (blocks every land with no workaround but an
operator-approved `K3DM_PAPERCUT_BUDGET_MS` override).

## Measured (Claude, m4, 10 cores, 2026-12-19, other builds running)

Ten pairs per row, hook start and bare start (`python3 -I -S -B -c 'import sys; sys.stdin.buffer.read()'`) in turn. Medians over repeated runs, lowest to highest:

| How the test ran | Hook | Bare start | Difference | Hook / bare |
|---|---|---|---|---|
| normal | 24.4-26.2 ms | 9.0-9.5 ms | 15.3-16.7 ms | about 2.7 |
| 10 and 20 busy processes beside it | 26.2-29.0 ms | 9.0-10.7 ms | 17.0-19.7 ms | about 3 |
| `nice -n 15`, with and without 20 busy processes | 25.4-26.8 ms | 9.2-9.6 ms | 16.0-17.0 ms | 2.72-2.77 |
| `taskpolicy -b` (macOS runs it on the slow cores) | 100.6-116.7 ms | 34.2-38.3 ms | 68.4-77.9 ms | 2.89-3.14 |

So the time depends on which cores macOS picks, not on the load alone. Subtracting a bare start, the direction approved on 2026-12-16, would **not** hold: the difference grows four times as well. The ratio holds.
Not measured: the ratio on the CI runners. The rule below therefore never makes CI stricter than it is today.

## Change

`scripts/tests/bin/test_papercut_hook.py::test_settings_templates_and_budget` only:

1. In each of the ten rounds also time one bare start (command above, same interpreter, same input, `capture_output=True, env=env`), right after the hook start, and assert that it exits 0 with no output.
2. New helper `_within_budget(hook_ms, bare_ms, budget_ms)`, two lists of ten: true when the median hook time is under `budget_ms` (40 as today), **or** when the median of the ten ratios hook / bare is under 4.0.
   It first asserts that both lists have the same length, are not empty, and that every bare time is above 0.
   On an idle m4 a ratio of 4.0 is about 38 ms, so the limit for the hook itself stays what it was.
3. The failure message shows both medians, the ratio and both lists. `K3DM_PAPERCUT_BUDGET_MS` keeps working for the first rule.

## Files

- `scripts/tests/bin/test_papercut_hook.py`

## New test

`test_budget_rule_follows_machine_speed` (pure numbers, no process): hook 25 / bare 9.4: pass; 105 / 35: pass (slow cores, **red with the current rule**); 45 / 9.4: fail; 160 / 35: fail; 38 / 5: pass (under 40 ms); nine times 105 / 35 and once 500 / 35: pass; lists of different length, empty lists, a bare time of 0: assertion error.

Mutants for the verifier: PT-a the ratio rule always true, red on the new test; PT-b a hook that starts Python two more times, run normally and under `taskpolicy -b`: `test_settings_templates_and_budget` red both times.

## Known limits (Neon, accepted)

- On slow cores a fixed extra wait of about 15 to 35 ms passes; it fails on fast cores, where CI and normal runs are.
- A `K3DM_PAPERCUT_BUDGET_MS` below 40 no longer tightens the test while the ratio is under 4.0. Nobody sets one.

## Contract readers

- `K3DM_PAPERCUT_BUDGET_MS`: only this test (`:273`). The fast gate and `land` run the test; they do not change.

## Rules

`make lint-python` clean. The other tests of the file pass unchanged. No change outside `## Files`.

## What NOT to Do

- Do not change the hook, the 40 ms, the fast gate or the number of rounds. No skip, no retry, no check of the load. Do not commit with `--no-verify`. No PR.

## Definition of Done

- [ ] The whole test file green normally, under `nice -n 15` and under `taskpolicy -b`; lint clean; report the three outputs.

## Acceptance

```yaml
must:
  - id: M1
    text: The timing test passes for today's hook on fast and on slow cores.
must_not:
  - id: N1
    text: A hook that became clearly slower still passes.
    red_on_prefix: guard; mutants PT-a and PT-b red
  - id: N2
    text: The test fails because the machine is slow or busy.
    red_on_prefix: the case 105 / 35 is red with the current rule
evidence:
  - id: PT-E1
    proves: [M1, N1, N2]
    kind: offline
    how: "the test file three ways on m4 (normal, nice -n 15, taskpolicy -b), the new test, mutants PT-a and PT-b, then CI green"
    intent: "Claude shows that this speed test passes for the current hook even when m4 runs it on its slow cores, and still fails when the hook itself gets much slower, so it no longer blocks merges by accident."
interface:
  - "pytest scripts/tests/bin/test_papercut_hook.py"
```
