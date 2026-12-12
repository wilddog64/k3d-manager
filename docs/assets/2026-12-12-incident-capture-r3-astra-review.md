## Review verdict

| Spec | Verdict |
|---|---|
| Parent design | READY WITH FIXES |
| A1 — evidence capture | READY WITH FIXES |
| A2 — Hermes wiring | NOT READY |

I built both children in an isolated scratch copy, exercised their tests, and ran all 26 specified mutants. The worktree remains unchanged, as required by the read-only review brief.

## BLOCKING

### B1. The 400-second timing guarantee is false

**Evidence:** A2 lines 16, 50, 156 and 198. Parent lines 93–101. `bin/k3dm-hermes:784–867,1017–1023`.

`_poll_cycle` calls `_refresh_index` before `_run_cycle`. That refresh includes two fetches with 60-second timeouts, a possible 120-second status check and an indexing command with a 900-second timeout.

The proposed capture block also uses the timestamp taken before that work. Consequently, capture timestamps can precede the actual reading considerably, and two captures can occur less than 900 real seconds apart.

**Fix:** Timestamp the capture immediately after reachability completes. Remove the 400-second upper bound unless the probe is moved ahead of the index refresh and other preceding work is bounded. Add a simulated slow-refresh test.

### B2. A2 test 5 contradicts the prescribed implementation

**Evidence:** A2 lines 47–57, 79 and 173–174.

The prescribed block always calls `capture_advisory`. Test 5 wraps that function and requires zero calls when disabled.

Actual failure:

```text
AssertionError: assert ('capture' not in
['reachability', 'capture', 'eso', 'argocd', ...])
```

**Fix:** Check `incident_capture.enabled(os.environ)` before invoking the advisory, or change the observation point to the source factory if the intended guarantee is zero collection work. The former passed the scratch test.

### B3. A2 test 6 does not reliably simulate an import failure

**Evidence:** A2 lines 49 and 80.

Setting `sys.modules["hermes.incident_capture"] = None` leaves the already-imported module available as an attribute of `hermes`. The prescribed import succeeded.

```text
AssertionError: assert '' ==
'[k3dm-hermes] incident capture skipped: ImportError\n'
```

Removing the cached package attribute as well produced `ModuleNotFoundError`.

**Fix:** Remove both cached references and assert `ModuleNotFoundError`, or inject an explicit `ImportError` through a narrowly scoped import stub. The first approach passed all four failure cases and the positive control.

### B4. Post-write retention failures disappear

**Evidence:** A1 lines 28, 61, 63, 93 and 162.

The mandatory M5 anchor silently discards exceptions from post-write pruning. The state contract requires a `prune_warning`.

I injected a pruning failure with 20 existing captures and fresh daily maintenance state.

```text
post-write prune failure captured 21 None
```

The write succeeded, 21 directories remained, and no warning was recorded.

**Fix:** Provide a mechanism for post-write pruning failures to reach advisory state. Add a test for this failure and amend M5 accordingly. Describe retention as a target subject to filesystem failures, with observable warnings.

### B5. Published evidence can contain partial hostnames

**Evidence:** A2 lines 28–30, 76 and 162. `scripts/lib/hermes/records.py:19–24`, `scripts/lib/hermes/sensors.py:550–555`.

The normalized record truncates evidence at 200 characters. A configured hostname can be 253 characters. A syntactically valid listed host was cut mid-name.

```text
evidence length 200 includes entire allowed name False partial length 171
```

This violates the guarantee that every hostname in evidence is listed or `<unlisted>`.

**Fix:** Build the evidence string using complete hostnames that fit the available space. Add a long-host and multi-host boundary case to tests 1 and 2.

## SHOULD

| Finding | Evidence and concrete fix |
|---|---|
| Persisted counters lack range validation | A1 lines 55, 63, 79, 156. A persisted `captures=-2` produced five successful captures before `budget`. Validate counter ranges, timestamps and incident identifiers, including correctly typed invalid values. |
| Retention behavior contradicts its fixture | A1 lines 61 and 75. Removing the recognized files before discovering extra content violates the requirement that the directory remain untouched. Inspect directory contents before unlinking anything. |
| A2 omits other capture callers | `bin/k3dm-hermes:333,1189,1192`. Approval processing also invokes `_run_cycle`, without `state_path`. Document whether those readings should consume capture budget and test the selected behavior. |
| A2 N6 has no behavioral red proof | A2 lines 181–188. The manual command runs the existing public probe, which calls curl at `bin/public-endpoint-probe:142`. Scope the prohibition to additional capture commands and add a source-adapter guard test. |
| A2 pre-fix predictions are inaccurate | A2 lines 73–76 and 98. Tests 1 and 2 encounter missing `configured_hosts` before their behavioral assertions. Record the actual failures and rely on the mutants for behavioral proof. |
| Parent interface is stale | Parent line 196 specifies `<incident_id>/bundle-<n>.json`. Both children specify `cap-<UTC>[-n]/bundle.json`. Update the parent interface. |

