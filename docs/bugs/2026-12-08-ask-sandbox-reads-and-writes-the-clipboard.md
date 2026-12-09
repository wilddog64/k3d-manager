# /ask claude sandbox can read and write the clipboard (pbpaste / pbcopy)

**Status:** LIVE-VERIFIED — targeted probe of the deployed wrapper on the hub 2026-12-09 (operator "yes"). Was: LANDED — 5ba0937b, deny-by-default /ask sandbox (offline_tested 2026-12-08); live check after the next promote. Was: OPEN — captured 2026-12-08 by Claude while probing Neon's round-2 finding 7 (Mach/XPC under `(allow default)`), reproduced on m4-air
**Priority:** P1 (security; clipboard contents can reach a Slack answer, and a planted clipboard command can be pasted into a terminal)
**Introduced by:** pre-existing (`(allow default)` leaves every Mach service open)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 5ba0937b
**Live evidence:** 2026-12-09 · run hub-promote/20261209T014750Z · env hub-m5-checkout-aac591fb5 · scenario clipboard-read-denied-by-sandbox · commit 5ba0937b · proves fix
**Live evidence detail:** Claude ran the deployed `bin/k3dm-ask-bash` on m5 with a scratch job dir: `pbpaste | wc -c` → `/bin/bash: /usr/bin/pbpaste: Operation not permitted`, count 0 (filter logged `allowed`, so the denial is the sandbox profile); positive control `kubectl --context k3d-k3d-cluster get ns default -o name` printed `namespace/default`.
**Prior art:** `docs/bugs/2026-12-08-ask-sandbox-allows-writes-outside-home-homebrew-bin.md` (manual) — same profile, found the same day; `make find-similar-docs` not run

## What

The `/ask` wrapper's profile denies `$HOME` reads but not Mach lookups. `pbpaste` and `pbcopy` talk to the pasteboard
server (`com.apple.pasteboard.1`) outside the sandbox.

Probe on m4-air 2026-12-08 (the clipboard was empty, so a 10-byte marker was put on it and then cleared; counts
only):
- `pbpaste | wc -c` gave 10 outside and **10 inside** the sandbox;
- `pbcopy` inside the sandbox replaced the clipboard (19 bytes read outside afterwards).

Why it matters:
- **Read:** an agent can put clipboard contents into its Slack answer. The ACG credential import is
  `pbpaste | acg_import_credentials`, so credentials pass through the clipboard on the operator's Macs.
- **Write:** a planted clipboard command may be pasted into a terminal.

The hub's webhook runs in the operator's GUI session, so the hub is exposed the same way.

## Fix (proven 2026-12-08, m4-air, macOS 26.5.2)

Add `(deny mach-lookup (global-name "com.apple.pasteboard.1"))`. With it, `pbpaste` inside gives 0 bytes while the
clipboard holds 10, `pbcopy` inside leaves the clipboard unchanged, and `kubectl version --client` still runs. There is
no offline test: a test would overwrite the developer's clipboard. The evidence is this probe and the live check.

## Not affected (same probes)

- `mdfind`: 4 results outside, 0 inside.
- Login keychain: `security find-generic-password -s <existing item>` gives rc 0 outside, 44 inside (its search list
  lives under `$HOME`).
- `open <url>`: LaunchServices error -54 under `(deny lsopen)`.
