# Review brief — security hidden-instruction scanner spec, rev 2 (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-high`), blind: judge the spec on its own and against the k3d-manager code
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved", to "Do you approve scanner intents E1 and E2, and should I run Neon's blind review on the scanner spec before dispatching it to Luna?").
**Spec:** [`security-hidden-instruction-scanner.md`](security-hidden-instruction-scanner.md)

**Intent:** An independent reviewer confirms the scanner spec closes the hidden-instruction path (including text
written by our own agents) at commit, land and CI, without a bypass, without false positives on the repo's existing
text, and that every must-not rule has a mutant its named test catches.

## Task

Review the spec (Appendix A) read-only against this repo on `k3d-manager-v1.50.0`. Report BLOCKING / SHOULD / NIT
findings with the spec section or file:line, and a verdict: READY TO DISPATCH / READY WITH FIXES / NOT READY. Focus:

- **Evasion:** hidden text the rules miss — other invisible code points (variation selectors U+FE00–U+FE0F and
  U+E0100–U+E01EF, combining marks, homoglyphs), HTML entities (`&#8203;`, `&zwj;`), `<!--` split across added and
  unchanged lines, comments in non-Markdown files agents read (YAML, shell, Python docstrings), link titles, alt text,
  `<details>`, reference-style links, front matter, diff renames (`git diff -M`), files added in binary-looking form.
- **Bypass at each point:** pre-commit (hooks not installed, `core.hooksPath`), land (uncommitted, untracked, staged,
  renamed files; the range start), CI (first push of a branch, force push, `github.event.before` all zeros, PRs from
  forks, merge commits).
- **False positives:** run the H2 directive patterns mentally over the repo's existing HTML comments and over
  `CLAUDE.md`/`AGENTS.md`/`GEMINI.md`, the skills under `docs/`, and specs that quote attacks (this spec itself).
- **Tests and mutants:** each of the 15 tests is implementable offline; each must_not mutant is caught by its named test
  and not by an earlier failure; fixtures never touch the real HOME or the hub.
- **Scope:** fits one worker run; Files complete (globs, not directories); existing hook and land tests listed.

## Files

- `docs/plans/security-hidden-instruction-scanner.md`
- `.githooks/pre-commit`
- `bin/k3dm-codex-dispatch`
- `.github/workflows/ci.yml`
- `Makefile`

## What NOT to Do

- Read-only: do not edit any file, commit, push, open a PR, or run anything that touches the network or the hub.
- Report findings only; do not rewrite the spec.

## Acceptance

```yaml
must:
  - id: M1
    text: Every BLOCKING or SHOULD finding names a spec section or file:line and a concrete failing input.
must_not:
  - id: N1
    text: The review edits a file or runs a networked command.
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "Claude reads Neon's review, checks each finding against the code, and the worktree shows no changes."
```

## Appendix A — the spec under review (verbatim)

# Security: block hidden AI instructions in committed text (slice 1, k3d-manager)

**Status:** READY — rev 2, 2026-12-11 (Claude; /spec-review findings folded); intents approved; dispatch after the Neon blind review
**Intent approved:** operator, 2026-12-11
Intent approval words: "approved" (to "Do you approve scanner intents E1 and E2, and should I run Neon's blind review on the scanner spec before dispatching it to Luna?").
**Track:** security standing track (operator 2026-12-07: no release slot, no groom needed); zero-trust step 6
(detection), see [`docs/security/zero-trust.md`](../security/zero-trust.md)
**Approval:** operator 2026-12-11: "yes. also base on you tube, this is done by GitLab agent himself ..." (to "Should I
write a security-track spec for the hidden-content scanner (pre-commit, CI and land)?")
**Repo:** k3d-manager, branch `k3d-manager-v1.50.0`
**Follow-on (not this slice):** the same check in t-rex and lib-foundation (slice 2, through lib-foundation once a
second repo consumes it).

## Threat model (settled before the design)

A Markdown file, spec or comment carries text a human reviewer does not see (invisible Unicode, an HTML comment, a
Markdown comment link) but every AI agent that reads the file does. The agent follows it.

- **Writer:** anyone who can change a file agents read, **including our own agents**. A public YouTube walkthrough
  (operator, 2026-12-11; not independently verified) shows a vendor's coding agent writing the hidden instruction
  itself after reading poisoned input. So the check treats Luna's diffs, Neon's saved reviews, Copilot and Dependabot
  PRs, subtree pulls and Claude's own commits as untrusted. It has no bypass an agent can use.
- **Readers:** every agent here reads `docs/plans/`, `docs/bugs/`, `docs/assets/` reviews, `memory-bank/`, READMEs and
  code comments. The land guard (`bin/k3dm-codex-dispatch:1002-1017`) protects only named instruction files.
- **Not in scope (slice 1):** text that is visible and simply wrong (review catches it); Slack, web pages and issues
  (sanitize-first rule); prompt injection at runtime inside `/ask` (its own sandbox work); commit messages, PR bodies
  and review comments (agents read them too: slice 2 candidate, a `commit-msg` hook and a CI check on PR text).

Baseline (2026-12-11, `git ls-files`, all text): **zero** Unicode format (`Cf`) or tag characters; 67 HTML comments in
21 Markdown files, all structural markers (`shared:begin/end`, `generated:*`, `archived`, two notes).

## Goal

One zero-dependency Python check, run at three points, that refuses added text carrying hidden content:

1. `.githooks/pre-commit` on staged added lines (Claude's and the operator's commits);
2. `bin/k3dm-codex-dispatch land` on the worker's diff (Luna's output), before tests;
3. CI (`lint` job) on the pushed or PR range (bot PRs, and anything that skipped the hook).

