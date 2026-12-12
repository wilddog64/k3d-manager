# Blind review — paper-cut loop rev 3

**Overall verdict — NOT READY.** The fixed-schema design substantially reduces exposure of command output. The remaining blockers affect hook latency, repository isolation, dispatch behavior, grouping correctness, and phone-note handling.

| Child | Verdict | Main blocker |
|---|---|---|
| A — Capture hook | **NOT READY** | Unbounded normalization cost and insufficient repository identity checks |
| B — Harvest and skill | **NOT READY** | Foreign repository dispatches receive the new prompt |
| C — Weekly grouping | **NOT READY** | Contradictory threshold mutant and session-count guarantee |
| D — Slack and display | **NOT READY** | Cleaning instability, authorization claims, display validation and mutant conflicts |

Line references below use A–D for the corresponding `docs/plans/v1.50.0-paper-cut-loop-*.md` files.

## A — Capture hook

**BLOCKING A1 — The normalizer can delay a tool call by seconds.** A:95–108, 149–159, 226–234, 428.

The path regex repeatedly scans long uninterrupted words. The 200-character limit applies after substitution. I measured the supplied implementation with synthetic, single-word lines.

```text
normalize 1000 13.3 ms
normalize 2000 48.19 ms
normalize 4000 192.56 ms
normalize 8000 819.3 ms
```

Another run took 1,413 ms at 8,000 characters. The hook permits 65,536 characters. The ten-run median on a normal fixture cannot establish the stated guarantee.

**Fix:** Bound the input before normalization, replace the expensive path matcher, and test long ordinary words and unsuccessful path matches. Require P1 to establish asynchronous execution before promising no observable delay.

**BLOCKING A2 — Repository identity can be forged, and store confinement is incomplete.** A:161–179, 267, 382–384.

A scratch directory containing a `.git` file pointing at an actual worktree administrative directory passed `is_ours`. The implementation checks the common directory without checking that the administrative entry points back to this checkout. A nested foreign repository also masks an enclosing manager checkout when checking the store location.

Additionally, reading `.git` and `commondir` has no specified byte limit or nonblocking regular-file requirement.

**Fix:** Verify the worktree backlink, reject unsafe metadata files, bound reads, and independently reject canonical store paths beneath the main checkout and its worktrees. Add forged-pointer, nested-repository and FIFO controls.

**BLOCKING A3 — The proposed branch trust decision overstates its protection.** A:244–257, 444.

The settings entry runs code from the currently checked-out branch and supplies the full hook input. That code can read and write outside the store. Python isolation flags do not restrict filesystem access. I also confirmed that `-I -S` can create bytecode under an imported module's directory.

**Fix:** Recommend an operator-installed, reviewed hook bundle outside the checkout. If branch execution remains an operator choice, accurately disclose its authority. Use `-B` for commands promising no repository writes.

**SHOULD A4 — The exclusions miss ordinary shell forms.** A:113–116, 265, 396.

The supplied classifier returned the following results.

```text
git commit LF make test-pytest ('git', 'commit')
make test; echo ok ('make', '')
make test-pytest|tail ('make', '')
```

**Fix:** Handle shell separators and multiline exclusions consistently, or narrow the exclusion guarantee to the supported syntax.

**SHOULD A5 — Exactly-once recording conflicts with intentional loss.** A:188–191, 235, 257, 378–386.

Oversized input, lock contention, malformed keys and unavailable storage intentionally lose records. Rotation also precedes duplicate detection, so a duplicate can evict the generation containing its only match.

**Fix:** Check duplicates before destructive rotation and state the eligible-input and available-store conditions in Acceptance. Best-effort capture is sufficient for a first version.

## B — Harvest and skill

**BLOCKING B1 — The project marker does not identify every foreign run.** B:31, 87–104, 142–145, 240.

`bin/k3dm-codex-dispatch:1123–1138,1254–1268` supports a foreign repository through `--repo --branch` without `--project`. Such runs have no `project` file. Existing examples are in `scripts/tests/bin/codex_dispatch_cross_repo.bats:25,57`.

Both proposed shell guards admit these runs. Python's later repository check cannot undo the prompt change.

**Fix:** Gate prompt creation on the actual manager-repository branch of `_dispatch_start`. Gate worker harvest on verified manager-run metadata. Add separate tests for `--project` and bare `--repo --branch`, and update M-k accordingly.

**BLOCKING B2 — The report pointer contract admits fewer runs than dispatch.** B:70–75, 238. A:39, 268.

Dispatch accepts slugs without the proposed 80-character limit (`bin/k3dm-codex-dispatch:1179`) and increments resume numbers without a 99-run ceiling (`:1963–1964`). The schema also accepts `..` where test A6 requires rejection.

**Fix:** Align run validation with dispatch, explicitly prohibit traversal components, and define any intentional capture limits in Acceptance.

**SHOULD B3 — A bounded tail can manufacture a heading.** B:41–59, 135.

I placed the beginning of the 80,000-byte tail inside a longer line immediately before `Papercuts:`.

