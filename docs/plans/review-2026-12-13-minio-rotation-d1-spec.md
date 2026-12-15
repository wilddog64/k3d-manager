# Review brief — MinIO password rotation spec d1 (blind, read-only)

**Status:** DRAFT — 2026-12-13 (Claude); waiting for the operator's approval of this review
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: do not read any other review output or `memory-bank/`.
**Intent approved:** pending
**Intent:** An independent reviewer confirms the MinIO rotation plan cannot leave the password half-changed or expose it, and that its tests would catch a broken command.

## What to review

`docs/plans/v1.50.0-security-public-exposure-d1-minio-rotation.md`, checked against the code and not against its own claims:

- **Half-changed states:** walk every failure and interrupt point. Which one leaves the hub Vault, Secret, MinIO, app Vault or a backup on
  different passwords without the operator being told?
- **Exposure:** any step where a password or token reaches an argument, output, log or shell history.
- **Checks:** can any check pass while its assumption is false (store address, login check, terminal check)?
- **Reuse:** does `vault_seed_hub_into_context` do what the spec says, and what else does calling it change?
- **Tests and mutants:** is each must_not covered by a test that goes red; is any must untested?

## Files

- `docs/plans/v1.50.0-security-public-exposure-d1-minio-rotation.md`
- `scripts/plugins/vault.sh`
- `scripts/plugins/shopping_cart.sh`
- `scripts/etc/vault/vars.sh`
- `scripts/lib/providers/k3s-hostinger.sh`
- `docs/howto/rotate-service-credentials.md`

## Rules

Read-only: no file edits, no commits, no network calls, no Keychain, no live systems. Made-up secrets only.

## Output

Verdict READY / READY WITH FIXES / NOT READY; then findings as BLOCKING / SHOULD / NIT, each with file:line evidence and a concrete
fix. Say what you checked and found fine.
