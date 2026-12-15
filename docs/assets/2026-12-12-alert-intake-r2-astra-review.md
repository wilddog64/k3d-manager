# Blind review — alert intake rev 2

| Scope | Verdict |
|---|---|
| Child A — shared bug-draft helper | **NOT READY** |
| Child B — webhook trigger | **NOT READY** |
| Umbrella plan | **NOT READY for dispatch** |

The revised design addresses several important safety issues. Remaining blockers include contradictory acceptance requirements, incomplete import validation, duplicate drafting across eligibility transitions, and incorrect mutation-test expectations.

References below use **A** and **B** for the respective child specs, and **U** for the umbrella.

## Child A — BLOCKING

### A1. Promotion violates its own Git prohibition

**Evidence:** A:38,57,91,135,204,229,260. `scripts/find-similar-docs.py:34–56,117–121`.

The default prior-art command invokes Git to determine the checkout branch when formatting results. Test 18 uses a fake repository without the search script, so it cannot establish the claimed production guarantee.

**Fix:** Either prevent that Git invocation through a validated branch override and test the actual search formatting path, or explicitly permit read-only Git operations during operator promotion. Update M5, N3 and E1 consistently.

### A2. Imported metadata bypasses the scrub requirement

**Evidence:** A:55,62,68,198–206,138.

Import explicitly re-scrubs bodies while retaining parsed header values. A credential-shaped title, source, slug or ID can satisfy the permitted character set. Imported metadata can consequently reach the ledger, filenames, promoted document or prior-art query.

The imported ID check also permits arbitrary prefixes because it requires only that the ID end with the slug.

**Fix:** Validate every imported metadata field against a canonical, independently scrubbed representation. Reject changed identity fields. Require an exact date, slug and optional numeric suffix relationship. Extend test 21 with credential-bearing metadata and forged IDs.

### A3. Collision handling generates invalid IDs

**Evidence:** A:52,63,67,71,126.

The slug may already contain 60 characters. Appending `-2` exceeds `valid_id`'s 60-character limit. The resulting draft cannot be read, marked or promoted through the specified public interface.

A missing draft file with an existing ledger entry also permits reuse under the stated file-only collision check.

**Fix:** Define a consistent suffix-aware ID grammar and reserve IDs against both ledger entries and filesystem entries. Test maximum-length collisions, missing files and orphan files.

### A4. Prior-art failure reporting is internally inconsistent

**Evidence:** A:57,88–90,133,137. `scripts/find-similar-docs.py:82–88,113–115`.

The default search returns `[]` on exceptions and nonzero exits. Promotion interprets `[]` as a completed search with no matches. The actual search tool also returns exit 0 when retrieval is unavailable.

The recorded `none above threshold` additionally implies a threshold that the specified search does not apply.

**Fix:** Distinguish unavailable, successful-empty and successful-with-results outcomes. Recognize the real tool's retrieval-unavailable response and test each outcome through the default promotion path.

### A5. State confinement cannot be implemented consistently from the declared interfaces

**Evidence:** A:59,69–72,92. B:50,63.

`_check_paths` requires `repo_root`, but several state-accessing public functions receive no repository root. Child B's episode writer has the same problem. Furthermore, creating all paths during validation conflicts with B's requirement that fresh alerts create neither drafts nor a ledger.

**Fix:** Pass explicit repository context to every state operation and separate validation from creation. Define distinct episode-only and draft-state initialization paths. Test symlinked lock files, episode files and repository-contained intake directories.

### A6. Structure fallback and mutation expectations are inconsistent

**Evidence:** A:64,118,124,212–254,259.

| Item | Defect |
|---|---|
| Test 7 | A permanently broken, monkeypatched `fence` also breaks the fallback rendering unless the fallback has an independent implementation. |
| M-r | Removing prefix generation and validation also affects the import rejection requirements in test 21. |
| M-p | Changing the fixed prior-art line conflicts with the strict parser and can break substantially more creation tests than 5 and 12. |
| M-w | Skipping `parse_draft` removes the operation that supplies the imported document fields. The replacement is underspecified. |
| M-a, M-d | Several before/after descriptions are pseudocode or combined edits, incompatible with the required single exact replacement without further definition. |

