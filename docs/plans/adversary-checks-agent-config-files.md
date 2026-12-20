# adversary-checks: files that run when an agent opens a repository (rev 1)

**Status:** SPEC rev 1 — 2026-12-20 (Claude); blind review next, then the operator's answer to AQ2 and the intents; AQ1 answered 2026-12-20; the stub of 2026-12-13 is in git at `33aceae0`
**Priority:** security track (high)
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.1.0`
**Approval:** operator, 2026-12-13: "our avisory-check should cover this too"; 2026-12-20: "can we get this going  Agent config files and AI model files. after complete it then release it?"
**Intent approved:** pending
**Intent approval words:** pending
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks --branch v0.1.0`; **Verifier:** Claude
**Risk:** medium: it uses a GitHub login that could also write, so only fixed reading calls are allowed
**Order:** second of the two children of v0.1.0, after `adversary-checks-model-files.md` (both change `cli.py`)

## Why

The "AI Hulud" worm (AIR research, 2026-12-10, https://www.air.security/blog-posts/ai-hulud) uses stolen GitHub tokens to
commit small files that Claude Code, Gemini CLI, Cursor and VS Code load when a folder is opened. They take tokens, cloud
and Vault credentials, SSH keys and agent files. It copies the previous commit's message and date, so the log looks normal.
It reportedly wipes the home folder when the stolen token is revoked. A check by hand on 2026-12-13 found no trace on
m4, m2, m5 or in 484 branches of 27 repositories.

## Facts (m4, 2026-12-20, read-only)

- GitHub: 135 own repositories (1 archived), 713 branches, 709 different newest commits; 844 reading calls in 336 s, no
  error, no truncated tree. GitHub allows 5,000 calls an hour.
- They hold 32 different agent files (path and content) at 13 paths: 13 versions of `.envrc`, 10 of `.claude/` settings and
  hooks, 7 of `.vscode/` files and 2 of `.devcontainer/` files. No `.github/setup.js`, no `Abra Teams` description.
  Commit messages and workflow contents were not read in this count.
- A git tree answer already holds each file's content hash (the blob id), so comparing needs no file content.
- The list of paths is wide on purpose. Whether one program really starts one of these files is not asked; an unknown file
  in one of these places is reported either way.

## Operator answer

**AQ1: yes** (2026-12-20: "yes", to "Is it OK for the agent file check to use the GitHub login that's already on m4, for
reading only?"). The check reads all your repositories, private ones too, with the GitHub login that is already on m4
(`gh`). Nothing new is stored and the check never sees the token. The login could also write, so the code
allows five fixed reading calls and nothing else.

## Open question

**AQ2 (operator).** The first version is started by hand. Recommended: yes; a daily run with a Slack alert follows as its
own step, after some runs have shown how often it reports a harmless change.

## Change

1. **`adversary_checks/github_read.py`** (new): runs `/opt/homebrew/bin/gh api -X GET <path>` with a fixed argument list.
   Allowed paths, matched as a whole: `user/repos?affiliation=owner&per_page=100`, `repos/<o>/<r>/branches?per_page=100`,
   `repos/<o>/<r>/git/trees/<40 hex>?recursive=1`, `repos/<o>/<r>/git/blobs/<40 hex>`, plus `repos/<o>/<r>/commits/<40 hex>`.
   `<o>` is only `wilddog64`. Anything else is refused before a process starts. The environment holds `PATH`, `HOME`,
   `LC_ALL`, `GH_PROMPT_DISABLED`, `NO_COLOR` and nothing else. 60 s per call. stderr is never shown or stored.
2. **`adversary_checks/checks/agent_files.py`** (new), three parts:
   - **GitHub:** every repository that is not archived, every branch; a tree is read once per commit. An entry whose path
     matches the list below is compared with the known list by path and blob id. A link at such a path is always a finding.
   - **This Mac:** every git checkout and linked worktree under `~/src/gitrepo`, at most five levels deep, links not
     followed: the same paths in the working folder, also files git ignores, hashed as git does (`blob <size>\0` and sha1).
   - **Traces of this worm:** `.github/setup.js`; a workflow file containing `deploy-pipeline-action`; the folder
     `~/.cheopis`; a repository described `Abra Teams Live`; a newest commit message containing `DontRevokeOrItGoesBoom`.
     Each is a finding named `worm-trace`, whatever the known list says.
   - **Repositories:** one that is not in the known list is a finding `unknown-repository`.
3. **Paths** (any folder depth): `.claude/settings*.json`, everything in `.claude/hooks/`, `.claude/commands/`,
   `.claude/agents/`, `.claude/skills/`; `.mcp.json`; everything in `.gemini/`, `.codex/`, `.cursor/`, `.devcontainer/`;
   `.devcontainer.json`; `.cursorrules`; `.windsurfrules`; `.vscode/tasks.json`, `.vscode/settings.json`,
   `.vscode/launch.json`; `.envrc`. Compared without regard to upper and lower case, because the Mac's disk is.
4. **`known-agent-files.toml`** (new): `[[file]]` with `path`, `blobs` (list of 40 hex) and `note`; `[[repository]]` with
   `name`. Parsed strictly; an error stops the run with exit 2. A known file is known in every repository. Claude fills the
   first version from the count above after reading each file, and the operator approves it in the pull request.
5. **Result:** repository, branch (at most three names and a count), path, blob id, rule. File content, commit messages and
   descriptions are never shown or stored. Findings with the same path and blob are one line.
6. **Outcome:** any finding: `findings`, exit 1. Any repository, branch list, tree or folder that could not be read, or a
   tree GitHub marks `truncated`: `error`, exit 2, and the findings are still listed. A run that saw no repository is an error.
7. **On a finding** the output ends with one fixed text: look at the machine first; do not revoke the token yet, because
   the worm may erase the home folder when it is revoked; rotate from a clean machine. The check changes nothing.
8. **Command line:** `run agent-files`, or `run agent-files --local-only` without GitHub. Only on an allowlisted Mac.
9. **`README.md`, `DEFENSES.md`:** how to run it, how to accept a new file, limits, the support table.

## Limits

- `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` are text that agents follow; they change daily and are not in the list.
- Settings in the home folder (`~/.claude`, `~/.codex`, `~/.gemini`) change daily and are not checked yet.
- Push time against commit time, from the stub, is not in this version: the newest commit's message and every file are
  read, and an unknown file is found whatever its date says.
- It sees what GitHub and the Mac show now, not what was there between two runs.

## Tests (new files `tests/test_github_read.py`, `tests/test_agent_files.py`, a fake `gh` in `tests/fakes/`)

| # | Test | Asserts |
|---|---|---|
| 1 | known file in two repositories | pass, exit 0 |
| 2 | one letter changed in a known file; a new file at a listed path | finding with path and blob id, exit 1 |
| 3 | the unknown file only on a side branch | finding, branch named |
| 4 | each path pattern once, one also in upper case and one four folders deep | every one found |
| 5 | a link at a listed path, on GitHub and on the Mac | finding |
| 6 | each of the five worm traces alone, also when its blob is in the known list | `worm-trace` |
| 7 | an unknown repository; an archived one | finding; skipped |
| 8 | second page of repositories and of branches | read |
| 9 | `gh` fails for one repository; truncated tree; broken JSON; timeout | exit 2, other findings still listed; never pass |
| 10 | empty repository list; `gh` missing | exit 2 |
| 11 | a path outside the five allowed forms, another owner, `..`, a method other than GET | refused, no process started |
| 12 | environment of the child | exactly the named variables; a planted `GH_TOKEN` is not passed and appears nowhere |
| 13 | checkout: ignored and untracked file; linked worktree; link to a folder outside; sixth level | found; found; not followed; not read |
| 14 | blob hash of an empty file and of a 1 MB file | equal to `git hash-object` |
| 15 | hostile branch name, description and message with escape sequences and a token shape | not in output or result file |
| 16 | the same head commit on 50 branches | one tree call |
| 17 | known list: unknown field, short hash, duplicate, link, missing | exit 2, no call |
| 18 | Mac not on the allowlist | exit 3, no call, no folder opened |
| 19 | `--local-only` | no process for GitHub; the result says GitHub was not checked |
| 20 | the advice text | printed on any finding, never on a pass |

## Files

| File | Change |
|---|---|
| `adversary_checks/github_read.py` | 1, new |
| `adversary_checks/checks/agent_files.py` | 2, 3, 5, 6, 7, new |
| `adversary_checks/cli.py` | 8 |
| `known-agent-files.toml` | 4, new |
| `tests/test_github_read.py` | new |
| `tests/test_agent_files.py` | new |
| `tests/fakes/gh` | new |
| `README.md` | 9 |
| `DEFENSES.md` | 9 |

## Contract readers

- `cli.py` `main`: the identity helper from the first child is used again. No other program reads the results folder.
- `gh`'s login is read only by `gh`. `targets.toml` is not used for repositories here: the point is to see all of them.

## Rules

1. Standard library only. Tests never call the real `gh`, the network or the real home folder.
2. Run `python3 -I -m unittest discover -s tests` and report the numbers. Leave the changes uncommitted.

## What NOT to do

- No call that writes, no token value read, printed or stored, no deleting or changing of a found file.
- Do not fill `known-agent-files.toml` with real entries: Claude does that. Do not weaken an existing test.
- No pull request, no `--no-verify`, no change outside the files above.

## Acceptance

```yaml
must:
  - id: M1
    text: Every branch of every own repository and every checkout on the Mac is compared with the list of known agent files.
  - id: M2
    text: The five traces of the worm are reported wherever they are.
must_not:
  - id: N1
    text: A new or changed agent file, or an unknown repository, passes.
    red_on_prefix: tests 2 to 8 and 13; the check does not exist before; mutants for each path pattern and each trace
  - id: N2
    text: Something that could not be read counts as pass.
    red_on_prefix: tests 9, 10, 17 and 19; mutants for truncated, error and empty list
  - id: N3
    text: The check writes to GitHub or the Mac's repositories, shows a token, or repeats text from a repository.
    red_on_prefix: tests 11, 12 and 15; mutants for the path match, the method and the environment
evidence:
  - id: AF-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "20 tests with a fake GitHub, every rule broken on purpose in a copy, by Claude"
    intent: "With a made-up GitHub, a new or changed agent file, an unknown repository and each trace of the worm are reported, reading problems never count as fine, and the check can only read."
  - id: AF-E2
    proves: [M1, N1]
    kind: live
    how: "Claude runs it on m4 with the approved known list, then once with one entry taken out of a copy of the list"
    intent: "On your real repositories the check passes with the list you approved, and reports the file as soon as one entry is missing from the list."
interface:
  - "python3 -I bin/adversary-checks run agent-files [--local-only] -> exit 0 pass, 1 finding, 2 unreadable, 3 refused"
```
