# Blind review brief — v1.47.0 plan 1: cloud-bridge Tier 2 (`make-e2e-sandbox` under `cloud-runner`)

**Status:** review brief, 2026-11-29
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "did Fable/Neon review plan 1 yet? if not, have them review plan 1 and send intent back to me for approval"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/v1.47.0-cloud-bridge-e2e-sandbox.md` (written 2026-10-17, not yet reviewed). Then the code it builds on, at
the places it cites: `scripts/lib/webhook/cloud_actions.py` (`ACTION_ALLOWLIST`), `scripts/lib/webhook/policy.py`
(`CLOUD_RUNNER_TARGETS`, `_role_allows`, `_ROLE_LEVELS`), `bin/k3dm-cloud-bridge` (token selection, `validate_request`),
`bin/k3dm-webhook` (`make` and `cluster` handlers, `_running_cluster_job`, `_redact_secrets`, `_notify_job`, job output
and `job-status`), `scripts/plugins/e2e.sh` (`e2e_verify_sandbox`, ACG session preflight),
`scripts/plugins/e2e_remote.sh` (`_e2e_remote_lock_acquire`), `scripts/tests/bin/test_cloud_bridge.py`
(`NEVER_EXPOSED`), `docs/plans/v1.41.0-cloud-bridge-e2e-dispatch.md`,
`docs/plans/v1.46.0-cloud-request-submitter-authentication.md`, `docs/howto/cloud-session-requests.md`,
`docs/architecture/cloud-bridge.md`.

The spec was written six weeks ago, before v1.46.0 landed. Check every file:line and function name it cites still
exists and behaves as it says on today's branch.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-cloud-bridge-e2e-sandbox.md` | read only (start here) |
| `bin/k3dm-webhook`, `bin/k3dm-cloud-bridge`, `scripts/plugins/e2e.sh` | read only |
| `scripts/lib/webhook/cloud_actions.py`, `scripts/lib/webhook/policy.py` | read only |

## Questions

1. **Security:** with a prompt-injected cloud session as the attacker, what is the worst a `make-e2e-sandbox` request can
   do? Can it choose anything (args, env, target suffix, alias)? Does the bridge ever present the admin token? Is the M4
   pattern redaction applied on every path output leaves the hub (job-status, Slack notice, logs, run dir, metrics)?
   Are the patterns enough for what Tier 2 actually prints (Stripe, Keycloak, Vault, ACG/AWS keys, kubeconfig)?
2. **Lock (M2/M3):** is the `mkdir` lock taken on every Tier 2 entry path (tmux, Slack `/k3dm`, bridge,
   `e2e-sandbox-provision`), before any sandbox/AWS/kubectl call, and released on every exit? Can a crash leave a lock
   that blocks forever, and is "report stale, never clear" acceptable operationally? Any race between the M3 409 check
   and job start (TOCTOU)?
3. **Current code drift:** does v1.46.0 submitter authentication change how M1/M5 must be written (verified submitter,
   approval aliases, drain)? Is `_running_cluster_job()` still the right test? Anything else on the branch since
   2026-10-17 that the spec misses?
4. **Acceptance:** is every `must_not` red on the pre-fix tree as stated (N6 in particular)? Do E1–E4 prove their
   claims, or can a test pass without the change? Missing contract readers or writers (the `NEVER_EXPOSED` list, action
   counts in docs, Slack slash command set, metrics labels)? Is E5 (live) safe and enough?
5. **Scope and split:** right size for one plan? Would you split it into children (code vs docs, bridge vs `e2e.sh`)?
   Anything to cut?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
