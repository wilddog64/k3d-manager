# adversary-checks: files that run when an agent opens a repository (rev 3)

**Status:** LIVE-VERIFIED 2026-12-20 — adversary-checks@d179f6c on `v0.1.0`, 2026-12-20 (Luna, 4 correction rounds; Claude: 159 tests, 85 deliberate breaks, each rule's break red); AF-E1 and AF-E2 done: on m4 `pass` over 135 repositories and all local checkouts at `07bf3f6`, and a finding as soon as one entry is missing. Neon's reviews: `docs/reviews/2026-12-20-adc-agent-files-neon.md`, `docs/reviews/2026-12-20-adc-agent-files-r2-neon.md`; the stub of 2026-12-13 is in git at `33aceae0`
**Priority:** security track (high)
**Project:** OOB, private repository `wilddog64/adversary-checks`, branch `v0.1.0`
**Approval:** operator, 2026-12-13: "our avisory-check should cover this too"; 2026-12-20: "can we get this going  Agent config files and AI model files. after complete it then release it?"
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "approved" (2026-12-20, to "Do you approve this check, so Luna can build it after the model file check: 'With a made-up GitHub, a new or changed agent file, an unknown repository and each trace of the worm are reported, reading problems never count as fine, and the check can only read'?"; AF-E1). AF-E2: "approved" (2026-12-20, to "Do you approve AF-E2 with that list, so I can run the agent config file check on m4 against your real repositories?", the intent and the list shown before it; the file in `jiraconfig` stays off the list).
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
- m4 has 64 checkouts within five levels below `~/src/gitrepo`, none deeper.
- The exact command of change 1 works with only those five variables and from `/`: page 2 gave the other 35 repositories.
- Second count with the paths of this revision: still 32 different files, 45 combinations of repository and file, 3 submodules,
  no link at such a path, 167 different workflow files of at most 17 KB.
- A git tree answer already holds each file's content hash (the blob id), so comparing needs no file content.
- The list of paths is wide on purpose. Whether one program really starts one of these files is not asked; an unknown file
  in one of these places is reported either way.

## Operator answer

**AQ1: yes** (2026-12-20: "yes", to "Is it OK for the agent file check to use the GitHub login that's already on m4, for
reading only?"). The check reads all your repositories, private ones too, with the GitHub login that is already on m4
(`gh`). Nothing new is stored and the check never sees the token. The login could also write, so the code
allows five fixed reading calls and nothing else.

## Open question

**AQ2: yes** (2026-12-20: "yes", to "Is it OK to run the agent config file check by hand at first, and add the daily Slack alert later?"). The first version is started by hand; a daily run with a Slack alert follows as its
own step, after some runs have shown how often it reports a harmless change.

## Change

1. **`adversary_checks/github_read.py`** (new), `get(path, *, gh_bin, timeout)`: runs exactly
   `[gh_bin, "api", "-X", "GET", "--", path]`, default `/opt/homebrew/bin/gh` and 60 s, in the folder `/`. The path must match
   one of these as a whole (`re.fullmatch`, `re.ASCII`), else it is refused before a process starts:
   - `user/repos?affiliation=owner&per_page=100&page=<n>`
   - `repos/wilddog64/<r>/branches?per_page=100&page=<n>`
   - `repos/wilddog64/<r>/git/trees/<sha>?recursive=1`, `repos/wilddog64/<r>/git/blobs/<sha>`, `repos/wilddog64/<r>/commits/<sha>`

   `<n>` is `[1-9][0-9]{0,2}`, `<sha>` is `[0-9a-f]{40}`, `<r>` is `[A-Za-z0-9._-]{1,100}` but not `.` or `..`. The next page is
   read until one has fewer than 100 entries; `--paginate` is not used. The environment holds only `PATH` (`/usr/bin:/bin`),
   `HOME` (from `pwd.getpwuid`, never from the caller's environment), `LC_ALL`, `GH_PROMPT_DISABLED` and `NO_COLOR`. stderr goes
   to `/dev/null`.
2. **`adversary_checks/checks/agent_files.py`** (new). One entry is (repository, path, mode, id). Paths are compared after
   Unicode form NFC and `casefold`.
   - **GitHub:** every own repository, archived ones too, every branch; each tree, commit and workflow blob is read once. A
     repository with another owner in the answer is an error. A repository without branches is fine.
   - **This Mac:** every checkout and linked worktree (a `.git` folder or file) found up to five levels below `~/src/gitrepo`.
     Inside a checkout every depth is read, except in `.git`; a checkout inside a
     checkout is its own entry, at any depth. Which paths count is decided with the path from the outermost checkout, so a
     `.git` put into `.claude/` hides nothing (added 2026-12-20 after Claude's probe). Also files git ignores. A file is hashed as git does (`blob <size>`, a zero byte, content,
     sha1), read in pieces, opened with `O_NOFOLLOW | O_NONBLOCK` and only when it is a regular file. The number of bytes read
     must equal the size, else it is unreadable.
   - **Name of a checkout:** the address of `remote "origin"`, read as text; git is not started. `.git` may be a folder, or a small
     regular file with `gitdir:`; then the config is in the folder named by `commondir` there. Both must lie inside
     `~/src/gitrepo`. Only an address on `github.com`, or on an ssh alias `github-<word>`, with the owner `wilddog64` gives the
     name `<r>`; a login part in the address is dropped before anything else. Every other case is `local:<path below
     ~/src/gitrepo>`, so a copy of somebody else's repository with the same name never gets our approvals.
   - **Links** (GitHub mode `120000`) at a listed path or at any folder that leads to one (`.claude`, `.claude/hooks`, `.vscode`,
     `.github`, `.github/workflows` and so on) are a finding `link`, on both sides; `.github/setup.js` and files in `.github/workflows/` count as listed here. They can never be approved.
   - **Submodules** (mode `160000`) are a finding `submodule` unless the known list names repository, path and commit id,
     because GitHub's answer does not look inside them.
   - **Traces of this worm**, finding `worm-trace` whatever the known list says: `.github/setup.js` and a file in
     `.github/workflows/` containing `deploy-pipeline-action` (both on GitHub and on the Mac); `~/.cheopis` in any form
     (`lexists`); on GitHub a description equal to `Abra Teams Live` and a newest commit message containing
     `DontRevokeOrItGoesBoom`. A workflow file over 1 MiB on either side, or not in
     strict base64 (after removing line ends), is an error. It is searched as bytes.
   - **Repositories:** one that is not in the known list is a finding `unknown-repository`, archived or not.
3. **Paths** (at any folder depth): `.claude/settings*.json`; everything in `.claude/hooks/`, `.claude/commands/`,
   `.claude/agents/`, `.claude/skills/`, `.claude/plugins/`, `.claude-plugin/`; `.mcp.json`; everything in `.gemini/`, `.codex/`,
   `.cursor/`, `.windsurf/`, `.devcontainer/`; `.devcontainer.json`; `.cursorrules`; `.windsurfrules`; `.vscode/tasks.json`,
   `.vscode/settings.json`, `.vscode/launch.json`, `.vscode/mcp.json`; `*.code-workspace`; `.envrc`.
4. **`known-agent-files.toml`** (new): read only for `agent-files`, after the Mac was accepted, and opened like
   `approved-models.toml`. `[[repository]]` with exactly `name` (`<r>`, without the owner); `[[file]]` with exactly `path`, `id` (40 lower-case hex; for a
   submodule its commit),
   `repositories` (list of names that have a `[[repository]]` row, or `local:` names) and `note`. An entry is known only when
   repository, path and id all match: a file approved in one repository may start another, planted file when it is copied
   elsewhere. One path may have several ids. A repeated repository name or a repeated (repository, path, id) is an error, as is
   an empty list or a path that starts with `/` or holds `..`. An empty file is valid; anything else unexpected stops the run with exit 2 before any call. Claude fills the
   first version after reading each file, and the operator approves it in the pull request.
5. **Result:** repository, branch (at most three names and a count), path, id and code; the same entry is one line. For names and paths, in this
   order: characters below 0x20 and from 0x7f to 0x9f become `?`, and a part that looks like a token
   (the patterns of `host_posture.py`) becomes `<token>`; then cut to 300 characters. File content, messages and descriptions are never shown or stored.
6. **Outcome:** `findings`, exit 1, if there is any finding; else `error`, exit 2, if anything could not be read; else `pass`.
   Everything unreadable is always listed, also next to findings, with the line `incomplete: <n>`, each as a fixed code and a cleaned name. Unreadable is: a failed or
   late call, an answer of another shape, a tree where `truncated` is not `false`, no repository at all, a folder or file that cannot be
   listed or opened, a missing `~/src/gitrepo`, no checkout at all.
7. **On a finding** the output ends with one fixed text: look at the machine first; do not revoke the token yet, because
   the worm may erase the home folder when it is revoked; rotate from a clean machine. The check changes nothing.
8. **Command line:** `run agent-files`, or `run agent-files --local-only` without GitHub; then the result says
   `github: not checked`, also on a pass. Only on an allowlisted Mac. `model.py` stays as it is: items as in the first
   child, with `id` `agent-file`, `repository` or `incomplete`, `severity` `high`, and `check` `agent-files`.
9. **`README.md`:** how to run it, how to accept a new file, limits.

## Limits

- `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` are text that agents follow; they change daily and are not in the list.
- Settings in the home folder (`~/.claude`, `~/.codex`, `~/.gemini`) change daily and are not checked yet.
- Push time against commit time, from the stub, is not in this version: the newest commit's message and every file are
  read, and an unknown file is found whatever its date says.
- Only the newest commit of each branch is read: no tags, no older commits, no pull requests from others.
- A checkout outside `~/src/gitrepo` is not seen. That includes about 1,260 build worktrees of k3d-manager: too many to read
  each time, and made from branches that the GitHub part reads. `known` means a person read the file, not that the file is safe.
- It sees what GitHub and the Mac show now, not what was there between two runs.

## Tests (new files `tests/test_github_read.py`, `tests/test_agent_files.py`, a fake `gh` in `tests/fakes/`)

| # | Test | Asserts |
|---|---|---|
| 1 | known file in the two repositories it is approved for | pass, exit 0 |
| 2 | one letter changed in a known file; a new file at a listed path | finding with path and id, exit 1 |
| 3 | the unknown file only on a side branch | finding, branch named |
| 4 | a known file planted in a third repository | finding |
| 5 | each path pattern once; one in upper case, one four folders deep, one under a folder name in the other Unicode form | every one found |
| 6 | a link at a listed path, at `.claude`, at `.github/workflows`, at a workflow file and at `.github/setup.js`, on GitHub and on the Mac, also when listed as known | `link` |
| 7 | a submodule; the same one known; known with another commit id | finding; pass; finding |
| 8 | each worm trace alone, on each side where it applies, also with its id in the known list; `~/.cheopis` as file and as broken link | `worm-trace` |
| 9 | an unknown repository; an unknown archived one; a planted file in a known archived one; one without branches; description `null` | finding three times; fine; fine |
| 10 | 101 repositories and 101 branches, the bad one last | found |
| 11 | a failing call, a late call (short limit in the test), broken JSON, a wrong shape, a truncated tree, another owner, a workflow file over 1 MiB, one not in base64 | exit 2; with a finding elsewhere exit 1, `incomplete` and the finding shown; never pass |
| 12 | empty repository list; `gh` missing; `~/src/gitrepo` missing; no checkout | exit 2 |
| 13 | folder, checkout and listed file without read permission; a pipe at a listed path | exit 2, no hang |
| 14 | forbidden paths: other owner, `..`, `?` or a line end in the name, upper-case id, page 0, an unlisted form | refused, no process |
| 15 | what the fake `gh` received | exactly the argument list, the folder `/` and the named variables; a planted `GH_TOKEN` is not passed and appears nowhere |
| 16 | checkout: ignored file, untracked file, linked worktree, checkout in a checkout, link to a folder outside, sixth level | found four times; not followed; not read |
| 16b | address forms: https, https with a login part, ssh, ssh alias, another owner with our repository name, none; linked worktree; `gitdir` outside | the right name four times; `local:` twice; the main checkout's name; `local:`; the login part appears nowhere |
| 17 | a checkout with a config that sets `core.fsmonitor` and hooks | no process is started |
| 18 | hash of an empty file and of a 1 MiB file | the fixed values from `git hash-object` |
| 19 | branch, path (also an unreadable one), description and message with escape sequences and a token shape, also across character 300 | none of it in output or result, except the cleaned path and branch |
| 20 | one head commit on 50 branches, one workflow file in all | one call each for tree, commit and blob |
| 21 | known list: empty; unknown field or table, short id, duplicate, unknown repository name, path with `..`, link, missing; two ids for one path | valid; exit 2, no call; valid |
| 22 | Mac not on the allowlist | exit 3, no call, no folder opened |
| 23 | `--local-only`, clean and with a finding; with any other check; `--target`, `--all`, `--file`, `--show-template` with this one | exit 0 and 1, `github: not checked`, no process; argument errors |
| 24 | the advice text | printed with any finding, never on a pass |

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

## Contract readers

- `host_posture.py` token patterns: read, not changed. `DEFENSES.md` exists only on `slice-3`; its table follows with that branch.
- `cli.py` `main`: the identity helper from the first child is used again. No other program reads the results folder.
- `gh`'s login is read only by `gh`. `targets.toml` is not used for repositories here: the point is to see all of them.

## Rules

1. Standard library only. Tests never call the real `gh`, the network or the real home folder.
2. Run `python3 -I -m unittest discover -s tests -t .` and report the numbers. Leave the changes uncommitted.

## What NOT to do

- No call that writes, no token value read, printed or stored, no deleting or changing of a found file.
- Do not fill `known-agent-files.toml` with real entries: Claude does that. Do not weaken an existing test.
- No pull request, no `--no-verify`, no change outside the files above.

## Acceptance

```yaml
must:
  - id: M1
    text: Every branch of every own repository and every checkout on the Mac is compared with the list of agent files known for that repository.
  - id: M2
    text: The five traces of the worm are reported wherever they are.
must_not:
  - id: N1
    text: A new or changed agent file, or an unknown repository, passes.
    red_on_prefix: tests 2 to 10 and 16; the check does not exist before; mutants for each path pattern, each trace, links, submodules and the repository in the comparison
  - id: N2
    text: Something that could not be read counts as pass.
    red_on_prefix: tests 11, 12, 13, 21 and 23; mutants for truncated, error, unreadable folder and empty list
  - id: N3
    text: The check writes to GitHub or the Mac's repositories, shows a token, or repeats text from a repository.
    red_on_prefix: tests 14, 15, 17 and 19; mutants for the path match, the method, the environment and the cleaning
evidence:
  - id: AF-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "25 tests with a fake GitHub, every rule broken on purpose in a copy, by Claude"
    intent: "With a made-up GitHub, a new or changed agent file, an unknown repository and each trace of the worm are reported, reading problems never count as fine, and the check can only read."
  - id: AF-E2
    proves: [M1, N1]
    kind: live
    how: "Claude runs it on m4 with the approved known list, then once with one entry taken out of a copy of the list"
    intent: "On your real repositories the check passes with the list you approved, and reports the file as soon as one entry is missing from the list."
interface:
  - "python3 -I bin/adversary-checks run agent-files [--local-only] -> exit 0 pass, 1 finding, 2 unreadable, 3 refused"
```
