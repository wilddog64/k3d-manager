# Review verdict — NOT READY

**Child A — NOT READY.** The design is viable, but the current specification has correctness, confidentiality, retention and verification gaps that should be resolved before dispatch.

The parent plan’s sequencing is reasonable. Children B and C remain design proposals and have no dispatchable specifications to review.

Below, **A** refers to `docs/plans/v1.50.0-autonomous-incident-investigation-child-a-evidence-capture.md` and **Parent** refers to `docs/plans/v1.50.0-autonomous-incident-investigation.md`.

## BLOCKING

| Finding | Evidence | Concrete fix |
|---|---|---|
| Manual capture misclassifies failures | A:183–186 specifies `threshold=1`. `scripts/lib/hermes/sensors.py:395–398,549` uses `count > threshold`. The first failure returns healthy. | Use `threshold=0` with throwaway state. Test 21 must assert degraded trigger status for a failing probe. |
| Full outages can prevent capture | `bin/public-endpoint-probe:43–45,138–155` allows five sequential samples, three seconds per host and four two-second intervals. Seven unreachable hosts can take 113 seconds. `bin/k3dm-hermes:132–135` times out after 60 seconds. `sensors.py:556–557` converts that into unknown, which A:129–130 ignores. | Establish a compatible probe deadline and bounded execution strategy. Add a full-outage regression test and explicitly define timeout evidence. |
| Log scrubbing cannot meet the confidentiality contract | A:83–94,360,382 prohibits credentials, cookies, headers and query-bearing URLs. `scripts/lib/webhook/redact.py:11–28,65–81` does not generally remove cookies, arbitrary query values or headers. Its multiline private-key pattern also cannot match independently scrubbed log lines. | Require a safe log extraction policy, preferably allowlisted structured facts. Address multiline and truncated sensitive content upstream. Test persisted JSON and Markdown against every prohibited category. |
| Filesystem containment is incomplete | A:89–94,113–120 checks the root symlink and performs a separate log `lstat`, but does not reject a symlinked incident directory or prevent replacement between validation and opening. `prune` has no explicit symlink-root refusal. | Require directory-relative operations with verified directory descriptors, no-follow opens and regular-file verification. Add incident-directory symlink, root symlink and replacement-race tests covering writes, reads and pruning. |
| Retention is not guaranteed | A:117–120,136–139 prunes only after successful capture and swallows pruning failures. An inactive installation can retain evidence indefinitely. Parent:117 describes 20 bundles, whereas A retains 20 directories containing up to 60 automatic bundles. | Define the retention unit, schedule bounded maintenance independently of captures, and record pruning failures. Test elapsed retention without a subsequent incident. |
| Host probe failures can be counted as successful evidence | A:95–100,161–165 treats returned dictionaries as successful by default. `scripts/lib/host_status/probes.py:42–47` returns a dictionary with `launchd_status="unavailable"` on failure. Lines 108–123 return invalid connector results. Lines 119–123 return the payload status in the second tuple position, which can differ from the HTTP response status. | Define explicit adapters mapping unavailable and malformed results to collection outcomes. Correct the HTTP-status contract or rename the field. Test actual helper return shapes and summary counts. |
| Secret-bearing record data can leave the local bundle | A:148–152,318–321 overlooks whole-record consumers. `bin/k3dm-hermes:588–610,1086,1099` serializes records into a cluster ConfigMap command and poll stdout. The new host fallback permits a URL, and codes are only length-limited. | Validate hostnames and status-code shapes before adding them to records. Specify which fields may be published and test both publication and stdout. Update Contract readers. |
| The proposed mutant evidence is unsound | A:220–224,233–237,265–267,287–292,380–404 makes several claims that the named tests cannot establish. | Correct the test and mutant mapping detailed below before accepting E1. |

## SHOULD

| Finding | Evidence and fix |
|---|---|
| First-success notification lacks persisted state | A:125–143 counts failed attempts but has no field identifying an earlier successful capture. Persist a first-success or notification-attempt flag. Test failure followed by success, reload and another success. |
| Incident identifiers can collide | A:113–116,121,183–189 uses second-resolution IDs and replacement writes. Concurrent manual and automatic captures can overwrite evidence. Require exclusive allocation and a collision policy. Test simultaneous captures. |
| Poll isolation stops at the advisory boundary | A:171–182 evaluates imports, root construction and immediate persistence outside the advisory. `bin/k3dm-hermes:63–66` writes state directly. Define containment for capture-specific setup and persistence failures, including preservation of existing state. |
| Healthy manual probes lose useful evidence | A:148–152,159–160 leaves healthy record data empty, so a successful manual probe becomes an unavailable reachability source. Define an explicit healthy manual result and test it. |
| Bundle size and report limits need precise semantics | A:102–112,235–237 does not define the actual serialized encoding, irreducible oversized metadata, or report overflow. Apply the cap to the exact bytes written, bound metadata, and specify deterministic report truncation. |
| Capture timing may miss transient evidence | `bin/k3dm-hermes:1022–1061` performs notifications, approval draining, token checks and audit work before the proposed capture point. Move local evidence collection closer to the sensor result, or document and verify the maximum delay. |
| Slack authorization remains unresolved | Parent:116 asks whether posting is approved. A:141–143,176 enables it whenever a relay exists. Obtain approval or make posting independently opt-in. |
| External proof deadlines disagree | Parent:107 requires log presence before dispatch. A:43–47 requires it before E2. Use one explicit prerequisite and record the operator’s result. |

