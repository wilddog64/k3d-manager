# Astra review: Slack admin-command fix, child 1 rev 3

**Reviewer:** Astra (gpt-6.3-astra), blind, read-only. **Date:** 2026-12-12. **Verdict:** NOT READY. Claude confirmed in the code: the unpinned `make up` in the ACG upgrade, the early allowed audit line, unrecorded refusals, real cleanup after a failed dry run, and the API ignoring `dry_run`. As received.

# Verdict — NOT READY

Child 1 passes its proposed tests, but the fixed scratch copy still violates the Hostinger isolation, dry-run and audit guarantees. I reproduced the failures below without executing a lifecycle command.

All file references below refer to the reconstructed revision 3 scratch copy unless otherwise indicated.

## BLOCKING findings

### B1. ArgoCD upgrade can still bring up Hostinger

**Reproduced through the guarded spawner.**

- `bin/k3dm-webhook:1044–1067` accepts `argocd-upgrade 1.2.3 acg`.
- `scripts/lib/webhook/lifecycle.py:272–274` launches an unqualified `make up`.
- `bin/k3dm-webhook:602` inherits the webhook environment when no environment is supplied.
- `Makefile:207–214` selects Hostinger deployment when the inherited provider is `k3s-hostinger`.

The recorder confirmed that the upgrade supplies neither an explicit provider nor a replacement environment.

**Smallest fix** — Pin the ACG upgrade to `CLUSTER_PROVIDER=k3s-aws`, sanitize its Make environment and add a guarded regression test. This belongs in child 1 because the console-only guarantee must hold independently of child 2.

### B2. The API records refused requests as allowed

**Reproduced.** Violates M6 and N6.

`bin/k3dm-webhook:2948–2955` writes the generic allowed audit line before subsequent validation and conflict checks at `:3021–3082`.

| Input | HTTP response | Recorded decision |
|---|---:|---|
| `up`, provider `bad` | 400 | allowed |
| `down`, provider `gcp`, existing running job | 409 | allowed |

The same ordering affects invalid kill requests, notification routing errors and resume conflicts.

**Smallest fix** — Move lifecycle audit decisions to the terminal acceptance and refusal branches. Keep the existing policy-denial audit. Assert one line and the matching decision for every response class.

### B3. Refused resume, kill and Worker commands escape auditing

**Reproduced.** Violates M6 and M8.

| Input | Audit lines | Evidence |
|---|---:|---|
| Events `cluster-resume hostinger` | 0 | `bin/k3dm-webhook:1185–1192` |
| Events `kill deadbeef`, nonexistent job | 0 | `bin/k3dm-webhook:943–947` |
| Worker `/cluster-up bad` | 0 | `workers/slack-relay/index.js:477–481` |
| Worker `/cluster-resume hostinger` | 0 | `workers/slack-relay/index.js:554–558` |

The running-process kill branch also records allowed before attempting the signal and silently catches signal failures at `bin/k3dm-webhook:1076–1082`.

**Smallest fix** — Audit every terminal refusal, including usage, missing job, inactive job, conflict and failed signal. Route Worker lifecycle validation failures through its refusal logger.

### B4. Dry-run behavior is inconsistent and can cause real cleanup

**Reproduced with guarded recorders.**

- `scripts/lib/webhook/lifecycle.py:464–469` schedules `_run_cleanup` after a failed dry-run bring-up.
- `_run_cleanup` at `:156–164` performs real tunnel and kubeconfig cleanup without considering dry-run mode.
- `bin/k3dm-webhook:3100–3105` silently drops an API `dry_run: true` request.
- `scripts/lib/webhook/console_only.py:107–108` retains an inherited `DRY_RUN=1` even for an ordinary teardown. The proposed test at `scripts/tests/bin/webhook_lifecycle.py:690–704` explicitly removes that inherited value before testing its control.

The Worker also refuses `/cluster-down gcp dry-run`, despite `docs/howto/slack-slash-commands.md:85` saying slash lifecycle commands accept dry-run.

**Smallest fix** — Suppress cleanup for dry-run jobs. Explicitly validate and propagate supported dry-run requests, remove inherited dry-run state for ordinary jobs, and test both directions. Make the Worker and documentation agree.

### B5. API validation and execution disagree under the trust flag

**Reproduced.** Violates N2 and the audit guarantee.

`scripts/lib/webhook/console_only.py:121–130` splits and normalizes the provider as command tokens. The API later passes the original provider string to the job, and `bin/k3dm-webhook:3068` skips exact provider validation under the trust flag.

The following request returned HTTP 202 and created a job with an invalid provider string.

