# Fable blind review — security hidden-instruction scanner spec rev 2 (2026-12-11)

**Reviewer:** Fable (`claude-fable-5-2`, in-session subagent, read-only; Neon unavailable: agy 429 quota)
**Spec:** [`docs/plans/security-hidden-instruction-scanner.md`](../plans/security-hidden-instruction-scanner.md) rev 2
**Verdict:** NOT READY (six blocking). Folded into rev 3; each fold is in the spec's "Review findings folded in" table.
Worktree unchanged (`git status --short` empty).

Measurements (`python3 -I` over `git ls-files`, 5369 files): two U+200B (spec :102, brief :163, both written by
Claude by accident); 278 U+FE0F, no other selectors; no private-use or unassigned; 75 HTML comments (43 in 19
non-instruction `.md`, 32 in 7 instruction files); H2 hits: one region in the review brief, zero in instruction files;
no comment links.

## BLOCKING

- B1 The spec fails its own H1 rule: a literal zero-width space in the Tests intro, copied into the brief. Test 15
  and the sweep gate would be red on arrival, and `docs/plans/` is outside Files.
- B2 Quoted attacks trip H2 unless code spans are exempt: spec :113 (`display:none` span in backticks); brief :19 (a
  backticked comment opener pairing with a closer 89 lines later); `docs/plans/v1.50.0-docs-drift-a-generated-blocks.md`
  (4 openers, 2 closers). Decide that inline code and fenced blocks are visible; add a test.
- B3 Three must_not mutants are not caught by their named tests: test 14 never sets `K3DM_SKIP_HIDDEN_TEXT`; test 13
  never passes `--allow-instruction-files`; the "begin" verb mutant adds zero hits (run over all 75 comments).
- B4 Land placement is ambiguous: `bin/k3dm-codex-dispatch:1582` refuses a dirty worktree, so an uncommitted-file
  scan either never runs or guards an unlandable state; the real path (committed range) is untested; the CLI has no
  mode for unstaged/untracked files.
- B5 The instruction-file H2 exemption holds only at land and is lifted by `--allow-instruction-files`; at pre-commit
  and CI a directive comment added to `CLAUDE.md` passes. Exemption is by basename (fixtures, new nested files). Zero
  existing hits, so it buys nothing. Drop it.
- B6 Variation selectors U+FE00–FE0E and U+E0100–E01EF are category `Mn`, not `Cf`, and can encode arbitrary bytes
  after a visible character. Ban them (allow U+FE0F after emoji only); also private-use, unassigned, U+034F, U+2800,
  U+2028/2029.

## SHOULD

- S1 An unterminated comment opener hides the rest of the file on GitHub; treat it as hidden to end of file.
- S2 Multi-line regions: an added line inside an existing comment, or added delimiters around existing text, must be
  checked.
- S3 Renames: `git diff` detects renames, so a directive moved from `.txt` to `.md` adds no lines. Use `--no-renames`.
- S4 The binary skip (NUL in first 8 KiB) is an evasion for `.md`; invalid UTF-8 handling unspecified.
- S5 Land must run the dispatcher's copy of the scanner, not the task's; out-of-band repos unstated; CI runs the PR
  head's copy (residual).
- S6 CI: fork PRs skip `lint`; PRs into `k3d-manager-v*` get no PR run; `cloud-requests`, `deploy/hub` never
  scanned; force push makes `github.event.before` unreachable; use the merge base for PR ranges.
- S7 The emoji ZWJ exception needs a table stdlib lacks and mis-handles real sequences; the repo has no ZWJ, drop it.
- S8 Hook placement contradicts itself ("after doc-links" vs "last"); forbid a silent `-f` existence guard.
- S9 Land tests live in bats with shared helpers; `precommit_docs_check.bats:19` sets `core.hooksPath /dev/null`,
  which would make a copied hook test vacuous.

## NIT

Command pattern lacks a leading `\b`; test 1 must hard-code code points; fixture glob conflicts with "never pasted";
`.html` unscanned; baseline is 75 comments not 67; guard is `:1566-1580`; put the CI step before `make docs-check`.
