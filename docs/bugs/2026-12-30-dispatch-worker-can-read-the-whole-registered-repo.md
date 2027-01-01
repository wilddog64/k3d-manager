# A dispatched worker can read the whole repository of its project, old branches included

**Status:** LIVE-VERIFIED — `60479c2a`, 2026-12-31 (Luna; corrected by Claude: 389 tests in both shells, every planted mistake caught; independently verified by the security lead, who found the gap with the hooks); IW-E2 passed 2027-01-01
**Fix commit:** 60479c2a
**Live evidence:** 2027-01-01 · run iw-e2-m4-20270101 · env m4 · scenario real-luna-start-resume-and-control-in-a-scratch-project · commit 510a82a5 · proves fix
**Live evidence detail:** codex-cli 0.180.0, gpt-6-luna, scratch project with harmless files, checks-8c563ea0d2. Listed, start and resume, same answers: the registered file and its git, the old commit by both gits, the worktree root, another file in the home folder and the home folder denied; the clone has 1 commit and no remote. The probe passed before each of these runs and the worker gave the same answers for its four outside paths and the git config of the clone. Control, not listed: all outside places readable, 3 commits, 1 remote.
**Priority:** P2
**Severity:** Medium — security: content that a worker of another vendor must not see is in its reach
**Introduced by:** pre-existing (linked worktrees since the first dispatch)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-24-worker-shells-read-operator-start-files.md` (related: another thing that workers can read); agent board 2026-12-26, "isolated clone for dispatches", agreed and not built
**Triage:** security track, no release slot; lands on v1.52.1 if it is ready before the release PR, else on the next version
**Branch:** `k3d-manager-v1.52.1`
**Intent approval words:** "yes" to "Do you approve these two checks, IW-E1 and IW-E2, so that Luna can build the protection?" (checks-a93a0539d2)
**Intent approved:** operator, 2026-12-30

## What happens

`bin/k3dm-codex-dispatch start` makes a linked worktree (`:1326-1328`). Its `.git` belongs to the registered checkout, so the worker reaches every branch and all history there. The worker sandbox is `workspace-write` (`:436-447`): it limits writing, not reading, so the worker can also read the checkout, other worktrees and the home folder by path. For most projects this is accepted. For a project whose history holds something that only one vendor may see, it is not.

A document of such a project said that its builds run from a shallow clone. No such mode exists, and two builds ran with the whole repository in reach. Their logs show no use of it; this is a sign and no proof.

## Proven, 2026-12-30, M4, codex-cli 0.180.0, gpt-6-luna, a harmless file

| Run | Registered checkout | Its git | Home folder | Own folder |
|---|---|---|---|---|
| `codex exec --sandbox workspace-write` (today) | readable | usable | readable | writable |
| `codex exec` with the profile below | denied | denied | denied | writable |
| `codex exec resume` with the same profile | denied | denied | denied | writable |
| `codex sandbox` with the same profile (the probe) | denied | denied | denied | writable |

**Exact forms, tried 2026-12-30 with codex-cli 0.180.0 on macOS (use them in the stand-in for codex, with this date in a comment):**
- Probe: `codex sandbox --permission-profile iso -C CLONE -c 'default_permissions="iso"' -c 'permissions.iso.filesystem={…}' -- COMMAND`. Without `--permission-profile` it ends with an error; `codex sandbox macos` does not exist.
- Worker: `codex exec … -c 'default_permissions="iso"' -c 'permissions.iso.filesystem={…}'`, no `--permission-profile`, no `--sandbox`, no `--add-dir`.
- The table: `{":minimal"="read",":project_roots"={"."="write"},"STATE"="write","RUN/spec.md"="read","/opt/homebrew"="read","/Library/Developer/CommandLineTools"="read"}`. An absolute path inside `:project_roots` is refused. `.git` of the clone is then read-only by itself. Without the entry for `RUN/spec.md` the worker cannot read its spec.
- `git` in the sandbox fails on `~/.gitconfig` unless `GIT_CONFIG_GLOBAL=/dev/null` and `GIT_CONFIG_NOSYSTEM=1` are set, for the worker and for the probe. Without them the line for the registered git is "denied" for the wrong reason.

## Change

1. **`scripts/etc/projects-isolated.list`** (new): one project name on each line. First entry: `security-checks`. A list that cannot be read, or a name in it that is not in `projects.list`, stops every `start` and `resume` of another project than k3d-manager. It never counts as "not listed"; the line about it under `must_not` forbids exactly that.
2. **`start` for a listed project** makes no linked worktree. It clones from the origin of the registered checkout with `--depth 1 --single-branch --no-tags`, checks that the tip is the commit that the spec was read from, makes the task branch, and removes the remote. Prompt, run folder and ledger stay as they are.
3. **Worker, `start` and `resume`,** of a listed project: the profile in place of `--sandbox workspace-write`, `sandbox_mode` and `--add-dir`, plus writing in `$run/state`, where `TMPDIR` is. No network, as today; `--network` is refused.
4. **Probe before each worker start,** with `codex sandbox` and the same settings, in the clone:
   - must be denied: a file of the registered checkout, `git -C <registered checkout> rev-parse HEAD`, the worktree root, the home folder;
   - must work: reading and writing in the clone and in `$run/state`;
   - control without a sandbox: each denied path can be read, so that a wrong path does not count as denied.
   The profile comes from one function, for the probe and the worker, so that they cannot differ. Anything else, a time limit of 30 seconds included: no worker starts, and the text names the line that failed.
5. **`land`:** the one commit comes from the clone into the registered checkout as `task/VERSION/SLUG`. Before: its parent is the recorded base, and the clone holds no other new commit. After this, `land` does the same checks and tests as today. When landed, the clone goes away; when not, it stays for `resume`.
6. **`status`, `verify`, `abandon`, `close`, `prune`** work with a clone. None of them removes a clone with changes that are not landed, except `abandon`, as today.
7. Only `--agent codex` for a listed project; the profile is not proven for `agy`.
8. **Tip check:** `start` and `resume` look for each line of a local list, `~/.config/k3d-manager/isolated-markers.list` (fixed text, not in git, owner only), in the files of the clone. A hit stops the start and names the file and the number of the line in the list, never the text. No list, an empty one, or one that others can read: no start.
9. `docs/howto/codex-dispatch.md`: what the list does; that only history and other files are shut off, so the newest commit must hold nothing that the worker must not see; that the commit must be pushed, because the clone comes from GitHub.

**Limit, on purpose:** the worker sees the newest commit of its branch, all files. Something that it must not see must not be in that commit.

**Learned from the first build; each point has its own test:**
- "The command failed" is no proof of "denied". The probe is one sandboxed call of a script that prints one line for each path (`denied NAME` or `readable NAME`: registered file, registered git, worktree root, home, write to `.git/config` of the clone), writes and reads in the clone and in STATE, and ends with `probe complete`. Only the exact full output with exit 0 counts. The 30 seconds cover the whole call with its children.
- `_dispatch_isolated_project` gives 0 for a listed name, 1 for a name that is not listed, 2 for a wrong list; a test calls it with a listed name of more than one letter.
- `resume` reads the list each time: a listed project whose run has no `$run/isolation` is refused, with a text that says to abandon and start again. A `start` that reaches the checkout of a listed project without `--project` is refused too.
- The marker check is in Python: names from `git ls-files -z`, contents as bytes, a symbolic link by its target text and never followed, the file names and the message of the tip as well. A file that cannot be read, and a list with only blank lines, stop the start. No marker text in output or arguments.
- `land`: after the checks of the clone (parent is the recorded base, one new commit, clean) fetch the commit into the registered checkout as `task/VERSION/SLUG`, make a linked worktree of it at `$run/land`, and let the landing of today work there, rebase on a target that has moved included. On every way out without success remove `$run/land` and the imported branch and leave the clone; a second `land` works.
- The clone takes over a relative `core.hooksPath` of the registered checkout; an absolute one stops the start.
- Bash 3.2: `${array[@]+"${array[@]}"}` for arrays that can be empty. For projects that are not listed the arguments of start and resume stay in the order of today.
- The tests go through `bin/k3dm-codex-dispatch` for start, resume, land, close, prune and abandon, with a bare origin over `file://`, a scratch HOME and the stand-in, not only through the functions.

