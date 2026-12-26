# Bug: `npx --yes wrangler` runs the newest version, with our Cloudflare token

**Status:** OPEN
**Priority:** P2 (a security finding is never below P2)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-25
**Prior art:** exact-slug search of `docs/bugs/`, `docs/issues/` and `docs/plans/` for `wrangler`: only `docs/bugs/2026-10-04-hermes-approvals-kv-tests-copy-bound-wrangler-toml.md`, other topic; similarity search not available on the m4 (login keychain locked for this session)

## Problem

The calls name no version, so `npx --yes` takes what the npm registry offers as the newest version and starts it without a question. The program gets the Cloudflare token in its environment and the webhook key on its input. A bad release of `wrangler`, or of one of its packages, would get both. Our rule (Supply chain, A08) forbids versions that are not pinned.

Found on 2026-12-25, when the operator asked about the `cf` notice in the output of `make rotate-webhook-token`. The notice itself is harmless. The version in the npx cache of the hub was 4.177.0, the same as the newest one in the registry on that day.

## Places

- `bin/rotate-webhook-token:56`
- `bin/k3dm-worker-setup:129`, `:130`, `:131`
- `Makefile:1109`, `:1110`, `:1111`, `:1499`, `:1528`, `:1538`

## Fix idea

One pinned version in one place, with a lock file for the packages below it (`package.json` and `package-lock.json` in `workers/slack-relay`, `npm ci --ignore-scripts` if `wrangler` works without install scripts, to be proven). A test that refuses `npx` with `wrangler` and no version. Do not move to `cf` now: 1.0 is new, and nothing here needs it.
