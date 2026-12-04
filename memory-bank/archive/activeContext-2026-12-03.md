# activeContext archive — 2026-12-03 (current-state section before the handoff cleanup)

## Current state — 2026-12-02 late PST — START HERE

- **Full text before this cleanup:** `memory-bank/archive/activeContext-2026-12-02.md` (12-01 handoff, dated standing-rule entries, evening handoff).
- **k3d-manager v1.48.0** (branch `k3d-manager-v1.48.0`; v1.47.0 merged `7e9a176b`). Hub deploy/hub `b1f95032`.
  - Plan 1 `v148-cloud-bridge-diagnostics`: verified, land refused by the fast gate (hub_deploy.bats agents test matches `cloud-bridge` in TMPDIR). Fix `hub-deploy-tmpdir-fix` (spec rev 2 in `docs/bugs/2026-12-02-hub-deploy-bats-agents-test-matches-cloud-bridge-in-tmpdir-path.md`, intents + `--allow-overlap` approved) **worker exited — run /verify-dispatch, land, then retry plan 1 land.**
  - Then dispatch plans 2 (READY rev 8, E0 passed), 3, 4 within WIP 3. Race fix landed `54ffb5c8`.
- **tw-stock-demo:** v0.0.9 + v0.0.9b LIVE-VERIFIED. v0.0.10 TAIEX share plan READY (intents approved, P1-P3 passed `20fd8097`); dispatch when a slot frees; child A needs the one-time operator `kubectl patch` removing `/spec/strategy/rollingUpdate` before first sync. 2026-12-03 07:30Z daily run: V8-E2 names + first daily log.
- **tw-stock-demo v0.0.10 CI** READY rev 2 (intents approved 2026-12-02; Fable + Neon applied); dispatch when a slot frees. Follow-up (OQ1): rename `review/argon` in tw-stock-demo, dirused, hoverfocus together.
- **Owed:** renew `k3dm-hermes-audit-token` before ~2026-12-05; Claude API credit before 2026-12-08 UTC; Sunday groom 2026-12-06 (triage due).
- **Carried:** dirused v1.0.0 waits on PR #42 merge; HoverFocus live checks on m2 — operator: this weekend (2026-12-05/06; daily use going well, "better than iTerm builtin"); old work email in public commits (discuss).

