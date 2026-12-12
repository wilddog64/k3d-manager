# Blind review — incident capture rev 2

**Child A verdict — NOT READY.** The design is implementable in principle, but several acceptance requirements contradict the proposed behavior or cannot be demonstrated by the specified tests.

**Parent design — READY WITH FIXES.** The A → B → C sequence is reasonable. Children B and C have no dispatch specs yet, so their implementation readiness remains unreviewed.

References below use **A** for `docs/plans/v1.50.0-autonomous-incident-investigation-child-a-evidence-capture.md` and **P** for `docs/plans/v1.50.0-autonomous-incident-investigation.md`.

## BLOCKING

| ID | Evidence and finding | Concrete fix |
|---|---|---|
| B1 | **Unvalidated data escapes through existing fields.** A:241–252 preserves `failed_hosts`. `sensors.py:547–555` copies raw `host`, `name` or `url` into that field and `evidence`. Both reach the ConfigMap and poll output. `scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml:509–532` additionally publishes them as metric labels. A:564–574 misses this reader. | Validate host values before constructing all three fields. Preserve valid repair mappings, reject malformed entries safely, and assert the entire serialized record and metric-label inputs are clean in tests 23–24. |
| B2 | **The log policy contradicts its own test.** A:143–146 withholds any line containing `secret` before cutting URL queries. Test 3 at A:352–356 expects a URL containing that keyword to survive with its query removed. The current shared scrubber leaves that fixture unchanged. | Specify precedence explicitly. Use a neutral query value for the query-cut control and separately assert that credential-keyword lines are withheld. |
| B3 | **IPv6 masking is incomplete.** A:130–135 consumes `[::1]:20241` as one candidate. Removing brackets leaves a port attached. IPv4-first replacement also disrupts IPv4-mapped IPv6 parsing. Test 2 requires both forms to work. | Parse bracketed addresses separately, handle zones and ports explicitly, and validate complete IPv6 candidates before IPv4 replacement. Assert the resulting masked values, including retained port punctuation where applicable. |
| B4 | **Automatic retention does not meet M4.** A:212–214 and 227–236 perform daily maintenance but omit pruning after successful automatic captures. A:323 and 641 require both. A fresh maintenance timestamp allows a 21st directory to remain. Lexical ordering at A:198 also ranks suffix `-9` above `-10`. | Prune after automatic and manual writes and during daily maintenance. Sort parsed timestamps and numeric suffixes. Add tests for a fresh maintenance timestamp, 21 directories and same-second suffixes. |
| B5 | **Allocation and persistence disagree.** A:114 and 182–188 specify incompatible return values. A:227–232 builds the bundle before the final allocated ID is known. A failed first attempt before directory creation consumes the attempt but leaves subsequent captures targeting a nonexistent directory. | Define one return type, allocate before finalizing bundle identity, and distinguish attempt count from successful directory allocation. Test a collision and a failed first allocation followed by a successful retry. |
| B6 | **Filesystem guarantees are incomplete.** A:182–200 verifies ownership and permissions during allocation, but does not require equivalent checks for reopening or pruning. Existing incident directories have no ownership/mode check. `os.replace` can overwrite a destination created after an existence check. | Revalidate root and incident descriptors on every operation, use descriptor-relative deletion, and publish numbered bundles using an atomic no-overwrite operation. Add concurrent-writer and unsafe-existing-directory tests. |
| B7 | **Source failure representations conflict.** A:149–165 preserves tail metadata for unavailable/error sources. A:276–277 preserves invalid connector data. Test 7 and M2 at A:371–374 and 637 require empty unavailable data and class-only errors. `host_status/probes.py:123` can return an invalid connector with numeric values. | Define one canonical failure schema and normalize all adapters to it. Test a populated invalid connector and actual missing-log results through `collect_sources` and `build_bundle`. |
| B8 | **The latency guarantee exceeds what the code provides.** P:84–91 and A:69–74 promise at most 300 seconds plus probe runtime. The LaunchAgent enables jitter (`com.k3d-manager.hermes.plist.tmpl:17–18`), `bin/k3dm-hermes:1133–1134` adds up to 30 seconds, and `_run_cycle` executes numerous additional sensors after reachability at lines 240–272. Optional automatic Kine remediation also runs at lines 292–294 before the proposed capture block. | Define M1 relative to the first completed failing reading and explicitly account for scheduling and intervening work. If evidence must precede recovery, place capture immediately after the reachability result and before remediation. |
| B9 | **The exact mutant evidence is unsound.** A:492–533 and 644–665 predict failures that the named tests cannot reliably produce. The largest discrepancies are detailed below. | Correct the fixtures, mutations and expected failure sets before dispatch. Require observed mutant results before accepting E1. |

### Mutant and acceptance audit