```text
cut before head 0 1
```

The complete report contained zero qualifying headings. The tail parser counted one.

**Fix:** Read one preceding byte and discard the initial partial line unless the boundary follows a newline.

**SHOULD B4 — Timing evidence promises too much.** B:11, 143, 219–220, 277.

The detached recorder test can show that dispatch does not wait for a slow recorder. It cannot establish zero timing change. The exit marker and ledger event also precede recorder completion.

**Fix:** Promise bounded dispatch overhead and no waiting for harvest. Give detached-recorder assertions an explicit completion or polling protocol.

## C — Weekly grouping

**BLOCKING C1 — M-j cannot satisfy both the implementation and the tests.** C:72–78, 128, 171–173.

The required parameterized implementation contains no occurrence of M-j's literal `before` line. Using the literal constant-based implementation instead makes the baseline threshold override test fail.

```text
j matches 0 'return g["count"] >= MIN_COUNT and g["sessions"] >= MIN_SESSIONS'
C baseline failures ['1']
```

**Fix:** Use `min_count` and `min_sessions` consistently in the reference implementation and both mutant lines.

**BLOCKING C2 — An unknown session is counted as a second session.** C:65–71, 128, 228, 243, 273.

The specification explicitly qualifies two empty-session records plus one known session. This does not establish two distinct sessions. A single session with intermittently unavailable identifiers can produce a draft.

**Fix:** Count distinct nonempty session identifiers for qualification. Continue displaying records with missing identifiers. Change test 1 and reverse M-l.

**BLOCKING C3 — The exact mutant failure sets conflict with other required tests.** C:127, 131–135, 153–158.

M-d adds the prohibited `prior_art` keyword. Test 8 also drives a qualifying draft with the strict helper stub, so it raises `TypeError` in addition to tests 4 and 5.

```text
C baseline failures []
d ['8TypeError']
e []
h ['8']
```

**Fix:** Include test 8 in M-d's expected failures. More generally, require named tests to detect a mutant and permit additional legitimate failures. Exhaustive exclusivity is unnecessary for the first useful release.

**SHOULD C4 — Report listings lose the resume pointer.** C:79, 104, 129. B:70–75.

Five reports over three runs are listed as reports, but the output describes runs and discards `call`, which identifies the particular `last-message-N.md`.

**Fix:** Retain the report number or `call` in report listings and distinguish report count from distinct run count.

### Required shared helper contract

The separately revised helper can proceed independently. Rev 3 needs the following from it, as described at C:20–28.

- Keyword-only draft arguments after `intake_dir`, without a required prior-art argument.
- `(id | None, state)` with `created`, `seen-again` and `draft-limit`.
- Unchanged validated titles and slugs.
- Stable-key deduplication, including documented discard and prune behavior.
- Fenced, untrusted evidence sections.
- Helper-created, confined intake storage and a shared default directory.
- Prior-art lookup restricted to promotion, with an offline opt-out.

I found no reason to block this review on the helper's ongoing revision.

## D — Slack and display

**BLOCKING D1 — A valid hub note can disappear during pull.** D:76–84, 145, 247, 254.

Whitespace is collapsed before the final cut. An input containing 299 letters, a space and another letter produces a 300-character stored note ending in a space. Cleaning it again removes that space. The laptop rejects the hub's own output.

```text
cleaning stable at space boundary False
```

**Fix:** Make cleaning idempotent, including trimming after truncation. Test `clean_note(clean_note(x)) == clean_note(x)` around whitespace, entity and masking boundaries.

**BLOCKING D2 — The proposed display validator accepts arbitrary words.** D:178–192, 259–260, 396.

The title regex accepts `Paper cut repeated: arbitrary private words`. It does not enforce the tool, subcommand or category allowlists. The six-row ceiling also permits six repeated-snag rows without a weekly row.

```text
off-list title accepted True
```

**Fix:** Parse and validate each title component against A's enums, enforce the matching row structure for weekly and group IDs, and separately cap group rows at five and weekly rows at one. Test malformed field types as well.

**BLOCKING D3 — Authorization and privacy evidence overclaim what the route establishes.** D:23–28, 55, 217–225, 401, 410, 442.

`workers/slack-relay/index.js:418–423` constructs an actor containing Slack identity. `scripts/lib/webhook/policy.py:227–244` stores that actor in the audit file. The existing audit behavior directly conflicts with N1's prohibition on logging a Slack ID.

The hub also accepts an admin-token caller supplying an admin-mapped body ID. The proposed role checks establish the supplied ID's mapped role, without proving that the corresponding Slack account originated the request.

**Fix:** Explicitly exempt the existing actor audit from N1 and describe the actual authorization boundary in Acceptance and E1. Keep the operator decision about trusting direct admin-token callers.

**BLOCKING D4 — The mutant failure lists are inconsistent.** D:247–256, 267–269, 276–326.

