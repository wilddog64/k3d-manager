# Fable review: Slack admin-command fix, child 1 rev 3

**Reviewer:** Fable, blind, read-only. **Date:** 2026-12-12. **Verdict:** READY WITH FIXES. As received. Claude accepts its point that the bats `git diff` assertion is not stale, so edit S2 and its approval request are dropped in rev 4.

# Blind review: Slack admin fix, child 1 rev 3

**Verdict: READY WITH FIXES.**

No Slack route got a Hostinger or hub teardown, or a Hostinger bring-up, through. Three Acceptance guarantees are false as written, and three things the operator is being asked about are described wrongly.

I built the fix from the spec text alone in a scratch clone with no remote. All 51 edits matched exactly once and the 4 new files applied. Line numbers below are in that patched copy unless they say "spec".

## What I ran

| Run | Result |
|---|---|
| Spec's two new pytest files, fixed tree | `114 passed` |
| `webhook_lifecycle` unittest, fixed tree | `Ran 28 tests ... OK` |
| `node --test workers/slack-relay/test/` | `tests 69, pass 69, fail 0` |
| Spec's handler test file on the pre-fix copy | `61 failed, 12 passed`; the 12 are the same controls the spec names |
| My probes (pytest, unittest, node) | results quoted per finding |

Not run: bats, the full pytest set, ruff, `docs-regen`, and the mutants.

Everything ran under `env -i`, scratch HOME, stubs first in PATH, the spec's spawner guard, `nice -n 15`, one command at a time. The stub log holds only the two `security find-generic-password` lookups the webhook makes at import, which went to the stub. No environment was printed and I saw no credential value. The real repo is unchanged by me; its HEAD moved to `03f8e1ad` during the review from another session.

## BLOCKING (a stated guarantee is false; each fix is small)

**B1. N2 is false: the API accepts a teardown for a provider outside the set when `trust_vault_ca` is true.** Reproduced.
- Where: `bin/k3dm-webhook:3068` (edit B22) skips the provider check whenever the flag is set. `api_cluster_refusal` (`console_only.py:125`) lower-cases and splits before classifying, so it passes `"AWS"`, `" aws"`, `"aws "` and `"aws\xa0"`.
- Input: `POST /api/v1/cluster {"action":"down","provider":"AWS","trust_vault_ca":true}`.
- Output: `PROBE p9b odd down queued: ("'down'", "'AWS'", 'True', 202)`, the same for the other three spellings, and an `allowed` audit line with provider `other`.
- Consequence: nothing is spawned, because `down_argv` raises. For `"AWS"` the job then goes down the failure path: `output-head ['ERROR: provider is not allowed for a Slack teardown', 'Traceback ...'] hits ['...write_failure_note']`. That is the failure note, analysis and metrics push that N3 rules out.
- Smallest fix: at B22 use `if not (trust_vault_ca and action == "up") and provider not in ("aws", "gcp", "az")`. Also make `down_provider_refusal` an exact membership test with no lower-casing. Add the four spellings with the flag to T28.

**B2. N6 is false: the API writes an `allowed` line for requests it then refuses.** Reproduced.
- Where: the allow-audit (edit B21, after `bin/k3dm-webhook:2940`) runs before all handler validation.
- Output:
  - `['up','hub'], 400, [('cluster-up','allowed','','hub','')]`
  - `['up', None], 400, [('cluster-up','allowed',...)]`
  - `['kill', None], 400, [('cluster-kill','allowed',...)]`
  - down aws while a job runs: `(409, [('cluster-down','allowed','','aws','')])`
- The Events path writes `denied job-running` for the same situation, so the two paths disagree.
- Smallest fix: narrow N6 and M6 to say the API line records authorisation, not outcome. Or write a `denied` line with reasons `invalid-request` and `job-running` at those returns in the cluster handler.

**B3. M6 and the plain-words summary are false for refused `cluster-resume` and `kill`.** Reproduced.
- Zero audit lines for each of:
  - `cluster-resume hostinger`, `cluster-resume hub`, `/resume hostinger`, and bare `cluster-resume` (`bin/k3dm-webhook:1186`)
  - `cluster-resume aws` while a job runs
  - `kill` and `kill deadbeef` (`:1091-1093` and the target-resolution return)
- A verifier writing tests from Acceptance alone will go red on M6.
- Smallest fix: add `_audit_slack_attempt(..., "denied", ...)` at those returns. Or reword M6 and the summary to "every cluster-down and cluster-up attempt, and every allowed cluster-resume and kill", which is what edit D4 already says.

## SHOULD

