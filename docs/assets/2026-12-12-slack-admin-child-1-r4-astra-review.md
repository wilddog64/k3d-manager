# Astra (gpt-6.3-astra) review: Slack admin fix, child 1 rev 4

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY. As received, with one invisible character written out.

# Verdict — NOT READY

I completed the blind, read-only review of child 1 rev 4 against `d4c62b82`. I reconstructed all 84 specification blocks in a scratch copy under `$TMPDIR`.

**All 268 proposed tests passed.** Additional guarded tests exposed failures that contradict the acceptance contract.

## BLOCKING

### B1. A dry run can become a real teardown during deployment

**Reproduced.** Proposed `workers/slack-relay/index.js:490–500`, existing `bin/k3dm-webhook:2998–3036`, existing `scripts/lib/webhook/lifecycle.py:383`.

With the new Worker and old webhook, `/cluster-down gcp dry` sends `dry_run: true`. The old webhook ignores it and queues a teardown without a dry-run keyword. Its teardown command also lacks the provider pin.

The specification's claim that either deployment order is safe is false.

**Smallest fix:** Require webhook promotion before enabling Worker dry-run forwarding. Add a mixed-version regression test and document the deployment order.

### B2. Dry-run handling still permits side effects

**Reproduced in the guarded harness and confirmed by source inspection.**

- Proposed `scripts/lib/webhook/lifecycle.py:391–397,444–469` checks the Python `dry_run` argument independently of inherited `DRY_RUN`. An inherited preview recorded state on success and scheduled cleanup on failure.
- Proposed `bin/k3dm-webhook:1265–1295` accepts `cluster-up --trust-vault-ca dry`. Existing `bin/cluster-up:151–174,460–466` reaches the trust operation without a dry-run guard.
- `Makefile:207–219,1507–1527` follows `make up` with additional reconciliation targets. The proposed tests stop at the recorded spawn.

**Smallest fix:** Resolve effective preview mode once and use it throughout the lifecycle. Refuse trust-only previews until they have a safe implementation. Ensure preview execution cannot reach the subsequent reconciliation recipes.

### B3. Slash-command ArgoCD refusals are missing from the audit

**Reproduced.** Proposed `workers/slack-relay/index.js:633–650`, `scripts/lib/webhook/console_only.py:127–132`.

`/argocd-upgrade 7.9.1 infra` without confirmation returns usage and sends zero reports. A valid ACG upgrade forwards no channel ID.

This violates M6 and M8.

**Smallest fix:** Include `/argocd-upgrade` in the report vocabulary, report its usage refusals and include `channel_id` in successful forwarding.

### B4. A failed detached kill can subsequently be audited as allowed

**Reproduced.** Proposed `bin/k3dm-webhook:2077–2088,1093–1096,3077–3080`.

A simulated signal failure returned 503 and left the request marker. Retrying returned 202 and wrote an allowed audit line without another signal attempt.

The proposed tests substitute the detached-kill helper itself, hiding this behavior.

**Smallest fix:** Distinguish successful signal delivery from failed and previously requested operations. Test the actual helper with a mocked signal function.

### B5. The refusal-report route accepts unattributed records

**Reproduced.** Proposed `bin/k3dm-webhook:2721,2891–2896,2960–2972`, `scripts/lib/webhook/console_only.py:127–132`.

A reader-role request without a Slack identity or channel received HTTP 200 and wrote a refusal with an empty identity. The validator also accepts extra fields. The route shares the general API rate budget, so its separate limiter does not isolate normal API traffic.

**Smallest fix:** Require valid identity and channel fields, enforce the report schema, distinguish relay reports from direct bearer assertions and isolate the report rate budget. The operator should explicitly approve the identity trust boundary.

## SHOULD

| Finding | Evidence and smallest fix |
|---|---|
| Missing audit on malformed API input — reproduced | Proposed `bin/k3dm-webhook:3057,3123–3126`. A numeric kill job ID and a numeric teardown response URL each raised `TypeError` with zero audit lines. Validate types before creating jobs and return audited 400 responses. |
| Internal refusal contract has an exception — reproduced | `console_only.py:109–111`. An internal Hostinger up request with the trust flag reached the trust-only spawn. No Hostinger provisioning occurred, but N3 promises no spawn. Reject this combination explicitly. |
| Worker and Python disagree on whitespace — reproduced | Worker `index.js:59–64` and Python `console_only.py:28–48`. A provider followed by U+FEFF was accepted by the Worker and refused by Python. Define common token normalization and add the case to the shared table. |
| Immediate-refusal test cannot prove timing — reasoning only | `relay.test.mjs:41–45,380–387`. The harness awaits all background promises, while both simulated failures settle immediately. Use a pending report promise and assert that the Slack response completes before releasing it. |
| Open question 12 is stale — reproduced | Proposed `bin/k3dm-webhook:3086–3091`. A trust-only request with a numeric provider returned 400 and one denied line. Remove that half of the question. |

