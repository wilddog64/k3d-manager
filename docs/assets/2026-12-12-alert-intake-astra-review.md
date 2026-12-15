# Alert intake review

| Child | Verdict |
|---|---|
| A — bugdraft helper | **NOT READY** |
| B — webhook trigger | **NOT READY** |

The umbrella’s operator-approval boundary is sound in principle. Both children need revisions before implementation dispatch.

References below use **A** and **B** for the respective child spec files and **Parent** for the umbrella plan.

## Child A — BLOCKING

### A1. Prior-art lookup violates the execution boundary

**Evidence:** A:64–66, 228. `scripts/find-similar-docs.py:34–40,83,92,120`. `scripts/lib/hermes/prior_art.py:416–445,668,731–735,795–813`.

The proposed subprocess can invoke Git, read Keychain, fall back to Vault, contact Gemini’s embeddings API and execute kubectl against the vector database. This contradicts the stated offline, no-Git design and potentially transmits alert-derived text externally.

**Fix:** Remove automatic semantic lookup from draft creation. Keep the local slug check and operator-run prior-art reminder. Alternatively, explicitly approve the external dependencies and revise the security contract, evidence and tests.

### A2. Credential handling is incomplete before normalization

**Evidence:** Parent:43–45. A:54–60,68–76,79–84,98,173,240.

The specification stores the original episode key and applies character normalization directly to source, title and slug. Normalization can destroy credential patterns before the final scrubber recognizes them. The final document pass cannot repair leaked filenames or ledger values.

A12 also scans file contents without explicitly checking filenames or transformed credential fragments.

**Fix:** Scrub before normalization, truncation and prior-art lookup. Store a deterministic digest of the episode key for deduplication. Test filenames, returned IDs, ledger values, query arguments and recognizable credential fragments.

### A3. Fenced content can satisfy the priority hook

**Evidence:** A:41–42,110–125,176. `.githooks/pre-commit:15–21`. `scripts/lib/hermes/prior_art.py:102,110,190,464–469`.

The hook searches the entire document for a matching priority line. An alert containing a fenced `**Priority:** P0` can satisfy it while the actual header remains TBD. The prior-art metadata reader has the same problem. Its fence parser also toggles on any triple-backtick prefix, regardless of the opening fence length.

The claimed mandatory operator priority decision is therefore unenforced.

**Fix:** Make metadata readers inspect the trusted header exclusively and correctly parse variable-length fences, or encode untrusted lines so existing readers cannot interpret them as metadata. Include the affected readers in scope and test hostile promoted documents against them.

### A4. The final scrub can damage Markdown fences

**Evidence:** A:61–62,90–98. `scripts/lib/webhook/redact.py:13–16,65–67`.

The shared scrubber permits whitespace across lines. A section ending in `Bearer` can cause the final document scrub to consume the closing backticks. I reproduced this with synthetic input.

**Fix:** Preserve structural delimiters during the final pass. Validate the resulting Markdown structure and test trailing credential prefixes, embedded headings, nested backticks and section-boundary text.

### A5. Makefile example is unsafe and does not reliably pass the ID

**Evidence:** A:143–146,185,220. `Makefile:29,1753–1755`.

The example interpolates `$(ID)` into a shell recipe. It also assigns `BUGDRAFT_ID` on the same command whose arguments expand `$$BUGDRAFT_ID`, so the shell can use an earlier or empty value.

A22’s semicolon payload does not reliably detect interpolation inside double quotes. Changing `PATH` alone cannot select Bash 5 because the Makefile explicitly sets `SHELL := /bin/bash`.

**Fix:** Preserve literal Make values without recursive evaluation, pass them through the environment to an argv-building wrapper, and test valid round trips alongside harmless execution markers for shell and Make expansion. Explicitly select each recipe shell.

### A6. Filesystem confinement and promotion semantics are incomplete

**Evidence:** A:99–110,125–131,175–179.

The realpath requirement covers draft IDs but leaves the intake root, ledger, lock, draft directory and existing recurrence destination insufficiently constrained. A configured intake directory inside the checkout also defeats the outside-repository guarantee.

Promotion derives a slug by removing a numeric suffix, which cannot distinguish collision suffixes from legitimate names ending in digits.

**Fix:** Reject intake paths inside the repository, protect all state and append destinations against symlink traversal, persist the canonical slug separately, and define permitted state transitions. Add confinement and concurrent-promotion tests.

### A7. Acceptance mutants are not demonstrated by the named tests