- M-a removes the shared cleaner, affecting both test 1 and test 6's rejection of an uncleaned credential-shaped note.
- M-o appends note text to both successful and unsuccessful replies. The stubbed Worker failed tests 13 **and** 14.
- M-q can also affect test 8's dry-run notification assertion.
- M-k bypasses the popup invocation entirely, so test 8 must check both invocation and state.

**Fix:** Align expected failures with the overlapping assertions. Preserve the assertions.

**BLOCKING D5 — The lock and failure guarantees contradict each other.** D:144–154, 255, 394.

Creating `pull.lock` and its enclosing store before contacting the hub changes an initially absent tree, even when the hub is unreachable. Test 7 requires the tree to remain identical. The specification does not define a compatible lock lifecycle.

**Fix:** Use a pre-existing, separately managed lock location or explicitly exempt lock infrastructure from the no-change guarantee. Test an initially absent store and an existing store separately.

**SHOULD D6 — Retention and notification guarantees need narrower wording.** D:25, 89–104, 154–165, 398.

Expired notes remain on disk until a subsequent write. A successful popup followed by a failed state update can also allow another popup inside the hour.

**Fix:** Describe retention as filtering on read and removal on the next successful rewrite. Describe notification throttling as best effort unless durable reservation is required. A scheduled deletion mechanism and perfect delivery accounting exceed what this first version needs.

## External proof still owed

| Proof | Result |
|---|---|
| P1 — Claude Code event and input behavior | Outstanding. Parent:76 must establish actual delivery, timeout, interruption, background execution, IDs and asynchronous behavior. A names-only revision is insufficient if event semantics differ. |
| P2 — agy report location | Outstanding. The Codex-only fallback is reasonable. |
| PD1 — Hub SSH and interpreter behavior | Outstanding. Also verify that the webhook writer and SSH exporter resolve the same notes directory. |
| PD2 — Background notifications | Outstanding. Appropriate as a live-evidence dependency. |
| Slack redaction prerequisite | Still open. The current shared scrubber failed the synthetic Slack control. |

## Checks that passed

- A's supplied normalization examples, keyed signatures, classifier examples, category rules and ordinary worktree layouts passed.
- The success prefilter suppressed the interpreter for a plain success, started it for all four specified markers, and accepted the 3 MiB fixture silently.
- B's report counting, last-heading behavior, five-item cap, large-report tail and ordinary report deduplication passed.
- C's parameterized grouping, window boundaries, distinct-record counting and strict helper argument checks passed on the scratch implementation.
- D's Worker integration passed with synthetic signed requests and stubbed fetch responses, including timeout and refusal cases. The existing webhook route and policy machinery can support the proposed route.
- The existing `ask-docs` route provides a suitable positive control for job creation and ledger events.

## Gate and scratch-test output

The review brief's Rules prohibit repository edits, network calls, Keychain access and live hosts. I ran isolated scratch implementations and applicable mutants under the supplied `$TMPDIR`. These were focused review probes, not the complete future child implementation suites.

Actual scratch output follows. Brackets identify failed test numbers. D's initial test 1 failure is the existing Slack redaction dependency.

```text
A baseline failures []
a ['1']
b ['2']
c ['3', '12']
d ['4']
e ['5']
g ['7']
forged common True

B baseline failures []
a ['1']
b ['1']
c ['2']
B baseline failures []
d ['4']
e ['4']
f ['3']

C baseline failures []
a ['1']
b ['1IndexError']
c ['2']
d ['4TypeError', '8TypeError']
e ['4', '8']
j matches 0 'return g["count"] >= MIN_COUNT and g["sessions"] >= MIN_SESSIONS'
l ['1']
literal C75 custom thresholds see next
C baseline failures ['1']
j ['1']
C-h static scan True

D baseline failures ['1']
a ['1', '6']
b ['1']
c ['1', '4']
j ['1', '8']
l ['1', '10']
m ['1', '9']
Slack masked False GitHub masked True
cleaning stable at space boundary False
off-list title accepted True

D baseline failures []
g ['2', '6']

baseline Worker failures []
319 Worker failures [ 13, 14 ]
322 Worker failures [ 13, 15 ]
```

The first C harness reused its evidence assertions in test 8. A separate strict-signature-only test 8 confirmed M-d's additional failure and cleared M-e.

```text
C baseline failures []
d ['8TypeError']
e []
h ['8']
```

Shell prefilter output, showing input length, exit status, output bytes and interpreter invocation count respectively.

```text
success 2 0 0 0
success 22 0 0 1
success 16 0 0 1
success 20 0 0 1
success 17 0 0 1
success 3145728 0 0 0
```

Repository checks:

```text
_agent_audit exit 0
diff-check exit 0
scratch removed True
git status exit 0
```

**Skipped:** `make test`, `make test-pytest`, shellcheck, full child integration suites, remaining implementation-dependent mutants and live evidence. The read-only review brief prohibits the repository-side work and live interactions those checks would require. No shell files were changed.

## Changed files

**None.** The working tree is clean. All temporary review files were removed. No staging, commits, pushes or memory-bank access occurred.