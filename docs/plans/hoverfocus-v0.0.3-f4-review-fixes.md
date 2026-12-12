# hoverfocus v0.0.3 F4 — release-review fixes: no silent ad-hoc downgrade; tick idles when the border is off

**Status:** LIVE-VERIFIED — LANDED `03608a7`, merged in hoverfocus PR #4 (`f6f4092`); F4-EL1 passed on m4 2026-11-29 16:13 PST
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Parent:** [`hoverfocus-v0.0.3-plan.md`](hoverfocus-v0.0.3-plan.md); fixes findings 1 and 2 of
[`2026-11-29-hoverfocus-v0.0.3-pr3-blind-review.md`](../issues/2026-11-29-hoverfocus-v0.0.3-pr3-blind-review.md)
(release PR https://github.com/wilddog64/hoverfocus-private/pull/3)
**Approval:** operator 2026-11-29 ("let's go for (a)": a small F4 fix before merging PR #3)
**Repo / branch:** `wilddog64/hoverfocus-private`, task branch from `v0.0.3` (head `dc9bff0`)
**Risk:** low-medium (install signing decision; one Swift line moved behind a pure helper)
**Implementer:** Luna (codex, `gpt-6-luna`). **Verifier:** Claude, from `## Acceptance` only.
**Filed:** 2026-11-29
**Review:** Fable (blind) 2026-11-29 — NEEDS FIXES (0 blockers, 5 should-fix, 6 nits), all applied in rev 2 (sequential red runs, named stub state files, T1 via make install with a marker, captured lookup + whole-line match, grep evidence for the Controller line, type name `FocusIndicatorModel`, cleanup on refusal, contract readers).
**Intent approved:** operator, 2026-11-29
**Intent approval words:** "approved" (reply to F4-E1, F4-E2, F4-EL1 shown verbatim)

## Problem (self-contained; the worker cannot read the review doc)

1. **A lookup that finds nothing silently downgrades to ad-hoc.** `Makefile` `bundle` (lines 36-42): when
   `CODESIGN_IDENTITY` is empty it runs `"$SECURITY" find-identity -p codesigning 2>/dev/null | grep -Fq "\"$SIGNING_NAME\""`
   and, if that finds nothing, signs with `-` (ad-hoc). `install` then copies the ad-hoc bundle over the installed
   app and restarts it. An ad-hoc signature has a new code identity, so macOS drops the Accessibility grant and
   HoverFocus stops focusing with nobody at the keyboard. `make install` exits 0.
2. **The idle tick never idles when the focus border is off.** `Sources/HoverFocusPlatform/Controller.swift:397`
   passes `tracked: indicator.trackedWindowID != nil` to `TickPolicy.interval`. `FocusIndicator.decided()`
   (`Sources/HoverFocusCore/FocusIndicator.swift:20-35`) sets `trackedWindowID` after every successful focus even when
   the border is disabled (`indicatorEnabled = config.enabled && config.focusIndicator`, `Controller.swift:57,379`);
   `enabled` only gates `frame()` (`:62-63`). So with the border off the timer stays at the 0.25 s tracked interval
   forever instead of stopping.

## External behaviour (proof, before dispatch)

Claude, m4-air, macOS 26.5.2, 2026-11-29 14:16, read-only:
- `security find-identity -p codesigning <nonexistent keychain>` prints `0 identities found` and **exits 0**. So a
  failed or empty lookup cannot be told apart from "identity absent" by exit status. The fix therefore keys on the
  **installed app's signature**, not on the lookup's exit code.
- `codesign -dvv ~/Applications/HoverFocus.app` (installed, identity-signed) prints, among other lines:
  `Identifier=com.wilddog64.hoverfocus`, `Signature size=1689`, `Authority=HoverFocus Local Signing`,
  `TeamIdentifier=not set`.
- `codesign -dvv <ad-hoc signed scratch copy of /usr/bin/true>` prints `Signature=adhoc`, `TeamIdentifier=not set`, and
  no `Authority=` line.

## Behaviour

### B1 — `bundle` refuses an implicit ad-hoc build that would replace an identity-signed install

In `Makefile` `bundle`, when `CODESIGN_IDENTITY` is empty (the recipe runs under `/bin/sh` without `pipefail`, so
capture output instead of piping):
1. `out=$$("$$SECURITY" find-identity -p codesigning); rc=$$?` (stderr not discarded). If `rc` is non-zero, print
   `hoverfocus: could not list signing identities (security exit <rc>).` to stderr, remove `build/HoverFocus.app` and
   `build/.codesign-identity` as the existing failure path does (`Makefile:49-51`), and exit 1.
2. If `$$out` contains `"\"$$SIGNING_NAME\""` (same match as today): sign with it, unchanged.
3. If it is not found **and** `"$$APPDIR/HoverFocus.app"` exists **and** the output of
   `"$$CODESIGN" -dvv "$$APPDIR/HoverFocus.app" 2>&1` has the whole line `Authority=$$SIGNING_NAME`
   (`grep -Fxq`, so a longer name with the same prefix does not match): print to stderr
   `hoverfocus: the installed HoverFocus.app is signed by "<SIGNING_NAME>" but that identity was not found; refusing to build ad-hoc (it would drop the Accessibility grant). Run make signing-identity at this Mac's keyboard, or pass CODESIGN_IDENTITY=- to build ad-hoc on purpose.`
   then remove `build/HoverFocus.app` and `build/.codesign-identity` and exit 1, **before** any `codesign --sign`.
4. Otherwise (no installed app, or installed app not signed by that identity): sign ad-hoc as today, with the existing
   `hoverfocus: signing with ad-hoc (-)` line.

An explicit `CODESIGN_IDENTITY=-` or any explicit identity skips steps 1-4 entirely: no `find-identity` and no `-dvv`
call (unchanged behaviour).

### B2 — the tick only tracks while the border is enabled

Add to `FocusIndicatorModel` (`Sources/HoverFocusCore/FocusIndicator.swift:13`) a pure method
`public func tracksForTick(enabled: Bool) -> Bool` returning `enabled && trackedWindowID != nil`. In
`Controller.swift:397` pass `tracked: indicator.tracksForTick(enabled: indicatorEnabled)`. No other Swift change.

## Files

| File | Change |
|---|---|
| `Makefile` | B1, `bundle` recipe only |
| `tests/install_test.sh` | new cases for B1 (below); stub state files and stub extensions as specified under Tests |
| `Sources/HoverFocusCore/FocusIndicator.swift` | B2 `tracksForTick(enabled:)` |
| `Sources/HoverFocusPlatform/Controller.swift` | B2, line 397 only |
| `Sources/hoverfocus-selftest/main.swift` | B2 checks |

## Tests

**Stub state (name these exactly):**
- `$root/codesign.authority` — when present, the `codesign` stub answers `-dvv <path>` on **stderr** (as the real tool
  does) with the captured identity-signed lines (`Identifier=com.wilddog64.hoverfocus`, `Signature size=1689`,
  `Authority=<file contents>`, `TeamIdentifier=not set`); when absent (the **default**), it answers with the captured
  ad-hoc lines (`Signature=adhoc`, `TeamIdentifier=not set`, no `Authority=`). Log the `-dvv` call to `codesign.log`.
  Comment: captured on m4-air, macOS 26.5.2, 2026-11-29 14:16. A default of `Authority=` would break existing cases
  1, 2, 4 and 13.
- `$root/security.find-identity-rc` — when present, the `security` stub's `find-identity` exits with its contents
  after printing nothing.
- Add both names to `reset_scratch` (`install_test.sh:261-266`) and to every scratch-root `find` exclusion list
  (`:287`, `:346`, `:417`, `:470`, `:485`, `:513`, `:526`).

**New cases, in this order** (each passes `APPDIR="$APPDIR"` explicitly; `CODESIGN_IDENTITY` unset unless stated;
identity absent in the `security` stub):
- **T2 allow (positive control):** no installed app → `make bundle` exits 0 and signs with `-`.
- **T3 allow:** installed app, no `codesign.authority` (ad-hoc) → exits 0, signs with `-`.
- **T4 explicit:** `codesign.authority` = `HoverFocus Local Signing`, `CODESIGN_IDENTITY=-` → exits 0, signs with `-`;
  the logs show no `find-identity` and no `-dvv` call (as case 9 checks at `:605`).
- **T1 refuse:** `codesign.authority` = `HoverFocus Local Signing`; marker files as in case 11b (`:758-771`); run
  `make install` (not `make bundle`) → exits non-zero; stderr has `refusing to build ad-hoc`; `codesign.log` has no
  `--sign`; the app marker and agent plist are byte-identical; `launchctl.log` is empty; `build/.codesign-identity`
  is absent.
- **T5 lookup error:** `security.find-identity-rc` = `2` → `make bundle` exits non-zero; stderr has
  `could not list signing identities (security exit 2)`; no `--sign` call.

Every existing case must still pass. If an existing case relied on implicit ad-hoc with an identity-signed installed
app, report it rather than changing its assertion.

**Pre-fix red runs (the script is `set -euo pipefail` and sequential):** with only `Makefile` reverted to `dc9bff0`,
run 1 stops at T1 (T2-T4 pass first); run 2 with `HF_SKIP_T1=1` (a documented guard that skips only T1) stops at T5.

`Sources/hoverfocus-selftest/main.swift`: after a successful `decided(.focus(...))`, `tracksForTick(enabled: false)` is
false and `tracksForTick(enabled: true)` is true; after `reset()`, both false. (The existing check at selftest :64
already proves `TickPolicy` returns nil, stopping the timer, when nothing is tracked and the pointer is idle.)

## Contract readers

- `CODESIGN_IDENTITY` (Makefile variable, exported): readers `Makefile:36` (`bundle`, changes) and `Makefile:71`
  (`install` hint, reads `build/.codesign-identity` first — unchanged); `tests/install_test.sh` explicit values
  `CODESIGN_IDENTITY=-` (`:6`, `:498`, `:599`, `:789`, `:861`) and `"Some Identity"` (`:779`) — unchanged;
  `README.md:25`, `:34` — unchanged.
- `APPDIR` (exported, `Makefile:12`): newly **read** by `bundle` (B1 step 3); writers `Makefile:1` default and
  `install`; existing `make bundle` test cases (`:576`, `:747`, `:798`, `:853`) get `APPDIR` from `HOME` in the scratch
  root — unchanged; new cases pass it explicitly.
- `SIGNING_NAME` and `CODESIGN` (exported): new use in the B1 `-dvv` check; existing uses unchanged.
- `FocusIndicatorModel` public API: adds `tracksForTick(enabled:)`; `trackedWindowID` readers `Controller.swift:124`,
  `:162` (unchanged) and `:397` (changes); selftest.

## What NOT to Do

- Do not change `install`, `uninstall`, the kickstart path, `packaging/signing-identity.sh` or the README.
- Do not call the real `security`, `codesign` or `launchctl`; every test uses the stubs and the scratch root.
- Do not touch `TickPolicy` thresholds or any other Swift file.
- Commit nothing; Claude lands.

## Acceptance

```yaml
must:
  - id: F4-M1
    text: "With CODESIGN_IDENTITY unset and the signing identity not found, make bundle refuses (exit non-zero, no codesign --sign call) when the installed HoverFocus.app is signed by SIGNING_NAME, and still signs ad-hoc when there is no installed app or it is ad-hoc signed."
  - id: F4-M2
    text: "A non-zero security find-identity exit stops make bundle with 'could not list signing identities (security exit <rc>)'."
  - id: F4-M3
    text: "Explicit CODESIGN_IDENTITY values (- or a name) behave exactly as before."
  - id: F4-M4
    text: "With the focus border disabled, the controller passes tracked=false to TickPolicy, so the timer stops when idle; with it enabled and a tracked window, behaviour is unchanged."
must_not:
  - id: F4-N1
    text: "An implicit build silently replaces an identity-signed install with an ad-hoc one (red on pre-fix: T1)."
  - id: F4-N2
    text: "With the border off, a past focus keeps the 0.25 s tick running (red on pre-fix: the selftest tracksForTick(enabled: false) check fails to compile or returns true)."
evidence:
  - id: F4-E1
    proves: [F4-M1, F4-M2, F4-M3, F4-N1]
    kind: offline
    command: "bash tests/install_test.sh: T1-T5 and every existing case PASS; with only Makefile reverted to dc9bff0: run 1 fails at T1 after T2-T4 pass; run 2 with HF_SKIP_T1=1 fails at T5."
    intent: "Shows a reinstall can no longer quietly swap your signed HoverFocus for an ad-hoc build that loses its Accessibility permission, while deliberate ad-hoc builds and first installs still work."
  - id: F4-E2
    proves: [F4-M4, F4-N2]
    kind: offline
    command: "grep shows `tracked: indicator.tracksForTick(enabled: indicatorEnabled)` in Controller.swift rearmTimer and no `trackedWindowID != nil` there; swift build clean; swift run hoverfocus-selftest all PASS including the new tracksForTick checks; mutant tracksForTick returning trackedWindowID != nil (ignoring enabled) turns the enabled:false check red."
    intent: "Shows HoverFocus stops its background timer when idle if you turn the focus border off, instead of ticking four times a second forever."
  - id: F4-EL1
    proves: [F4-M1, F4-M3]
    kind: live
    command: "Operator or Claude on m4 (identity present, installed app identity-signed): make install over SSH signs with HoverFocus Local Signing and restarts as in F3-EL1 (no refusal); codesign -dvv on the installed app still shows Authority=HoverFocus Local Signing."
    intent: "On your Mac, the normal reinstall still works exactly as it did for the F3 check, so the new safety check does not get in the way."
interface: "Makefile bundle: implicit identity + not found + installed app Authority=SIGNING_NAME → stderr refusal, exit 1; security non-zero → stderr, exit 1; FocusIndicatorModel.tracksForTick(enabled:)"
```

## Worker definition of done

- Change only the files in the table. Report each command, its rc and the proving lines; list every error seen; show the
  pre-fix red run for T1/T5 and the mutant's failing selftest line, with `git diff --stat` after restoring. Commit
  nothing; Claude lands.

## Live evidence

- **F4-EL1, 2026-11-29 16:13 PST, m4-air, operator ran / Claude checked read-only:** `make install` from `main` at
  `f6f4092` printed `signing with "HoverFocus Local Signing"` (no refusal) and `restarted the running agent from this
  session (launchctl kickstart); no sudo needed`. `codesign -dvv ~/Applications/HoverFocus.app`:
  `Authority=HoverFocus Local Signing`, `Signed Time=Nov 29, 2026 at 16:13:18`; `launchctl print` shows the agent
  `running`. Note: the install message still says the key is named "id"; the real label is "Imported Private Key"
  (already in the v0.0.4 follow-up on the signing-key bug).