## Gate output

### A1

```text
.................... [100%] Hermes hermetic guard hits: 0
20 passed in 1.13s
```

All 17 mutants matched their specified failing test names after isolating test 9’s second scenario in a separate scratch root.

| Mutant | Failing test numbers | Failed / passed |
|---|---|---|
| M1 | 7 | 1 / 19 |
| M2 | 5 | 1 / 19 |
| M3 | 6 | 1 / 19 |
| M4 | 6 | 1 / 19 |
| M5 | 8 | 1 / 19 |
| M6 | 8 | 1 / 19 |
| M7 | 10 | 1 / 19 |
| M8 | 9, 11 | 3 / 17 |
| M9 | 9, 10, 11 | 4 / 16 |
| M10 | 2 | 1 / 19 |
| M11 | 3 | 1 / 19 |
| M12 | 11 | 1 / 19 |
| M13 | 13 | 1 / 19 |
| M14 | 9 | 1 / 19 |
| M16 | 4 | 1 / 19 |
| M17 | 4 | 1 / 19 |
| M18 | 1, 13 | 2 / 18 |

Initially M2 also failed test 9 because the second scenario reused the same root and timestamp. Specify separate roots to make the exact failure matrix reproducible.

### A2

Pre-fix:

```text
11 failed, 1 passed, 169 deselected in 0.92s
Hermes hermetic guard hits: 0
```

Literal implementation:

```text
FAILED test_run_cycle_captures_first_before_other_sensors_and_repairs
FAILED test_run_cycle_survives_capture_failure[import]
2 failed, 10 passed, 169 deselected in 0.84s
```

After the scratch corrections described in B2 and B3:

```text
12 passed, 169 deselected in 0.85s
Hermes hermetic guard hits: 0
```

All nine mutants were run against both the literal implementation and the corrected baseline. The corrected results were:

| Mutant | Failing test numbers | Failed / passed |
|---|---|---|
| A-M1 | 1, 2 | 2 / 10 |
| A-M2 | 1, 2 | 2 / 10 |
| A-M3 | 3 | 1 / 11 |
| A-M4 | 4 | 1 / 11 |
| A-M5 | 4 | 1 / 11 |
| A-M6 | 5 | 1 / 11 |
| A-M7 | 6 | 4 / 8 |
| A-M8 | 7 | 1 / 11 |
| A-M9 | 8 | 1 / 11 |

### Regression and lint

```text
118 passed in 7.58s
Hermes hermetic guard hits: 0

1..1
ok 1 public-endpoint-probe lists each hostname once

make lint-python
All checks passed!

make docs-check
python3 scripts/docs-regen.py --check

check-doc-links: 1 file(s) OK

_agent_audit
exit 0
```

The 118 cases covered A1, Slack sensors and the existing reachability debounce regression. An initial regression run had one missing-guide failure, and lint found an unused import in my scratch mutant runner. Both were corrected before rerunning.

**Gate limitations:** Documentation checks covered the scratch subset. I did not run the complete repository documentation scan, full Hermes suite, `make test`, `make test-pytest`, or live host-status tests because those paths include prohibited review material, Git mutations in fixtures or network activity. No shell implementation files changed, so ShellCheck was inapplicable. No live proof was attempted.

## What checked out

- The two-child split is practical, with A1 preceding A2.
- Facts-only log extraction removes the previous need to scrub copied log text.
- Exclusive directory allocation, private permissions, parsed retention ordering, bounded log scanning and ordinary cooldown behavior passed.
- The connector and launchd mappings agree with the existing probe interfaces.
- Excluding `hosts` from repair digests preserves R2 and R3 approvals while retaining verdict and failed-host checks.
- The remaining deployment evidence and operator policy decisions are appropriately outstanding.

**Changed files in the supplied worktree:** None. `git status --short` and `git diff --stat` were empty. No staging, commit, push, or memory-bank access occurred.