**Evidence:** A:165–176,179,184–185,250–267.

| Mutant | Problem |
|---|---|
| M-c | A6’s separated token fragments do not establish that removing the final scrub changes output. |
| M-f | Dots are explicitly permitted by `safe_token`, making part of the mutant inconsistent with its contract. |
| M-h | A4 and A5 do not supply an invalid section heading. |
| M-k | A22 does not reliably distinguish the unsafe recipe from the intended implementation. |
| M-l | A18 tests invalid slugs and missing directories, never exclusive creation. |
| M-o | Concurrent processes alone do not guarantee overlapping ledger updates. |

**Fix:** Give each mutant a deterministic distinguishing input. Include an exclusive-create collision between checking and opening, and synchronize concurrent writers. Record actual failing test IDs. Missing-module collection errors do not establish the individual negative guarantees.

## Child B — BLOCKING

### B1. Fresh-alert recording contradicts test 15

**Evidence:** B:53–57,67–68,117,129.

The implementation must record an episode before evaluating recurrence. Test 15 requires a fresh alert to leave no intake directory. Both cannot hold with the specified file-backed episode store.

**Fix:** Require a fresh valid alert to update private episode history while producing no draft, ledger entry or Slack addition. Reserve the no-directory assertion for disabled, excluded and invalid alerts.

### B2. Redaction happens too late

**Evidence:** B:58–70,123,132,190–199. `bin/k3dm-webhook:1397–1435,2523,2701–2703`.

Label and annotation limits are applied before the helper scrubs them. Alert names and display names are normalized before scrubbing. The slug receives raw values. Existing diagnostics also truncate application descriptions before intake receives them.

B18 does not explicitly register its synthetic runtime secret with the webhook’s registration mechanism. The current registration calls shown at lines 2701–2703 cover webhook authentication tokens and do not establish coverage of every Slack credential.

**Fix:** Define a shared scrub-before-transform pipeline for all alert-derived fields and metadata. Explicitly register synthetic runtime secrets in the integration test, verify the registration, check filenames and returned notes, and add boundary-straddling canaries. Clarify the limitation of already-truncated diagnostics.

### B3. Episode identity loses timestamp precision

**Evidence:** B:49,53–57,69,113,121.

Parsing supports fractional timestamps, but the dedup key formats only whole seconds. Two distinct starts in the same second can count as separate episodes while sharing one draft key.

The episode store also caps fingerprints without bounding the number of timestamps per fingerprint.

**Fix:** Define a canonical UTC timestamp representation with consistent precision for counting and deduplication. Test distinct fractional starts, equivalent offsets, future timestamps and bounded per-fingerprint history.

### B4. Function interfaces cannot deliver the specified behavior

**Evidence:** B:58–71,77–89,125.

`build_sections(alert, diagnostics, diagnosis)` has no episode count or current time from which to construct its trusted Episode section. The webhook wrapper receives an empty string for both draft-limit and seen-again outcomes, so it cannot log only the former.

**Fix:** Pass the trusted counts explicitly. Return a structured intake result containing the optional Slack note and outcome, or inject a constrained logging callback. Update the test contracts accordingly.

### B5. Several acceptance tests and mutants are incompatible

**Evidence:** B:111–134,197–216. A:64–67.

| Test or mutant | Problem |
|---|---|
| B10 | Its allowed character set excludes `=`, which the required `ID=` note contains. |
| B11 / M-c | The claimed split-token case is absent from B11. |
| B11 / M-b | Child A still scrubs section text, so skipping an earlier scrub may remain green. |
| B18 / M-a | Runtime registration is not established by the integration fixture. |
| B19 / M-g | A’s `run=subprocess.run` default is bound at definition time. Monkeypatching `bugdraft.subprocess.run` afterward need not intercept it. |
| B20 | Copies of the same captured alert require distinct episode identities to produce five drafts. |

**Fix:** Correct the note assertion to validate the fixed template and captured ID separately. Introduce deterministic dependency injection, independent episode fixtures and explicit distinguishing inputs for each mutant.

### B6. Inline lookup has no guaranteed 15-second upper bound

**Evidence:** B:97. A:65–66,101–102. `bin/k3dm-webhook:2478–2479,2496,2546–2552,3288–3292`.

The timeout bounds one search subprocess. It does not bound waiting for another writer’s lock, filesystem operations or cumulative processing of five alerts. Concurrent analyze jobs run in separate threads.

