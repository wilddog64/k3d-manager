# HoverFocus v0.0.3 release PR #3 — blind review (Fable)

**PR:** https://github.com/wilddog64/hoverfocus-private/pull/3 (head `dc9bff0`)
**Reviewer:** Fable, blind and read-only, 2026-11-29 (agy expired; operator-approved fallback). `swift build` clean;
`swift run hoverfocus-selftest` 148 passed. `tests/install_test.sh` and `tests/uc_probe_test.sh` not run by the reviewer.
**Verdict:** NEEDS FIXES (findings 1 and 2 before merge, per reviewer). Claude's verification and proposed handling below.
**Waiting on:** operator decision — merge as is with follow-ups, or a small F4 fix before merge.

| # | Finding | Claude check | Proposed |
|---|---|---|---|
| 1 | `Makefile:38-42` — `security find-identity ... 2>/dev/null \| grep -Fq` treats a failed lookup as "identity absent" and silently signs ad-hoc; kickstart then runs a bundle that lost the Accessibility grant, `make install` exits 0. No test covers a failing lookup. | Confirmed in code. Not observed live: over SSH on m4 today `find-identity` succeeded with the keychain locked. | P2. F4: fail when `security` exits non-zero; refuse implicit ad-hoc when the installed bundle is not ad-hoc unless `CODESIGN_IDENTITY=-`; add a failing-lookup test case. |
| 2 | `Controller.swift:397` — `tracked:` uses `indicator.trackedWindowID != nil`; `FocusIndicator.decided()` (`FocusIndicator.swift:20-35`) sets it even with `focusIndicator: false`, so the tick never idles once something is focused. | Confirmed: `enabled` only gates `frame()`. Cost equals the indicator-on case that passed the C1 live idle budget on m4, so waste with the indicator off, not a budget regression. | P3. F4 or v0.0.4: `tracked: indicatorEnabled && trackedWindowID != nil`; reset when `windowBounds` returns nil. |
| 3 | `Controller.swift:341` sets `AXManualAccessibility` on every focus target, even after a successful lookup. | Not yet checked. | v0.0.4 candidate. |
| 4 | `Makefile:82-93` — a failed kickstart exits 0 (case 13b asserts it); `kickstart -k` reuses the cached job definition. | Not yet checked. Matches F3 spec interface (kickstart failure → stderr + sudo lines). | Operator decision: keep (spec'd) or exit non-zero in v0.0.4. |
| 5 | `packaging/signing-identity.sh:21` — `pipefail` + `grep -q` can return 141 and import a duplicate identity. | Plausible; two "Imported Private Key" keys exist in the m4 login keychain (signing-key bug). | Fold into the v0.0.4 signing-identity fix. |
| 6 | `Health.swift:14` + `AppCoordinator.swift:13` — pause/disable resets notification dedup, so unpausing re-notifies a persisting error. | Not yet checked. | v0.0.4 candidate. |
| 7 | Low: `Makefile:47` literal `"id"` (matches the macOS dialog text the operator saw; likely intended); Dock found by owner name not bundle id (`Controller.swift:253`); indicator reset on mouse-down when lookup returns nil (`:161`). | — | v0.0.4 hygiene. |

Reviewer could not verify live: codesign with the untrusted self-signed identity, grant survival on rebuild, SSH
kickstart, AX hit-test on border strips, Electron focus, z-order across Spaces, notification delivery. (Codesign,
grant survival and SSH kickstart were proven live in F2b/F3-EL1.)