```json
{"action":"down","provider":"aws dry-run","trust_vault_ca":true}
```

A valid `down` request with the trust flag was also audited as `cluster-trust-vault-ca` while its queued operation was teardown.

**Smallest fix** — Validate teardown providers as exact canonical API values regardless of the trust flag. Use the same resolved action for policy, audit and execution. Resolve open question 2 before dispatch because the proposed behavior changes a formerly trust-only request into a destructive operation.

### B6. Raw audit fields bypass the vocabulary restrictions

**Reproduced.** Violates N7.

`scripts/lib/webhook/policy.py:156–158` accepts the actor header verbatim. The audit payload stores it directly at `:258–266`. A synthetic canary supplied in that header appeared unchanged in the audit file.

The Events helper at `bin/k3dm-webhook:918` similarly constructs the actor from the unvalidated user ID, despite separately validating `slack_user_id`.

**Smallest fix** — Construct actor labels from validated identity components. Bound and validate legacy actor values, and add canary assertions covering every serialized audit field.

## SHOULD findings

### S1. The no-thread acceptance criterion contradicts the implementation

**Reproduced.**

`bin/k3dm-webhook:2869–2886` creates an anchor directory and starts the guarded command thread before classification. The corresponding test at `scripts/tests/bin/test_webhook_slack_lifecycle_policy.py:202–210` explicitly expects the additional directory.

A refused Hostinger command created one dispatch thread and zero lifecycle jobs.

**Smallest fix** — Clarify N1 to prohibit lifecycle jobs, lifecycle worker threads and child processes while permitting the existing dispatch thread and reply anchor. Otherwise classification must move ahead of anchor creation.

### S2. The proposed Worker parity test proves less than claimed

**Reproduced.**

`scripts/tests/bin/test_webhook_console_only.py:220–232` compares the provider set and searches source text for mappings and replies. It does not execute corresponding classifier inputs.

For example, the Worker accepts `azure` and refuses `gcp dry-run`. Python rejects the former and accepts the latter.

**Smallest fix** — Run a shared input-and-outcome table against both implementations, explicitly accounting for approved aliases and transport differences.

### S3. The environment guarantee needs a stronger boundary

**Reasoning only.**

`scripts/lib/webhook/console_only.py:107–108` copies every environment key outside a denylist. `bin/k3dm-webhook:609–615` subsequently launches through a shell. The proposed tests establish removal of the twelve enumerated keys, but cannot establish the broader claim that inherited execution behavior is impossible.

**Smallest fix** — Define the trusted execution environment explicitly, including shell initialization and executable resolution. Narrow the acceptance wording if only the enumerated variables are intended to be covered.

### S4. The proposed audit writer can block on an unexpected file type

**Reasoning only.**

`scripts/lib/webhook/policy.py:237–243` opens the audit destination synchronously without establishing that it is a regular file. An existing FIFO can block the open indefinitely, before the exception handler can help.

**Smallest fix** — Reject nonregular destinations using nonblocking, no-follow opening and descriptor validation. Add a bounded offline failure test paired with a successful regular-file control.

## What I would cut

**The S2 git-diff assertion is genuinely stale.** The original `scripts/tests/plugins/slack_slash_commands.bats:141–143` tests unstaged working-tree state. It cannot enforce a permanent architectural guarantee after changes are committed.

The reconstructed diff produced exactly the two paths S2 proposes removing.

```text
bin/k3dm-webhook
scripts/lib/webhook/policy.py
```

I would retain the positive API-route assertion and replace the remaining working-tree cleanliness assertion with explicit behavior checks, subject to the operator's test-removal approval.

I would also cut the unreachable Hostinger Worker success messages and the claim that the current source-string parity test proves behavioral equivalence.

## Open questions

The existing six questions are incomplete. Before dispatch, resolve these additional points.

- Whether API dry-run requests must be supported or explicitly refused.
- Whether the trust flag on teardown should be rejected instead of silently changing the operation.
- Whether an audit decision describes authorization, successful queueing or successful signal delivery.
- Whether Worker-only refusals satisfy the audit requirement without a local audit record.
- Whether existing dispatch anchors and threads are exempt from N1.
- Whether the ACG ArgoCD upgrade path must always provision AWS.

## What checked out

