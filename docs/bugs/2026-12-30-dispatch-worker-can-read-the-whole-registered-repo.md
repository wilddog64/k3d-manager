# A dispatched worker can read the whole repository of its project, old branches included

**Status:** OPEN — spec rev 2, 2026-12-30, after the security lead's review
**Priority:** P2
**Severity:** Medium — security: content that a worker of another vendor must not see is in its reach
**Introduced by:** pre-existing (linked worktrees since the first dispatch)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-24-worker-shells-read-operator-start-files.md` (related: another thing that workers can read); agent board 2026-12-26, "isolated clone for dispatches", agreed and not built
**Triage:** security track, no release slot; lands on v1.52.1 if it is ready before the release PR, else on the next version
**Branch:** `k3d-manager-v1.52.1`
**Waiting on:** dispatch — since 2026-12-30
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

The profile: `default_permissions="iso"` and `permissions.iso.filesystem={":minimal"="read",":project_roots"={"."="write"},"/opt/homebrew"="read","/Library/Developer/CommandLineTools"="read"}`. Without the last entry the `python3` of Apple does not start. Its temporary files need a `TMPDIR` that the profile lets it write.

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

**Build order, all in one run:** (1) the list and `scripts/lib/dispatch_isolation.sh` with tests of its functions: list, clone, profile, probe, marker check; (2) `start` and `resume` use them; (3) `land`, `status`, `verify`, `abandon`, `close`, `prune`, then the guide. Run the new tests after each step. The size is known: go on until all three are done.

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
