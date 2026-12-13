Astra (gpt-6.3-astra), blind review of rev 1 at d942aa5f, 2026-12-12; links turned into plain text

# Verdict — NOT READY

The dispatched spec is a **blind, read-only review**. I applied all seven proposed changes in scratch copies under `$TMPDIR`, leaving the worktree unchanged.

The proposed fix passes all 504 Hermes tests, and all 16 mutants produce the expected failures. Additional offline sequences exposed approval and notification defects that block dispatch.

## BLOCKING

### 1. An expired button can execute a renewed proposal

**Evidence:** Proposed `bin/k3dm-hermes:408–413`, `scripts/lib/hermes/repairs.py:399–413`.

The drain checks the nonce before re-sampling. The re-sample can replace an expired proposal with a fresh proposal carrying the same action ID. `approve()` then executes the replacement without another nonce comparison.

I reproduced this with an active incident, an expired R8 proposal, missing drift data and recovery during approval sampling.

```text
active incident, expired at drain: executed
prior revision on disk: executed
changed pod at approval: executed
```

This violates N4 and undermines the revision and records-digest guarantees.

**Fix:** Preserve the original approval-bound proposal through re-sampling. Reject expired proposals before sampling and validate the original nonce, revision, command and digest against fresh readings. Apply the same protection to CLI approval.

### 2. Cleared and superseded proposals retain working buttons

**Evidence:** Proposed `bin/k3dm-hermes:357–369`, `scripts/lib/hermes/repairs.py:352–370,399–415`.

Reconciliation is skipped during active incidents. It also evaluates the repair key without checking whether the pending command still matches the current target.

```text
cleared then recurrent during incident, original button: executed
run 7 -> 8, pending: 2 shown: 1
run 7 returns, original button: executed
```

An R4 proposal for a superseded CI run can survive alongside its replacement. Its old button becomes usable again when the original run returns.

**Fix:** Reconcile on every normal poll, including active incidents. Retire superseded action IDs and invalidate the previous nonce when a confirmed fault clears. Keep approval re-samples non-withdrawing.

### 3. R2 can execute with missing substrate data

**Evidence:** Current `scripts/lib/hermes/repairs.py:119–125,268`, proposed `repairs.py:342–349`.

R2 accepts `data_layer != "degraded"`, which includes `"unknown"`. `fault_state()` checks the precondition before checking unknown readings.

```text
data_layer unknown: r2 executed
```

This contradicts N2 and the assertion that R2 requires a healthy substrate.

**Fix:** Require healthy data-layer status for R2. Add standalone, resolve and approval tests for missing substrate data. Preserve R1's deliberately unknown-based precondition as an explicit exception.

### 4. The change modifies automatic R5 execution policy

**Evidence:** Proposed `scripts/lib/hermes/repairs.py:388–390,480–492`, current `docs/guides/hermes.md:146–153`, fix spec lines 927 and 1057.

The new attempt cleanup also resets the opt-in automatic Kine guard outside an incident.

```text
opt-in r5, no incident, bad/healthy/bad runs: 2
```

The policy question says R5 requires a human press. Existing code permits automatic execution when enabled. The proposed attempt reset changes when that automatic action can repeat.

**Fix:** Separate automatic guard attempt tracking from human-approved repairs, preserving its existing behavior until the operator explicitly approves a change. Correct policy question 4 and the evidence intent.

### 5. A failed notification can disappear permanently

**Evidence:** Proposed `bin/k3dm-hermes:283–291,357–383`.

Closing events remove proposals before delivery succeeds. Failed incident cards containing non-standalone repairs have no reliable retry path. Standalone retries during an active incident also claim that no incident is open.

```text
closing delivery failed, next polls: [None, None]
failed r4 post, retries: [None, None, None]
standalone retry in active incident: Hermes repair available, no incident open True
```

**Fix:** Retain undelivered notifications until successfully posted or explicitly superseded. Generate the message from actual incident state. Add failed-delivery controls for closing, incident and resolved cards.

### 6. Mutant M6 violates the hermetic gate

**Evidence:** `scripts/tests/hermes/test_approvals.py:164–173`, `scripts/tests/hermes/conftest.py:122–173`, fix spec lines 919 and 979.

Removing the nonce check allows the existing stale-nonce test to enter real sensor sampling.

```text
Hermes hermetic guard hits: 2
Failed: real Slack transport reached in test: k3dm_hermes._slack_relay_probe, k3dm_hermes._slack_relay_probe
Failed: sensitive child tool reached in Hermes test: curl
2 failed, 502 passed, 1 error in 141.19s (0:02:21)
```

The guards blocked the sensitive calls. The test also logged network errors from CI sampling.

I verified a scratch-only correction that makes `_run_cycle` fail immediately if a stale approval reaches sampling.

```text
2 passed, 17 deselected in 0.96s
Hermes hermetic guard hits: 0
```

With M6 applied to that correction:

```text
1 failed, 1 passed, 17 deselected in 0.58s
Hermes hermetic guard hits: 0
```

**Fix:** Permit this third existing test to change. Preserve its assertions and add the fail-fast sampling stub.

## SHOULD