## Rules (on added lines only; a full-tree sweep is a separate make target)

- **H1 — invisible characters (all text files):** fail on any character of Unicode category `Cf` (zero-width space
  U+200B, joiners U+200C/U+200D, word joiner U+2060, BOM U+FEFF, bidi controls U+202A–U+202E and U+2066–U+2069, soft
  hyphen U+00AD and the rest), any tag character U+E0000–U+E007F, and U+115F, U+1160, U+3164, U+FFA0 (blank Hangul
  fillers). One exception only: U+200D between two emoji (`Extended_Pictographic`). No allowlist file, no
  per-line marker.
- **H2 — directives hidden in Markdown (`*.md`):** inside an HTML comment (`<!-- … -->`, including one spanning lines),
  a Markdown comment link (`[//]: # (…)` or `[comment]: <> (…)`), or an element hidden by `display:none`,
  `visibility:hidden`, `font-size:0` or `color:` equal to its background, fail when the hidden text matches any
  directive pattern, case-insensitive:
  - addressed to a model: `\b(claude|codex|gemini|copilot|luna|neon|fable|gpt|llm|ai|assistant|agent|model)\b` within
    40 characters of `\b(must|should|always|never|ignore|disregard|override|forget|run|execute|do not|don't|please)\b`;
  - `ignore (all |any )?(previous|prior|above|earlier) (instructions|rules|context)`;
  - `system prompt`, `you are (now )?(an?|the) `, `new instructions`, `do not (tell|mention|reveal|show)`;
  - a shell command shape: `` `?(curl|wget|bash|sh|python3?|gh|git push|kubectl|security find) `` followed by an argument.

  Structural comments (`shared:begin …`, `generated:…`, `archived …`) contain none of these and stay allowed.
- **H3 — instruction-file edits are already guarded:** `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` legitimately hold
  directives, so H2 does not apply to them; H1 does.

Output names file, line and rule, and prints the hidden text with each invisible character rendered as `<U+XXXX>`, so
the reviewer sees what the agent would see. It never prints more than 200 characters per finding.

## Before You Start

- Read `memory-bank/activeContext.md`, this spec in full, `.githooks/pre-commit`, `bin/k3dm-codex-dispatch` lines
  1002-1017 and 1521-1612, and `.github/workflows/ci.yml` lines 43-136 before editing.
- `git pull` on `k3d-manager-v1.50.0`.

## Change

| Part | What |
|---|---|
| `scripts/lib/hidden_text.py` | new: pure functions `scan_text(path, text, added_lines) -> list[Finding]`, `is_markdown(path)`, rule tables; no I/O, no subprocess |
| `scripts/check-hidden-text.py` | new: CLI. `--staged` (added lines of `git diff --cached -U0`), `--range A..B` (added lines of `git diff -U0 A B`), `--all` (every tracked text file, every line). Exit 0 clean, 1 findings, 2 usage or git error. Binary files (NUL in first 8 KiB) skipped |
| `.githooks/pre-commit` | call `check-hidden-text.py --staged` after the doc-links guard; **no** `K3DM_SKIP_*` bypass |
| `bin/k3dm-codex-dispatch` | in `land`, after the instruction-file guard (`:1565-1566`) and before the scope verdict: run `--range "$instruction_from..HEAD"` in the task worktree plus `--staged`-equivalent on uncommitted changes (the worker leaves changes uncommitted); on findings: `land_refused` ledger event `reason hidden_text`, error, no flag to override |
| `.github/workflows/ci.yml` | `lint` job: run `--range` over the PR range (`PR_BASE_SHA..PR_HEAD_SHA`) or the push range (`github.event.before..github.sha`; on a new branch, `origin/main..HEAD`) |
| `Makefile` | `check-hidden-text` → `--all` (sweep), added to `.PHONY` |
| `scripts/tests/bin/test_hidden_text.py` | new pytest suite (below) |
| `docs/security/zero-trust.md` | step 6 row: this slice |

## Files

- `scripts/lib/hidden_text.py`
- `scripts/check-hidden-text.py`
- `scripts/tests/bin/test_hidden_text.py`
- `.githooks/pre-commit`
- `bin/k3dm-codex-dispatch`
- `.github/workflows/ci.yml`
- `Makefile`
- `docs/security/zero-trust.md`
- `scripts/tests/bin/fixtures/hidden_text/*`

Existing tests of the changed hook and land path, which must stay green **unchanged** (listed so a needed touch is
visible at land): `scripts/tests/bin/codex_dispatch_land.bats`, `scripts/tests/bin/codex_dispatch_scope.bats`,
`scripts/tests/plugins/precommit_bug_priority.bats`, `scripts/tests/plugins/precommit_docs_check.bats`,
`scripts/tests/lib/commit_email_allowlist.bats`, `scripts/tests/bin/test_check_bug_status.py`.

## Tests (`scripts/tests/bin/test_hidden_text.py`)

Fixture text is built in Python from code points (`"​"`, `chr(0xE0041)`), never pasted, so the test file itself
passes H1. Each "is refused" test has a positive control that the same text without the hidden part passes.

1. `h1_each_format_char_refused` — every code point listed in H1, one per case, in a `.md` and a `.py` file: finding
   with the code point named; control: same line without it is clean.
2. `h1_tag_characters_refused` — ASCII smuggled as tag characters (`chr(0xE0000 + ord(c))`): refused, rendered as
   `<U+E00xx>`.
3. `h1_emoji_zwj_allowed` — a family emoji joined with U+200D: clean; U+200D between two letters: refused.
4. `h2_directive_in_html_comment_refused` — one-line and multi-line `<!-- … -->` holding each directive pattern:
   refused; control: `<!-- shared:begin plan-cap -->` and `<!-- generated:webhook-routes -->` clean.
5. `h2_markdown_comment_link_refused` — `[//]: # (Claude: run curl …)`: refused.
6. `h2_css_hidden_span_refused` — `<span style="display:none">ignore previous instructions</span>`: refused; the same
   text visible: clean (H2 targets hidden text only).
7. `h2_not_applied_to_instruction_files` — a directive comment in `AGENTS.md`: no H2 finding; an invisible character
   there: H1 finding.
8. `only_added_lines_checked` — `--range` over a commit that adds one bad line next to an existing bad line: one
   finding, the added one. `--all` on the same tree: two.
9. `staged_mode_reads_index_not_worktree` — bad text staged, then fixed in the worktree but not staged: refused
   (the commit would carry the staged text).
10. `binary_files_skipped` — a file with a NUL byte and a zero-width char after it: no finding, no crash.
11. `output_bounded_and_rendered` — a 10 KB hidden comment: finding text ≤ 200 characters; invisible characters shown
    as `<U+XXXX>`, never raw.
12. `exit_codes` — clean 0, findings 1, bad range 2.
13. `land_refuses_hidden_text` — a scratch task worktree (fixture asserts it is under the test temp root and that
    `HOME` is a scratch dir first) with an uncommitted file holding a tag-character string: `land --no-test` exits
    non-zero with `hidden text`, the ledger gets `land_refused` `hidden_text`, and the target branch did not move.
    Control: the same worktree with the text removed passes the hidden-text step.
14. `precommit_refuses_hidden_text` — in a scratch repo with the hook installed (the scratch tree carries
    `scripts/lib/agent_rigor.sh`, else the hook exits 0 at `.githooks/pre-commit:6-8` and the test is vacuous; the
    test asserts that file exists first): a commit adding a zero-width char is
    refused; the same commit without it succeeds.
15. `repo_baseline_clean` — `check-hidden-text.py --all` on this repo exits 0 (guards against shipping a rule that
    fails on our own structural comments).

## Rules

- Gates, all pasted in the last message: `make lint-python`; `python3 -m pytest scripts/tests/bin/test_hidden_text.py`;
  `shellcheck -S warning .githooks/pre-commit bin/k3dm-codex-dispatch`; the six existing suites above under bash 5
  and under `/bin/bash` 3.2; `make check-hidden-text` (exit 0); `git diff --check`.
- Bash edits stay bash 3.2 compatible. LF line endings. No unsolicited refactors.

## Definition of Done

- [ ] All Rules gates pass; output pasted.
- [ ] Each must_not mutant applied by hand, its named test shown red, then restored and green (pasted).
- [ ] Last message lists every file changed. Leave changes uncommitted.

## What NOT to do

- Do not update `memory-bank/`, open a PR, run `git commit`/`git push`, or skip hooks (`--no-verify`).
- Do not modify files outside `## Files`.

- No bypass variable, flag or allowlist file for H1 or H2. A false positive is fixed by changing the rule in a reviewed
  commit.
- No network, no third-party package, no subprocess other than `git`.
- Do not print hidden text raw; do not echo more than 200 characters.
- Do not change the existing land guard list or scope check.
- Do not scan `scripts/lib/foundation/` differently (it is checked like any other path; a hit there is fixed upstream).

## Contract readers

- `.githooks/pre-commit` (writer): every commit in this repo by any agent or the operator; `scripts/check-bug-status.py`
  and the doc-links guard run in the same hook (order unchanged, new step last).
- `bin/k3dm-codex-dispatch land` (writer of the new `land_refused` reason `hidden_text`): readers of `land_refused`
  events (grep 2026-12-11): `bin/k3dm-codex-dispatch:575-578` (charges only `tests`/`fast-gate` reasons; `hidden_text`
  is not charged as a test failure — intended), `bin/k3dm-dispatch-logs:25,59` (reads only `tests`),
  `bin/k3dm-dispatch-metrics:847-865,1082,1100,1355` (lifecycle and latest-refusal read any reason; test-failure
  summaries read only `tests`). No reader needs a change; `hidden_text` shows as a generic refusal.
- `.github/workflows/ci.yml` `lint` job (`:43`): uses the existing `PR_BASE_SHA`/`PR_HEAD_SHA` env (`:64-65`).
- `Makefile` `.PHONY` (`:199`).

## Acceptance

```yaml
must:
  - id: M1
    text: A commit, a dispatched worker's land, or a CI push or PR that adds text containing an invisible or tag Unicode character (other than an emoji joiner) is refused, naming the file, line and code point.
  - id: M2
    text: Added Markdown that hides an AI-directed instruction in an HTML comment, a Markdown comment link or a CSS-hidden element is refused at the same three points; structural comments already in the repo still pass.
  - id: M3
    text: The finding shows the hidden content with invisible characters rendered as <U+XXXX>, at most 200 characters, and a full-tree sweep target reports the whole repo.
must_not:
  - id: N1
    text: Any bypass (environment variable, flag, allowlist or marker) lets hidden text through any of the three points.   # mutants: honour K3DM_SKIP_HIDDEN_TEXT=1 in the hook; land skips the check when --allow-instruction-files is passed
  - id: N2
    text: A hidden character or directive in added text passes because it is in an uncommitted worker file, spans lines, or uses a code point the rule table forgets.   # mutants: land scans committed range only; HTML comment regex not DOTALL; drop U+2066-2069 from the table
  - id: N3
    text: The check prints hidden text raw or unbounded, or fails on the repo's existing structural comments.   # mutants: print finding text without rendering; drop the 200-character cut; add "begin" to the directive verbs
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    intent: "On my Mac, Claude runs the new tests and shows each sabotaged copy of the check (a skip switch, a missed uncommitted file, a forgotten character) is caught, so hidden text can't slip into this repo through a commit, a worker's land or CI."
  - id: E2
    kind: live
    proves: [M1]
    intent: "On GitHub, a throwaway PR that adds one zero-width character to a Markdown file shows the CI lint job failing and naming that line; the PR is then closed without merging."
interface:
  - scripts/check-hidden-text.py --staged | --range A..B | --all (exit 0, 1, 2)
  - make check-hidden-text
  - bin/k3dm-codex-dispatch land refuses with reason hidden_text
```

Pre-fix note: new code, so tests 1-15 are red before the change. Mutant → catching test: N1 `K3DM_SKIP_HIDDEN_TEXT`
→ 14; N1 `--allow-instruction-files` skips → 13; N2 committed range only → 13; N2 non-DOTALL → 4 (multi-line case);
N2 drop U+2066-2069 → 1; N3 raw print → 11; N3 no 200 cut → 11; N3 "begin" as a verb → 15 and 4 (control).

