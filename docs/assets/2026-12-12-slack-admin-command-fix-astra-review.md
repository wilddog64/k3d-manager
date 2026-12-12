# Review verdict — NOT READY

The supplied spec is explicitly a **blind, read-only review brief**. I completed the review against the working tree. The underlying implementation spec remains marked draft, with intent approval pending at lines 68–70.

| Child | Verdict | Principal issue |
|---|---|---|
| 1 — Console-only teardown | NOT READY | Provider isolation, audit ordering and unsafe test fixture instructions |
| 2 — Events approval cards | NOT READY | Approval identity, single-use guarantees and authorization ordering |
| 3 — Slash-command approvals | NOT READY | Incomplete routing, attribution and execution contract |
| 4 — Agent authority | NOT READY | Reader-level execution still enables filing |

## BLOCKING findings

### 1. The teardown test stubs the wrong function

**Child 1** — Fix spec lines 213–215, `scripts/lib/webhook/lifecycle.py:64-67,390`, `scripts/tests/bin/webhook_lifecycle.py:243-248,294-295`.

Test 10 instructs the implementer to stub `_spawn_job`. The teardown implementation calls `_posix_spawn_job`. Replacing the former after runtime configuration leaves the latter unchanged.

This makes the prescribed pre-fix test unsafe.

**Fix:** Stub `_posix_spawn_job` explicitly, assert the installed stub's identity before invoking `_run_cluster`, and use the same fixture for the positive ACG control. Stub failure analysis and metrics too.

### 2. Provider and environment isolation are incomplete

**Child 1** — Fix spec lines 108–120, `scripts/lib/webhook/lifecycle.py:302-303,375-390`, `Makefile:292-318`.

The proposed explicit provider and `KEEP_LOCAL=1` are correct improvements. The environment remains a copy of the webhook environment with six keys removed. Inherited Make configuration remains outside the specified scrub.

Additionally, the current lifecycle implementation defaults unknown providers to AWS and treats every non-up action as down.

**Fix:** Require an exact validated action/provider pair before constructing teardown argv. Isolate inherited Make configuration, including `MAKEFLAGS`, `GNUMAKEFLAGS` and `MAKEFILES`. Add offline argv/environment tests covering these cases.

### 3. The API authorization and audit requirements conflict

**Children 1–3** — Fix spec lines 211, 435–448, `bin/k3dm-webhook:2863-2886,2964-3001`, `scripts/lib/webhook/policy.py:157-173,189-203`.

- The API records `allowed` before validating the requested provider. Adding the proposed refusal audit inside the handler produces two contradictory records.
- Test 8 expects HTTP 400 for a cloud-runner Hostinger request. Existing capability enforcement returns 403 first.
- The existing `trust_vault_ca` condition bypasses normal provider validation.

**Fix:** Define a single authorization and validation sequence with one terminal audit decision. Preserve the cloud-runner capability denial and specify its expected status. Require down-provider validation independently of trust flags.

### 4. The reused approval decision loses the clicker's identity

**Child 2** — Fix spec lines 152–155, `scripts/lib/webhook/cloud_approval.py:52-58,184-216`, `workers/slack-relay/index.js:229-235`.

The Worker returns `approved_by`, but `Decision` has no corresponding field. The reused `decide()` discards it. The proposed drain therefore lacks the identity needed for its admin check and click audit.

The helper also defaults a missing decision to approval and emits `drop` alongside successful decisions. Treating every drop as a denied attempt would produce misleading audit records.

**Fix:** Specify an admin-specific decision contract retaining the validated clicker, explicit decision, requester metadata and terminal reason. Reject missing decisions. Separate KV cleanup instructions from user-visible decisions.

### 5. Single-use approval is insufficiently specified

**Child 2** — `workers/slack-relay/index.js:276-294`, `scripts/lib/webhook/cloud_approval.py:96-118,184-216`, `bin/k3dm-cloud-bridge:745-763`.

The Worker checks for an existing decision and writes it in separate operations. Concurrent clicks can race. Atomic file replacement also does not serialize concurrent webhook admissions and drains.

The existing bridge persists the consumed decision before execution and rechecks expiry immediately before running. The proposed webhook drain does not specify equivalent ordering.

**Fix:** Define serialized state transitions, durable consumption before execution, a final expiry check, duplicate handling and restart behavior. Add concurrent approval/denial, repeated drain, interrupted-save and restart tests.

### 6. The proposed card gate precedes target-specific authorization

**Child 2** — Fix spec lines 150–155, `bin/k3dm-webhook:917-924,960-991`.

The general role check explicitly exempts `k3dm`. Its actual authorization occurs later, after parsing the target. Inserting the gate immediately after the general check allows an unauthorized requester to create a privileged approval request. The drain subsequently executes using the admin role.

**Fix:** Parse and authorize the complete request before admission. Preserve requester identity and role separately from approver identity. Use one canonical representation for authorization, card display and execution.

### 7. The audit contract cannot currently cover every promised path

**Children 1–3** — Fix spec lines 435–461, `bin/k3dm-webhook:2758-2772,2785-2826`, `scripts/lib/webhook/policy.py:227-244`, `workers/slack-relay/index.js:270-294,415-423,494-499,605-607`.

