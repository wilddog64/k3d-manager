# Astra review: Hermes repair offers, children A and B, rev 2

**Reviewer:** Astra (gpt-6.3-astra, codex, read-only run). **Date:** 2026-12-12. Saved as received; Claude reran the A1 sequence (old button runs after the pods changed) and it reproduces; the other sequences were not rerun one by one.

| Child | Verdict |
|---|---|
| A — Approval binding and lifetime | **NOT READY** |
| B — Resolve and offer behaviour | **NOT READY** |

Both proposed implementations pass their full offline suites. Additional sequences exposed failures in both children, including an old approval executing against changed readings.

I followed the review brief's read-only Rules. All implementation and testing took place in scratch copies under `$TMPDIR`. The dispatched worktree remains clean.

## Child A

### BLOCKING A1 — Normal polling defeats approval binding

**Evidence:** `bin/k3dm-hermes:1022,1039` on the base, proposed `scripts/lib/hermes/repairs.py:384–400`, proposed `bin/k3dm-hermes:315–324`.

The normal poll refreshes proposals before draining approvals. `propose()` replaces the records digest while retaining the nonce. Consequently, `_approve_bound()` copies the refreshed proposal instead of the proposal originally shown.

I reproduced this with r8. The operator sees drifted pod A, a normal poll observes pod B, then the original button executes against B.

```text
A changed digest True same nonce True old press executed
B changed pods old press executed
```

The new changed-readings test bypasses the intervening normal poll.

**Fix:** Preserve the approved snapshot across ordinary polls. When the material records digest changes, invalidate the previous offer and issue a fresh nonce and card. Add a regression test that follows the production poll-before-drain ordering.

### BLOCKING A2 — Cleared and superseded offers revive when A lands alone

**Evidence:** proposed `bin/k3dm-hermes:275–287`, `scripts/lib/hermes/repairs.py:374–400`.

A retains pending proposals that cease to qualify outside a resolve. If the condition returns before expiry, the old nonce is reused. The same happens when a CI target changes from run 7 to 8 and back to 7.

```text
A clear-return old press executed
CI 7-8-7 old press executed
```

This contradicts the standalone safety claim and M3.

**Fix:** Move invalidation of cleared and superseded offers into A. Keep notification decisions in B. Alternatively, require both children to land together.

### SHOULD A3 — Pre-fix evidence and relay lifetime are overstated

**Evidence:** child A spec lines 718–732, 1013–1015, 1092. `workers/slack-relay/index.js:303–306`.

The supplied r9 pre-fix test stops at the missing nonce comparison. It never demonstrates the claimed deploy-ref execution. I separately verified the underlying defect.

```text
deploy moved before drain executed
deploy moved before drain refused: deploy-ref-moved
```

The relay's 3,600-second TTL starts when the approval is written to KV. It does not expire a Slack button one hour after the card was posted.

**Fix:** Separate the deploy-ref refusal test from nonce rotation. Correct the pre-fix evidence and relay lifetime wording. Also qualify the child A Risk statement at line 7 for automatic r5.

## Child B

### BLOCKING B1 — Retried resolved cards can contradict current state

**Evidence:** proposed `bin/k3dm-hermes:339–354,418–428,1185–1188`.

The outbox stores old text and action IDs. Retry looks up current pending entries without rechecking eligibility, nonce or whether the message remains true.

I reproduced three cases.

```text
retry under unknown buttons 1 still pending text True
unknown Vault retry ['r7-8d401b43']
returned pending True last post Nothing to approve True
```

The second case violates N7. The third reproduces the original misleading resolution through the retry path.

A partial delivery also repeats a successfully posted repair.

```text
partial resolve delivered [['r5-a7c4218f'], ['r5-a7c4218f'], ['r6-634cb426']]
```

**Fix:** Store individually undelivered notifications with their offer identity. Rebuild or discard them against current readings before retrying. Never retry successful siblings or attach buttons to unconfirmed entries.

### BLOCKING B2 — Attempt tracking loses real fault transitions

