# Verdict — NOT READY

Child D has blocking privacy, authorization, reliability and acceptance-test defects. The dispatched spec explicitly requires a **blind, read-only review**, so I made no implementation changes.

Line references below use **D** for `docs/plans/v1.50.0-paper-cut-loop-d-slack-and-display.md`, **A** for the capture-hook spec and **C** for the weekly-grouping spec.

## BLOCKING

1. **The audit log retains Slack identity.** D:152,270,297 prohibit storing Slack IDs. `workers/slack-relay/index.js:419-423` includes the user ID in the actor header. `scripts/lib/webhook/policy.py:146-148,227-243` persists that actor, and `bin/k3dm-webhook:2867-2886` audits before entering the handler. Test 20 checks only message text.  
   **Fix:** Use a fixed actor and an explicitly restricted audit payload for this route, including denied requests. Test the absence of user IDs, usernames and message canaries in both audit paths.

2. **Operator-only authorization is unproven.** D:90-96,152,288-289,385 permit every mapped admin. A direct admin-token request can supply a mapped operator ID in its body. `scripts/lib/webhook/policy.py:135-143` and `scripts/lib/webhook/auth.py:153-160` resolve the supplied identity without authenticating its Slack origin. PD3 establishes membership only.  
   **Fix:** Resolve the single-operator decision before dispatch. Require authenticated relay provenance and the designated operator identity. Test a second mapped admin and a direct-token request claiming the designated identity.

3. **The privacy contract contradicts the storage design.** D:92-96,172,270,297,357 require simultaneously retaining ordinary prose word for word and never storing raw Slack text. A:71-73 removes certain flag arguments and assignments but cannot establish that arbitrary prose contains no secrets.  
   **Fix:** Choose structural-only storage or explicitly approve retained, scrubbed prose and narrow the evidence claims accordingly. Define handling of pasted commands, identifiers, multiline content and opaque credentials.

4. **Deduplication cannot deliver the promised guarantees.** D:87,116,133,290 requires permanent retry deduplication and accurate newly appended counts. A:98-103 searches only the active file's final 262,144 bytes, rotates before checking, and returns `True` for both a duplicate and an insertion.  
   **Fix:** Provide an atomic insertion result distinguishing inserted, duplicate and failed. Cover both retained generations or maintain a durable deduplication index. Test rotation, records outside the tail, overlapping pulls and accurate phone counts.

5. **The harvest and cursor can permanently lose records.** D:85,97,116 limits harvesting to the oldest 200 failures and export to 500 records using an inclusive, second-resolution cursor. Repeated harvesting can continually revisit the same 200 entries. A full page sharing one timestamp can prevent cursor progress. Late-arriving older failures can fall behind the cursor.  
   **Fix:** Specify durable ingestion progress and stable pagination with a tie-breaker. Advance only through successfully persisted records. Add tests for 201 failures, 501 equal-timestamp records, late arrivals and partial append failures.

6. **The SSH operation is not read-only.** D:33,87,102,117,290 calls `hub-export`, which harvests into the hub store even during a dry run. A:92-97 also permits directory creation, permission changes and lock-file creation. The parent at lines 12-13 and 108 describes a read-only SSH exception.  
   **Fix:** Separate hub harvesting from export, or obtain explicit approval for hub writes and revise the parent, acceptance and dry-run contract. Specify a genuinely non-mutating store resolver for display and dry-run paths.

7. **Untrusted output is insufficiently bounded and validated.** D:65,97-98,114-116 uses `capture_output=True` before checking the 1 MiB limit. A malformed or excessively large response can consume memory before rejection. The proposed schema also accepts mismatched source/tool combinations and arbitrary prose in bot records. Test 24 expects over-cap records rejected, while rebuilding normally truncates them.  
   **Fix:** Bound stdout and stderr during collection, validate source-specific fields and canonical timestamps, reject oversized fields before rebuilding, and define cursor handling for rejected records. Test those cases explicitly.

8. **The t-rex schema and privacy gate are incomplete.** D:126-138 lists ten keys. `bin/k3dm-trex-source:12` requires eleven, including `parent`. The weekly item omits further fields. The proposed validator checks only keys, ID, kind and title, allowing arbitrary `detail`, `agent`, `project` and other values through.  
   **Fix:** Define both complete eleven-key schemas, validate every value, rebuild accepted rows from validated fields and enforce unique IDs, item limits and the document byte limit. Add hostile values in every display field to test 40.

9. **Notification throttling is not concurrency-safe.** D:116-134 specifies atomic replacement without serializing the read, decision, notification and state update. Two simultaneous pulls can both fire. A failed phone notification also cannot retry once the underlying record is deduplicated.  
   **Fix:** Serialize notification decisions across processes, specify pending phone delivery semantics and define first-run behavior for newly arriving phone records. Test simultaneous pulls, failed notification retries and first-run phone delivery.