Several paths lack the required metadata or never reach the proposed writer.

- Unallowlisted Events requests return before the handler audit.
- Worker-rejected clicks never reach the webhook drain.
- The stored approval request omits the original event ID and provenance.
- Refresh and Argo CD slash payloads omit channel identity.
- Existing audit fields accept raw provider, action and source-command values.
- The Worker refusal log introduces another location containing Slack identities, contradicting the stated retention policy.

**Fix:** Define ownership of each audit step, propagate immutable request metadata, sanitize existing fields against fixed vocabularies, and explicitly document Worker-side identity retention. Add rejection and redaction tests for every ingress.

### 8. The agent proposal does not disable filing

**Child 4** — Fix spec line 166, `scripts/lib/webhook/agent.py:600-607,958-959,1018-1041`.

Fix mode checks role. Filing mode checks only the question. Downgrading an Events request to reader leaves the filing branch enabled.

**Fix:** Require explicit authorization for both filing and fixing, with separate positive and negative controls across Events and slash requests.

## SHOULD findings

- **Alias coverage.** `bin/k3dm-webhook:807-819,911-914,2792-2809` excludes bare `down`, `up` and `resume` from the routing sets. The spec must distinguish reachable slash-prefixed thread aliases from ignored bare aliases. Test 5 cannot establish its claimed pre-fix execution through every described ingress.
- **Mixed providers.** `bin/k3dm-webhook:630-639` selects the first recognized provider. Specify rejection of ambiguous multiple-provider requests, including two different ACG providers.
- **Slash cleanup.** `workers/slack-relay/index.js:524-537` treats `apply` as confirmation. Events explicitly refuses it at `bin/k3dm-webhook:1215-1224`. Child 3 must reconcile this difference.
- **Approval display.** `scripts/lib/hermes/approvals.py:62-79` uses Markdown and truncates confirmation text. Require inert rendering and proof that the complete approved action is visible.
- **Agent-independent destructive operations.** `bin/k3dm-webhook:1052-1058` permits an operator to interrupt a running job. Resolve the outstanding `kill` policy before claiming every destructive command requires approval.
- **Audit permissions.** A failure to narrow existing permissions conflicts with the unconditional owner-only guarantee. Define the failure behavior and evidence explicitly.
- **Hub refusal wording.** `Makefile:290-318` establishes that hub deletion can accompany remote teardown. The refusal must identify a verified hub-only console workflow. Test 20 currently expects the Hostinger command even for a hub refusal.

## Acceptance and evidence review

| Requirement | Assessment |
|---|---|
| N1 | Hostinger execution exists pre-fix. Hub and bare-alias cases do not establish the same pre-fix failure. |
| N2 | Admin acceptance exists pre-fix. Cloud-runner already rejects non-AWS lifecycle requests. |
| N3 | Pre-fix execution exists, but the prescribed stub is incorrect. |
| N4 | The inherited-provider defect is confirmed. Test 11 references a module absent pre-fix. Test 12 provides the behavioral control. |
| N5 | Hostinger relays pre-fix. Hub already fails provider validation. |
| N6 | Existing Events execution supports the claimed behavioral regression tests for valid commands. |
| N7 | Mutants cover basic checks but omit concurrency, restart and missing-decision behavior. |
| N8 | Prefix separation is correct. Test 44 proves filtering only, without proving the bridge never deletes admin records. |
| N9 | Tests 50–51 establish missing attribution. They do not independently establish redaction. The mode mutant can survive when `fchmod` corrects the initial permissions. |

The mutant failure lists also need revision. For example, removing the card gate affects the audit and forged-message tests beyond M-j's declared list. M-a cannot make the existing hub parser queue a hub teardown merely by removing the new refusal.

**Evidence intents:** E1 overstates environment isolation. E2 promises only the operator's click while the specification permits another admin. E3 needs independent no-execution evidence before its live exercise. E4 and E5 remain unperformed operator evidence.

## Checked and found sound

- `bin/cluster-down:170-188` implements both GCP and Azure teardown. The source-code portion of open question 5 is settled.
- `Makefile:311` and `scripts/lib/providers/k3s-hostinger.sh:1130-1157` confirm the reported Hostinger teardown risk.
- `scripts/lib/webhook/cloud_actions.py:23-24` fixes cloud lifecycle requests to AWS. `policy.py:35` independently restricts cloud-runner capabilities.
- `scripts/lib/webhook/make_targets.py:24-58,77-102` excludes direct teardown targets and teardown-variable arguments. I found no direct teardown invocation in the inspected allowlisted Makefile recipes. Complete transitive verification remains owed.
- Events and API resume handlers restrict providers to the ACG set.
- The proposed separate approval prefix and unchanged cloud regex are appropriate.
- The design correctly avoids relying on undocumented message fields to distinguish human and app authorship.

## Rules gates and output

The named review brief specifies read-only restrictions, with no executable test gates. I did not run implementation suites, mutation tests, `_agent_audit`, live commands, network requests or Keychain operations.

Actual working-tree verification output:

```text
$ git diff --check
$ git status --short
```

Both produced no output. No implementation or test results are claimed.

**Changed files:** None.