## Acceptance and mutant audit

| Requirement | Assessment |
|---|---|
| N1 — secrets and addresses | **Insufficient.** M-a and M-b have plausible detection. M-c is unproven because test 7 injects nested source content that the report may never render. Inject sensitive trigger evidence and failing-host fields, then inspect both files. |
| N2 — poll survival and retries | **Partial.** Tests 16, 17 and 23 cover ordinary failures. Add capture initialization and persistence failure cases. |
| N3 — budget and unknown state | **Partial.** Tests 12–15 cover the principal transitions. Test 15 needs an inactive unknown case. M-j and M-f overlap unless the mutation sites are defined precisely. |
| N4 — read-only behavior | **Insufficient.** Test 18 scans one module. It cannot establish the behavior of adapters in `bin/k3dm-hermes`. The guard in `scripts/tests/hermes/conftest.py:27–65` checks selected executable names. Add runtime guards around all capture entry points and verify permitted calls explicitly. |
| N5 — path and read bounds | **Insufficient.** M-m can read the complete file and slice afterward while passing test 3. Instrument read sizes and seeks using a file larger than the byte limit. Extend tests 4, 9 and 10 to cover the containment gaps above. |
| N6 — disabled isolation | **Incorrect mutant claim.** `scripts/tests/hermes/test_slack_sensors.py:801` supplies only a Slack record, so removing the default still produces an idle advisory. Test 23 explicitly enables capture. Neither reliably detects M-q. Add a dedicated fixture-default test with degraded reachability and a forbidden factory, paired with an enabled control. |

Test 8 also needs multiple large strings or structured entries. A single one-megabyte string is reduced to 2,000 characters before bundle serialization, so it does not necessarily exercise bundle truncation.

The requirement that all 23 tests fail on the unmodified tree should distinguish collection failures from behavioral red tests. A missing module proves absence of implementation, but does not demonstrate the individual safety properties.

## Evidence and parent design

- **E1 — A:400–404.** The intent overstates what the proposed tests establish. Limit it to tested failure modes and defined redaction categories.
- **E2 — A:405–409.** One manual capture establishes observed modes, sizes and source outcomes. It cannot establish automatic triggering, retention, absence of all secrets or absence of other changes. Specify the scanning patterns and inspect both output files. `grep -c` counts matching lines.
- **E3 — A:410–414.** Appropriate optional evidence of real automatic triggering. Keep this outstanding until observed.
- **Parent:89–95,131–155.** B needs a defined interface for diagnostic exit status, transport failure and partial results. C needs a defined classification input contract shared with B. Their independence and lack of file overlap remain unproven. Parent evidence also lacks operator-facing `intent` fields and explicit coverage for N1.

## Checked and found sound

- `scripts/lib/hermes/repairs.py:113–131` consumes the existing verdict and failed-host fields. Preserving them supports backward compatibility.
- `bin/public-endpoint-probe:184–195` supplies the expected per-host JSON fields.
- `scripts/lib/provider.sh:82–84,177–183` and `bin/hub-new:107` support the proposed default provider path.
- `scripts/plugins/tunnel.sh:20–33,112–118,165,207` confirms the standard SSH log naming and rotation paths.
- `scripts/lib/host_status/probes.py:29–35,79–102` restricts subprocess arguments, disables proxies and redirects, and bounds readiness-response reads.
- Parent:52–68 correctly preserves the historical count discrepancy and avoids unsupported causal attribution.
- The shared Slack-redaction dependency is correctly identified as a dispatch prerequisite. The current scrubber still lacks that coverage.
- Separating local capture, origin classification and probe improvements is a reasonable implementation sequence.

## Rules and gate output

The supplied review brief explicitly requires a blind, read-only review. Its Rules section contains no executable test gates. I therefore did not run implementation suites, mutants, live probes or external verification.

Actual working-tree verification output:

```text
$ git diff --stat
$ git status --short
```

Both commands produced empty output.

**Changed files:** None.