## What passed review

- Hostinger and hub teardown refusals across the tested Events, API and Worker paths.
- Hostinger bring-up refusal through the tested external paths.
- Explicit AWS, GCP and Azure teardown provider arguments.
- The listed environment scrub and AWS pin for the ArgoCD ACG upgrade.
- Ordinary API validation and response-based auditing.
- FIFO and symlink audit destination protections.
- Existing assertion changes for provider-specific teardown arguments and refused API requests.
- An old webhook returns 404 for the new refusal route without starting a job.

Child 1 can deliver the console-only protections independently of child 2 once the blocking issues are addressed. The approval-card work can remain separate.

## Operator questions and cuts

Retain operator decisions **1–6 and 14**, including acceptable audit loss, retention, account attribution and console-only scope. Add the refusal-report identity and deployment-order decisions.

Treat **7–13** as engineering or deployment matters, with the following exceptions and corrections.

- Question 7 needs the detached-kill fix before its description is accurate.
- Question 8 belongs in the deployment checklist.
- Question 10 needs the inherited dry-run correction.
- Question 12 should retain only the unresolved slash-only input issue.

Cut the dead Worker reply branches, redundant classification calls and unsupported deployment-safety claims. Keep the shared table, spawner guard and existing protected-file test intact.

## Actual gate output

All test commands were serialized with `nice -n 15`, scratch HOME and stub commands first in PATH.

### Pre-fix

```text
ERROR scripts/tests/bin/test_webhook_console_only.py
!!!!!!!!!!!!!!!!!!!! Interrupted: 1 error during collection !!!!!!!!!!!!!!!!!!!!
1 error in 0.06s

106 failed, 13 passed in 5.57s

Ran 13 tests in 0.016s

FAILED (failures=7)

ℹ tests 66
ℹ suites 0
ℹ pass 59
ℹ fail 7
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 99.650583
```

The collection error was the expected missing `audit_vocab` module. The pre-fix failures included the named N1–N9 regression groups.

### Reconstructed rev 4

```text
........................................................................ [ 38%]
........................................................................ [ 76%]
.............................................                            [100%]
189 passed in 0.69s

.............
----------------------------------------------------------------------
Ran 13 tests in 0.017s

OK

ℹ tests 66
ℹ suites 0
ℹ pass 66
ℹ fail 0
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 122.771917
```

### Additional guarded probes

```text
old webhook 202 ('down', 'gcp') {}
old report 404
.
1 passed in 0.60s

detached 503 denied total signal calls 1
detached 202 allowed total signal calls 1
kill TypeError audit delta 0
down TypeError audit delta 0
trust-vault-ca 400 audit delta 1
reader report 200 identity ''
trust preview {'dry_run': True, 'trust_vault_ca': True}
python BOM ('unavailable', None)
.
1 passed in 0.44s

review /argocd-upgrade "7.9.1 infra" 0 undefined undefined undefined
review /argocd-upgrade "7.9.1 acg" 1 undefined undefined undefined
review /cluster-down "gcp dry" 1 CTEST1 gcp true
review /cluster-down "aws<U+FEFF>" 1 CTEST1 aws undefined

report 200
report 200
next API 429 lines 2
.
1 passed in 0.58s

Ran 1 test in 0.004s

OK
inherited preview: recorded 1 checked 0
cleanup threads 1
internal hostinger+trust spawn count 1
```

These probes passed by confirming the reported behavior. The signal and lifecycle operations were mocked.

The stub log contained only intercepted `security` calls. No real Keychain, lifecycle, network or deployment operation ran.

The broader `make test`, `make test-pytest`, shellcheck and `_agent_audit` gates were not run under the dispatched brief's read-only and guarded-execution restrictions. I did not independently rerun the 46 mutants.

## Changed files

**None in the working tree.** All reconstruction and review probes were confined to scratch storage. `git status --short` returned empty output. No staging, commits, pushes or memory-bank changes were made.
