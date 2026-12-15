# Blind review — paper-cut loop rev 4

**Overall verdict — NOT READY.** The design is substantially buildable, but the scratch review reproduced an existing regression gate failure, a phone-note loss case, and several discrepancies between the guarantees and the proposed implementation.

| Child | Verdict | Main issue |
|---|---|---|
| A — Capture hook | **NOT READY** | Capture guarantees exceed the reference implementation. P1 remains outstanding. |
| B — Harvest and skill | **READY WITH FIXES** | Dispatcher integration works, with exceptions to the ledger and report guarantees. |
| C — Weekly grouping | **READY WITH FIXES** | Different groups can produce drafts that cannot both be promoted. |
| D — Slack and display | **NOT READY** | Existing Bats regression fails, cleaning loses valid notes, and a named mutant survives its specified fixture. |

## A — Capture hook

**BLOCKING A1 — The capture guarantee exceeds the actual matching rules.**

Child A, lines 114–122, 152–162, 279, 407

The reference implementation produced these results.

```text
make build | grep test             -> None
git commit\n  make test-pytest     -> ('git', 'commit')
exit 0, refusal after 65536 chars  -> None
```

The first command is incorrectly excluded because the `make` exclusion crosses shell separators. The second records an explicitly excluded test command because the line starts with whitespace. The third contradicts M1's coverage of anchored refusals in inputs under 1 MiB.

**Fix:** Restrict the `make` argument pattern to its command segment, support indentation at line starts, and explicitly limit the acceptance guarantee to the inspected command and output prefixes. Add all three fixtures.

**SHOULD A2 — Oversized input is truncated without detecting overflow.**

Child A, lines 211–222, 267, 407

A valid JSON object padded through the first 1 MiB followed by additional bytes was recorded.

```text
oversize input recorded True
```

Read one extra byte, drain the remainder, and discard oversized input. Apply equivalent handling to the success prefilter.

**SHOULD A3 — The checkout exclusion guarantee has an undocumented limit.**

Child A, lines 175–185, 411

`checkout_roots` examines at most 200 worktree entries. A nested foreign repository inside an unexamined linked checkout can conceal an otherwise forbidden store location.

Fail closed when the enumeration exceeds its bound, or explicitly narrow M3. An unbounded worktree scan on every failure would be excessive for this first version.

**SHOULD A4 — M-e's additional red tests depend on fixture layout.**

Child A, lines 289, 310–312, 360

M-e accepts the real scratch checkout. It rejects a sibling store through the same identity check but accepts a store outside the checkout's parent.

```text
A13 base checkout accepted True sibling accepted True outside parent accepted True
A13 e checkout accepted True sibling accepted False outside parent accepted True
```

Pin the sibling layout and explicitly assert that the budget fixture actually records ten lines. Timing and absence of bytecode alone cannot establish that.

**External proof:** P1 is correctly identified as outstanding in the parent, lines 63–79. Keep it as a hard dispatch dependency. Remove the unconditional “never slows” wording at A:20 until asynchronous execution is established.

## B — Harvest and skill

**SHOULD B1 — Harvest can run without a ledger event.**

Child B, lines 33, 105–113, 235 and dispatcher, lines 339–350, 455–467.

The real dispatcher continues after `_dispatch_codex_exit` fails. With scratch bookkeeping forced to fail, the proposed harvest still ran.

```text
ledger_has_codex_exit=no
0
```

The worker correctly preserved its exit status. Change the guarantee to “after the ledger write attempt,” or condition harvest on successful bookkeeping if the event is essential. Add a failed-bookkeeping control.

**SHOULD B2 — Binary reports and the byte bound are underspecified.**

Child B, lines 53–68, 91, 144–146

```text
B2 invalid utf8 bytes after replacement 240000
binary report count 1
```

The specified replacement decoder accepts invalid bytes followed by a valid section. Re-encoding the result can exceed 80,000 bytes.

Define the bound on bytes read from disk. If binary reports must produce `harvested 0`, reject invalid UTF-8 explicitly. Retain the partial-line boundary test.