**Evidence:** proposed `scripts/lib/hermes/repairs.py:133–137,364–371,402–412,444–445`.

Human attempts are cleared only outside an active incident or at resolve. A fault can genuinely clear and return during an unrelated ongoing incident, leaving its repair permanently suppressed.

Conversely, an unknown reading interrupts r3's sustained-history predicate. Its first returning degraded reading is classified as cleared, allowing another attempt without a healthy reading.

```text
clear-return in incident True pending False told ineffective ['r8']
r3 degraded -> unknown -> degraded twice: offered again True
```

**Fix:** Evaluate human fault recovery on every normal poll. Separate evidence of actual recovery from eligibility debounce and missing history. Preserve the automatic r5 exception.

### BLOCKING B3 — Automatic r5 can execute silently or leave dead buttons

**Evidence:** proposed `bin/k3dm-hermes:416–437,458–467`, `scripts/lib/hermes/repairs.py:546–563`.

Automatic execution happens after proposals are constructed. The pending entry is removed, but the event still carries its buttons. Approval re-sampling can also execute automatic r5 and discard the resulting notification.

```text
auto runs 1 buttons 1 pending False
resample commands ['kubectl', 'bin/k3dm-hostnet-drift'] auto reported False
```

Pre-upgrade automatic attempts lack `automatic_attempts`. The new cleanup can therefore classify them as human attempts and allow another automatic execution before resolve.

```text
legacy auto runs before resolve 2
```

**Fix:** Restrict automatic execution to normal polls, remove executed proposals before composing cards, and reconstruct outstanding automatic attempts from the existing audit during upgrade. Test all three sequences.

### SHOULD B4 — Unconfirmed offers lose their lapse notification

**Evidence:** proposed `bin/k3dm-hermes:286–291,422–423`.

Resolve sets `announced=False` for an unconfirmed repair. Lapse notification requires `announced=True`. A previously shown offer that remains unknown until expiry therefore disappears silently.

```text
post-resolve lapse posts 0 pending 0
```

**Fix:** Use `announced_at` to establish whether the operator has ever seen the offer. Track the need for a return card separately.

### SHOULD B5 — Approval re-sampling can consume an incident opening

**Evidence:** proposed `bin/k3dm-hermes:410–416,466–467`, `scripts/lib/hermes/correlator.py:19–30`.

A second sensor becoming degraded during approval re-sampling opens an incident in persistent state. Its event is discarded. The next ordinary poll sees an already-open incident and produces no opening notification.

```text
resample press executed active True next event None
```

The known limit describes missed resolves but omits missed openings.

**Fix:** Separate approval validation from persistent incident transitions, or preserve undelivered incident events for the normal poll.

### SHOULD B6 — The card contract contradicts its tests

**Evidence:** child B spec lines 765–777, 1648–1660 and proposed `bin/k3dm-hermes:427–440`.

N3 prohibits posting the same repair card again when an incident opens. The supplied test explicitly requires the original nonce and buttons on the second message.

An r4 that first qualifies at resolve also receives buttons with no incident active.

```text
r4 first card resolved False ['r4-9acfddad']
```

**Fix:** Define whether an incident summary may repeat existing buttons and whether a newly eligible r1/r4 may first appear at resolve. Align the tests, guide and acceptance wording with that decision.

## What checked out

- Direct approval binding rejects expired proposals and changes discovered during the approval re-sample.
- Foreign, missing and stale Slack nonces are rejected.
- r2 requires a healthy data layer.
- The ordinary high-impact rotation and low-impact lifetime controls pass. A revision change invalidates the original nonce.
- The ordinary drift → CI red → CI green → approval replay succeeds.
- The normal standalone allowlist, straightforward withdrawal, and separate-message posting behave as designed.
- The changed stale-nonce fixture is hermetic. The existing pinned approval-resample test still detects B25.
- The other `interactive_blocks` caller's cloud approval suite passes.

I would cut the cached resolved-message replay design and the claim that A is independently landable. I would retain the approval snapshot, per-offer nonce, healthy-data-layer requirement, and separate repair messages.