**Build order, all in one run:** (1) the list, `scripts/lib/dispatch_isolation.sh` and tests of its functions; (2) `start` and `resume`; (3) `land`; (4) `close`, `prune`, `abandon`, `status`; (5) the guide. Run the new test file after each step. Do not run `make test` or `make test-pytest`: they take an hour and your sandbox has no local network, so they say nothing. At the end run `bats scripts/tests/bin/codex_dispatch*.bats` and shellcheck. The size is known: go on until all five are done.

## Contract readers

| What | Writer | Readers |
|---|---|---|
| `$run/repo`, `$run/base`, `$run/target` | `start` (`:1339-1346`) | `land` (`:1655-1867`), `abandon` (`:2161-2170`), `close`, `prune` (`:2367`), `status`: no change of meaning |
| the worktree path | `start` | the same, and `verify`; now it can be a clone, so `git worktree remove` needs the other way |
| `projects-isolated.list` | the operator, by a pull request | `start`, `resume` |
| `~/.config/k3d-manager/isolated-markers.list` | the security lead or the operator, by hand | `start`, `resume` |

## Acceptance

```yaml
must:
  - a worker of a listed project gets a clone with exactly one commit, one branch and no remote, and the read limit, at start and at each resume
  - its landed commit is the same change on the same base, and the tests of the landing run as for a linked worktree
  - a project that is not listed starts, resumes and lands exactly as before
must_not:
  - a worker of a listed project starts when the probe reads one forbidden path, cannot run, or takes too long
  - a worker of a listed project starts with --network, with another agent than codex, or from a linked worktree
  - a list that is missing or wrong means "not listed"
  - a worker of a listed project starts when a marker is in the newest commit, or without the list of markers; the text of a marker is printed
  - a clone with changes that are not landed is removed by land, close or prune
  - land takes a commit with another parent than the recorded base
evidence:
  - id: IW-E1
    kind: offline
    proves: all must and must_not in Bash 5 and Bash 3.2 where the suite runs there, with scratch repositories and a stand-in for codex; each must_not red with a planted mistake
    intent: A build for a protected project never starts unless its worker is shut out of the old history and of your other files.
  - id: IW-E2
    kind: live
    proves: must 1 with the real codex and gpt-6-luna in a scratch project that is listed, start and resume; and the control, the same project not listed, where the probe reads; and that the probe and a run of the worker give the same answer for each forbidden path
    intent: In a real run, Luna sees only the newest copy of a protected project and nothing else of yours.
interface:
  - scripts/etc/projects-isolated.list
  - ~/.config/k3d-manager/isolated-markers.list
```

## Files

`bin/k3dm-codex-dispatch`, `scripts/etc/projects-isolated.list`, `scripts/lib/dispatch_isolation.sh` (new; the clone, the profile, the probe), `docs/howto/codex-dispatch.md`, `scripts/tests/bin/codex_dispatch_isolated.bats` (new), `scripts/tests/bin/codex_dispatch_helpers.bash`

## What not to do

- No change of the sandbox for projects that are not listed. It would be better, but each has other tools; that is a later step.
- No test uses the real registered checkouts, the real codex or a model.
- Do not print the content of a forbidden path, also not in an error.
