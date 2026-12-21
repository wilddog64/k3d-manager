# Land's instruction-file guard misses `memory-bank/` and `docs/process/rules.md`, which every session reads as trusted context

**Status:** LANDED — `39c1a08f` (2026-12-21; verified offline by Claude: 31 tests bash 5, new tests red on pre-fix, 4 of 4 mutants caught; Claude fixed the old scope test (b.txt + refusal text), stub paths and a bash 3.2 return; first land without the flag was refused on `.github/copilot-instructions.md`, operator allowed the flag); IG-E2 live on the next real land
**Fix commit:** `39c1a08f`
**Priority:** P2 (security: memory and context poisoning path; the security-first rule keeps a security finding at P2 or above)
**Introduced by:** pre-existing (`_dispatch_instruction_files`, `bin/k3dm-codex-dispatch:1006-1021`, never listed these paths)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-21 (IG-E2, next real land)
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (question card "Clear language (ASD-STE100)" with IG-E1 and IG-E2 as line lists, 2026-12-21; the intent text below is the text on that card)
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

The scope check already treats `memory-bank/*` as always out of scope (`bin/k3dm-codex-dispatch:993`), but
`--allow-out-of-scope` passes it (the guard's own test uses that flag: `scripts/tests/bin/codex_dispatch_scope.bats:176`),
and `docs/process/rules.md` has no such rule. So this guard is the last check before a worker's change to these files
reaches the release branch and the next session's context.

Found by Neon (2026-12-21), checked by Claude against the code:

- **Code run at every session start:** `.claude/settings.json` runs `.claude/hooks/urgent-bugs.sh` at `SessionStart`;
  it runs `scripts/lib/urgent_bugs.py`, which imports `hermes.prior_art` (`urgent_bugs.py:31,163`) and puts its output into
  the session as `additionalContext` (`urgent_bugs.py:216`). `.claude/*` is guarded; these three Python files are not.
- **Renames get past the guard today, for every guarded name:** `git diff --name-only` (`bin/k3dm-codex-dispatch:1009-1011`)
  detects renames and prints only the new path, so `git mv CLAUDE.md notes.md` shows only `notes.md`. With the default
  `core.quotepath=true`, a path with non-ASCII characters is printed in quotes and misses the patterns.

## Not a mistake in practice so far

No landed worker change to these paths is known as harmful. Five specs list them in their Files table (for example
`docs/plans/shared-budget-limits-part-1-test-lock.md`), so workers may change them for real reasons. The fix keeps that
possible, with the explicit flag.

## Fix spec (rev 2)

**Repo / branch:** `k3d-manager`, the release branch at dispatch
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Risk:** low: patterns and git flags in one function; a land that changes these paths now needs `--allow-instruction-files`
**Start after:** `dispatch-project-spec-luna` has landed (same file, one dispatch per file)

## Change

1. `bin/k3dm-codex-dispatch` `_dispatch_instruction_files`: also print a path when it is
   - below top-level `memory-bank/`;
   - exactly `docs/process/rules.md`;
   - exactly `scripts/lib/urgent_bugs.py`, `scripts/lib/hermes/__init__.py` or `scripts/lib/hermes/prior_art.py`
     (run and read at every session start).
2. Same function: every `git diff` gets `-c core.quotepath=false` and `--no-renames`; `git ls-files --others` gets
   `-c core.quotepath=false`. A rename then shows both the old and the new path.
3. Nothing else changes: flag name, refusal text (`instruction-file: <path>` plus diff lines), exit code 2, the scope check.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | Change 1 and 2 |
| `scripts/tests/bin/codex_dispatch_scope.bats` | new tests below; lines 20-24 use `b.txt` in place of `memory-bank/x.md`, so they still test the scope and dirty checks |
| `scripts/tests/bin/codex_dispatch_cross_repo.bats` | lines 128-131: the out-of-scope file becomes `docs/blocked.md` (not an instruction file), so the test still proves the scope refusal |
| `.github/copilot-instructions.md` | line 148: add the new guarded paths to the list |

## New tests (`codex_dispatch_scope.bats`; setup as in "instruction path patterns cover nested names and uncommitted files"; one `@test` per land, every land with `--allow-out-of-scope` so the scope check is not what refuses)

- **IG-1** `memory-bank/activeContext.md` changed: `land --no-test --allow-out-of-scope` exits 2, `instruction-file: memory-bank/activeContext.md`. Red before.
- **IG-2** `memory-bank/progress.md` changed: same. Red before.
- **IG-3** `docs/process/rules.md` changed: same. Red before.
- **IG-4** `scripts/lib/urgent_bugs.py` changed, and in a second `@test` `scripts/lib/hermes/prior_art.py`: same. Red before.
- **IG-5** `git mv CLAUDE.md notes.md` committed: exit 2 and the output names `CLAUDE.md`. Red before.
- **IG-6** a new file `memory-bank/é.md`: exit 2 and the output names the path without quotes. Red before.
- **IG-7** positive control: IG-1 with `--allow-out-of-scope --allow-instruction-files` lands (exit 0).
- **IG-8** no over-match: `docs/process/rules-notes.md`, and in a second `@test` `nested/memory-bank/x.md`, land with `--allow-out-of-scope` only (exit 0).

## Rules

- Bash 3.2 and bash 5; no new dependency; keep the case-statement style.
- Run `bats scripts/tests/bin/codex_dispatch_scope.bats scripts/tests/bin/codex_dispatch_cross_repo.bats scripts/tests/bin/codex_dispatch.bats` and paste the summary.

## What NOT to do

- Do not change the scope check or the flag names.
- Do not guard Claude's own commits: the guard runs at `land` for dispatched tasks only.

## Acceptance

```yaml
must:
  - id: IG-M1
    text: with --allow-out-of-scope but without --allow-instruction-files, land refuses a task that changes a file below top-level memory-bank/, docs/process/rules.md, scripts/lib/urgent_bugs.py, scripts/lib/hermes/__init__.py or scripts/lib/hermes/prior_art.py
  - id: IG-M2
    text: a renamed guarded file and a guarded path with non-ASCII characters are refused the same way
  - id: IG-M3
    text: with --allow-instruction-files such a task lands as before
  - id: IG-M4
    text: a path that only looks similar (docs/process/rules-notes.md, nested/memory-bank/x.md) lands without --allow-instruction-files
must_not:
  - id: IG-N1
    text: a change to memory-bank/activeContext.md lands with --allow-out-of-scope alone (red on pre-fix code)
  - id: IG-N2
    text: a change to docs/process/rules.md or scripts/lib/urgent_bugs.py lands with --allow-out-of-scope alone (red on pre-fix code)
  - id: IG-N3
    text: git mv CLAUDE.md notes.md lands with --allow-out-of-scope alone (red on pre-fix code)
evidence:
  - id: IG-E1
    proves: [IG-M1, IG-M2, IG-M3, IG-M4, IG-N1, IG-N2, IG-N3]
    mode: offline
    intent: "Tests on m4: A worker changes one of these files. Land stops the change. Land stops it with a new name too. With the flag, the change comes in. A file with a similar name comes in."
    command: bats scripts/tests/bin/codex_dispatch_scope.bats scripts/tests/bin/codex_dispatch_cross_repo.bats
  - id: IG-E2
    proves: [IG-M1]
    mode: live
    intent: "I watch the next real land. It works as before. No such file comes in without the flag."
interface:
  - "bin/k3dm-codex-dispatch land --allow-instruction-files (unchanged)"
```

## Contract readers

- `--allow-instruction-files` writers: the operator and Claude at land time (dispatcher closeout in
  `docs/process/rules.md`; the verify-dispatch skill). Reader: `bin/k3dm-codex-dispatch:1545,1576`. Same meaning, more paths.
- `.github/copilot-instructions.md:148` lists the guarded paths: updated in this change.
- Specs that list `memory-bank/`, `docs/process/rules.md`, `scripts/lib/urgent_bugs.py` or `scripts/lib/hermes/prior_art.py`
  in their Files table must name the flag in their land command from now on (5 found for the first two by grep, 2026-12-21).
