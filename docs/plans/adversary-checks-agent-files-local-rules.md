# adversary-checks: agent files on our own Macs, two rules

**Status:** LIVE-VERIFIED 2026-12-20 — adversary-checks@a9bc1a7 on `v0.1.0`, 2026-12-20 (Luna, 3 correction rounds; one test corrected by Claude; 168 tests, 72 deliberate breaks: 70 noticed, two that change nothing because another rule refuses the same); LR-E1 and LR-E2 done: on m4 `pass` at `07bf3f6`; one missing file entry and one missing link entry are each reported; a copy of the real settings passes with one more ordinary command and is reported with `Bash(*)`. Rev 2; Neon: `docs/reviews/2026-12-20-adc-local-rules-neon.md`.
**Priority:** security track (high)
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.1.0`
**Parent:** [`adversary-checks-agent-config-files.md`](adversary-checks-agent-config-files.md) (child: found by its first real run, AF-E2; v0.1.0 waits for it)
**Approval:** operator, 2026-12-20, two policy answers below
**Intent approval words:** "yes" (operator, 2026-12-20, to "Do you approve LR-E1 and LR-E2, so Luna can build the two rules for the agent config file check?", both intents shown in full before it)
**Intent approved:** operator, 2026-12-20
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks --branch v0.1.0`; **Verifier:** Claude
**Risk:** medium: it loosens a security check in two exact places

## Why

The first real run on m4 (2026-12-20) read every branch of 135 repositories and every checkout. The GitHub side was as expected. On the
Mac it reported 28 entries, all read by Claude, none harmful. Most can be approved by content. Two kinds cannot:

1. `.claude/settings.local.json` is written by Claude Code whenever a command is allowed. One file has more than 1,500 entries and
   changes almost daily, so an approval by content does not last.
2. `.envrc` in one checkout is a link to a file in the operator's own dotfiles repository. A link can never be approved.

It also showed a gap: `.envrc` files in folders above the checkouts are not looked at, although projects load them (`source_up`).

## Operator answers