10. **The mutation contract is not executable as written.** D:264 requires literal substitutions exactly once and failure on exactly the named tests. Several substitutions are English descriptions, and others are masked by existing behavior.

| Mutants | Evidence and required correction |
|---|---|
| M-g, M-j, M-p, M-t, M-ab–M-ad, M-af–M-aj | D:306,309,319,327,339-351 contains prose substitutions. Supply executable, uniquely matched replacements. |
| M-l | D:315 cannot bypass the existing role cap or admin-role check for unmapped and missing IDs. Replace with an independently observable authorization mutation. |
| M-o | D:318 targets the existing allowlist suffix and supplies prose as replacement. Pin the actual post-change line. Removing allowlist membership also affects tests 44–46. |
| M-a | D:300 may be masked by A:80-89 rebuilding and cleaning the record. Test the reduction boundary independently. |
| M-e, M-h | D:304,307 reference unpinned `raw` and `tool` variables. Ensure mutations exercise the prohibited behavior without producing unrelated name errors. |
| M-q, M-v, M-w, M-y | D:324,329-330,336 include descriptive replacements. Pin valid Python replacements. |

   **Fix:** Provide runnable mutants against the intended implementation and a verified failure matrix. Add explicit negative tests for audit identity leakage, cursor corruption, concurrent notifications and cross-generation duplicates.

## SHOULD

- **Correct PD1 and PD4.** D:55-58. A remote `true` cannot prove the checkout path exists. `bin/k3dm-webhook:3436-3444` measures server processing duration, which excludes the full Worker round trip. Require a fixed read-only checkout check and measured end-to-end relay latency. Define how a timeout followed by successful storage is represented.
- **Repair the test harness assumptions.** `workers/slack-relay/test/relay.test.mjs:27-38` does not expose `setTimeout` to the VM. `scripts/tests/bin/test_trex_source.py:23-25` imposes an eight-second outer timeout against D:138's ten-second command timeout. Supply timer globals and a suitable timeout seam. D:96,175 also needs an injectable lock wait for the one-second test.
- **Complete the Files table.** D:222-245,251 omits `docs/architecture/webhook-server.md:81-107,187-206,212-214`. `scripts/docs-regen.py:144-180,195-206` generates affected module, route and monolith-size sections. Include this file and require `make docs-check`.
- **Specify the relay test command.** D:265 assumes an existing repository invocation. I found neither a relay package manifest nor a matching test command in the specified Makefile and workflow locations. Pin `node --test workers/slack-relay/test/relay.test.mjs`.
- **Reconcile the parent completion criteria.** `docs/plans/v1.50.0-paper-cut-loop.md:117-122` still requires A–C only. Add D's offline and live evidence, including the notification proof.
- **Correct the automatic-capture claim.** D:371-372,388 promises automatic capture while pull cadence remains undecided. Specify the required scheduling step or qualify the claim.
- **Handle malformed display output.** `bin/k3dm-trex-source:33-48,69-73` can propagate decoding errors from subprocess execution. Include invalid UTF-8 and unexpected subprocess failures in the isolation tests.

## NIT

- D:254 misses the existing `K3DM_HUB_HOST` reader at `bin/k3dm-repo-sync:603`.
- D:158 describes ledger storage as status-only, although D:86 also stores the validated action and provider.
- The parent dependency list at lines 69-74 numbers item 5 before item 4.

## Checked and found sound

- The ledger's event names, status values, job ID format, provider set and rotation match `scripts/lib/webhook/commands.py:16-51,57-105`.
- The ledger location agrees with `scripts/lib/webhook/config.py:30-31`.
- The Worker verifies Slack signatures before parsing slash-command fields and forwards the user ID through `relay`.
- `jsonReply(..., true)` produces an ephemeral response without attaching the thread timestamp.
- The fixed SSH argument-list approach, host validation, end-of-options marker and fixed notification strings are appropriate design choices.
- The existing t-rex item helper and isolated test harness provide a suitable integration point.

## Gate output

The dispatched review brief's Rules section at lines 25–27 contains read-only restrictions and no executable test commands.

Actual read-only gate output:

```text
_agent_audit exit 0
git diff --check exit 0
git status --short exit 0
```

`git status --short` produced no file entries. `_agent_audit` had no staged changes to inspect.

`make test`, `make test-pytest`, implementation tests and mutation runs were not run because this dispatch prohibits file edits. ShellCheck was inapplicable because no shell files changed. No test pass counts or mutation results are claimed.

The Slack-redaction prerequisite remains OPEN, and the child A/C implementation files are absent from this checkout. PD1–PD4 remain external proof obligations.

**Changed files: None.**