**S1. The S2 approval request is described wrongly; the bats assertion is not stale.** Reproduced with git.
- The guard runs `git diff --name-only`, which sees unstaged edits only.
- Dirty scratch tree: it lists `bin/k3dm-webhook` and `scripts/lib/webhook/policy.py`. Same content after `git add -A`: empty output, rc 0.
- So spec:35 ("on any branch that edits the webhook it can only fail") and spec:37 ("cannot land with a green bats suite") are false. `bin/k3dm-codex-dispatch:1582` refuses to land a dirty worktree, so land-time tests see a clean tree.
- The test is red only while a worker's edits are uncommitted, which is also how the proof run saw it.
- Fix: drop S2 and its approval request, and tell the worker test 7 is expected red until commit. Or keep S2 and state the real reason.

**S2. Open question 2 misstates the old behaviour.** Reproduced on the pre-fix copy.
- `PROBE y1 pre-fix argv for down+trust: ['make', 'down', 'KEEP_LOCAL=1'] metrics pushed: 0`. It already ran a teardown, not the trust command.
- After the fix the teardown is audited under the trust policy name: `{'action': 'cluster-trust-vault-ca', 'request_action': 'down', 'provider': 'aws', 'decision': 'allowed'}`.
- Recommendation: refuse `action=down` with `trust_vault_ca` (400, denied line). That also closes B1.

**S3. A refused slash command leaves no durable record.** Reasoning for the Cloudflare part; the doc claim is reproduced false.
- The Worker refuses `/cluster-down hostinger` itself, so the hub audit file never sees it. The only trace is one `console.log`.
- `workers/slack-relay/wrangler.toml` has no `[observability]` block. As far as I know the line is then live-tail only; this needs proof from Cloudflare's docs for the deployed setup.
- spec:90 says the Free-plan limit "is recorded in `docs/architecture/cloudflare-slack-relay.md`". A grep for `Free` or `retention` in that file finds nothing, and edit D6 does not add it.
- The live evidence items E2 and E3 never exercise the slash path either.
- Fix: enable Workers Logs and record the proven retention, or have the Worker post an audit-only record to the webhook. Add a live step for `/cluster-down hostinger` as a slash command. This belongs in the open questions.

**S4. "Raw values never reach the audit file" is false for two existing fields.** Reproduced.
- `actor` (`policy.py:261`): header `X-K3DM-Actor: CANARY-lemon-42 free text` gives `p3 canary-in-audit-file: True`. The Worker builds this header from the Slack `user_name`.
- `action` on the make route: `{"target":"CANARY-lemon-42"}` gives `['make:CANARY-lemon-42']`.
- Edge case: a Slack role-map value that is a capability role gives `('thread-canary-lemon-42','denied','cloud-runner')` from the message's first word.
- Fix: pass `actor` and `action_name` through a regex label, or narrow the claim in `audit_vocab.py`, the Audit section, N7 and edit D7 to the fields actually labelled.

**S5. `_run_cluster_resume` has no refusal of its own.** Reproduced at function level.
- `PROBE z1 _run_cluster_resume('hostinger') argv handed to the (stub) spawner: [['make','up','CLUSTER_PROVIDER=k3s-hostinger','K3DM_RESUME=1']]` (`lifecycle.py:470`).
- Not reachable today: both callers validate (`bin/k3dm-webhook:1186` and the API resume handler).
- Fix: add the same two-line first-statement refusal that `_run_cluster` received.

**S6. Unallowlisted `/resume aws` in a thread writes no line.** Reproduced: `('/resume aws','thread',[])`, while `/up` and `/down` do. Fix: add `"resume"` to the tuple at `bin/k3dm-webhook:2812`.

## NIT

- **Anchor directory on refusal.** The behaviour table (spec:55) and E2 say "no job directory" on a refusal. A top-level or orphan refusal leaves one: `p12: (1, ['thread-anchor'])`. Say "no job with an action file". Reproduced.
- **Trust-only notices name Hostinger.** They read `cluster-up (hostinger) started` and `cluster-up (hostinger) — success`, and the job's provider file says `hostinger`. That is confusing next to the new rule. Reproduced.
- **M3 wording on DRY_RUN.** An inherited `DRY_RUN=1` makes a non-dry request dry, yet it still reports success and pushes metrics. This errs on the safe side. T58 pops the variable first, so it cannot see this. Reproduced.
- **Scrub is a denylist.** `BASH_ENV`, `ENV`, `GCP_PROJECT`, `KUBECONFIG` and `FRONTEND_PF_PLIST` pass through to `make`. The plain-words claim should name the listed variables only. Reproduced by key names.
- **Sender identity is account-level.** The API-path sender comes from the request body, so it is asserted by the bearer-token holder. On Events it is the Slack account, not the person or agent typing. Intent E3's "exactly who asked" should say "which Slack account". Reasoning only.
- **M7 on the allowed path.** No spec test covers it, though it holds: with the audit open failing, `cluster-down aws dry-run` still queued and API down gcp returned 202. Add one test.
- **Manifest hints.** The bats check at `slack_slash_commands.bats:47` now passes only because of the status and refresh hints. Nothing pins the new up and down hints, and the operator must update the live Slack manifest by hand. Reasoning only.
- **`cluster-up aws dry_run`** (typo) runs a real bring-up. Teardown is now strict about this; bring-up is not. Reproduced.
- **Existing crashes, outside this child.** Event text `/` raises `IndexError` in `do_POST`. A trust-only API body with a non-string provider raises `TypeError` after the allow line. Reproduced.

