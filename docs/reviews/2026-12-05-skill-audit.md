# Skill audit — 2026-12-05

**Requested by:** operator, 2026-12-05 ("we should probably evaluate the quality of skills! if the skills you hardly use
then they must have some issues. either we need to improve it or remove it" → "go for it")
**Auditor:** Claude. **Decisions:** operator, per row (nothing is changed until then).
**Scope:** the 21 skills in `~/.claude/skills` (claude-settings repo, last commit c23b3d7 2026-12-03).

## Method

1. **Usage** — `Skill` tool calls and `<command-name>` slash commands in the 28 retained transcripts (2026-11-20..12-05,
   counts only). A slash command typed by the operator can also appear as a `Skill` call, so "model" counts for
   user-only skills are really operator invocations.
2. **Missed opportunities** — sessions with the trigger action but no call: `bugfix` (wrote a bug doc) 15 of 20,
   `verify-dispatch` (ran `codex-dispatch land`) 10 of 22.
3. **Structure against our skill rules** (`build-skill`): trigger-precise description, "What NOT to do" first, short
   body with details moved out, current facts.

## Findings by skill

| Skill | Uses (2 wk) | Finding | Recommendation |
|---|---|---|---|
| `bugfix` | 6 | Skipped in 15/20 bug-writing sessions. Friction: step 4 runs a Neon classification per capture; pass 2 (`find-similar-docs`) does not work on m4 (needs the hub route, ~77 s). Pass 1 is exact-slug only: today's duplicate (`retired` vs `withdrawn`) would pass it; a grep for the identifier (`gemini-3.8-flash-medium`) would have caught it. | **Improve:** add an identifier grep pass (model id, env var, file:line) to dedup; make pass 2 use the hub route on m4 until plan 3 lands; move Neon classification to triage time only |
| `verify-dispatch` | 15 | Skipped in 10/22 landing sessions. Description lists retired workers (Flash, Terra). | **Improve:** update worker list; enforce instead of remember — `codex-dispatch land` could refuse without an `offline_tested` evidence file (the mark already exists) |
| `diagnose` | 0 | Model-invocable, never used, though 2026-12-05 alone had three diagnoses (Flash default, `/ask` login, cosign gate). 8 steps incl. ranked hypotheses in the bug doc: too heavy for read-only investigations, so it is bypassed. | **Improve:** add a light path (one red command, one finding) for read-only checks; keep the full path for hard bugs |
| `review-pr` | 0 | 178 lines; names Argon (retired 2026-12-01). Overlaps the built-in `/steward` (watches a PR and handles review comments). | **Operator decides:** update to Neon/Fable, or remove in favour of `/steward` |
| `create-pr` | 3 | 413 lines — far past "short body". | **Improve:** move checklists to `references/`, keep steps in SKILL.md |
| `post-merge` | 3 | 351 lines — same. | **Improve:** same as `create-pr` |
| `spec-review` | 3 | No "What NOT to do" section. | **Improve (small):** add it |
| `handoff` | 13+8 | Healthy; no "What NOT to do" section. | **Keep;** add the section |
| `acg-status` | 0 | Model-invocable; no ACG sandbox work in the window, so zero is expected. No "What NOT to do". | **Keep;** add the section |
| `build-skill`, `release-groom` | 1, 1+1 | Healthy; low use matches their cadence. | **Keep** |
| `acg-up`, `acg-down`, `acg-refresh`, `acg-sandbox` | 0 | Operator-only, situational (sandbox not used in the window). | **Keep** while the ACG provider is supported |
| `pat-rotate`, `tax-install`, `tax-prep` | 0 | Operator-only, seasonal or rare. | **Keep** |
| `copy-output` | 0 | Operator-only; unchanged since 11-29. | **Operator decides:** keep or remove |
| `lib-statusline` | 0 | One-time setup skill; unchanged since 11-29. | **Operator decides:** remove if the status line is set up everywhere |
| `wizard` | 0 | Operator-only; unchanged since 11-29. | **Operator decides:** keep or remove |

## Cross-cutting

- **Friction, not just triggers.** The two most-skipped model skills (`bugfix`, `diagnose`) are the heaviest per use.
  Skipping costs quality (today's duplicate bug doc), so the fix is to make them cheaper, not only to describe them
  better.
- **Enforcement beats memory.** Where a gate already exists (dispatch marks, pre-commit hooks), wire the skill's
  essential check into it — the pre-commit evidence hook caught a bad LIVE-VERIFIED today when no skill was involved.
- **Stale facts.** Retired models still named in `verify-dispatch` and `review-pr`; add a "names current models" check
  to each release cut's memory/skill review.
- **15 of 21 skills lack "What NOT to do"**; required by `build-skill`.
- **Measurement:** `docs/plans/v1.49.0-skill-usage-metrics.md` will track usage, installed-but-unused and missed rate
  so these findings can be re-checked instead of re-derived.
