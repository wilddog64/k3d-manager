# Blind review — alert intake rev 3

| Spec | Verdict |
|---|---|
| Umbrella | **NOT READY** |
| Child A — bugdraft helper | **NOT READY** |
| Child B — webhook trigger | **NOT READY** |

The review brief explicitly requires a read-only review. I completed that review without implementing either child or editing files.

References below use **A**, **B** and **Umbrella** for the three reviewed plan files.

## Child A — NOT READY

### BLOCKING

**A1. The shared helper contract breaks its other planned caller.**

A:168–179 removes `slug`, `sections` and recurrence history. `docs/plans/v1.50.0-paper-cut-loop-c-weekly-grouping.md:22–27,95,132,230` still requires those arguments, a seen-again line and `promote --no-prior-art`.

The specified call would raise `TypeError`.

**Fix:** Revise the paper-cut caller, its stub, acceptance criteria, tests and documentation to use the rev 3 interface before dispatching that dependent work.

**A2. Generated drafts can fail their own promotion checks.**

A:71–73 strips separators before truncation. A:84 requires canonicalization to reproduce the stored value exactly.

A slug consisting of 47 letters followed by `-` and another letter becomes a 48-character slug ending in `-`. Reapplying `slugify` removes that trailing separator. Similar cases exist for titles and sources ending at a truncation boundary.

**Fix:** Normalize trailing separators after truncation. Add round-trip tests covering all three fields at their exact limits.

**A3. The state and destination path checks do not establish the advertised containment guarantee.**

A:78–84 checks selected paths but leaves gaps.

- An intake directory outside the checkout can contain a `drafts/` directory that is itself the checkout or lies inside it.
- `docs/bugs` can be reached through a symlinked `docs` ancestor.
- Existing permissive state directories need no mode correction or rejection under the specified algorithm.

`O_NOFOLLOW` on the final file does not validate its ancestors.

**Fix:** Validate resolved write destinations and relevant ancestors, enforce private existing state permissions, and add scratch-directory tests demonstrating refusal with unchanged destination contents.

**A4. The Slack-fix reversal evidence cannot produce its specified result.**

A:195 plants GitHub credentials in test 10. A:380 requires tests 1, 6 **and 10** to fail when only Slack redaction is reverted.

GitHub redaction already exists at `scripts/lib/webhook/redact.py:20,74–81`. Test 10 has no specified Slack canary.

**Fix:** Add a Slack-shaped credential to the carried-body test and verify its removal, or correct the expected reversal set.

### SHOULD

- **A5 — Promotion concurrency.** A:40,84–85,194 claims exclusive creation prevents duplicate promotion. It protects one destination filename. Concurrent promotions crossing a UTC date boundary can target different filenames for the same slug. Serialize slug reservation or narrow the guarantee and test concurrent promotion.
- **A6 — Interrupted writes.** A:80,83 allows orphan drafts and missing files after interrupted file/ledger updates. The 200-entry ledger cap does not bound orphan files. Specify recovery behavior and fault-injection tests, or narrow N4 at A:338–339.
- **A7 — Hook evidence.** A:385 needs a complete disposable checkout or equivalent hook dependencies. `.githooks/pre-commit:6–8` exits successfully when `scripts/lib/agent_rigor.sh` is absent. Require the exact priority rejection diagnostic and a positive control.
- **A8 — Reader inventory.** A:222 omits `scripts/check-bug-evidence.py:43–55`, `scripts/lib/webhook/ask_docs.py:161–199`, and `scripts/index-docs.py:9`. Include these readers and assess how promoted alert text enters downstream excerpts.

### NIT

A:67 says no function reads the environment. `tildify_home` reads `HOME` at `scripts/lib/webhook/redact.py:38`. Clarify that dependency.

## Child B — NOT READY

### BLOCKING

**B1. The required lock call is incompatible with child A.**

A:79 declares:

```python
locked(path, *, timeout=None)
```

B:105 requires:

```python
with bugdraft.locked(Path(intake_dir, "episodes.lock"), lock_timeout):
```

The second positional argument raises `TypeError`. B:126–128 catches it, leaving eligible alerts without drafts.

**Fix:** Pass `timeout=lock_timeout` and update mutant M-s at B:316–320 accordingly. Verify against the actual child A implementation.

**B2. The proposed Slack note and filenames contain alert-derived text.**

B:82 derives the title from `alertname` and `display_name`. A:175 derives the filename slug from that title. The filename-derived ID then appears twice in the Slack note.

This contradicts B:82,235 and Umbrella:43. Character filtering does not establish that no alert text reaches those locations.

**Fix:** Use an opaque identity-derived identifier and a fixed title if the stated isolation guarantee is required. Otherwise explicitly define the permitted sanitized metadata and test that narrower guarantee.

