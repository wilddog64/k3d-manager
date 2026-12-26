# `make rotate-webhook-token` says the Cloudflare token is missing when the Keychain is only locked

**Status:** LANDED — `6d09c053`, `docs/plans/v1.51.2-rotate-webhook-token-all-readers.md`, on the hub since 2026-12-25 16:23 (captured 2026-12-23)
**Priority:** P3 (proposed; nothing is changed, but the message sends the operator to `make setup-worker`)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-25
**Prior art:** `docs/bugs/2026-10-02-deploy-worker-keychain-error-misleading.md` — same cause in `make deploy-worker`, fixed there with `_kc_read`; this script was not in its scope

## What happened

On 2026-12-23 the operator ran it on the hub in an ssh session. It printed `k3dm-cloudflare-api-token not found in Keychain — run make setup-worker first`.
The item was there: `security find-generic-password -s k3dm-cloudflare-api-token -a k3dm` without `-w` gave 0. `security show-keychain-info` gave 36, so the
login Keychain was locked for that session. `bin/rotate-webhook-token:14` hides the error with `2>/dev/null`.

## Fix (sketch)

Use the same check as `_kc_read`: tell locked from missing, and for locked say `security unlock-keychain`, then try again.
