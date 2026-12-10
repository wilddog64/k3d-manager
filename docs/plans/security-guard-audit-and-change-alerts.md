# Security track — guard audit: every guard, who can turn it off, and an alert when one changes

**Status:** STUB — 2026-12-09; security track (zero-trust), no release slot; target: ships with v1.50.0
**Filed:** 2026-12-09, by Claude
**Approval:** operator 2026-12-09 — "yes, and this should be in the security category and implment in v1.50.0"
**Intent approved:** pending (spec not written)
**Origin:** `docs/security/threat-intel/2026-12-09-artex.md` § "Our own agent workflow has the same shape" — ARTEX's
guards are settings its operator can switch off silently; a guard like that is policy, not boundary.

## Problem

Our agent workflow relies on guards, but some can be turned off by one person with no second check and no alert.
Same-day example: `enforce_admins` on `wilddog64/tw-stock-demo` was disabled on request after a wrong diagnosis
(the `review/argon` context is Claude-posted, not a dead check) and restored minutes later; nothing alerted.

## Scope (to settle in the spec)

1. **Inventory** (`docs/security/guards.md`): each guard, where it is enforced, who or what can turn it off, how a
   change would be noticed today. Candidates: branch protection and rulesets (`main`, `enforce_admins`, required
   contexts) on k3d-manager, lib-foundation and the app repos; secret scanning and push protection; `.githooks/`
   pre-commit (and `--no-verify`); Claude Code settings deny rules and hooks; the `/ask` sandbox profile and command
   filter; the dispatch intent gate (`scripts/lib/spec_intent.py`); Vault policies; ArgoCD sync policy.
2. **Drift check**: a read-only script that compares live state with the inventory (GitHub API for repo settings,
   file hashes for hooks, profiles and settings) and exits non-zero on drift; offline tests from real captures.
3. **Alert**: run it on a schedule (hub cron or Actions) and post drift to Slack; a guard turned off on purpose
   carries an expiry and is re-checked.

## What NOT to do

- Do not let the checker hold write tokens: read-only scopes only; it reports, it never re-enables.
- Do not read or print secret values while inventorying (presence checks only).
