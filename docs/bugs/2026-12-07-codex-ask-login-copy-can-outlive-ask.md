# codex /ask: its own OpenAI login copy can outlive the ask by non-file routes

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Defense-in-depth sandbox hygiene; leftover login copy stays isolated and cannot reach cluster or host secrets."
**Introduced by:** e6dd836e (v1.49.0 P1, per-question codex home)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** none above threshold — `pasteboard`/`pbcopy` identifier pass finds nothing; similarity pass not run (m4)

## What happened

Neon's fourth diff review of P1 (`v149-fix-ask-readonly-diff-neon4`, 2026-12-07) listed three routes by which the copy
of codex's OpenAI login (`auth.json` in `~/.config/k3d-manager/codex-runs/<job>/home`) can outlive the ask:

1. A background child of codex survives codex's exit (see the companion P2 doc on `proc.py`), can race cleanup or keep
   touching the run folder.
2. The sandbox profile does not deny the pasteboard (`mach-lookup com.apple.pasteboard.1`) or POSIX/SysV shared memory,
   so codex could leave the login there for a later Claude or codex ask.
3. A webhook restart during an ask skips the `finally` cleanup; the sweep runs only on the next codex ask and only for
   folders older than 1 h.

Operator decision 2026-12-07 ("Land rev 6, file bugs"): P1 landed without these because none reaches the kubeconfig,
`~/.ssh`, ArgoCD or Keychain, and codex can already disclose its own login by printing it into its Slack answer
(accepted limit, spec Design 10(b)). A leftover copy sits in a folder neither Claude's nor other codex asks' profiles
can read, next to the original `~/.codex/auth.json`.

## Fix options (for triage)

- Process-group teardown (companion P2).
- Add `(deny mach-lookup (global-name "com.apple.pasteboard.1"))` and shared-memory write denies to the codex profile
  (and the pasteboard deny to `bin/k3dm-ask-bash`); re-probe codex on m4.
- Sweep `codex-runs` at webhook start and on every `/ask`; lower `_CODEX_RUN_MAX_AGE` to about 600 s.
