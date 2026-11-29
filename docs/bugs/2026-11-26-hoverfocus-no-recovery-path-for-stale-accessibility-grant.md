# Bug: HoverFocus offers no working recovery when its Accessibility grant goes stale

**Status:** OPEN — triaged 2026-11-29
**Priority:** P3
**Introduced by:** pre-existing (M1b app shell, "Grant Accessibility…" item)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** scheduled run — since 2026-11-29 (hoverfocus v0.0.4)
**Classified:** Fable blind classification from this doc alone, 2026-11-29 (stand-in for Argon: agy signed out)
**Triage:** P3 → hoverfocus v0.0.4 (operator 2026-11-29). Fable classified P2 from the doc alone, with "P3 once the signature-churn bug is fixed"; that fix `a4244b6` is live-verified, so P3. Fix options 1+2 (clickable red line → Accessibility pane + remove/re-add hint); option 3 (`tccutil reset`) only after a dated probe; probe option 2's settings URL on macOS 26.5.1 first
**Branch:** hoverfocus v0.0.4
**Prior art:** `2026-11-26-hoverfocus-bundle-ignores-codesign-failure.md` (cited in the body) — related, different cause: its signing fix (`a4244b6`, live-verified) removes the usual trigger, the signature changing on every reinstall
**Severity:** low — the menu shows a red "Needs Accessibility permission" but the only action is a one-time system prompt, which does nothing when a stale entry exists; recovery needs `tccutil` from a terminal (README:69)
**Filed:** 2026-11-26, operator: "is it possible to allow user to prompt the red highlight and bring system preference to grant the permission?"
**Component:** HoverFocus `Sources/hoverfocus/AppDelegate.swift` (`grantAccessibility`, line 267; status line), `MenuModel.swift:70`

## Symptom

After a reinstall that changed the code signature, System Settings showed HoverFocus enabled (switch would not turn off);
the menu showed "Needs Accessibility permission". "Grant Accessibility…" calls `AXIsProcessTrustedWithOptions(prompt:
true)`, which macOS shows once per app identity, so nothing happened.

## Fix options (for triage)

1. Make the red status line clickable, same action as "Grant Accessibility…".
2. That action also opens `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` and shows a
   short hint: "If HoverFocus is listed and on, remove it with − and add it again."
3. Optionally offer "Reset permission…" that runs `tccutil reset Accessibility com.wilddog64.hoverfocus` (no sudo for
   the user's own app) and then prompts.

Selftest rows for the menu-model text and action routing. Less needed once the signing bug
(`2026-11-26-hoverfocus-bundle-ignores-codesign-failure.md`) is fixed, but a first install and ad-hoc builds still hit it.

## Scope widened (operator, 2026-11-29)

Becomes the hoverfocus **v0.0.4 permission onboarding** spec (operator: "something like BTT and other apps will do";
"also an option on menu bar to allow restart app"; "as you recommended"):

1. First run or untrusted: an onboarding window (why the permission is needed, **Open System Settings** button that lands
   on Privacy & Security → Accessibility, the remove/re-add hint for a stale entry); the red status line and
   "Grant Accessibility…" open the same window.
2. The existing v0.0.2 trust watch closes the window and enables HoverFocus once granted (no relaunch).
3. Menu item **Restart HoverFocus**: `launchctl kickstart -k gui/<uid>/com.wilddog64.hoverfocus` when launched by launchd;
   relaunch-the-bundle-then-quit fallback otherwise; never exit non-zero to get a KeepAlive restart. Offered also from the
   onboarding window when the grant does not take effect live.
4. Optional "Reset permission…" (`tccutil reset`) only after a dated probe.

**Probe before the spec (operator approved, 2026-11-29):** on m2 (macOS 26.5.1) at the keyboard, during the Universal
Control capture 2 session: does `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"`
land on the Accessibility list? If not, which URL does (e.g. the macOS 13+ `com.apple.settings.PrivacySecurity.extension`
form)?

## Settings-URL probe result (operator, m2, macOS 26.5.1, 2026-11-29 ~15:40 PST)

`open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"` opens System Settings
**directly on Privacy & Security → Accessibility** ("Allow the applications below to control your computer", the app list
with HoverFocus in it; operator screenshot). The legacy URL still works on macOS 26.5.1, so the onboarding window's
Open System Settings button can use it. Proven on m2 only; m4 (26.5.2) assumed the same, check at the live test.
