# acg_extend hides why the CDP connect failed, then launches a second Chrome on the profile the CDP browser holds

**Status:** OPEN — captured, not triaged
**Priority:** P2 (Neon 2026-12-05; was: P2 (proposed; extend fails, sandbox can lapse at its deadline; rerun is the workaround))
**Triage:** lib-foundation next release, ACG Playwright batch; investigate CDP cause first — operator, 2026-12-05 ("approved"; Neon classification docs/reviews/2026-12-05-v149-bug-triage-neon-classification.md)
**Branch:** lib-foundation next release branch
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-01 — agrees
**Introduced by:** unknown (the fallback predates v0.5.x; the empty `catch` is in lib-foundation `scripts/lib/acg/playwright/acg_extend.js`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-05
**Prior art:** `docs/bugs/2026-11-01-acg-extend-guard-reads-stale-profile-dir.md` (exact-slug glob + grep; vector search unavailable) — read, different root cause (profile path, not the CDP fallback); `docs/issues/2026-07-08-acg-extend-cdp-reuses-404-tab.md` — read, different (tab reuse)

## What happened

m5 (hub), 2026-12-01 19:46 PST, operator ran `make e2e-sandbox-provision` from a terminal on `deploy/hub` `7b65a382`
(lib-foundation v0.5.14). Run `1796183169-23317`, phase `extending-sandbox`, exit 1. Log
`~/.k3dm/e2e/make-e2e-sandbox-provision-20261202T034609Z.log`:

```
INFO: [acg] Extending ACG sandbox TTL at https://app.pluralsight.com/hands-on/playground/cloud-sandboxes...
INFO: [acg] acg_extend failed: ERROR: browserType.launchPersistentContext: Opening in existing browser session. This usually means that the profile is already in use by another instance of Chromium.
  - [pid=65971] exception while trying to kill process: Error: kill EPERM
```

- `acg_extend.js:187-197` tries `chromium.connectOverCDP(CDP_URL)`; on any error the `catch` sets `_cdpBrowser = null`
  and prints nothing. With no context and `K3DM_NONINTERACTIVE` unset (`_guiFallbackAllowed`, `:26-28`), it calls
  `launchPersistentContext(AUTH_DIR, …)` (`:210`) — the same profile the CDP Chrome on 9222 has open, so the launch can
  only fail while that Chrome runs. The reported error names the fallback, not the cause.
- The CDP Chrome was up: pid 96010 listening on 127.0.0.1:9222 since 2026-11-29 20:10. Claude probe 2026-12-01 ~19:55
  (same `connectOverCDP`, disconnect only): `connected ms=1387 contexts=1 pages=102`. Why the 19:46 connect failed is
  unknown because the error was discarded.
- Side finding: that Chrome has **102 pages** open after two days; a tab leak may slow or break the connect.
- Only occurrence found on m5 (grep of `~/.k3dm/e2e/*.log`).
- From a terminal with the sandbox already up, `e2e-sandbox-provision` goes straight to the extend (`scripts/plugins/e2e.sh:570-577`;
  the session check runs there only for `via=slack|bridge`), so this run never reached the v0.5.14 login code.

## Fix options (for triage)

1. Log the CDP error (`ACG_EXTEND_CDP_CONNECT_FAILED: <message>`) and retry the connect once or twice before falling back.
2. Do not fall back to `launchPersistentContext` while 9222 answers `/json/version` (the profile is certainly locked); fail with the CDP error instead.
3. Separately: find what leaves pages open in the CDP Chrome (extend, session check, credential extraction) and close them.

## Follow-up run — 2026-12-01 19:58 PST

The operator killed the 102-tab CDP Chrome and reran `make e2e-sandbox-provision` (run `1796183884-21471`, log
`make-e2e-sandbox-provision-20261202T035804Z.log`). With no Chrome on 9222 the extend fell back to its own
`launchPersistentContext` browser, which opened the sandbox page onto a "Checking your browser before accessing the
application … Please allow up to 5 seconds…" interstitial (screenshot
`~/.local/share/k3d-manager/acg-extend-failure-1796183918473-missing_extend_button.png`); the extend reloaded and gave up:
`Visible buttons at failure: []`, `ERROR: Extend button not found or not visible after multiple attempts (including recovery)`.
So the fallback browser is not a working path even when the profile is free: it does not wait out the bot check.

Control, 2026-12-01 20:11 PST: after `acg_get_credentials` relaunched the automation Chrome on 9222, the same
`make e2e-sandbox-provision` passed (run `1796184582-5544`, result pass, 4 passed / 0 failed, commit `7b65a382`) with
`INFO: Connected via CDP to existing browser session.` — the extend works whenever the CDP connect succeeds.
