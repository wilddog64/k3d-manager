# password-bundle rejects every public key from age 1.4.0 (post-quantum hybrid keys by default)

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing (the key check predates age 1.4.0; it broke when Homebrew's age moved to v1.4.0)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-04
**Prior art:** not run — `make find-similar-docs` had no embeddings credential (keychain locked). `ls docs/bugs/*password-bundle*` found 5 docs; `docs/bugs/2026-11-21-password-bundle-keychain-and-input-errors-give-no-next-step.md` added the `Invalid KEY` message (read, different root cause: message wording, not the key format)
**Classified:** P1 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — enroll/add-laptop reject every age 1.4.0 key with no verified workaround; Claude proposed P2. Higher stands until the operator decides (P1 blocks the v1.48.0 release PR).

## What happened

During verification of `hub-grafana-root-url` (2026-12-04, m4-air.local), the worker reported that `make test` failed in
`scripts/tests/plugins/password_bundle.bats`. Claude reproduced it on the release branch without that change:
18 of 22 tests `not ok`, each with `Invalid KEY: pass the full age1... public key that password-bundle-enroll printed.`
The same suite is green in CI (k3d-manager-v1.48.0 `dd5b8c20`, all check-runs success).

Cause, read-only on m4:
- `age --version` → `v1.4.0` (`/opt/homebrew/bin/age`).
- A throwaway `age-keygen` key starts `age1p` and is **1959 characters**. The classic X25519 key is 62.
- The check at `scripts/plugins/password_bundle.sh:91` is `[[ "$key" =~ ^age1[02-9ac-hj-np-z]{58}$ ]]`, which only
  accepts the 58-character classic body. Every age 1.4.0 key fails it.

The test fixtures generate keys with the local `age-keygen`, so the suite fails on any host with age 1.4.0. The real
command fails the same way: a laptop enrolled with age 1.4.0 prints a key that `password-bundle-add-laptop` and
`-add-recipient` refuse. CI passes only because its `age` is older.

## Fix options (for triage)

- Accept post-quantum hybrid recipients as well. Prove the exact format first, from age v1.4.0's source at the tag
  (prefix, bech32 HRP, length) and from a live capture. Keep rejecting malformed keys.
- Or make enrollment generate a classic X25519 key, if age 1.4.0 has a flag for it (prove it from the source or
  `--help`). Decide whether post-quantum recipients are wanted at all; see the 2026-12-04 ideas row "post-quantum watch".
- Pin the CI and test `age` version explicitly, so a version change shows up as a deliberate bump.