## Checked and found sound

- **Events `cluster-down`.** 31,280 fuzzed messages across five command spellings, odd separators (tab, newline, NBSP, em space), case, mrkdwn wrappers, zero-width characters and `KEY=value` tokens. Only 210 queued, each exactly one of aws, gcp, az with the right dry flag. No allowed line for any other provider.
- **API `/api/v1/cluster`.** 2,475 bodies over odd actions, providers, types and trust values. No Hostinger or hub teardown and no Hostinger up was queued. The only anomalies are B1.
- **Worker.** About 1,250 texts including `constructor`, `__proto__` and `azure`. It relayed only single aws, gcp or az. Every refusal had a text and exactly one log line; invalid user ids log as `other`.
- **Other routes.**
  - `/k3dm down` with `CLUSTER_PROVIDER=k3s-hostinger confirm` returns 400 `unknown target`.
  - `trust-vault-ca` rejects `CLUSTER_PROVIDER`.
  - API `cluster-resume` accepts only aws, gcp, az.
  - `cleanup-stale-sandbox` runs only its local script.
  - Cloud actions are fixed to aws.
  - `cluster-refresh hostinger` is a reconcile, not a teardown.
- **Pinned argv.** `make down KEEP_LOCAL=1 CLUSTER_PROVIDER=k3s-<p>` per provider. By reading `Makefile:292-317` and `bin/cluster-down`, the hub is only deleted with `--delete-hub` or provider `k3d`, neither reachable here. The dry-run path is guarded throughout the keep-hub branch, and deployment metrics skip under `DRY_RUN`. I did not run `make`.
- **Thread-local.** Eight concurrent guarded commands with different senders and contexts gave 8 lines and 0 mismatches.
- **Agent commands.** Not tested. By reading only: `bin/k3dm-ask-bash` blocks `make` and `ssh` outside `fix-*`.

## Safe and honest landed alone?

Safe, yes. The webhook promote is what closes the hole; the Worker change is extra defence and lands only at merge to `main`. In the window between, the old Worker still relays `/cluster-down hostinger`; the new API refuses it, but the old Worker has already replied "Tearing down the permanent Hostinger app cluster". That is misleading and worth a line in the spec.

Honest only after B2, B3, S3 and S4 are fixed or reworded. The parent bug must stay OPEN, because wet ACG teardown, `argocd-upgrade infra confirm`, `cleanup-stale-sandbox confirm` and admin `k3dm` targets still run from any app posting as the operator until child 2.

## What I would cut

- Edit S2 and its approval request (see S1).
- The lower-case and split normalisation in `api_cluster_refusal`; it is the source of B1.
- T54 and T67. They pin behaviour child 2 will change, or the Worker filter this child does not touch.
- `MAKEOVERRIDES` in the scrub list; make does not read it from the environment.
- The D7 sentence "no request text is written", unless S4 is fixed.

## Open questions for the operator

The six listed are real. Two things the operator is asked to decide are misdescribed:
- **Question 2** says the old behaviour was the trust command; it was already a teardown (S2).
- **The S2 approval** is not one of the six but is an operator decision, and it rests on a false premise (S1).

Missing questions:
1. Should refused `cluster-resume` and `kill`, and API requests refused after authorisation, get `denied` lines, or should the guarantee be narrowed (B2, B3)?
2. Where is a refused slash attempt durably recorded, and what loss is acceptable (S3)?
3. Is a local file with no reader, no rotation, and writable by the webhook's own user an acceptable security audit?
4. Is account-level identity, caller-asserted on the API path, enough for "identify who issues command"?
5. Should a contradictory `down` plus `trust_vault_ca` body be refused outright?

## Files

Everything is under `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/`:
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/repo/scripts/tests/bin/test_fable_probe.py`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/repo/scripts/tests/bin/fable_lifecycle_probe.py`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/repo/workers/slack-relay/test/fable.probe.mjs`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/prefix-src/scripts/tests/bin/fable_prefix_probe.py`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/tools/apply.py`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/tools/run.sh`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/stub.log`
- `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/repo` is the patched copy; `/private/tmp/claude-501/s/637390814052/scratchpad/fable-slack/prefix-src` is the pre-fix copy.
- Spec reviewed: `/Users/cliang/src/gitrepo/personal/k3d-manager/docs/bugs/2026-12-12-slack-admin-child-1-console-only-teardown-and-audit.md`