**Fix:** Specify an independent safe fallback renderer or a deliberately one-shot failure fixture. Supply executable mutation substitutions after implementation and verify the complete observed red-test sets before declaring E1 satisfied.

### A7. Promotion and recurrence recovery are incomplete

**Evidence:** A:58,73–78,90,134.

Promotion requires both a lock covering the complete check-write-mark sequence and an unlocked prior-art lookup. The required revalidation after reacquiring the lock is unspecified.

An interrupted recurrence append can also be repeated because recovery recognizes only the original document's promotion status.

**Fix:** Specify the two-phase lock protocol with final state and destination revalidation. Detect an existing recurrence marker for the same draft ID before appending. Add concurrent promotion and interrupted-recurrence tests.

## Child B — BLOCKING

### B1. One episode can create two drafts

**Evidence:** B:51,64,112,180,204.

A third distinct start can qualify immediately as `recurring`. A notification for that same start 30 minutes later qualifies as `firing-long`. Those paths generate different keys.

Consequently, a single firing episode can produce two drafts and two Slack notes despite N3.

**Fix:** Persist a stable association between the episode and its chosen draft key, or define equivalent cross-key deduplication. Add a test that advances the clock across the duration threshold without changing the fingerprint or start.

### B2. Imported and stored credentials remain insufficiently covered

**Evidence:** B:48,50,53–57,114,184,191. `bin/k3dm-webhook:1397–1435,2523,2701–2703`.

An accepted hexadecimal fingerprint is stored verbatim in `episodes.json`. A registered secret consisting of hexadecimal characters can therefore bypass the text scrubbers. Test 11 does not plant a credential in the fingerprint.

Additionally, diagnostics are truncated before intake receives them. The spec acknowledges that limitation, but M3 and E1 make stronger claims than the implementation can establish.

**Fix:** Store a digest of the selected fingerprint consistently in the episode store. Add a registered hexadecimal canary and a truncated-diagnostics boundary test. Narrow the evidence intent to the fields and complete credential shapes actually tested.

### B3. Exact mutation-test sets are demonstrably incorrect

**Evidence:** B:112–129,194–233,238.

| Mutant | Declared red tests | Additional or conflicting results |
|---|---|---|
| M-c | 9, 10 | Test 17 checks the exact appended note. Test 11 checks that the display-name canary is absent from it. |
| M-n | 5, 13 | Test 18 independently requires `episodes.json` for a fresh alert. |
| M-q | 17, 18, 19, 20 | Tests 21 and 23 require unchanged empty-note messages. Test 19's eligible sealed and unsealed cases both produce notes. |
| M-j | 3 | Integration tests 17–19 use the captured alert retaining `remediation: none`. They also require eligible behavior. |

M-j also fails to cover the separate N5 prohibition against excluding alerts with a **missing** remediation label.

**Fix:** Revise the expected sets, add the missing-label positive control and mutant, and verify each actual set in the implementation scratch copy.

### B4. Episode storage lacks enough specified information

**Evidence:** B:45–50,108–110.

The store contains only canonical start timestamps, yet eviction is defined by the oldest **touch**. A repeated notification may update that ordering without introducing a new timestamp. No ordering representation or update rule is specified.

The accepted repeat threshold is also unbounded while storage retains only 50 starts. A setting of 51 silently makes recurrence impossible.

**Fix:** Define persisted touch ordering and test retention after duplicate notifications. Specify valid threshold bounds and behavior above the storage cap.

### B5. The live deduplication proof has no defined collection path

**Evidence:** B:37,53,64,243. `bin/k3dm-webhook:2505–2506,2543–2546,3283–3294`.

E2 requires recording both notifications' fingerprints and start times. The proposed draft contains the original start but omits the fingerprint. Repeat notifications append only their observation time. The existing analyze job does not record both identity fields.

Observing a seen-again line alone cannot independently establish upstream identity stability.

**Fix:** Identify an approved read-only source for both original notifications and specify how their identity fields are compared. Keep E2 pending until that source is available and the comparison is completed.

## SHOULD