**What worked:** The real dispatcher's prompt gating, manager and foreign branches, detached recorder, noisy and failing recorder isolation, successful ledger ordering, and second-report selection passed under both Bash versions. The stall-diagnose reader does not depend on the prompt's final line.

## C — Weekly grouping

**SHOULD C1 — Different drafts can collide permanently at promotion.**

Child C, lines 25, 94–100 and bugdraft helper rev 4, lines 73, 81–85.

Two dispatch-land refusal groups with different signatures and different ID suffixes generated the same 48-character slug.

```text
papercut-k3dm-codex-dispatch-land-refused-by-too
papercut-k3dm-codex-dispatch-land-refused-by-too
```

The helper's numeric suffix distinguishes draft IDs. Promotion separately rejects an existing bug with the same slug, so the second group cannot be promoted through the documented workflow.

**Fix:** Move the group ID immediately after `papercut-` in the title. Test two long titles through the real helper's promotion path once it lands.

**SHOULD C2 — The absent-store dry-run fixture demands impossible output.**

Child C, lines 105–113, 134

Test 6 requires `would draft` across three cases including an absent store. An absent store contains no qualifying group.

Require unchanged filesystem state in all three cases and `would draft` only in populated qualifying cases.

**What worked:** The rev 4 helper's callable signature and return values remain compatible. The grouping thresholds, distinct non-empty sessions, window boundary, report pointers, repeat-key behavior and all fourteen grouping mutants worked in the scratch prototype.

## D — Slack and display

**BLOCKING D1 — The required regression suite rejects D's mandatory edits.**

Child D, lines 365–366, 409 and existing Bats test, lines 132–143.

The existing test requires an empty working-tree diff for the webhook and policy files. D explicitly requires changing both.

I reproduced this against the scratch webhook implementation using the repository's read-only Git index.

```text
bin/k3dm-webhook
scripts/lib/webhook/policy.py
```

Both Bash runs failed the same assertion.

**Fix:** Replace the unrelated whole-file cleanliness assertion with an equally strong, behavior-specific protection of the hostinger-status route and policy. Preserve the existing regression coverage. Resolve this contract before dispatch.

**BLOCKING D2 — Cleaning is still non-idempotent and silently loses notes.**

Child D, lines 76–90, 151, 255.

A synthetic input of 285 letters followed by ` password="sample"` cuts through the quoted redaction marker. The second pass treats the truncated quoted value differently.

```text
First cleaning suffix:   password="***R
Second cleaning suffix:  password=***RE
Equal: False
```

This also reproduced with the proposed Slack scrubber dependency applied in memory.

The hub reports success, but the laptop rejects the note because it differs from its re-cleaned form.

**Fix:** Canonicalize the bounded result before storing it. Verify stability with a bounded number of passes and refuse any result that remains unstable. Add quoted-value, Bearer-prefix and entity-boundary cases.

**BLOCKING D3 — M-a survives the specified test 6 fixture.**

Child D, lines 262, 284–286, 429.

The good note and the uncleaned-token variant differ only in text. They therefore have the same ID. When the good note arrives first, deduplication discards the bad variant even with credential scrubbing removed.

```text
M-a same id survived
D a red [('t1', 'AssertionError', ''), ('t6', 'AssertionError', 'isolated bad id')]
```

The second line reflects the additional isolated bad-note control I ran.

**Fix:** Give the uncleaned note a fresh valid ID or submit it alone against an empty scratch store. Assert zero stored notes and no canary bytes.

**SHOULD D4 — The existing t-rex harness needs an importable library.**

Child D, lines 200, 268 and test_trex_source.py, lines 11–20.

The harness copies only the executable and command stubs. The new validator lives in `scripts/lib`. A valid-row integration test therefore needs to populate that library path as well.

The scratch integration passed after providing it.

**What worked:** The actual webhook route accepted the mapped administrator, refused the other roles, created no job or command-ledger entry, and kept the note text out of the audit record. The existing audit exemption is accurately described. M-w and M-x both failed their intended checks. The actual Worker passed signed-request, ephemeral-reply, truncation and timeout tests.

## Gate output

The dispatched review brief is read-only. I ran scratch implementations and targeted mutation checks, with real dispatcher, webhook and Worker copies. External Git operations, agent execution, credentials and network services were isolated or stubbed. The pure prototypes exercised the review-relevant paths and did not implement every production CLI or filesystem branch.

