# Land's instruction-file guard misses `memory-bank/` and `docs/process/rules.md`, which every session reads as trusted context

**Status:** OPEN — captured 2026-12-21; fix spec below; not dispatched
**Priority:** P2 (security: memory and context poisoning path; the security-first rule keeps a security finding at P2 or above)
**Introduced by:** pre-existing (`_dispatch_instruction_files`, `bin/k3dm-codex-dispatch:1006-1021`, never listed these paths)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-21
**Prior art:** docs/bugs/2026-11-08-dispatch-land-allow-out-of-scope-lands-instruction-file-changes.md (exact-slug and filename search; `make find-similar-docs` unavailable: Keychain locked over ssh) — read: same guard, it added the guard for `AGENTS.md`/`CLAUDE.md`/`.claude/` and does not name `memory-bank/` or `rules.md`; new gap. Also read: `2026-11-22-dispatch-instruction-check-unstaged-tracked-edit-untested.md`, `2026-11-22-dispatch-land-instruction-check-uses-dispatch-base-after-rebase.md` (other gaps of the same guard)
**Found by:** Claude, 2026-12-21, mapping an attacker skill pack's "LLM security: memory and context poisoning" step against our own setup (read-only peek, nothing installed)

## What happens

`bin/k3dm-codex-dispatch land` refuses a task that changes an instruction file unless `--allow-instruction-files` is
given. The list (`bin/k3dm-codex-dispatch:1016-1019`): `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `.mcp.json`, `.envrc`,
`.github/copilot-instructions.md`, `.claude/*`, `.codex/*`, `.gemini/*`, at any depth.

Two paths that act as instructions are missing:

- `memory-bank/activeContext.md` — `.claude/hooks/handoff-on-clear.sh:5` puts its first section into every new Claude
  session as context. `CLAUDE.md` also tells every agent to read `memory-bank/activeContext.md` and `progress.md`.
- `docs/process/rules.md` — `CLAUDE.md` names it as the full rule text, and the `shared:` blocks are checked against it.

The scope check can be passed with `--allow-out-of-scope` (the guard's own test uses it:
`scripts/tests/bin/codex_dispatch_scope.bats:176`), so this guard is the last check before a worker's change to these
files reaches the release branch and the next session's context.

## Not a mistake in practice so far

No landed worker change to these paths is known as harmful. Five specs list them in their Files table (for example
`docs/plans/shared-budget-limits-part-1-test-lock.md`), so workers may change them for real reasons. The fix keeps that
possible, with the explicit flag.

## Fix spec

**Repo / branch:** `k3d-manager`, the release branch at dispatch
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low: one more pattern in a case statement; a land that changes these paths now needs the flag

### Change

1. `bin/k3dm-codex-dispatch` `_dispatch_instruction_files`: also print a path when it is `memory-bank/*` (top level of the
   repository only) or exactly `docs/process/rules.md`.
2. Nothing else changes: the flag name, the refusal text format (`instruction-file: <path>` plus the diff lines), exit
   code 2.

### Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | two patterns in `_dispatch_instruction_files` |
| `scripts/tests/bin/codex_dispatch_scope.bats` | tests below |

### New tests (in `codex_dispatch_scope.bats`, setup as in "instruction path patterns cover nested names and uncommitted files")

- **IG-1** `memory-bank/activeContext.md` committed in the task: land without the flag exits 2 and prints
  `instruction-file: memory-bank/activeContext.md`. Red on pre-fix code.
- **IG-2** same for `memory-bank/progress.md` (any file below `memory-bank/`). Red on pre-fix code.
- **IG-3** `docs/process/rules.md` committed in the task: exit 2, `instruction-file: docs/process/rules.md`. Red on pre-fix code.
- **IG-4** positive control: each of the three with `--allow-instruction-files` lands (exit 0).
- **IG-5** no over-match: `docs/process/rules-notes.md` and `nested/memory-bank/x.md` land without the flag (exit 0).

### Rules

- Bash 3.2 and bash 5; no new dependency; keep the existing case-statement style.
- Do not change other guard patterns or the scope check.

### What NOT to do

- Do not block these paths for Claude's own commits: the guard runs at `land` for dispatched tasks only.
- Do not rename the flag.

## Acceptance

```yaml
must:
  - id: IG-M1
    text: land refuses a task that changes any file below top-level memory-bank/ without --allow-instruction-files
  - id: IG-M2
    text: land refuses a task that changes docs/process/rules.md without --allow-instruction-files
  - id: IG-M3
    text: with --allow-instruction-files such a task lands as before
  - id: IG-M4
    text: a path that only looks similar (docs/process/rules-notes.md, nested/memory-bank/x.md) lands without the flag
must_not:
  - id: IG-N1
    text: a change to memory-bank/activeContext.md lands without the flag (red on pre-fix code)
  - id: IG-N2
    text: a change to docs/process/rules.md lands without the flag (red on pre-fix code)
evidence:
  - id: IG-E1
    proves: [IG-M1, IG-M2, IG-M3, IG-M4, IG-N1, IG-N2]
    mode: offline
    intent: Tests show that a worker's change to the memory-bank files or to the rules file is refused at landing unless the flag is given, that the flag still lets it land, and that files with similar names are not refused.
    command: bats scripts/tests/bin/codex_dispatch_scope.bats
  - id: IG-E2
    proves: [IG-M1]
    mode: live
    intent: On the next real landing, I check that it works as before, and that nothing in the memory-bank or rules file came in without the flag.
interface:
  - "bin/k3dm-codex-dispatch land --allow-instruction-files (unchanged)"
```

## Contract readers

- `--allow-instruction-files` writers: the operator and Claude at land time (`docs/process/rules.md` dispatcher closeout;
  `.claude/skills` verify-dispatch). Readers: `bin/k3dm-codex-dispatch:1545,1576`. No change in meaning; it now also
  covers the two new paths.
- Specs that list `memory-bank/` or `docs/process/rules.md` in their Files table (5 found by grep on 2026-12-21) must name
  the flag in their land command from now on.
