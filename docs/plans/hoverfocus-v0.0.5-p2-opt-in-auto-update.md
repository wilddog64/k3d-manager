# HoverFocus v0.0.5 P2: opt-in auto-update

**Status:** STUB — depends on P1 (`docs/plans/hoverfocus-v0.0.5-p1-release-packaging.md`)
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Approval:** operator 2026-12-06 — "can have HoverFocus detect and auto update if user allowed"; signing "Just my Macs (Recommended)"
**Intent approved:** pending
**Filed:** 2026-12-06

## Design

- Opt-in: menu toggle "Check for Updates Automatically", default off, asked once on first launch of a version with
  the feature; "Check for Updates Now" always available.
- Check: at most daily, GitHub Releases API (HTTPS) for `wilddog64/hoverfocus`; newer semver only (no downgrade, no
  re-install of the same version); pre-releases only if the user opts in.
- Update: menu item "Update to vX.Y.Z and Restart" (never silent install without a click unless a second opt-in is
  added later). Download zip + signature to a private temp dir; verify Ed25519 signature with the embedded public key
  (reject on any mismatch); unzip; verify bundle id and version; re-sign locally with "HoverFocus Local Signing";
  swap `~/Applications/HoverFocus.app` atomically (keep the old copy until the new one starts); restart through R1's
  `RestartPlan` (launchd kickstart or wait-and-reopen).
- Failure keeps the running version and posts the existing error notification.

## Proof needed before the spec

- Does a file written by HoverFocus with URLSession get `com.apple.quarantine`? (no `LSFileQuarantineEnabled` today) —
  capture on m4.
- `codesign` from inside the app (non-interactive, key "Always Allow" set by F3) works from a launchd-started process.
- Accessibility grant survives an in-place swap re-signed with the same identity (F2 says yes for `make install`;
  confirm for the updater's swap path).

## Security notes (A08 supply chain)

The update key is the trust root: kept only as a CI secret and an offline backup; rotation means shipping a release
with a new embedded key signed by the old one. HTTPS alone and `.sha256` alone are not authenticity.