### Dispatcher — real Bash code with scratch fixtures

```text
/bin/bash
1..4
ok 1 B7 prompt
ok 2 B8 exit
ok 3 B9 disabled and foreign
ok 4 B10 resume
/opt/homebrew/bin/bash
1..4
ok 1 B7 prompt
ok 2 B8 exit
ok 3 B9 disabled and foreign
ok 4 B10 resume
```

Shell mutation results after using explicit failure assertions for Bash 3.2.

```text
              Bash 3.2   Bash 5.3
M-i test 8       rc=8       rc=8
M-j test 8       rc=8       rc=8
M-k test 9       rc=9       rc=9
M-l test 7       rc=7       rc=7
M-m test 9       rc=9       rc=9
```

### Webhook and Slack Worker

```text
D11 PASS
M-w  AssertionError: policy
M-x  AssertionError: OP
M-d  AssertionError: OP
```

```text
...............................
----------------------------------------------------------------------
Ran 31 tests in 0.111s

OK
```

```text
Worker baseline
ℹ pass 64
ℹ fail 0
ℹ skipped 0

M-o  pass 62  fail 2  skipped 0
M-p  pass 63  fail 1  skipped 0
M-y  pass 63  fail 1  skipped 0
```

M-p also failed the shell role assertion under both Bash versions.

### Slash-command regression — both runs

```text
1..12
ok 1 slack commands doc lists the cluster-status slash commands
ok 2 slack commands doc manifest matches the relay command set
ok 3 cluster-refresh manifest documents its required provider argument
ok 4 slack commands doc gives a concrete example for each command
ok 5 slack commands doc fix mode names the real FIX_CONTEXT override
ok 6 slack relay allowlist includes cluster-status without hostinger-status
not ok 7 the hostinger-status API stays while protected webhook files remain unchanged
# (in test file scripts/tests/plugins/slack_slash_commands.bats, line 143)
#   `[ -z "${output}" ]' failed
ok 8 relay architecture allowlist omits hostinger-status and API route stays documented
ok 9 slack relay assigns remote-operator roles to cluster commands
ok 10 slack relay forwards remote-operator metadata headers
ok 11 slack relay parses cluster-diagnose payloads
ok 12 slack relay allows /papercut with the admin role and the docs list it
```

### Scratch mutation checks

```text
A baseline GREEN
A red: a b c d e g h i j k l m n p q r s t u v
simplified hook median ms 22.9 bytecode []

B baseline GREEN
B Python/skill red: a b c d e f g h n
B dispatcher red: i j k l m

C baseline red []
C red: a b c d e f g h i j k l m n

D baseline red []
Slack gate masked: False
D pure red: a b c d e f g h i j k m q r t u v
D route red: w x d
D Worker red: o p y
```

The A timing measurement used a simplified scratch store. It does not establish the full production hook budget. D's M-a test 6 required the additional isolated fixture described above. The current shared Slack scrubber remains an outstanding dependency.

### t-rex integration

```text
absent ['dispatch/v/s', 'waiting/0']
valid ['dispatch/v/s', 'waiting/0', 'papercut/weekly']
exit ['dispatch/v/s', 'waiting/0', 'source-error/papercut']
json ['dispatch/v/s', 'waiting/0', 'source-error/papercut']
utf8 ['dispatch/v/s', 'waiting/0', 'source-error/papercut']
timeout ['dispatch/v/s', 'waiting/0', 'source-error/papercut']
```

### Repository checks

```text
shellcheck rc=0
audit rc=0
Review scratch removed: True
git status --short
(empty)
git diff --stat
(empty)
```

`make test` and `make test-pytest` were not run. Their existing fixtures execute prohibited Git operations, including precommit_hidden_text.bats:20–21 and test_vectordb_bug_metrics.py:88–89. Full implementation lint, documentation regeneration and live proofs were outside this read-only review. P1, P2, PD1 and PD2 remain unverified.

## Changed files

**None.** All review prototypes were removed. The working tree is clean, `memory-bank/` was untouched, and no changes were staged, committed or pushed.