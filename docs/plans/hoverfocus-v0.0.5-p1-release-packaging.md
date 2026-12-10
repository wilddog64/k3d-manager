# HoverFocus v0.0.5 P1: release packaging (GitHub Release like dirused)

**Status:** STUB — design agreed, full spec after v0.0.4 ships
**Tracked:** hoverfocus (OOB repo), not a k3d-manager release.
**Approval:** operator 2026-12-06 — "can we have release package like dirused" and signing choice "Just my Macs (Recommended)"
**Intent approved:** pending
**Filed:** 2026-12-06

## Design

- Model: dirused `.github/workflows/release.yml` (tag `v*` → build → zip + `.sha256` → `gh release create` with
  CHANGELOG notes, pre-release).
- HoverFocus: `macos` runner, `swift build -c release --arch arm64 --arch x86_64`, bundle `HoverFocus.app` (same steps
  as `make bundle`, ad-hoc signed in CI), `HoverFocus-vX.Y.Z.zip`, `.sha256`, and a detached **update signature**
  (Ed25519) over the zip made with an update-signing key held as a CI secret; public key committed in the app.
- Signing choice (operator 2026-12-06): no Apple Developer ID. The CI artifact is not Gatekeeper-clean; installs go
  through `make install-release` / the updater, which re-sign locally with the "HoverFocus Local Signing" identity so
  the Accessibility grant survives (F2).
- Actions pinned to tags; workflow `permissions: contents: write` only on the release job.

## Proof needed before the spec

- Universal build on the GitHub macOS runner image with the repo's Swift tools version.
- Ed25519 sign/verify path with zero new dependencies (CryptoKit `Curve25519.Signing` in the app; `openssl pkeyutl`
  or a Swift script in CI) — capture both on m4.
- `make install-release VERSION=` flow: download, verify signature, re-sign locally, install with the F5/F3 logic.
