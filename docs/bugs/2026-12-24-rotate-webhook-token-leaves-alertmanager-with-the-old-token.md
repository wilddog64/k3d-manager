# `make rotate-webhook-token` leaves Alertmanager with the old token: every alert analysis and CVE fix request gets 401

**Status:** LIVE-VERIFIED — `6d09c053`, RT-E2 passed 2026-12-27, `docs/plans/v1.51.2-rotate-webhook-token-all-readers.md`, on the hub since 2026-12-25 16:23 (captured 2026-12-24)
**Priority:** P2 (proposed; one command repairs it, but nothing reports the failure)
**Triage:** next work after raptor is workable, not at the Sunday groom — operator, 2026-12-24 ("this is kind affect our daily monitoring system, I'd like to see it happen sooner than late. we can work on this after raptor reach workable state")
**Introduced by:** pre-existing (`bin/rotate-webhook-token` is from v1.6.0; Alertmanager became a reader of the token later)
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Fix commit:** `6d09c053`
**Live evidence:** 2026-12-27 · run webhook-token-rt-e2 · env m5 · scenario token-change-then-slack-and-alert · commit 87b8cbe2 · proves fix
**Live evidence detail:** [`docs/assets/2026-12-27-webhook-token-live-rt-e2.txt`](../assets/2026-12-27-webhook-token-live-rt-e2.txt)
**Prior art:** `docs/bugs/2026-12-23-rotate-webhook-token-says-missing-when-keychain-is-locked.md` (exact read) — same script, another fault; `docs/plans/v1.18.0-webhook-token-secret-dr.md` — made the function that copies the token into the cluster

## What happened

Read-only look at the hub (`m5-air`), 2026-12-24 20:50 PST:

- Keychain item `k3dm-webhook-token` changed 2026-12-23T22:05:47Z; the webhook restarted at 22:05:48Z. The operator had run the token change after the deploy.
- Secret `cicd/k3dm-webhook-token` was last written 2026-10-30T21:05:06Z. Alertmanager reads it for `/api/v1/analyze` and `/api/v1/cve-remediate`.
- Webhook log: last `POST /api/v1/analyze` with 202 at 2026-12-23T21:29:25Z, first 401 at 2026-12-24T09:09:25Z, since then one every five minutes: 235 for `analyze`, 234 for `cve-remediate`, none accepted.
- So since the change no alert was analysed and no CVE fix was started from an alert. No alert says so.
- GitHub secret `K3DM_WEBHOOK_TOKEN` is also from 2026-10-30. **Do not run `deploy-worker.yml` before it is renewed:** it would put the old token into the Cloudflare Worker and cut off Slack.

## Repair now (hub, operator)

In a session with the login Keychain unlocked: `./scripts/k3d-manager argocd_sync_webhook_token_secret cicd`. Then the next `analyze` line in the webhook log must show 202.

**Done by the operator, 2026-12-24 21:19 PST.** Secret written 05:19:06Z; last 401 at 05:19:26Z; `analyze` 202 and `cve-remediate` 200 at 05:19:40Z; the diagnosis was in Slack at 21:19:56 PST. The GitHub secret `K3DM_WEBHOOK_TOKEN` is still the old one.

## Fix (sketch)

1. `bin/rotate-webhook-token` renews every reader of the token: Worker, Keychain, cluster Secret, GitHub secret. It names each one, and it ends with an error if one failed.
2. Its last check also asks with the value that Alertmanager uses, not only with the new one.
3. An alert if the webhook refuses requests from Alertmanager for 15 minutes. It must not go through the webhook itself.
4. List of readers by grep under `## Contract readers` in the fix spec; `bin/k3dm-webhook-setup --rotate` has the same gap.

## Seen beside it

`AI analysis unavailable — agy: unknown-model; gemini: exit 41` in Slack, 2026-12-23 13:30 PST, one time in the log since 2026-12-18. The model name is right (`gemini-4-neon-medium`; it works on the M4 with agy 1.6.4), the hub has agy 1.6.3. The cause is not known. The first analysis after the repair (2026-12-24 21:19 PST) worked with the same model name, so the fault was a passing one. `docs/bugs/2026-12-01-webhook-ai-analysis-defaults-to-withdrawn-flash-model.md` is the earlier case with the same text.
