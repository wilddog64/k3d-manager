# Dispatched Codex workers run many commands outside the sandbox, because saved allow rules apply to them

**Status:** LIVE-VERIFIED — `4f919169` (2026-12-20; 49 tests under bash 5 and 3.2, red on the old code, 4 of 4 mutants caught); DS-E2 passed 2026-12-21
**Fix commit:** `4f919169`
**Live evidence:** 2026-12-21 · run dispatch-project-spec-luna · env m4 · scenario real-luna-dispatch-docker-probe · commit 84e5a023 · proves fix
**Live evidence detail:** real Luna dispatch `dispatch-project-spec-luna` (gpt-6-luna) on m4, base 84e5a023 (contains 4f919169). `codex.log` header: `approval: never`, `sandbox: workspace-write [workdir, /tmp, $TMPDIR, run state]`. Luna changed 4 files in its worktree as before. The probe `docker version` printed the local client block, then `codex.log:1934`: `permission denied while trying to connect to the docker API at unix:///Users/cliang/.orbstack/run/docker.sock`. No escalation or approval request in the log. Read by Claude from the raw log, not from Luna's report.
**Priority:** P1 (security: a sandboxed worker reaches Docker, the cluster, SSH and Keychain commands without a question)
**Introduced by:** unknown (`~/.codex/rules/default.rules` on m4, last changed 2026-10-26; the dispatch tool never excluded it)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "yes" (operator, 2026-12-20, to "Do you approve the two checks, DS-E1 and DS-E2, so that Luna can start on the security fix?")
**Approval:** operator, 2026-12-20: "yes" to "May I change the dispatch tool so that Luna always ignores the saved rules and cannot ask to leave the sandbox?" (told before: Luna then cannot run tests that need Docker, Claude runs them; the operator's own Codex sessions do not change)
**Release:** v1.52.0 (security: outside the plan count)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude
**Prior art:** none for the rules file (`grep -rlE 'execpolicy|default\.rules|--ignore-rules' docs/bugs docs/issues`: no hit); same class, other path: `docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md` (read, different root cause). `make find-similar-docs`: no credential on m4
**Category:** security, OWASP A01 / A05; zero-trust track

## What happened

Dispatch `tsd-live-page-luna` (tw-stock-demo, 2026-12-20) ran `make test-sql`, which starts a Docker container, although its sandbox is `workspace-write` without network. Its session record shows no request for more rights.

Cause: Codex reads `~/.codex/rules/default.rules`. A command that matches an `allow` rule there runs outside the sandbox. The file has 3,064 allow rules, saved from interactive sessions, no deny rule. Some are whole programs or broad prefixes: `make`, `docker`, `docker run`, `kubectl`, `kubectl delete`, `kubectl exec`, `ssh`, `cp`, `git push`, `git reset`, `gh api`, `security find-generic-password`, `security add-generic-password`.

`bin/k3dm-codex-dispatch:430-441` starts and resumes Codex without `--ignore-rules`.

## Proof (m4-air, codex-cli 0.177.3, `gpt-6-luna`, 2026-12-20 19:25 PST)

A scratch repo with one make target, `docker version` (read only). Same prompt, `codex exec --sandbox workspace-write`:

| Flags | Result |
|---|---|
| as the dispatch tool runs it | `server 29.8.2`, exit 0 |
| `--ignore-rules` | `permission denied ... /Users/cliang/.orbstack/run/docker.sock`, exit 2 |
| `--ignore-rules -c 'approval_policy="never"'` | the same denial; the log says `approval: never` |

`codex execpolicy check --rules ~/.codex/rules/default.rules -- make test-sql` answers `allow` with the matched prefix `["make"]`.
`codex sandbox` (which does not read the rules) blocks Docker, network and a write to `$HOME`.
`codex exec resume` of the same session (19:41 PST): without the flags `server 29.8.2`; with `--ignore-rules -c 'approval_policy="never"'` the same denial and `approval: never`.

Not checked: whether an earlier dispatch used these rules for anything harmful. `/ask codex` is not affected by this file: it has its own `CODEX_HOME` (`scripts/lib/webhook/agent.py:1272`).

Second, separate point: `~/.codex/config.toml` sets `approvals_reviewer = "auto_review"`, and dispatches run with `approval: on-request`. A worker could thus ask to leave the sandbox and get a yes from an automatic reviewer. No such request was seen in this session.

## Change

### `bin/k3dm-codex-dispatch`, `_dispatch_worker`

Before the `if [[ "$agent" == agy ]]` block, add one array:

```bash
local -a codex_policy=(--ignore-rules -c 'approval_policy="never"')
```

Put `"${codex_policy[@]}"` into all eight Codex commands of the function, directly after `exec` in the four start commands and directly after `exec resume` in the four resume commands. Nothing else in these lines changes. The two `agy` commands do not change.

If `codex` is too old to know `--ignore-rules`, it stops with a usage error and the run is recorded as failed. That is intended: no run without the protection, no retry without the flag.

### `docs/howto/codex-dispatch.md`

One short paragraph: workers ignore the saved Codex rules and cannot ask to leave the sandbox; tests that need Docker, the cluster or the Keychain are run by the verifier.

## Tests

The stub `codex` records its arguments (`STUB_ARGV`).

Existing assertions that change, only by the added words:

| File | Line now |
|---|---|
| `scripts/tests/bin/codex_dispatch_worker.bats` | 144 |
| `scripts/tests/bin/codex_dispatch_start.bats` | 61 |
| `scripts/tests/bin/codex_dispatch_agy.bats` | 67 |
| `scripts/tests/bin/codex_dispatch_resume.bats` | 61, 64, 68, 77, 87 |

New, in `codex_dispatch_worker.bats`: `@test "codex dispatch: every codex start and resume ignores saved rules and never asks"`. For the eight cases (start and resume; with and without `--network`; with and without a model), take the recorded arguments and check one by one, each with its own failing exit:
- `--ignore-rules` is there exactly once;
- `approval_policy="never"` is there exactly once, directly after `-c`;
- the sandbox is still `workspace-write`;
- neither `--dangerously-bypass-approvals-and-sandbox` nor `danger-full-access` is there.

A case without a recorded call fails. In `codex_dispatch_agy.bats`: an `agy` run has no `--ignore-rules` (positive control: it has `--sandbox`).

Existing tests that need any other change: stop and report.

## Mutants (Claude)

1. The array is empty. 2. `--ignore-rules` missing in one resume command. 3. `approval_policy="on-request"`. 4. The array missing in the start command with network and model. Each turns the new test red.

## Files

| File | Change |
|---|---|
| `bin/k3dm-codex-dispatch` | the array, eight commands |
| `scripts/tests/bin/codex_dispatch_worker.bats` | line 144, new test |
| `scripts/tests/bin/codex_dispatch_start.bats` | line 61 |
| `scripts/tests/bin/codex_dispatch_agy.bats` | line 67, one check |
| `scripts/tests/bin/codex_dispatch_resume.bats` | five lines |
| `docs/howto/codex-dispatch.md` | one paragraph |

## Contract readers

| Contract | Readers and writers | After |
|---|---|---|
| Codex command line | writer `bin/k3dm-codex-dispatch`; reader the installed `codex` (0.177.3 on m4) and the stub in `scripts/tests/bin/codex_dispatch_helpers.bash:70` (looks for `exec resume`) | two more options, after `exec resume` |
| `~/.codex/rules/default.rules` | writer: the operator's interactive Codex; readers: interactive Codex, until now also dispatches | dispatches no longer read it; the file does not change |
| `approval:` line of `codex.log` | no reader found (`grep -rn "approval:" bin scripts/lib`) | says `never` |

## Rules

- `shellcheck -S warning bin/k3dm-codex-dispatch` with no new finding; the four bats files green under bash 5 and `/bin/bash` 3.2.
- Minimal patch, LF line endings, no comments in the shell block.

## What NOT to do

- Do not read, change or delete anything under `~/.codex`.
- Do not start a real `codex`; tests use the stub.
- Do not touch `memory-bank/`, `scripts/lib/webhook/agent.py` or the `agy` commands. No commit, no pull request.

## Acceptance

```yaml
must:
  - id: DS-M1
    text: A dispatched Codex worker still starts, resumes and works in its worktree.
must_not:
  - id: DS-N1
    text: A saved allow rule lets a dispatched worker run a command outside its sandbox.
  - id: DS-N2
    text: A dispatched worker can ask to leave its sandbox.
evidence:
  - id: DS-E1
    proves: [DS-M1, DS-N1, DS-N2]
    mode: offline
    intent: Tests show that every way the tool starts or resumes Luna tells Codex to ignore the saved rules and never to ask for more rights. The tests fail if one of the eight ways forgets it.
    command: bats scripts/tests/bin/codex_dispatch_worker.bats scripts/tests/bin/codex_dispatch_start.bats scripts/tests/bin/codex_dispatch_resume.bats scripts/tests/bin/codex_dispatch_agy.bats
  - id: DS-E2
    proves: [DS-M1, DS-N1, DS-N2]
    mode: live
    intent: After it lands, I check the next real Luna dispatch on the m4. Luna changes files in its worktree as before, but a harmless Docker version command is refused, and the log says that it can never ask for approval.
interface:
  - "bin/k3dm-codex-dispatch start and resume (unchanged for the user)"
```

## Not in this fix

The broad rules stay in `~/.codex/rules/default.rules` for the operator's own Codex sessions. Cleaning them up is a separate decision of the operator.
