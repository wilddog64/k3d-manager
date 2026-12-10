# adversary-checks secret-exposure triage: wilddog64/k3d-manager (run 20261209T122108Z)

**Date:** 2026-12-10 (Claude, m4) · **Requested by:** operator, 2026-12-10: "first you can start triaging that 224 findings now"
**Input:** `adversary-checks/results/20261209T122108Z-secret-exposure-wilddog64__k3d-manager-b13f9de5.json` (repo commit `89bfd814`, gitleaks 8.30.1; result stores commit, file, line, rule only)
**Method:** read each flagged line from git; classify by shape (prefix, length, entropy, character classes, placeholder words, `$VAR`/template, hex SHA); values masked, never printed.

## Result: 224 findings → 3 real-looking, 221 not secrets

| Rule | Count | Classification |
|---|---|---|
| stripe-access-token | 59 | `sk_test_`/`pk_test_` test-mode keys and placeholders |
| stripe-access-token | 4 | "live"-prefixed fixtures in `scripts/tests/bin/test_redact.py:88` (redaction test; tokens contain literal `ABCD` runs) |
| aws-access-token | 5 | `AKIA…` fixtures with literal `ABCD` runs in `acg_extend.test.js` and the bug doc quoting it |
| private-key | 2 | `docs/bugs/2026-08-28-stage-c-cosign-signing-fails-post-merge.md:52` names the BEGIN/END markers only, no key body |
| curl-auth-header | 24 | `Bearer $VAR`, deliberate `wrongtoken`, line-offset duplicates |
| curl-auth-user | 5 | `$VAR` credentials and `demo:demo`, **except 1** (below) |
| generic-api-key | 119 | placeholders, `$VAR`/templates, SHAs, Vault paths, test fixtures, memory-bank prose, line-offset duplicates, **except 2 groups** (below) |

Line-offset duplicates: 44 hits name a line past the end of the file at the reported commit; each sits in a file whose in-range hits were classified above.

## Real-looking (bug docs filed)

1. `scripts/plugins/shopping_cart.sh:821` — hardcoded `payment/encryption` fallback key, at HEAD → `docs/bugs/2026-12-10-shopping-cart-seed-hardcoded-payment-encryption-key-fallback.md`
2. `docs/issues/2026-02-27-jenkins-admin-password-zsh-glob.md:38` — Jenkins admin password → `docs/bugs/2026-12-10-committed-docs-contain-real-credential-values.md`
3. `docs/bugs/v1.5.0-bugfix-eso-stale-secrets-force-refresh.md:16-18` — order-database passwords → same bug doc

## Follow-up for adversary-checks

The false-positive rate (221/224) makes the check noisy. A reviewed per-target baseline (gitleaks fingerprints of the
221 triaged hits, kept in adversary-checks, never values) would let the next run report only new findings.
