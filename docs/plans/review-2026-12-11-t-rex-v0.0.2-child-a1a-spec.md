# Review brief — t-rex v0.0.2 child A1a spec (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the spec against the code it changes, not against any verdict
**Parent:** [`t-rex-v0.0.2-child-a1a-socket-protocol.md`](t-rex-v0.0.2-child-a1a-socket-protocol.md)
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved intent for A1a"; the question approved also asked to send the spec to Neon for review, then dispatch).

**Intent:** An independent reviewer confirms the A1a spec is complete and safe to hand to a worker: every security
control has a test that would catch its removal, and nothing a worker needs is missing or ambiguous.

## Task

Review `docs/plans/t-rex-v0.0.2-child-a1a-socket-protocol.md` read-only against t-rex branch `v0.0.2` at `d6ebfd6`
(`git -C ~/src/gitrepo/personal/t-rex show v0.0.2:<path>`). Report BLOCKING / SHOULD / NIT findings with the spec
section (or code file:line) and a verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY.

Check:
- **Worker-readiness:** the worker sees only this spec. Is every function, file, error text, constant and test named
  precisely enough to implement without guessing? Anything contradictory?
- **Security controls:** runtime-dir choice and checks, lock-then-unlink, umask restore, socket mode, peer uid on both
  sides before any byte, frame cap before allocation, handshake timeout and per-connection threads. Any gap a local
  attacker (another uid, a pre-created directory, a silent or hostile peer) could use?
- **Tests and mutants:** each must_not is red under its named mutant, and each test proves the control it names (not a
  different check that fails first); positive controls where a test asserts something is refused.
- **Static scan:** the per-file rewrite keeps every existing ban; the allow-lists are as narrow as stated; the new
  case-sensitive tokens do not false-positive on the existing tree.
- **Portability:** macOS and Linux differences (peer credentials, `sun_path`, `flock`, CI `macos-latest` job and the
  deny action on Linux only) are handled.
- **Scope:** nothing from later children (PTY, `serve`, `attach`) leaks in; Files table and "Not changed" are complete.

## Files

| File | Use |
|---|---|
| `docs/plans/t-rex-v0.0.2-child-a1a-socket-protocol.md` | the spec under review |
| `docs/plans/t-rex-v0.0.2-panes.md` | parent plan (threat model, gates changed, crate proofs) |
| `docs/assets/2026-12-11-t-rex-a1a-crate-proof.txt` | proof output the spec relies on |
| t-rex `v0.0.2`: `src/*.rs`, `tests/static_scan.rs`, `deny.toml`, `.github/workflows/ci.yml`, `Cargo.toml` | code it changes |

## What NOT to Do

- Do NOT edit, commit or push anything in any repo; do NOT post on GitHub.
- Do NOT run cargo builds or network probes; reading is enough.
