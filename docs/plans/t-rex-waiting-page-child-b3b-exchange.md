# t-rex waiting page, child B3b: what Claude and the agent said, in brief

**Status:** LANDED — 45e53cd4 (auto: land 2026-12-19; verify pending); , rev 2 — 2026-12-19 (Claude); Neon's blind review of rev 1 (READY WITH FIXES) folded in (`docs/reviews/2026-12-19-trex-page-child-b3b-neon.md`)
**Parent:** `docs/plans/t-rex-waiting-page.md` (agent rows; enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head **after child B3 has landed** (both change `bin/k3dm-trex-source`)
**Worker:** Luna via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Risk:** medium (text written by agents reaches a page; a secret in it must not)
**Proof of outside behaviour:** section "Measured"
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve this check, so Luna can build it: 'Claude shows with tests and with today's real tasks that each task on the page tells in a few lines what Claude asked and what the agent answered, that a missing answer says so, and that no password or foreign file can appear there'?"; B3b-E1)
**Intent approved:** operator, 2026-12-19

## Goal

Operator, 2026-12-18: "can we see agent commucation in brief?" Each open dispatch gets its last three rounds: one short text from Claude and one from the agent per round, cut from what was written, never rewritten by a model. This child gives the data; the page (child C) draws it.

## Measured (m4, 2026-12-19 about 16:30 PST, read only, 74 run folders of v1.51.0)

| Fact | Consequence |
|---|---|
| Codex: each `prompt.md` / `prompt-N.md` has its `last-message.md` / `last-message-N.md` (31 of 31 folders) | One round = one number |
| agy has no `last-message` file. `agy.log` (43 of 43) and `agy-N.log` are one JSON object with the answer as text in `response` | Read `response`, nothing else of it |
| While Codex works, `last-message-N.md` exists and is empty | Empty is "no answer yet" or "no answer", never an empty bubble |
| All 74 first prompts begin with the same standing sentence; `spec` holds the path of the spec | Round 1 shows the spec's title |
| 14 of 39 corrections begin with a heading ("Correction round 2: …"), 2 of 70 answers too, others with a bold line such as "**Defects**" | Skip headings when text follows |
| Answers are up to 12,304 characters and contain links with full paths of this Mac | Show the link's words, not its target; shorten the home folder |
| Reading all 74 folders took 0.07 s | No cache, no extra command: a function call in the source |

## Change

1. **New `scripts/lib/trex_exchange.py`:** `read_exchange(worktree_root, version, slug, agent, exited) -> list | None`. `exited` is `exited or last == "land_refused"` in the source. An agent name other than `codex` or `agy` gives `None`.
   - `version` and `slug` must each be one plain path part (as in `trex_error_lines.py`, `_plain_part`: reuse it, do not copy it). Folder `<worktree_root>/<version>/<slug>.run`. The version folder and the run folder are opened with `O_DIRECTORY | O_NOFOLLOW`, every file relative to the run folder with `O_NOFOLLOW | O_NONBLOCK`; a file must be a regular file of at most 1 MB, checked on the open file. It is decoded as UTF-8 with replacement.
   - Rounds: 1 (`prompt.md`) and every `prompt-N.md` with N from 2 to 999 without a leading zero. The newest three, oldest first. No `prompt.md` and no other prompt: `None`. A folder that cannot be opened: `None`.
   - Claude's text: round 1 = the title of the spec, the first line starting with `# `, through `opening`. Read `spec.md` in the run folder when it is there (dispatches into other repositories keep it there). Else the file named in `spec`, looked up in `<worktree_root>/<version>/<slug>/`: the path must be relative, without `..`, directly under `docs/plans/` or `docs/bugs/`; it is opened folder by folder (`slug`, `docs`, `plans` or `bugs`, file), each with `dir_fd` and the flags above, at most 1 MB. A path that breaks these rules, or a refused file: `unknown`, text and `ts` null, its name not shown. A file without a title: its name without `.md`, through `opening`. `ts` of round 1 is that of `prompt.md`. Later rounds = the opening of `prompt-N.md`.
   - The agent's text: Codex: the opening of `last-message.md` / `last-message-N.md`. agy: the opening of `response` in `agy.log` / `agy-N.log`. The file is parsed whole; when that fails, its last line that is not empty (agy can print warnings first). No JSON object with a text in `response`: not readable.
2. **The opening of a text**, `opening(text, cap=240)`. Order matters, because a secret must be whole when the filter sees it:
   a. `clean_log` of `trex_error_lines.py` on the whole text (escape sequences, private keys, `scrub_credentials`, home folder);
   b. go through the lines: leave out fenced code blocks (three or more backticks or tildes; a block that is never closed runs to the end), lines of only `-`, `=`, `*` or `_`, and headings: a line starting with `#`, or wholly bold (`**…**`, also with a `:` after it);
   c. take the first paragraph: the first run of lines that are left. An empty line, a fence, a line left out under b or the end closes it. When there is none, the first heading without its marks;
   d. `[words](target)` becomes `words`, also when the target has one level of parentheses in it; remove `**` and backticks, and a list mark at the start;
   e. `clean_log` again, because d can join the parts of a secret; then `clean(text, None)` on one line; then cut to at most 240 characters at a space, without the space, with `…` as the last character when something was left out; no space in it: cut hard;
   f. nothing left: the text counts as empty.
3. **Output.** A dispatch item gets `exchange`; every other item has no such field. `null` when there is nothing to read.

```json
"exchange": [
  {"round": 1, "who": "claude", "state": "ok", "text": "t-rex waiting page, child B3: tokens and limits", "ts": 1797725700},
  {"round": 1, "who": "agent", "state": "ok", "text": "Implemented the collector, CLI, …", "ts": 1797726720},
  {"round": 2, "who": "claude", "state": "ok", "text": "The numbers are right: …", "ts": 1797726780},
  {"round": 2, "who": "agent", "state": "working", "text": null, "ts": null}
]
```

   - `state`: `ok`; for the agent's text that is missing or empty (agy: also not readable) `working` when the round is the newest and the dispatch has not exited, else `none`; an empty prompt of Claude is `none`; `unknown` when a file is there but refused (link, too large, no regular file, no permission). Text only with `ok`.
   - `ts` is the modification time of the file as an integer, only with `ok`.
   - Always two objects per round, Claude first.
4. **`bin/k3dm-trex-source`** calls it for each dispatch item with the raw `version` and `slug` (before `cap_id`). Worktree root: `K3DM_WORKTREE_ROOT`, else `~/.local/share/k3d-manager/worktrees`, as `bin/k3dm-codex-dispatch:11` has it (the source has no such setting today). `trex_exchange` is imported inside try/except, because some tests copy only the script: without the module every dispatch has `exchange: null`. Any exception of one dispatch gives `exchange: null` for that one, and all others stay. `bounded` stays as it is for all other fields. Everything that exists today stays equal.
5. All reading together stops after 2 s: the dispatches that are left get `null`. A function `exchanges(rows, worktree_root, limit=2.0, now=time.monotonic)` in the new module does the loop, so that test 7 can pass its own limit and clock.

## Files

| File | Change |
|---|---|
| `scripts/lib/trex_exchange.py` | new |
| `bin/k3dm-trex-source` | change 4 |
| `scripts/tests/bin/test_trex_exchange.py` | new |
| `scripts/tests/bin/test_trex_source.py` | only the new field in the exact key comparisons of dispatch items |
| `scripts/tests/bin/test_trex_usage.py` | only if its test 9 compares the exact keys of a dispatch item |
| `docs/howto/operator-waiting-queue.md` | the new field |

## New tests (`test_trex_exchange.py`; every path under `tmp_path`, checked first; `K3DM_WORKTREE_ROOT` set to a folder there in every run of the source)

1. `test_rounds_of_a_codex_dispatch` — one, three and five rounds (the newest three, oldest first; round 10 after round 9); round 1 shows the spec's title; no title: the file name; a title of more than 200 letters is cut; `spec.md` in the run folder wins over the path in `spec`; `prompt-02.md`, `prompt-x.md` and `last-message-7.md` without a prompt are ignored.
2. `test_rounds_of_an_agy_dispatch` — `response` of `agy.log` and `agy-2.log`; a log with half a JSON object, with a list, with a number in `response`: `working` while it runs and is the newest round, else `none`; canaries in the other keys of the JSON never appear; a warning line before the JSON does not hide the answer; an unknown agent name gives `null`.
3. `test_working_none_and_unknown` — empty answer: newest round and running `working`; newest and exited `none`; an older round `none` also while running; a link, a folder, a named pipe (does not hang), a file over 1 MB, mode 0 (skipped as root): `unknown`; `text` and `ts` null in all of them.
4. `test_the_opening_is_the_first_real_paragraph` — heading then text; bold line then text; only a heading; a code block first; a list first; a paragraph over three lines; two paragraphs (only the first); a paragraph ended by a fence, a separator or a heading; a fence never closed; a fence of `~~~`; a link with a path; a link whose target has parentheses; 240 characters exactly (no `…`), 241 (cut at a space, at most 240 with the `…`), 300 letters without a space.
5. `test_no_secret_in_the_text` — a made-up token in the first paragraph; a made-up key of fixed length (`AKIA` and 16 letters) that starts at character 235, so that a cut before the filter leaves a part of it; a colour code inside a private key's first line, the key without its end; one split by `**` and one by a link; a right-to-left mark made with `chr()`; the home folder: nothing of them in the output. Control: the words around them are there.
6. `test_paths_stay_inside` — `..`, `/`, empty or `.` as version or slug; the run folder a link; the version folder a link; `docs` or `docs/plans` in the worktree a link; `spec` with `../x`, an absolute path, a path under `memory-bank/`, a link, a named pipe (does not hang), a file over 1 MB: `unknown`, no text from outside (canary) and not the file name.
7. `test_source_adds_the_exchange_to_dispatch_items_only` — the real `k3dm-trex-source` with stub commands: on two dispatches, each its own; a waiting item, a CI item and a `waiting/dispatch/…` item have no field; one dispatch that raises gets `null` and the other stays; the limit (through `exchanges` with its own clock) gives `null`, not a missing item; all other fields equal to a run without run folders.

Mutants for the verifier: B3b-a cut before the filter, red on 5; B3b-b colour codes left in for the first filter, red on 5 (private key without its end); B3b-n no second filter after d, red on 5; B3b-c link target shown, red on 4 or 5; B3b-d links followed in the run folder, red on 3 and 6; B3b-e `spec` path not checked, red on 6; B3b-f the empty answer as `ok`, red on 3; B3b-g `working` after the exit, red on 3; B3b-h whole `agy.log` shown, red on 2; B3b-i rounds sorted as text (10 before 9), red on 1; B3b-j oldest three, red on 1; B3b-k heading shown though text follows, red on 4; B3b-l one error empties all dispatches, red on 7; B3b-m first prompt's standing sentence shown, red on 1.

## Contract readers

- Run folder files `prompt*.md`, `last-message*.md`, `agy*.log`, `spec`: written by `bin/k3dm-codex-dispatch` (`:424-447` for the two agents); read only.
- Output of `bin/k3dm-trex-source`: t-rex v0.0.1 ignores unknown fields (t-rex `docs/source-protocol.md`, "Forward compatible"); child C will read the new one.
- `clean`, `scrub_credentials`, `clean_log`, `_plain_part`: used, not changed.

## Rules

Standard library only. `make lint-python` clean. All existing tests pass. LF endings. No change outside `## Files`. Tests never read the real worktree folder.

## What NOT to Do

- No model call, no network. Nothing is written anywhere.
- No line from `codex.log`, `supervisor.log` or `state/`: they quote whole files.
- Do not commit with `--no-verify`. Do not change `memory-bank/`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`. No PR.

## Definition of Done

- [ ] Changes 1-5, seven tests green, existing tests green, lint clean; report the files changed and what is not finished.

## Acceptance

```yaml
must:
  - id: M1
    text: Each open task shows in a few lines what Claude asked and what the agent answered, for the last three rounds.
must_not:
  - id: N1
    text: A secret, or text from a file outside the task's own folder, gets into the page's data.
    red_on_prefix: new behaviour; mutants B3b-a, B3b-b, B3b-d and B3b-e red on tests 3, 5 and 6
  - id: N2
    text: A missing answer looks like an answer, or a finished task looks as if it still works.
    red_on_prefix: new behaviour; mutants B3b-f and B3b-g red on test 3
evidence:
  - id: B3b-E1
    proves: [M1, N1, N2]
    kind: offline
    how: "the seven tests, the existing tests and mutants B3b-a..B3b-n, run by Claude; plus one run on m4's open dispatches, read by Claude"
    intent: "Claude shows with tests and with today's real tasks that each task on the page tells in a few lines what Claude asked and what the agent answered, that a missing answer says so, and that no password or foreign file can appear there."
interface:
  - "bin/k3dm-trex-source: field exchange on dispatch items"
```