**Fix:** Remove automatic remote search from the webhook path, keep expensive work outside ledger locks, and specify failure and contention behavior. Test that an intake failure preserves both successful and failed Slack-delivery outcomes.

## SHOULD

- **Resolve contradictory promotion output.** A:112–125 says copy the body from the notice onward, while A15 explicitly excludes the advisory section. Define exact section boundaries and extract them using structure-aware parsing.
- **Correct CLI test expectations.** A:132,184 specifies list output without titles while A21 expects a sanitized title. Choose one contract.
- **Correct the recurrence cap test.** A:71–72,168 needs to distinguish the initial creation from 50 subsequent sightings. Assert the first ignored repeat explicitly.
- **Complete the hub-to-workstation workflow.** A:150–152 and B:102–104 explain raw export but do not define how a copied draft becomes a valid, ledger-backed local draft eligible for promotion. Specify a validated import procedure or supported equivalent.
- **Strengthen storage bounds.** A:71–76,138 retains discarded files and ledger entries indefinitely. The 200-pending limit alone does not establish N4’s disk-exhaustion guarantee. Define retention or narrow the evidence claim.
- **Correct contract-reader inventories.** A:211 and B:160 omit existing `K3DM_REPO_ROOT` readers and writers, including `bin/k3dm-ask-bash:11`, `bin/k3dm-cloud-bridge:892`, `bin/k3dm-webhook-setup:78` and `scripts/lib/webhook/agent.py:1074`. B:156 also omits route consumers in `scripts/tests/lib/webhook.bats:694,705` and the observability plugin tests.
- **Narrow evidence intents.** A:E1 and B:E1 cannot establish that every possible password or token is absent. State the credential shapes, registered synthetic values and destinations actually tested. B:E3 cannot establish that alert text never reaches logs generally, since `_run_analyze` already records alert names and analysis at `bin/k3dm-webhook:2506,2514,2544`.
- **Define deterministic failure recovery.** A:74–76,99–102 specifies atomic individual files but leaves a crash between draft creation and ledger replacement unresolved. Define recovery for orphan drafts and interrupted promotion.

## NIT

- B:36–37 describes the CVE repeat interval imprecisely. The remediation receiver uses 24 hours and its analyze sibling uses 12 hours at `scripts/etc/argocd/platform-ops/alertmanager-config.yaml:24,34`.
- B:138 says routing tests lack `startsAt`. The captured-batch test at `scripts/tests/bin/test_webhook_analyze_routing.py:189–209` does supply timestamps. Those alerts remain excluded because of their upstream tier.
- Parent:58 and B:22 should reference the alertname matcher value at configuration line 13.

## Checked and found sound

- The captured fixture contains 26 firing alerts, all upstream with remediation `none`, 16-character fingerprints, and summary and description annotations.
- Excluding remediation values other than empty or `none` is consistent with the captured payload.
- The sealed-Vault insertion point and existing Slack fallback paths are correctly identified.
- The five-alert cap is established by `scripts/lib/webhook/config.py:17` and `bin/k3dm-webhook:2478–2479`.
- The webhook architecture regeneration requirement is correct. `scripts/docs-regen.py:142–171` discovers new webhook modules.
- The separate Slack-redaction dependency is appropriate and explicitly ordered before both children.
- The repeat-notification fingerprint and timestamp stability proof is correctly identified as outstanding. The existing fixture cannot establish it.

## Rules and gate output

The dispatched review brief requires read-only work and defines no executable test-suite gates. I performed local, read-only checks without network, Keychain, cluster or host access.

**Dependency checks**
```text
Slack prerequisite: FAIL
Child A prerequisite: FAIL
```

**Captured fixture inspection**
```text
4 26 Counter({('firing', 'upstream', 'none', 16, ('description', 'summary')): 26}) 2026-10-30T22:42:54.117Z
```

**Synthetic final-scrub fence check**
````text
```
Bearer
***REDACTED***
## Next
````

The closing fence was consumed.

**Synthetic pre-commit priority-pattern check**
```text
**Priority:** P0
```

The matching line was inside the synthetic fenced body beneath a TBD header.

**Working-tree checks**
```text
$ git diff --stat
(no output)

$ git status --short
(no output)
```

`make test`, `make test-pytest`, `_agent_audit`, child implementation gates, mutation runs and live evidence were not run under the review brief’s read-only restriction. ShellCheck was inapplicable because no shell files changed.

**Changed files: none.**