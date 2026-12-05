# Blind spec review brief — v1.49.0 plan 4 `host-control-plane-lifecycle-management`

**Status:** REVIEW BRIEF — 2026-12-05 · reviewers: Neon and Fable (blind, independent; high risk: host restart authority)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-05
**Intent approval words:** "so can we have fable/neon review 4, and 5 specs then send me intents?" (review only; the spec's evidence intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.49.0-host-control-plane-lifecycle-management.md` (the spec under review); `docs/howto/launchd-daemons.md`; `docs/howto/independent-heartbeats.md`; `docs/howto/machine-setup.md`; `docs/howto/m5-hub-migration.md`; `scripts/etc/launchd/*.plist.tmpl`; `bin/k3dm-heartbeat`, `bin/k3dm-hermes`, `bin/k3dm-machine-setup`, `bin/k3dm-cloudflare-posture`; `docs/bugs/2026-10-26-independent-heartbeat-healthchecks-monitoring.md`; `docs/bugs/2026-10-26-webhook-unresponsive-minimal-diagnosis-recovery.md`; `docs/plans/v1.55.0-hermes-not-running-recovery.md`; `docs/process/rules.md` (Acceptance block, contract readers, test controls) | read only |

## Questions

1. Currency: the spec was written 2026-10-26. Does it still match the repo (which host runs these services now, which
   launchd jobs and heartbeat tooling already exist)? List every statement that is now stale.
2. Dispatchability: is it dispatchable as written under `docs/process/rules.md` — exact Files table, Contract readers,
   evidence `intent` lines, every `must_not` red on pre-fix code, runnable offline gate? What is missing?
3. Scope: is Phase 1 + Phase 2 one plan's worth of work? Propose a split (child specs) if not, and say which slice
   should land in v1.49.0.
4. Safety: can the supervisor and the v1.55.0 HermesNotRunning handler or launchd `KeepAlive` fight over restarts?
   Are the eligibility, lock, cooldown and "functional recovery" rules testable and sufficient? Any path to a
   privileged or secret-leaking action?
5. Overlap: what in this spec duplicates existing tooling (heartbeat, cloudflare posture, machine setup) or plan 5
   (`v1.49.0-platform-component-inventory-lifecycle-intelligence.md`)?

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise.
