## Handoff — 2026-12-22 17:20 PST — zoom live, current folder with Luna — START HERE

- **Operator:** at the m4 or m2, t-rex runs on the m4 (`target/debug`, prefix Ctrl+A). Only the operator: live checks, merges, promotes, approvals, passwords. **Ask format:** STE (asd-ste100, checker 0 flags); motivation and a real example first, then facts, Yes/No with effect, a recommendation; ONE approval question last, in its own paragraph, that names the action and the target.
- **Standing approval for small changes** (operator, 2026-12-22): `docs/process/rules.md#standing-approval`. Used today for t-rex A2e (zoom) and A2b-4 (current folder): both go in the daily report. owner: Claude, by 2026-12-23.

**Finish first — can finish next session**

1. **t-rex v0.0.2, A2b-4 current folder** — LANDED and pushed, t-rex@b7d1b37 + Linux lint fix 8e2b92a, offline_tested (9 of 9 faults caught). CI green on 8e2b92a. Open: CV-E2 (operator, live: `new_pane_folder` = `current`). After it: A2c, A2d. owner: Claude, by 2026-12-27.
2. **tw-stock v0.0.24 indicators** — v0.0.21 RELEASED 2026-12-22 (PR #23 merged `c1b3253`, tag and release `v0.0.21`; the friend confirmed PT-E2). Next: child A rev 3 (`tw-stock-demo docs/plans/tw-stock-demo-v0.0.24-child-a-indicator-panels.md`, branch `v0.0.24`, two Neon reviews done): the operator approves IP-E1..E3, then Luna builds, Claude verifies, one server update, live check in market hours. owner: Claude, by 2026-12-31. PARKED by the operator until the contract is signed: child U, the fixes from the PR review (a restore is refused when finished jobs exist; manual workaround in `deploy/demo-host/README.md`, not tried live). The demo period ends 2026-12-31; the setup on `kgi-vm` stays as it is (operator). An offered one-page contract draft is not answered.
3. **v1.52.0 batches** — 1 (`7b255b6a`) and 2a (`018950ad`) are on the hub (`6b9cc7ae`, checked 2026-12-22 17:00). SH-E2 live at the next real cluster-up. Next: 2b (Vault, incl. `keycloak.sh:212-213`, `cluster-up:1276`), then 2c. owner: Claude, by 2026-12-27.
4. **tax-returns Phase 1a** — private repo `docs/plans/phase1a-tools-and-version-check.md` rev 5 (`bd667a8`), build on 2027-01-04. Before it: the lib-foundation `v0.5.17` release (ask before the PR; `release/v0.5.17` at `dde9940` has not run on Linux CI), subtree pull, `scripts/tools.json` by Claude. Never point an outside agent at that folder. owner: Claude, before 2027-01-04.
5. **e2e leaves the m2** — tax-returns `docs/plans/prep-move-e2e-off-m2.md`; `bin/k3dm-hermes:564,:580`. Spec owner: Claude, by 2026-12-29. First e2e run after the m2 update: 12-23 02:00, check it.

**Set aside until the 2026-12-27 groom**

6. t-rex later: v0.0.3 flow view; v0.0.5 windows, scroll back, copy mode; v0.0.6 ssh panes and clipboard; v0.0.7 password manager (prefix `f`; open: what MFA means, which store). The four `com.clip.*` services stay until copy mode is complete.
7. security-checks: plan for the start entries (`f52e433`, DRAFT) after the tax work; branch `slice-3` paused; A1a marks, spec status, then A1b. owner: Claude, 12-27.
8. Groom rows in `docs/ideas.md` (Hermes r11, toil 1 to 5, spec page from Markdown) and the `toil:` lines in `progress.md`. owner: Claude, 12-27.
9. Carried: dispatch-spec-from-project-repo SR cards (Claude, 12-27); live checks GC, AQ, PS, B1, TL (operator, 12-27); webhook outage doc, m5 outputs (operator, 12-24); triage and Dependabot PRs #170, #175, #176, lib-foundation #79, #81, #102, #103 (Claude, 12-27); Copilot auto review off (operator, 12-28 to 12-31); `scripts/etc/machine/brew.hub.list` and `brew.worker.list` still name ollama and podman (Claude, 12-27); 27 finished review runs are open in the dispatch list, not a WIP problem: `close` them (Claude, 12-27).

- **Operator, own items:** m4 key for `kgi-vm`: `ssh-add --apple-load-keychain` in Terminal; if it fails, Claude gives the steps for a new key (Claude reaches kgi-vm through the m2 until then). m5 macOS update 2026-12-23 (it is on 27.3), then Claude checks the hub services. Parallels: answer of Cleverbridge by 2027-01-08, bank block by 2027-01-15; ask before the three apps on the m2 are deleted. Kept until the operator decides: ChatGPT Atlas data folders, `ubuntu20` disk. Tailscale rule for Macs to `kgi-vm:443`: offered, not approved.
- **Private hobby repos:** `cube-merge` waits for wishes; `scroll-tracer` in January 2027, NOT before.
- **Dispatches:** 0 of 3. Neon report = JSON in `<run>/agy.log`; Luna report = `<run>/last-message-N.md`; the run is finished when the `exit` file has text.
- **Claims, checked 2026-12-22 about 17:00:** ssh from the m4 to `m5-air.local` and `m2-air.local` works with `-o ClearAllForwardings=yes` (the older "host key fails" is out of date). m4: SIP on, macOS 27.3.1. A new t-rex build keeps the old server and panes; `exit` in the last pane ends the server (tested).
- **Standing facts:** previous handoffs: `memory-bank/archive/activeContext-2026-12-22.md`. `progress.md` is oldest first: add at the bottom. Spec reviews: `start --role review --parent <build slug>`. Run `_agent_audit` alone (source system.sh and agent_rigor.sh) before a commit. Commits take about 55 s: run them in the background and check that origin moved. Always `--model gpt-6-luna`; tell Luna to list each test name with its result. One heavy job at a time on the m4. New tw-stock docs go in the private repo. Never print private names from security-checks, nor values of `targets.toml`.

## Dispatcher task closeout (standing workflow)
On "dispatch a bug and verify/land it": (1) inspect accepted diff vs spec, confirm worker exited; (2) run focused tests + regressions, lint, `git diff --check`, `_agent_audit`; (3) commit reviewed uncommitted changes on the task branch; (4) `bin/k3dm-codex-dispatch land --slug <slug> --test '<gates>'` (`--allow-out-of-scope` only if explicitly allowed); (5) push release branch; (6) set bug + memory-bank to `VERIFIED` with SHA and real test results; (7) stop short of `LIVE-VERIFIED` until operator evidence; give the exact safe live check. If a local-server suite fails only because the sandbox cannot bind localhost, report that and rerun with approved permission. Never infer live success from offline tests.

## Log

Older log: `memory-bank/archive/activeContext-log-thru-2026-12-17.md`. New entries go to `memory-bank/progress.md`.