- **Clarify promotion evidence.** A:106–107,264 specifies no Makefile equivalent for `--no-prior-art`. `.githooks/pre-commit:15–18` examines staged additions, so an untracked document cannot demonstrate hook rejection. Use the CLI directly and a disposable repository for the hook proof.
- **Correct the contract-reader inventory.** A:169–172 and B:152 omit `bin/k3dm-codex-dispatch:414,1666`, `bin/k3dm-dispatch-metrics:71`, `scripts/bug-tally.py:32,136`, `bin/k3dm-vectordb-metrics:146` and the existing bug writer at `scripts/lib/webhook/agent.py:725–739`.
- **Make the transfer command reproducible.** U:19, A:111 and B:243 assume the remote SSH session starts in the repository. Specify the hub checkout directory explicitly and use `make -C` with clean raw stdout.
- **Align activation with deployment behavior.** `bin/k3dm-hub-deploy:312,339–363` already checks active jobs and restarts changed webhook code. `docs/howto/hub-promote.md:47–54` documents the pending case. Avoid an unconditional second restart that bypasses those checks. Include the new shared helper in future dependency-change detection.
- **Bound imported recurrence history.** A:63,68,138 accepts parsed `seen_again` lines without explicitly enforcing `SEEN_CAP`. Reject oversized histories and test the exact boundary.
- **Clarify the hub retention workflow.** U:48,95 and A:92,111 describe separate hub and workstation ledgers. Local promotion cannot free hub waiting slots. Document how the operator retires transferred drafts on the hub.
- **Protect Make variable handling.** A:106–107,146. Environment expansion protects shell quoting, but GNU Make can expand command-line variable expressions before exporting them. Test literal Make expansion syntax with harmless markers and define a raw-value handoff.
- **Resolve pending policy choices before dispatch.** U:91–98 and the children’s pending intent approvals still require operator decisions.

## NIT

- B:35 cites lines 17 and 27 for repeat intervals. The actual values are at `scripts/etc/argocd/platform-ops/alertmanager-config.yaml:24,34`.
- A:121 identifies `_PRIORITY_RE` at line 102. It is at `scripts/lib/hermes/prior_art.py:110`. Line 102 defines `_FENCE`.
- B:150 incorrectly describes all routing-test alerts as lacking `startsAt`. The captured-batch test at `scripts/tests/bin/test_webhook_analyze_routing.py:189–209` is the exception.

## Checked and found sound

- All 26 captured fixture alerts have `tier: upstream` and `remediation: none`, with 26 distinct fingerprints.
- All six documented whole-document scrubbing hazards reproduced with synthetic inputs.
- Prefixed fenced body lines address the current Priority hook and prior-art metadata patterns.
- The proposed `_run_analyze` insertion point accommodates sealed and unsealed Vault branches and preserves the existing five-alert cap.
- `REPO_ROOT`, `Path` and `datetime` are available through the proposed imports.
- The architecture regeneration scope matches `scripts/docs-regen.py:142–170,195–206`.
- Moving prior-art retrieval out of webhook intake removes the proposed intake dependency on external retrieval, Keychain and cluster access.
- The operator-controlled promotion boundary and private draft storage are appropriate design choices once the identified gaps are resolved.

## Rules and gate output

The dispatched review brief's Rules section requires read-only operation and specifies no executable test gates. I performed the following read-only prerequisite and fixture checks, with synthetic credential output suppressed.

```text
Slack redaction prerequisite: FAIL
Fence cases changed: 6 / 6
version 4 alerts 26 upstream + remediation none 26 distinct fingerprints 26
dict_keys(['alertname', 'app', 'cluster', 'group', 'image_repository', 'namespace', 'prometheus', 'remediation', 'severity', 'tier']) 2026-10-30T22:42:54.117Z warning
Child A interface check exit=1
```

The Slack dependency is still OPEN in `docs/bugs/2026-12-12-webhook-redact-misses-slack-token-shapes.md:3`. Child A has not landed.

The implementation suites, mutation runs, `make test`, `make test-pytest`, shellcheck, `_agent_audit` and live checks were **not run** under the review-only contract. No passing results are claimed.

`git status --short` produced no output.

**Files changed: None.**