**B3. Episode files bypass the specified symlink checks.**

B:79 calls A's `check_state`, which checks neither `episodes.json` nor `episodes.lock` at A:78.

Consequently, the proposed implementation does not establish the umbrella's no-symlink state guarantee.

**Fix:** Validate both episode paths before opening them, use no-follow opens where applicable, and test both against scratch symlink targets with positive controls.

**B4. The diagnostic scrub-before-cut guarantee is already broken upstream.**

`bin/k3dm-webhook:2523` truncates application diagnostics to the last 3,000 characters. B:131 passes the resulting diagnostics into intake. The missing credential prefix cannot subsequently be recovered by the scrubber.

B:34 acknowledges this limitation, but B:214 and the security design at Umbrella:42 still make broader claims.

**Fix:** Supply intake with separately scrubbed application diagnostics before truncation, preserving existing analysis behavior. Alternatively omit that diagnostic source from drafts and document the reduced coverage. Add a boundary-crossing canary test.

**B5. The exact mutant results are not reproducible from the specified tests.**

- **M-b**, B:257–261. Test 4 at B:150 keeps the first identity in `firing-long` for the subsequent old starts because B:80 gives that reason precedence. Its second identity's later start has no specified age. The test does not deterministically exercise an identity switching reasons.
- **M-s**, B:316–320. Its required original line already fails against A's lock interface.
- **M-h**, B:350–354. Test 1 at B:147 checks absent and `none` remediation labels, but the proposed mutation still permits absent labels. It cannot independently establish both protections.

**Fix:** Specify an explicit recurring-first episode that later crosses the duration threshold, repair the lock mutation, and add a separate missing-label exclusion mutant. Recompute the exact red sets against the landed helper.

### SHOULD

- **B6 — Live proof.** B:66,374–375 and Umbrella:71,82 require stability across webhook deliveries. Two Alertmanager API reads establish stability of its current records. They do not establish the contents of two delivered notifications. Obtain approved, privacy-preserving delivery evidence or narrow the LIVE-VERIFIED criterion.
- **B7 — Diagnostic retention.** B:81 permits over 12,000 characters of labels alone. A:176 caps the complete body at 8,000. The diagnostic and diagnosis sections can disappear entirely. Reserve section budgets and test the maximum-label case.
- **B8 — Timestamp precision.** B:75–76 accepts nine fractional digits and canonicalizes to six. Distinct starts within one microsecond collapse. Define the supported resolution and test it.
- **B9 — Delivery failure.** The proposed hook creates its draft before Slack delivery at `bin/k3dm-webhook:2546–2566`. A failed first delivery leaves a ledger entry, so a later successful retry receives no note. Document this behavior and obtain a decision on whether announcement retry is required.
- **B10 — Live log evidence.** B:379–380 can pass without observing any intake log records. Successful creation has no specified log line. Require explicit observation of the relevant job and distinguish absence of unexpected logs from proof of successful intake.

## What checked out

- The captured fixture contains 26 alerts with distinct fingerprints. All 26 have upstream tier and `remediation=none`.
- The six specified fence-eating endings reproduce against the existing scrubber.
- The priority hook and multiline metadata reader justify prefixing every untrusted body line.
- The existing analyze cap is five. The proposed insertion point preserves the original message when the note is empty.
- The sealed-Vault branch requires the proposed separate diagnostics initialization.
- The hub deployment watch list at `bin/k3dm-hub-deploy:312` agrees with the documented restart caveat.
- The architecture regeneration targets agree with `scripts/docs-regen.py:142–170,195–206`.
- Both children correctly identify Slack credential redaction as an outstanding dependency.

## Rules and gate output

The review brief's Rules section specifies read-only operation and contains no executable test gates. I performed read-only checks with Python bytecode generation disabled.

Actual output:

```text
version 4 alerts 26 distinct fingerprints 26 upstream/none 26
first label keys ['alertname', 'app', 'cluster', 'group', 'image_repository', 'namespace', 'prometheus', 'remediation', 'severity', 'tier']
first severity warning
Slack canary masked: False
endings consuming fence: 6
A mutants 20
B mutants 25
Child A helper present: False
```

**Prerequisite status:** Slack redaction fails the synthetic canary. Child A is absent. Neither child is ready for dependent implementation verification.

`make test`, `make test-pytest`, `_agent_audit`, implementation mutation runs and live checks were not run under the review brief's read-only restrictions. ShellCheck is inapplicable because no shell files changed. No passing suite counts or mutant results are claimed.

## Changed files

**None.** No files were edited, staged, committed or pushed. `memory-bank/` was untouched.