- **LQ1: yes** (2026-12-20, "yes", to "Do you agree that on your own Macs, a `.claude/settings.local.json` containing only ordinary
  permissions and harmless choices is accepted, while anything that can run or connect is still reported?"). Shown with it: the file on
  GitHub is always reported unless approved; a permission that allows everything is reported; a single ordinary permission added by an attacker is not noticed.
- **LQ2: yes** (2026-12-20, "yes", to "Do you agree that on your own Macs a link to a file can be approved when its place, its target and the
  real file's content are all fixed, and that the two `.envrc` files above your repositories are checked as well?"). Shown with it:
  links on GitHub and links to whole folders can still never be approved.

## Facts (adversary-checks `4a96084`, `adversary_checks/checks/agent_files.py`, read 2026-12-20)

- `_scan_checkout` handles the Mac: a link at `is_link_path` is always a finding `link`; a file at `is_agent_path` is a finding unless `_known`.
- `_read_local_file(.., keep_content)` returns the content of files up to 1 MiB.
- `_discover_checkouts` visits every folder above the checkouts, up to five levels below `~/src/gitrepo`, and reads no file there.
- `KnownFiles(repositories, files)` is built directly by tests; `load_known` accepts the tables `repository` and `file` only.
- `~/.zsh` is itself a link to the dotfiles checkout, so a link's target may pass through other links.

## Change

All in `adversary_checks/checks/agent_files.py`, except 4.

1. **Ordinary local settings.** In `_scan_checkout` only: a regular file whose classification path, normalized, is `.claude/settings.local.json` or ends in `/.claude/settings.local.json`, in a checkout whose
   name is in `known.repositories` (so never a `local:` one or a repository we do not know), and that is not `_known`, is accepted when
   `_is_ordinary_settings(content)` is true. Otherwise it is the finding `agent-file`, as today. True only if all of this holds:
   - at most 1 MiB, strict UTF-8, a JSON object, no repeated key at any level, no `NaN` or `Infinity`; every parser error, `RecursionError`
     too, is false and never an exception;
   - its keys are among `permissions`, `outputStyle` (text), `disabledMcpjsonServers` (list of texts). Any other key is false: `hooks`,
     `env`, `apiKeyHelper`, `statusLine`, `enabledMcpjsonServers`, `enableAllProjectMcpServers`, `sandbox` and every key we do not know;
   - `permissions` is an object with keys among `allow`, `deny`, `ask`, each a list of texts. `defaultMode`, `additionalDirectories` and
     every other key are false;
   - every entry of `allow` is ordinary: it has the form `<tool>` or `<tool>(<argument>)`, the tool is `[A-Za-z0-9_-]+`. Without an argument
     the tool must be `Read`, `Glob`, `Grep`, `WebSearch`, `Artifact`, or one named tool of one server: `mcp__<server>__<tool>`, both not empty.
     An argument must not be empty or only white space, and holds no control character except tab and line end. Then one leading `domain:`, `url:`, `http:` or
     `https:` is taken off; the rest must not consist only of `*`, `?`, `:`, `/`, `.`, `~` and white space while holding a `*` or `?`. So `Bash`, `Bash()`, `Bash(*)`,
     `Bash(:*)`, `Bash(?*)`, `Write(/**)`, `WebFetch(domain:*)`, `*`, `mcp__*`, `mcp__` and `mcp__srv` are false; `Bash(:)`, the shell's command that does nothing, is true.
     (Checked 2026-12-20 on the five files of m4: all 1,789 entries are ordinary.)
     `deny` and `ask` entries are not judged.
   The worm rules and the link rule come first and are unchanged.
2. **Approved links.** `KnownFiles` gets a third field `links: frozenset[tuple[str, str, str, str]] = frozenset()` (repository, normalized
   path, target, id). `load_known` accepts a table `[[link]]` with exactly `path`, `target`, `id`, `repositories`, `note`, with the rules of
   `[[file]]`, and: `path` must be one for which `is_agent_path` is true and `_is_setup` and `_is_workflow` are false; `target` is a text that is not
   empty and holds no zero byte; a repeated (repository, path, target) is an error, so one link has one approved content.
   - In `_scan_checkout`, a link at `is_link_path`: a row counts only if the classification path passes the same three tests as in `load_known`, and the repository is in
     `known.repositories` or begins with `local:`; this also holds for a `KnownFiles` that a test builds directly. Without such a row for (repository, path, target) it
     is the finding `link`, and **the target is not opened**. With a row: open the target (relative targets from the link's folder), following links, `O_RDONLY | O_NONBLOCK`; it must be a regular file; hash
     it as git does in pieces; read the link again, the target must be the same text. Equal id: accepted. Other content: the finding
     `link-content` with the id of the content found. Missing, not a regular file, unreadable, a size that changed while reading, or a second look at the link that
     fails or differs: the finding `link`, never a pass.
   - A link to a folder stays a finding, also with a row. GitHub's mode `120000` stays a finding always.
3. **`.envrc` above the checkouts.** `.envrc` in the home folder, in `~/src`, in `~/src/gitrepo` and in every folder that `_discover_checkouts` visits
   and that is not a checkout. Names: `local:~`, `local:~/src`, `local:~/src/gitrepo`, and `local:<path below ~/src/gitrepo>`; path `.envrc`. The rules are those of
   a checkout: regular file by `[[file]]`, link by `[[link]]`, anything else there is unreadable. No other file name is looked at in these folders, and links to folders
   are not entered, as today. Each folder is looked at once: `~/src/gitrepo` is never `local:.`. In a folder of `_discover_checkouts` the file is looked at only after the
   folder could be listed, so an unreadable folder stays one entry (`test_13`, `test_26`). `~` and `~/src` are looked at also when `~/src/gitrepo` is missing or empty. Share one function with `_scan_checkout`; do not write the link rule twice.
4. **`README.md`:** the two rules, how to write a `[[link]]` row (`readlink <path>`, `git hash-object <target>`), and the limits below.

`known-agent-files.toml` is not changed by the worker. Claude adds the rows for the files read on 2026-12-20 after landing; the operator approves them.

## Limits

- An ordinary permission may still be broad: `Bash(bash *)`, `Bash(python3:*)` or `Bash(curl:*)` let an agent run almost anything without asking. The check accepts
  them, because they are in use. An attacker who can write on the Mac can add one without being reported. It runs nothing by itself.
- What an approved `.envrc` loads (`source_up`, `source_env`, a script) is not followed. Files above are covered by 3, others are not.

## Tests (new, in `tests/test_agent_files.py`, real `run` on a scratch home, `local_only=True` unless said)

| # | Name | Asserts |
|---|---|---|
| 1 | `test_29_ordinary_local_settings` | pass: only `allow` with `Bash(git add:*)`, `Bash(:)`, `Read`, `mcp__x__y`; all three permission lists; `outputStyle` and `disabledMcpjsonServers`; `{}`; the same file below `node_modules/x/` |
| 2 | `test_30_settings_that_can_do_more` | finding `agent-file`, one case each: every key named in change 1 as not allowed, an unknown key, `defaultMode`, `additionalDirectories`, `Bash`, `Bash(*)`, `Bash(:*)`, `Bash( * )`, `Bash()`, `Bash( )`, `Bash(?*)`, `Write(/**)`, `Write(/?*)`, `Edit(~/**)`, `WebFetch(domain:*)`, `*`, `mcp__*`, `mcp__`, `mcp__srv`, an argument with `\u001b`, an entry that is no text, `outputStyle` that is no text, `disabledMcpjsonServers` that is no list or holds a number, `permissions` that is no object, `deny` and `ask` that are no list or hold a number, a list in place of the object, repeated `permissions` (harmless last), repeated key inside, not UTF-8, broken JSON, `NaN`, `Infinity`, `-Infinity`, 100,000 nested lists, over 1 MiB |
| 3 | `test_31_where_ordinary_settings_count` | still a finding: the same content as `.claude/settings.json`; in a `local:` checkout; in a checkout of ours without a `[[repository]]` row; as a link; on GitHub. Positive control: approved by id in the `local:` checkout passes |
| 4 | `test_32_approved_link` | pass: absolute target outside the checkout; relative target; a target reached through a linked folder |
| 5 | `test_33_changed_link` | other target with the same content: `link`; same target with one letter changed: `link-content` with the new id; other repository: `link`; other path: `link`; target missing, a folder, a pipe, unreadable: `link`, under 5 s |
| 6 | `test_34_unapproved_target_is_not_opened` | `patch("os.open", wraps=os.open)` (no audit hook: it cannot be removed): the target path is never opened without a row; positive control: with a row it is |
| 7 | `test_35_links_that_stay_forbidden` | with a row that fits, `KnownFiles` built directly: `.claude` as a link to a folder, and as a link to a regular file: `link`, target not opened; `.github/setup.js`: still reported; a repository without a `[[repository]]` row: `link`; on GitHub mode `120000`: `link` |
| 8 | `test_36_link_rows` | refused: `.github/setup.js`, a workflow, `README.md`, empty target, zero byte, unknown field, missing field, short id, unknown repository, repeated (repository, path, target) with another id; valid: one path with two targets |
| 9 | `test_37_envrc_above_the_checkouts` | unknown `.envrc` in each of the four places: four findings with the right names; each reported once; approved by file row, and one by link row: pass; `~/.envrc` also when `~/src/gitrepo` is missing; a `.envrc` folder: error; `.mcp.json` beside it: not reported; a link to a folder that holds a `.envrc`: not entered |

Landed tests stay green unmodified.

## Mutants (Claude)

Each forbidden key accepted; unknown keys accepted; each bare tool rule off; a bare server accepted; the empty argument accepted; the star rule off; `?` left out of it; the `domain:` prefix kept; each type check off; duplicate keys accepted; size limit off; the rule on GitHub; the rule in `local:` checkouts and in unknown repositories; the rule for `settings.json`; link row without target; without repository; without content; target opened without a row; a folder target accepted; `link-content` treated as pass; each
of the four places above left out.

## Files

| File | Change |
|---|---|
| `adversary_checks/checks/agent_files.py` | 1, 2, 3 |
| `tests/test_agent_files.py` | tests 29 to 37 |
| `README.md` | 4 |

## Contract readers

- `KnownFiles`: built by `load_known` and by the helper `known` in `tests/test_agent_files.py`; the new field has a default, so the helper stays as it is.
- `load_known`: called by `cli.py` only. A list without `[[link]]` stays valid.
- Finding codes: printed and stored by `cli.py`, which does not compare them. New code: `link-content`.

## Rules

1. Standard library only. No process is started. No file content, entry of a settings file or link target appears in a result, the output or an error.
2. Run `python3 -I -m unittest discover -s tests -t .`, paste the last lines, name tests 29 to 37 one by one: done or not done. Leave the changes uncommitted.

## What NOT to do

- Do not change the GitHub side, the worm rules, `known-agent-files.toml` or a landed test. Do not read the real home folder in a test.
- No pull request, no `--no-verify`, nothing in k3d-manager.

## Acceptance

```yaml
must:
  - id: M1
    text: On an own Mac, local Claude settings with only ordinary permissions pass without an approval, and an approved link passes as long as place, target and content are unchanged.
  - id: M2
    text: An .envrc above the checkouts is checked like one inside.
must_not:
  - id: N1
    text: Local settings that can run, connect, set variables, change the mode or allow everything pass without an approval.
    red_on_prefix: test 30 needs the new rule to exist; mutants for each key and entry form
  - id: N2
    text: A link with another target, other content, or in another place passes, or an unapproved target is opened.
    red_on_prefix: tests 33 to 35; mutants for each part of the row
  - id: N3
    text: The loosened rules reach GitHub, other people's checkouts or .claude/settings.json.
    red_on_prefix: test 31 and 35; mutants
evidence:
  - id: LR-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "Claude on m4: all tests, every mutant alone"
    intent: "On made-up folders, Claude's local settings pass only while they hold ordinary permissions, an approved link passes only while its place, its target and the real file stay the same, and anything else is still reported."
  - id: LR-E2
    proves: [M1, M2]
    kind: live
    how: "the run of AF-E2 on m4 again, with the rows the operator approved; then once with one row missing"
    intent: "On your m4 the check passes with your approved list, also after you allow a new command in Claude, and it reports the file as soon as one entry is missing from the list."
interface:
  - "known-agent-files.toml: new table [[link]] path, target, id, repositories, note"
```