- **Resolve can miss a newly eligible repair.** Proposed `bin/k3dm-hermes:358–364` calls `propose()` only when an earlier proposal was kept. I reproduced a newly eligible R8 receiving “Nothing to approve” at resolve. Evaluate current eligibility independently of the previous pending set.
- **Missing-data text can contradict itself.** `scripts/lib/hermes/correlator.py:42–56` derives missing sensors from incident contributors. An R7 resolve reported `No data: none` followed by `Cannot confirm cleared` because Vault was unknown. Include missing repair dependencies in the message.
- **Upgrade behavior is overstated.** Fix spec line 1068 promises replacement cards for legacy proposals. With R4 and R8 pending during an active incident, only R8 was reannounced. Specify how previously announced non-standalone proposals regain working buttons.
- **One response can remove other buttons.** `workers/slack-relay/index.js:302–308,354–359` replaces the entire Slack message on approval or denial. A multi-repair card can lose its remaining buttons while those proposals stay marked announced. Account for this in the delivery design.
- **The pre-fix evidence overstates coverage.** New tests 7 and 8 fail before exercising attempt retention because the standalone card is absent. Test 6 fails on the missing `STANDALONE` name. Retain the mutants and add independently reachable regression scenarios.

## What I would cut

Remove the redundant `incident_nonce` fallback and the unused first-announcement return value reserved for future text messaging. Keep the per-proposal nonce, explicit reconciliation and unchanged human approval checks.

## What checked out

- The original drift → CI red → CI green → approval replay passes.
- Ordinary standalone drift posts once after successful delivery.
- Withdrawn proposals reject old and foreign nonces in the supplied scenarios.
- An unchanged proposal survives escalation, and a duplicate approval is rejected.
- R7 correctly refuses approval while Vault is unknown.
- The two modified existing approval tests retain their execution, deletion and reporting assertions.

## Gate output

### Pre-fix tests

```text
FFFFFFFFFFFF                                      [100%]
Hermes hermetic guard hits: 0
12 failed in 1.52s
```

Full pre-fix output (`/tmp/astra.NvBzcGv2/pre.log`)

### Exact proposed fix

```text
python3 -m pytest -q scripts/tests/hermes
........................................................................ [ 14%]
........................................................................ [ 28%]
........................................................................ [ 42%]
........................................................................ [ 57%]
........................................................................ [ 71%]
........................................................................ [ 85%]
........................................................................ [100%]
Hermes hermetic guard hits: 0

504 passed in 112.81s (0:01:52)
```

The initial scratch run lacked an architecture fixture and reported `1 failed, 503 passed`. Restoring the unchanged fixture resolved it.

### Mutants

All expected named tests went red. All mutations were restored and verified against the exact proposed files.

| Mutant | Actual pytest output | Guard hits |
|---|---|---:|
| M1 | 6 failed, 498 passed | 0 |
| M2 | 2 failed, 502 passed | 0 |
| M3 | 6 failed, 498 passed | 0 |
| M4 | 4 failed, 500 passed | 0 |
| M5 | 1 failed, 503 passed | 0 |
| M6 | 2 failed, 502 passed, 1 error | **2** |
| M7 | 1 failed, 503 passed | 0 |
| M8 | 2 failed, 502 passed | 0 |
| M9 | 1 failed, 503 passed | 0 |
| M10 | 1 failed, 503 passed | 0 |
| M11 | 2 failed, 502 passed | 0 |
| M12 | 3 failed, 501 passed | 0 |
| M13 | 1 failed, 503 passed | 0 |
| M14 | 1 failed, 503 passed | 0 |
| M15 | 4 failed, 500 passed | 0 |
| M16 | 1 failed, 11 passed | 0 |

### Additional offline sequences

```text
Hermes hermetic guard hits: 0
2 passed in 1.69s

Hermes hermetic guard hits: 0
1 passed in 2.10s
```

These diagnostic probes completed successfully and produced the counterexamples above.

### Broader gates

`make test`

```text
scripts/tests/tripwire.sh ./scripts/k3d-manager test all
running under bash version 5.3.20(1)-release
1..2430
[tripwire] blocked 519 call(s) to host tools; none reached a real binary:
make: *** [test] Error 1
```

Counted **2,370 passed, 41 failed, 19 skipped**. Failures included webhook loopback tests, the fast-gate timeout, hub-data path resolution and password-bundle tests.

Full BATS output (`/tmp/astra.NvBzcGv2/test.log`)

`make test-pytest`

```text
Agent docs check passed
[make] pytest (pytest suites)
collected 4065 items
Hermes hermetic guard hits: 0
= 232 failed, 3798 passed, 5 skipped, 143 warnings, 30 errors in 1374.28s (0:22:54) =
[tripwire] blocked 8 call(s) to host tools; none reached a real binary:
make: *** [test-pytest] Error 1
```

The broader scratch suite encountered sandbox socket restrictions and incomplete repository fixtures. No Hermes tests failed in this run. I cannot certify the broader gates as green.

Full pytest output (`/tmp/astra.NvBzcGv2/pytest3.log`)

`make lint-python`

```text
All checks passed!
```

Touched Python files checked separately with Ruff:

```text
All checks passed!
```

`_agent_audit`

```text
audit=0
```

ShellCheck was inapplicable because the proposed changes contain no shell files.

## Changed files

**None in the working tree.** `git status --short` returned empty.

The proposed implementation, diagnostic probes, mutants and gate logs remain exclusively under `/tmp/astra.NvBzcGv2/`. No worktree changes were staged, committed or pushed. The repository's `memory-bank/` was not read or modified.