## Gate output

Applied the exact code blocks against `b26a46940cb69319b7a51f496def672c23ba5603`, A first and B on top.

### Child A

```text
$ python3 -m pytest -q scripts/tests/hermes
........................................................................ [ 13%]
........................................................................ [ 27%]
........................................................................ [ 40%]
........................................................................ [ 54%]
........................................................................ [ 68%]
........................................................................ [ 81%]
........................................................................ [ 95%]
.........................                                                [100%]Hermes hermetic guard hits: 0

529 passed in 86.60s (0:01:26)

$ ruff check bin/k3dm-hermes scripts/lib/hermes scripts/tests/hermes
All checks passed!
```

### Child B

```text
$ python3 -m pytest -q scripts/tests/hermes
........................................................................ [ 12%]
........................................................................ [ 25%]
........................................................................ [ 38%]
........................................................................ [ 51%]
........................................................................ [ 64%]
........................................................................ [ 77%]
........................................................................ [ 90%]
......................................................                   [100%]Hermes hermetic guard hits: 0

558 passed in 91.09s (0:01:31)

$ ruff check bin/k3dm-hermes scripts/lib/hermes scripts/tests/hermes
All checks passed!

$ python3 -m pytest -q scripts/tests/bin/test_cloud_approval.py
....................................                                     [100%]
36 passed in 0.77s
```

The current checkout contains 27 more Hermes cases than the prototype counts in the parent. No skips were reported in the final suites.

### Pre-fix runs

```text
Child A
FFFFFFFFFF                                                               [100%]Hermes hermetic guard hits: 0
10 failed in 1.18s

Child B
FFFFFFFFFFFFFFFFFFFFFFFFFFFFF                                            [100%]Hermes hermetic guard hits: 0
29 failed in 2.72s
```

Representative genuine pre-fix failures:

```text
AssertionError: assert 'executed' == 'refused: proposal expired'
AssertionError: assert ('executed' == 'refused: Her...ision changed'
AssertionError: assert 1 == 2
AssertionError: assert [] == ['repair']
```

Some failures establish only that the new interface is absent, as the specs acknowledge.

### Sampled mutants

Each sampled replacement matched exactly once. These were focused runs against the corresponding new test file.

```text
A1   5 failed, 5 passed in 0.93s
A7   1 failed, 9 passed in 0.88s
A9   4 failed, 6 passed in 1.00s
A10  1 failed, 9 passed in 0.85s
A13  1 failed, 9 passed in 0.90s
B1   20 failed, 9 passed in 4.17s
B9   1 failed, 28 passed in 4.31s
B18  1 failed, 28 passed in 4.53s
B22  1 failed, 28 passed in 4.03s
B25  29 passed in 4.37s
B27  1 failed, 28 passed in 4.74s
```

B25 survived the new tests alone. The existing controls caught it.

```text
FF                                                                       [100%]Hermes hermetic guard hits: 0

FAILED scripts/tests/hermes/test_hermes.py::test_resolved_keeps_pending_on_approval_resample
FAILED scripts/tests/hermes/test_hermes.py::test_recommended_line_on_text_card
2 failed, 114 deselected in 0.55s
```

All sampled mutants were detected with the applicable controls. All reported zero hermetic guard hits.

### Initial environment failures

The first scratch invocation could not locate pytest under the isolated HOME. After restoring the installed Python package path, the initial combined Hermes and cloud runs lacked Git revision metadata.

```text
/opt/homebrew/opt/python@3.15/bin/python3.15: No module named pytest

13 failed, 552 passed in 69.01s (0:01:09)
13 failed, 581 passed in 71.84s (0:01:11)
```

I restored the local HEAD and deploy/hub refs in the scratch repositories. The final suites above passed without weakening or skipping tests.

The review brief prohibits `make` targets and live checks. I performed neither.

## Changed files

**None in the dispatched worktree.** Both `git status --short` and `git diff --stat` returned empty output. All prototype edits, diagnostic tests and logs remained under `$TMPDIR`.
