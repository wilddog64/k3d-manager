# A file that Git ignores in an isolated clone can run outside the sandbox

**Status:** LANDED — `da4a6b84` on `k3d-manager-v1.52.1`, 2026-12-31 (Luna; two gaps repaired by Claude; CT-E1: 395 tests in both shells, 20 of 20 planted mistakes caught; checked by the security lead before landing)
**Priority:** P2
**Severity:** Medium — security: a worker of another vendor could run its own program with the rights of the operator
**Introduced by:** pre-existing (found while the isolated builds were reviewed; no protected project has been built that way yet)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (security lead)
**Prior art:** `docs/bugs/2026-12-30-dispatch-worker-can-read-the-whole-registered-repo.md` (parent: it closes the same way for hook files); the search by meaning was not available, the search by name found no other
**Triage:** security track, child of the isolated builds; must land before the first build of a listed project
**Branch:** `k3d-manager-v1.52.1`
**Intent approval words:** "yes" to "Do you approve this check, CT-E1, checks-568e7dc260, so that Luna can build it after the build for protected projects has landed?" (checks-568e7dc260)
**Intent approved:** operator, 2026-12-31

## What happens

The worker can write every file in its clone. A file that Git ignores does not show in a diff or in `git status`. Two kinds of such files run outside the sandbox, when the verifier works in the clone:

- the pre-commit hook of `security-checks` starts `tools/gitleaks` (`.gitignore:4` ignores `tools/`);
- a test run loads caches such as `__pycache__`.

The security lead decided on 2026-12-30: restore the ignored tools from the registered checkout before each commit or test run, refuse on any doubt, and keep the tools in a list.

## Change

1. **`scripts/etc/clone-tools.list`** (new): `project|path|sha256`, one tool on each line. First line: `security-checks|tools/gitleaks|ba52fb1bfabbcde42f032afad3d6e0b19dff8ed105229a16e7caa338bbc0e84f` (8.30.1, the binary in the registered checkout, 2026-12-30). A new version of a tool needs a change of this line. Every ignored file that the hook or a test needs must be in the list: if one is not, the commit fails with the error of the hook. The answer to that is a new line, never a way around the check.
2. **`bin/k3dm-codex-dispatch clone-tools --slug S [--version V] [-- COMMAND …]`** (new), only for a run with `$run/isolation` whose worker has ended:
   1. check that the worker has ended: `$run/exit` exists and holds a number, `$run/pid` holds a number, and no process with it lives. Anything that is missing or cannot be read counts as "still runs";
   2. for each line of the project, before anything is deleted or written: refuse when the target or a folder above it in the clone is a symbolic link;
   3. delete every ignored file in the clone with `git clean -ffdX`. It removes a symbolic link itself and does not follow it (a test proves it). Nothing that the dispatcher needs is in the working files of the clone: the hooks, the spec and the state are in `$run`, the settings in `.git`. So nothing is kept, and no exception may be added;
   4. copy each listed file from the registered checkout to a new file beside the target, compare the sha256 of the copy, move it into place with mode 0755;
   5. print the names of the files that were deleted, at most 20, and the tools that were restored;
   6. with `-- COMMAND`: run it in the clone, only after all this worked, and give back its exit code. This is the way to run the tests of a worker in such a clone.
   Any failure, a list that is missing or wrong, or a worker that still runs: exit 2, and the tool is not in the clone.
3. **The commit does it by itself.** At `start` the hooks of the base go to `$run/hooks-base`; `$run/hooks/pre-commit` is a small file of the dispatcher that runs `clone-tools` for this run and then, only on success, the base hook with the same arguments. Every other hook of the base is copied as it is today. A base without a pre-commit hook gets the small file too.
4. `docs/howto/codex-dispatch.md`: a test run in such a clone always goes through `clone-tools --slug S -- COMMAND`, after you have read the whole diff. Claude puts the same rule into the `verify-dispatch` skill (another repository, not part of this build). The tests of `land` are safe already: they run in a worktree of the registered checkout, and ignored files never travel with a commit.

A file that Git does not ignore needs nothing new: `land` refuses a clone with uncommitted files, and the diff shows it.

## Contract readers

| What | Writer | Readers |
|---|---|---|
| `$run/hooks` | `_dispatch_isolated_hooks_pin` in `scripts/lib/dispatch_isolation.sh` | git, by `core.hooksPath` of the clone |
| `scripts/etc/clone-tools.list` | the operator, by a pull request | `clone-tools` |
| `tools/gitleaks` in the registered checkout | `bin/install-gitleaks` of security-checks | `clone-tools`, the pre-commit hook of security-checks |

## Acceptance

```yaml
must:
  - a commit in an isolated clone runs the tool of the registered checkout, also when the worker left another file in its place
  - clone-tools removes every ignored file in the clone and names what it removed
  - a command given to clone-tools runs in the clone after the ignored files are removed and the tools are restored
  - a project without a line in the list commits as before, after the ignored files are removed
must_not:
  - a file that the worker wrote and that Git ignores is started by a commit in the clone or by a command given to clone-tools
  - a commit is made when a tool is missing in the registered checkout, has another sha256, or when the list is missing or wrong
  - clone-tools writes or deletes a file outside the clone, also when the worker put a symbolic link there; with a link on the path of a tool nothing is deleted at all
  - clone-tools works while the worker still runs, when that cannot be told, or on a run that is not isolated
evidence:
  - id: CT-E1
    kind: offline
    proves: all must and must_not in Bash 5 and Bash 3.2, with scratch repositories; each must_not red with a planted mistake
    intent: A program that a worker hid in its copy of a protected project never runs on your computer when we commit or test there.
interface:
  - bin/k3dm-codex-dispatch clone-tools
  - scripts/etc/clone-tools.list
```

## Files

`bin/k3dm-codex-dispatch`, `scripts/lib/dispatch_isolation.sh`, `scripts/etc/clone-tools.list`, `docs/howto/codex-dispatch.md`, `scripts/tests/bin/codex_dispatch_isolated.bats`

## What not to do

- No change in the security-checks repository.
- No option that skips a check.
- No test uses the real registered checkouts or the real gitleaks.
