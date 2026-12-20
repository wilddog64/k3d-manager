# t-rex shows the source refresh time as raw epoch seconds

**Status:** OPEN — captured during child B live E2, 2026-12-10
**Priority:** P3 (proposed; Neon classifies) — cosmetic; the data is correct and fresh, only unreadable
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Purely cosmetic formatting issue; displayed refresh data is accurate and fresh."
**Introduced by:** t-rex@b92ed096 (child B)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Triage:** t-rex, next release — operator, groom 2026-12-13 ("go with your suggestion")
**Waiting on:** operator decision — since 2026-12-10
**Prior art:** not run (embeddings credential unavailable this session; exact-slug glob found no match)

## What happened

`t-rex --once` on m4 (operator, 2026-12-10 ~20:59Z) ends with `k3d-manager: refreshed 1796937196`; the TUI status bar
uses the same text (`src/main.rs` `print_snapshot`, `format!("refreshed {}", s.refreshed...)`; `src/ui.rs` statuses).
Evidence: `docs/assets/2026-12-10-trex-b-tui-scaffold-verify.txt` (live E2 part 1).

## Direction

Show local wall-clock time (`refreshed 12:59:56`) or an age (`refreshed 12s ago`) without adding a time crate if
possible; keep `--once` output stable for tests. Candidate for the next t-rex child or v0.0.2, not child D (frozen).