| Requirement | Assessment |
|---|---|
| N1 | M-a and M-b predict test 3 failures even though that test has no IP fixture and separately applies whole-text redaction. M-r changes `tail_lines`, while test 3 directly exercises `scrub_log_text`. Add an actual multiline file-tail test and isolated scrubber controls. |
| N2 | M-f also removes the suppression relied on by test 27. M-d depends on the exact exception handling structure, which is unspecified for individual operations. Freeze the mutation targets and include all affected tests. |
| N3 | The budget, resume and unknown-reading cases are substantively covered. M-j needs explicit failing-record statuses across the remaining advisory tests to establish its exact failure set. |
| N4 | M-k demonstrates the module guard, but injected adapters cannot establish the behavior of production wiring. Existing guards at `conftest.py:27–43` block only selected commands. Add an adapter-level allowlist test with denied unexpected commands and connections. |
| N5 | M-y can also break the frozen-clock two-run assertion in test 26. M-n combines two independent filters, making its failure ambiguous. Split the mutations and add descriptor ownership and concurrent publication cases. |
| N6 | M-p and M-q have useful controls. M-w and M-x need explicit post environment isolation and a reload following an interrupted persistence attempt. |
| N7 | M-s checks only `hosts`, leaving the existing publication leak undetected. M-t correctly targets the repair digest change. |

The pre-fix prediction at A:495–497 also needs correction. Tests referencing absent functions or imports can fail with `AttributeError` or `ImportError` before reaching an assertion. Run those tests independently and record their actual failure reasons.

## SHOULD

- **S1 — Size and report limits.** A:170–181 and 379–383 do not guarantee that 400 ordinary sources reach the minimal fallback. A synthetic 400-source reduced payload measured only 47,090 bytes. Twenty failing hosts also need not exceed 60 report lines. Use individually controlled fixtures that force each limit, include Unicode serialization expansion, and define the final fallback when metadata alone exceeds the byte cap.
- **S2 — Report truncation.** A:180 requires `scrub` on the complete report, while A:134 caps every string at 2,000 characters. This can silently truncate a report before the documented line limit or remove its truncation notice. Separate report-wide sanitization from individual field length limits.
- **S3 — Posting durability.** A:233–236 sets `posted` in memory before sending, but A:290–294 persists it afterward. A process interruption between those operations permits another attempt. Persist the reservation before transport or narrow the once-only guarantee.
- **S4 — Live evidence.** A:675 requires grep patterns in the howto, but A:319–328 never specifies those patterns. E2 also claims nothing else changes despite pruning existing directories. Define the scanner, its positive controls and expected exclusions. Limit E2 to observed manual-capture results.
- **S5 — Parent coverage.** P:155–179 contains no evidence item listing N1. Parent E3 claims M1 from a manual capture, which cannot demonstrate automatic triggering. Map N1 to explicit offline review/tests and reserve automatic latency evidence for A E3.
- **S6 — Probe output fidelity.** `bin/public-endpoint-probe:142` can concatenate curl's `000` output with its fallback `000`. A:247–248 converts the resulting six-character value to `?`. Document the loss of diagnostic detail and assign normalization to child C with a captured fixture.
- **S7 — Policy decisions.** P:130–139 and A:121–128 correctly leave retention and Slack authorization open. Resolve and record the operator decisions before implementation approval. The current review approval does not authorize deployment.

## NIT

- A:25 references the relay lookup at line 1027. It is currently at `bin/k3dm-hermes:1028`.
- A:57 says provider normalization may rewrite `k3s-aws`. `scripts/lib/provider.sh:84` currently preserves it.
- P:139 repeats the Slack-default decision as an open question. Consolidate it with question 2.

## Checked and found sound

- The manual `threshold=0` choice matches `sensors.py:395–398` and correctly detects the first failure.
- Adding only `reachability.hosts` to `VOLATILE_DATA_FIELDS` is consistent with `repairs.py:67–78, 113–131, 418–421`. The verdict and failed-host list remain approval-relevant.
- The six proposed source adapters match the existing launchd and connector interfaces, subject to B7.
- The named-tunnel and SSH log defaults match the documented code paths in `bin/hub-new:107`, `scripts/lib/cloudflare_tunnel.sh:19` and `scripts/plugins/tunnel.sh:20,115`.
- The shared Slack-token redaction prerequisite remains necessary. The current `scripts/lib/webhook/redact.py:11–28,74–80` does not cover that shape.
- The parent's sequential child ordering, explicit schema evolution, historical-count discrepancy and outstanding external proof requirements are appropriate.
- The acknowledged 60-second probe timeout remains an explicit limitation. No live proof was attempted.

## Rules and gate output

The dispatched **review brief** explicitly requires read-only operation at lines 25–27 and specifies no executable test gates. The implementation gates belong to the proposed child A dispatch. I did not run those gates, apply mutants, or modify files.

Actual read-only verification output from synthetic, in-memory checks:

```text
raw URL in failed_hosts and evidence: True True
first failure default / threshold 0: healthy degraded
test 3 keyword matches before query cut: True
bracketed IPv6 candidate: ['[::1]:20241']
400 reduced normal sources, bytes: 47090
newest suffix by lexical order: -9
```

Working-tree verification:

```text
$ git status --short
(no output)

$ git diff --check
(no output)
```

No network calls, Keychain access, live-host diagnostics, other review files or `memory-bank/` access were performed.

**Changed files — none.** The working tree remains clean.