- Direct Hostinger and hub teardown refusals worked across the tested Events, thread, orphan, API and Worker routes.
- Allowed teardown argument vectors explicitly selected AWS, GCP and Azure.
- The listed Make and provider environment variables were removed from recorded teardown invocations.
- The GCP and Azure provider deletion operations have dry-run guards on static inspection.
- The `k3dm` target allowlist contains no direct teardown target. Sandbox provisioning explicitly selects AWS.
- Stale sandbox cleanup rejects non-AWS providers.
- Resume entry points reject Hostinger.
- The cloud action registry fixes sandbox lifecycle requests to AWS.
- The thread-local audit context is cleared in `finally`.
- The tested owner-only permissions and ordinary audit-write failure behavior passed.
- Hostinger refresh does not invoke the provider's cluster deployment or destruction functions. It does perform reconciliation, so describing all Hostinger operations as console-only is too broad.
- I found no additional proven direct teardown route through the inspected agent command handlers. Agent execution was not exercised.

## Gate output

The review ran against `ba196cc0` in a scratch copy under the supplied `$TMPDIR`. Test execution was serialized with `nice -n 15`, scratch HOME, command stubs and the specified spawner guards.

The sandbox initially rejected setting niceness. I reran the tests with approved execution outside that restriction.

### Exact-block reconstruction

```text
tests 9 edits applied once each
fix 43 edits applied once each
```

### Pre-fix Python tests

The new Events/API tests and guarded lifecycle class were run together.

```text
65 failed, 14 passed in 0.79s
```

### Pre-fix Worker tests

```text
✖ cluster-down hostinger and k3s-hostinger are refused with the console command and never relayed (0.787291ms)
✖ cluster-down hub and k3d are refused with the hub console command and never relayed (0.845083ms)
✖ cluster-down with other words or several words gets the fixed text and never relays (0.4195ms)
✖ cluster-up hostinger is refused with the console command; cluster-up aws, cluster-resume and cluster-refresh hostinger still relay (0.468916ms)
✖ cluster-down and cluster-up refusals log user id, command and reason only (0.488292ms)
✖ an unrecognized cluster name never silently retargets the command (0.402834ms)
ℹ tests 69
ℹ suites 0
ℹ pass 63
ℹ fail 6
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 102.350583
```

### Fixed Python tests

```text
........................................................................ [ 60%]
................................................                         [100%]
120 passed in 0.87s
```

### Fixed Worker tests

```text
ℹ tests 69
ℹ suites 0
ℹ pass 69
ℹ fail 0
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 105.167
```

### Independent review probes

These diagnostic tests recorded the observed behavior. Their passing status means the probes completed.

```text
cluster-resume hostinger lines 0
kill deadbeef lines 0
cluster-down hub lines 1
{'action': 'up', 'provider': 'bad'} 400 allowed cluster-up kwargs -
{'action': 'down', 'provider': 'aws dry-run', 'trust_vault_ca': True} 202 allowed cluster-trust-vault-ca kwargs {}
{'action': 'down', 'provider': 'aws', 'dry_run': True} 202 allowed cluster-down kwargs {}
{'action': 'down', 'provider': 'aws', 'trust_vault_ca': True} 202 allowed cluster-trust-vault-ca kwargs {}
{'action': 'down', 'provider': 'gcp'} 409 allowed cluster-down kwargs -
actor canary persisted True
refusal threads 1 cluster jobs 0
upgrade argv ['make', 'up'] inherits env True
2 passed, 73 deselected in 0.41s
```

```text
probe up bad logs 0 relay 0
probe resume hostinger logs 0 relay 0
probe down gcp dry-run logs 1 relay 0
probe down azure logs 0 relay 1
probe down hub logs 1 relay 0
✔ review probes (16.877292ms)
ℹ tests 1
ℹ suites 0
ℹ pass 1
ℹ fail 0
ℹ cancelled 0
ℹ skipped 0
ℹ todo 0
ℹ duration_ms 99.960584
```

```text
ordinary down inherited dry flag True
failed dry up queued _run_cleanup
.
1 passed in 0.23s
```

### Targeted documentation regeneration

```text
docs/architecture/webhook-server.md: block webhook-modules regenerated
docs/architecture/webhook-server.md: block webhook-monolith-size regenerated
webhook-server.md regeneration check OK
```

### Gates not run

The review brief mandates read-only, guarded offline execution. I did not run repository-wide `make test`, `make test-pytest`, `_agent_audit`, unrestricted lifecycle suites, the full documentation scan, or the implementation spec's mutation campaign. No shell files were edited in the worktree.

No live lifecycle commands, network calls, Slack requests, Keychain access or cluster operations were performed.

## Changed files

**Worktree files changed — none.** `git status --short` returned no output.

The reconstruction, diagnostic probes and generated documentation existed only in the temporary review copy. The dispatched review brief explicitly requires the working tree to remain unchanged.
