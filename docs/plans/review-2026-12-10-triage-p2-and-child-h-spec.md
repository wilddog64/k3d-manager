# Blind review brief — security triage P2 fixes and tw-stock-demo v0.0.21 child H

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only (tw-stock-demo code at `~/src/gitrepo/personal/tw-stock-demo`, branch `v0.0.21` @ `a6c04fd`, read only; shopping-cart repos under `~/src/gitrepo/personal/shopping-carts/`, read only)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "can you have Fable/Neon review and send me the intents for approval" (blind review requested by the operator; intents follow the reviews)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Two specs, reviewed independently:

1. `docs/plans/security-2026-12-10-triage-p2-payment-key-and-doc-redaction.md` (risk low-medium, security track):
   the sandbox seed's `payment/encryption` fallback in `scripts/plugins/shopping_cart.sh` generates a 32-byte key
   instead of writing a literal; two docs get credential values redacted. Bugs:
   `docs/bugs/2026-12-10-shopping-cart-seed-hardcoded-payment-encryption-key-fallback.md`,
   `docs/bugs/2026-12-10-committed-docs-contain-real-credential-values.md`.
2. `docs/plans/tw-stock-demo-v0.0.21-child-h-readme-tagged-device-note.md` (risk low): one README sentence plus a
   doc test.

## Check especially

- Every file:line claim in the specs against the code (shopping_cart.sh `:721-725`, `:813-823`; the bats stubs
  `:13-14`, `:164-166`, `:284-298`; the payment service key decode in shopping-cart-payment; the ESO property).
- Whether each `must_not` is really red on the base or on the named mutant; missing mutants; tests that cannot fail.
- Bash 3.2 compatibility of the new shell lines; shellcheck; whether the key can leak (stderr, xtrace, `_err` text).
- Whether the README sentence trips the existing README scans (`test_demo_host_install_remote.py:346-351`,
  `test_demo_host_edge.py:102-107`) and whether the new test reads step 2 robustly.
- Anything missing from Files or Contract readers.

## Output

Per spec: verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT), each with
the file:line evidence you checked.

## Files

Read only: the two specs, the three bug docs, `scripts/plugins/shopping_cart.sh`,
`scripts/tests/plugins/shopping_cart_seed_idempotent.bats`, `scripts/tests/plugins/vault_seed_hub.bats`, the two docs
to redact, tw-stock-demo `deploy/demo-host/README.md` and `tests/test_demo_host*.py`, shopping-cart-payment
`go/internal/crypto/encryption.go`, `src/main/java/com/shoppingcart/payment/security/EncryptionService.java`,
`k8s/base/deployment.yaml`, shopping-cart-infra `data-layer/secrets/payment-encryption-externalsecret.yaml`.
