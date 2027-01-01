# Codex dispatch

For component relationships, trust boundaries, task lifecycle, and Mermaid diagrams, see the [Codex Dispatch architecture](../architecture/codex-dispatch.md).

`bin/k3dm-codex-dispatch` gives each spec a separate worktree and task branch. Run it from a clean, pushed release branch:

Projects named in `scripts/etc/projects-isolated.list` use a shallow single branch clone with no
remote. The list must name registered projects, and the operator's
`~/.config/k3d-manager/isolated-markers.list` must exist, be owner-only, and contain at least one
marker. Each marker is checked against every tracked file in the newest commit; a hit stops the
dispatch and reports the file and marker line number without printing the marker text. The same
isolation profile is probed before start and every resume, with a no-sandbox positive control and a
30 second limit. Listed projects require `--agent codex`; network access is refused.

Isolation shuts off older history and files outside the clone. The worker can read every file in
the newest commit, so that commit must not contain anything the worker must not see. The commit
must be pushed to GitHub before dispatch because the isolated clone is created from the origin.
Landing imports the one task commit into the registered checkout, runs the usual landing checks in
a temporary linked worktree, and removes the clone only after a successful landing.

Commits in the clone use the hooks of the approved commit, kept in the run directory where the worker
cannot write. A commit that changes the hooks directory is never landed, with any option.

Dispatched Codex workers ignore saved Codex rules and cannot ask to leave the sandbox. Tests that need Docker, the cluster, or the Keychain are run by the verifier.

Specs, plans, bugs and issues for a private project belong in that project's repository from the first line. When a document in this repository mentions a listed project in its filename or first heading, add a header line `**Belongs here:** <reason>` with at least three words explaining why the document belongs here. New ideas rows use the same line in the row. The pre-commit check reads `scripts/etc/projects-private.list`; keep each repository name and its aliases there. Project names elsewhere in a document's body are allowed.

## Approval before start

`start` looks in the chat logs for a plain yes of the operator to a question that showed the code of the checks:

```bash
make approval-code SPEC=docs/bugs/<file>.md                            # a spec of k3d-manager
make approval-code SPEC=<path> NAME=<project>:docs/bugs/<file>.md      # a spec of another project
```

Put the code in the question; the next message must be the yes. The name is part of the code: with `NAME=k3d-manager:...` for
a spec of k3d-manager the code is a wrong one and `start` refuses. A change of the checks gives a new code and needs a new yes.

## Prior-art lookup at start

Build dispatches look up similar prior plans and bug reports using the spec's `## Problem` text, or its title when that section is empty or absent. The query is sent to the lookup client and is not stored. The lookup has a 30 second client budget; its results are advisory and the worker may decide they do not apply.

Each lookup records a `prior_art` ledger event with `state`, `reason`, up to five `candidates` (`path`, `score`, and optional `title`), `corpus_indexed_at`, `k`, and `duration_ms`. Set `K3DM_DISPATCH_PRIOR_ART=0` to disable the lookup; this writes no `prior_art` event.

After a codex worker's exit marker and ledger write attempt, dispatch starts a detached, best-effort paper-cut harvest of its final report; it does not wait for the recorder.

If the lookup cannot access the Keychain, dispatch prints a `no_credential` hint. Keychain access requires starting tmux from a local Terminal; a tmux server started over SSH may not have access.

Build starts check declared paths against open build dispatches in the same project or repository pool. A conflict
refuses the start before creating a branch, worktree, run directory, or ledger row. P0/P1 work can override this with
`--allow-overlap '<reason>'` (1–200 printable characters); the reason and affected dispatches are recorded in the
ledger. Review and verify children are exempt.

For a session acting as the primary coordinator, export `K3DM_COORDINATOR=vendor/model` before
starting or resuming (for example, `openai/gpt-6.1-sol`). An explicit
`--coordinator VENDOR/MODEL` overrides the environment variable. If neither is set, dispatch continues with an
unreported coordinator and prints a warning. End each commit with `Coordinator: <vendor/model>`;
Claude sessions keep their existing `Co-Authored-By` trailer too.

```bash
make codex-dispatch SPEC=docs/plans/v1.43.0-example.md
make codex-status
```

Assign the primary coordinator explicitly when dispatching. The worker identity remains
independent; this example records Codex as both coordinator and implementation worker:

```bash
make codex-dispatch SPEC=docs/plans/v1.43.0-example.md PRIMARY_COORDINATOR=openai/gpt-6-luna
```

An omitted primary assignment is recorded as `unknown`. To append a later coordinator handoff,
record the acting identity and a bounded reason explicitly:

```bash
make codex-handoff SLUG=example ACTING_COORDINATOR=openai/gpt-6-luna HANDOFF_REASON=manual
```

`HANDOFF_REASON=quota_exhausted` is an operator declaration; the dispatcher does not detect or
infer provider quota exhaustion. `HANDOFF_PROVENANCE` accepts `declared` or `runtime-reported`.
Handoff events preserve the first primary assignment and do not count as verification.

After a release PR merges, record its merge time once in the dispatch ledger (the command makes no network call):

```bash
make codex-release-merged VERSION=v1.43.8 PR=151 MERGED_AT=2026-10-25T23:01:51Z
```

The target calls `bin/k3dm-codex-dispatch release-merged --version VERSION --pr PR --merged-at MERGED_AT`. Repeating the same version and merge time is idempotent; a corrected merge time is appended and the exporter uses the latest recorded event.

Review the task worktree, run the spec's gates, and commit the verified changes in that worktree. Then return to the operator checkout and land it. `land` rebases first, runs the requested command on the rebased task, and only then fast-forwards:

```bash
make codex-land SLUG=example TEST="bats scripts/tests/bin/codex_dispatch.bats"
git push origin k3d-manager-v1.43.0
```

Use `NO_TEST=1` for a docs-only task; otherwise exactly one of `TEST` or `NO_TEST=1` is required. The landing lock serializes land operations. A `--network` task is exclusive: another networked task cannot start until its `exit` file exists, while non-networked tasks may still run. Tests must not bind fixed local ports because task tests can run in parallel.

Codex never commits: Claude or the operator verifies the diff, gates, and scope before creating the one commit. Landing refuses any changed path not listed in the spec's `## Files` table, and always refuses `memory-bank/**`, even when the spec lists it. The scope comes from the spec as dispatched, and editing the spec itself is out of scope. For an intentional scope exception, run `bin/k3dm-codex-dispatch land --slug <slug> --allow-out-of-scope` only after review; otherwise fix or remove the extra change in the worktree and retry. Instruction and hook files require the separate `--allow-instruction-files` flag because they change what later agent sessions read or execute; `--allow-out-of-scope` does not authorize them.

Everything for a task lives under `~/.local/share/k3d-manager/worktrees/<version>/` (override with `K3DM_WORKTREE_ROOT`): the worktree `<slug>/` on branch `task/<version>/<slug>`, and the run folder `<slug>.run/` holding `prompt.md`, `codex.log`, `supervisor.log`, `last-message.md`, `start`, `pid`, `exit`, `codex-exit-ts` and a private `state/` directory. The worker is launched in a detached session, so an agent-launched dispatch no longer requires the launching command to stay alive. `start` is written by the worker itself and records its PID and process start identity; `exit` and `codex-exit-ts` are written before Git, ledger or metrics bookkeeping. Startup and bookkeeping diagnostics go to `supervisor.log`; Codex's own output remains in `codex.log`.

`codex-status` reports `starting` while the detached worker has not acknowledged startup, `running` after the start marker is verified, `exited successfully` for exit code 0, and `exited nonzero (<code>)` for another Codex result. A worker with a start marker but no terminal marker is reported as `terminated unexpectedly (see .../supervisor.log)`, rather than remaining indefinitely `unknown`. `unknown` is reserved for runs that never produced a worker start marker.

Codex gets `K3DM_REPO_ROOT`, `K3DM_JOB_DIR`, `K3DM_RUN_DIR`, `K3DM_STATE_DIR`, `K3DM_LOG_DIR`, `K3DM_TMP_ROOT`, `K3DM_PORT_CACHE_DIR` and `TMPDIR` pointed into that folder, so it never touches the live webhook's state.

Two tasks can run in parallel with different slugs. Each has its own worktree and state directory, though two full suites compete for CPU. If Codex finishes without implementing the spec, use `make codex-resume SLUG=example PROMPT=/path/follow-up.md REASON=correction` to continue the same session. Use `abandon` and re-dispatch only when the task should be discarded or its session cannot be resumed; resume does not change the recorded scope.

To remove an abandoned task, preview first and then confirm:

```bash
make codex-abandon SLUG=example
make codex-abandon SLUG=example YES=1
```

To close a finished review run without scoring it as a failure, use `bin/k3dm-codex-dispatch close --slug SLUG [--version V]` (preview), then add `--yes` to record it; add `--remove` as well to delete the worktree and branch. Only review runs that exited 0 can be closed; they show as `reviewed` in the run outcomes.

## Landing while Claude is away

When Codex finishes a task and Claude is not available to review it, the operator can land it
with one command:

```bash
make codex-land-pending SLUG=example TEST="bats scripts/tests/plugins/example.bats"
```

When the landing actor is known, pass it separately from the worker:

```bash
make codex-land-pending SLUG=example TEST="bats scripts/tests/plugins/example.bats" LANDING_ACTOR=codex LANDING_MODEL=openai/gpt-6-luna
```

Supported actor labels are `human`, `claude`, `codex`, `other_agent`, and `unknown`. An omitted
actor stays `unknown`. The pending wrapper appends a `review_pending` event; it never creates a
verification event. Direct legacy land events without actor metadata also remain `unknown`.

It refuses unless the main checkout is on a clean release branch that is not behind `origin` and
the task's state is `exited successfully`. Then it:

1. commits the worktree with the message from the spec's `- [ ] Commit: \`...\`` line;
2. runs `codex-land` with `TEST` and pushes the release branch;
3. rewrites the spec's `**Status:**` line to `LANDED — Claude review pending (<sha>, <time>)`,
   appends a pending line to `memory-bank/progress.md`, commits that and pushes.

It never marks a task verified or fixed. Claude's review (tests shown red on the pre-fix code,
small fixes as new commits) and any live evidence follow when Claude is back, and only then does
the status change to FIXED. If the change touches dashboards, ApplicationSets, `platform-ops` or
the webhook, landing is safe, but hold `make appsets-reapply`, `make platform-ops` and
`make restart-webhook` until that review.

## Advisory S1 status and evidence

The S1 commands record self-reported milestones and provide a read-only summary. They do not
enforce dispatch, resume, scope, landing, deployment, or reviewer authorization. Recorded digests
show that a file existed at record time; they do not establish independent verification, deployment,
or reviewer identity. The reviewer check compares literal identity strings only.

```bash
bin/k3dm-codex-dispatch gate-status --slug example --json
bin/k3dm-codex-dispatch mark --slug example --state offline_tested --sha <commit> --evidence /path/result.txt --by operator
bin/k3dm-codex-dispatch gate-record --slug example --event attempt_assessed --run 2 --outcome progress --assessor operator --baseline-sha <commit>
bin/k3dm-codex-dispatch gate-coverage-start
bin/k3dm-codex-dispatch link --slug example-review --parent example --role review
bin/k3dm-codex-dispatch combine --parent example --parts example,example-review --conflicts 0 --result pass --evidence /path/combine.txt --by operator
```

`gate-status` makes no network call and does not create a missing ledger or run directory. The
ladder keeps implementation, offline testing, independent verification, landing, deployment, and
live verification as separate states. Only captured deployment evidence with the required header
can record `deployed` or `live_verified`; an offline result cannot promote the live rung. `--as-of`
filters valid ledger events by timestamp while preserving append order. Malformed lines are counted
and skipped.

`gate-record` appends assessments, review decisions, scope/architecture observations, and gate
clears. Evidence paths are recorded as supplied with a SHA-256 digest. `start --parent P --role R`
and `make codex-dispatch PARENT=P ROLE=R` attach split work; `link` can attach an existing task.
`combine` records a parent result and is repeatable. These records do not independently prove that
the stated reviewer or evidence is authentic.

`land` tests the rebased commit before it is pushed, so a test that requires HEAD to be on
`origin` fails there. The four `e2e_remote.bats` dispatch tests do: give `TEST` a `bats -f`
filter that excludes them, and run the full suite after the push.

## Pruning old task worktrees

`make codex-prune` previews landed task worktrees and leftover task branches across every release
under `K3DM_WORKTREE_ROOT`. It keeps tasks with unapplied commits, uncommitted work, a live worker,
or no matching remote release branch. Run the preview first, then add `YES=1` to remove eligible
worktrees and branches. The command leaves every `.run` directory and its logs, plus the dispatch
ledger and metrics, untouched.

```bash
make codex-prune
make codex-prune YES=1
```

Worktree caveats:

- Gitignored files such as `.envrc`, `bin/.ask-sandbox/`, `node_modules` and `.wrangler` are not in a new worktree. Anything that needs them fails there.
- A branch can be checked out in only one worktree at a time.
- `git worktree prune` cleans up stale entries.

## Metrics

The dispatcher appends lifecycle events to the shared `K3DM_WORKTREE_ROOT/ledger.jsonl` and
publishes them to the hub Pushgateway with `make dispatch-metrics`. Subcommand `bin/k3dm-codex-dispatch schedule-metrics` runs the single-flight scheduler `_dispatch_schedule_metrics`, coordinating background exporter invocations via `metrics.lock` and `metrics.pending` with automatic lock freshness refresh. It is invoked automatically after Python-path ledger events and periodically every 15 minutes by the `com.k3d-manager.dispatch-metrics` LaunchAgent. The exporter keeps 1d, 7d,
and 30d windows for the `k3dm Agent Dispatch` dashboard:

- Fleet throughput is landed tasks per day.
- Landing success is landed divided by landed plus refusals at the integration-test step.
- **Dispatch-to-land elapsed (wall clock)** is `land.ts - earliest(start.ts)`, including retries,
  idle time and overnight waits. It is total elapsed time, not worker execution time.
- **Final worker exit → land** is `max(0, land.ts - latest qualifying codex_exit.ts)`, using the
  latest valid Codex exit at or before land. Missing or invalid timestamps are omitted. This is a
  wall-clock gap, not proven human waiting or active review; live verification occurs after land.
- **Coordinator → agent prompts** counts resume prompts the coordinator (Claude) sent to dispatched
  agents, by recorded reason. It is not a count of operator turns; those are counted by the v1.45.0
  human-operator-turns plan. Record one with
  `bin/k3dm-codex-dispatch intervention --slug SLUG --reason continue_prompt|clarification|correction|other`.
  The first accepted record writes a coverage-start marker. The dashboard's tracked-task count is
  the denominator from that point; older history remains unknown and zero recorded prompts does
  not prove no prompt was sent.
- Agent efficiency is Codex tokens per landed task. It excludes Claude's verification tokens and
  is not converted to dollars because token pricing is not stable.
- Per-spec series include the latest Codex token total, Codex seconds summed across runs, elapsed
  seconds from the first start to land, and the number of Codex runs. They use validated version
  and slug labels only on these task series, with at most 50 newest landed tasks per window; the
  exporter exposes skipped and truncated counts. The two per-spec means cover all landed tasks,
  not only the displayed rows.
- Per spec identifies the first primary coordinator assignment, latest acting coordinator handoff,
  and explicit landing actor independently. Missing historical identity is shown as `unknown`.
  Primary cost is blank unless a distinct source supplies a measurement; an explicitly measured
  zero appears as `0`. Worker tokens and API cost are never relabeled as coordinator cost. The
  existing `Coordinator (legacy)` field keeps
  its earlier `--coordinator` semantics.

### Independent verification and delivered cost

After the controlled landing step, Claude records the independent verifier's result once it has
reported. Use `bin/k3dm-codex-dispatch verify --slug SLUG --result pass|fail`; include
`--verifier NAME` when the verifier identity is useful and `--tokens N` only when that verifier
was itself a Codex task. A verifier run outside Codex has no token value. The command requires an
existing `land` event and refuses invalid values without appending a ledger event.

A passing result requires `--evidence FILE`; failures may also provide it. Ask the independent
verifier to write this file itself using its own captured command output, including the red runs
for every `must_not`; do not construct it from a summary. For example:

```text
verifier: codex
tests_from: acceptance
fix_sha: abc1234
command: bats scripts/tests/example.bats
rc: 0
pre_fix_sha: def5678
pre_fix_command: bats scripts/tests/example.bats
pre_fix_rc: 1
---
Raw captured test output goes here.
```

Each SHA must resolve to a commit, and each pre-fix triple must appear in order. The dispatcher
copies valid evidence into the task run directory and records its path and SHA-256. A legacy pass
without an evidence hash is claimed and remains awaiting verification.

A spec is **delivered** when its latest independent verification passed and, if its Acceptance
requires live evidence, its document is `LIVE-VERIFIED` with well-formed `Live evidence`. Delivered
cost is Codex tokens for implementation plus any recorded Codex verifier tokens. It excludes
Claude's own verification tokens. **Awaiting verification** means the landed document exists but
the pass or required live evidence is still missing; **verification unknown** means the spec path
was not recorded or the document cannot be read. A failed review adds `cause="review"` to landed
rework.

The `Run outcomes and verified bug cost` dashboard readouts classify an implementation run only
when controlled test, review, or live-verification evidence identifies its outcome. Investigation
and unknown outcomes are not counted as rejected tokens. A task without an explicit immutable link
to a bug cannot contribute a known bug-level token total; N/A means attribution is unavailable.

Use `make dispatch-metrics DRY_RUN=1` to render the Prometheus text without contacting
Pushgateway, including the per-task series. The exporter uses the latest Codex token total that a
task recorded.

## Worker environment

Codex and agy workers, `agy models`, landing tests and the fast gate run through `bin/k3dm-clean-env`. It passes `HOME USER LOGNAME SHELL PATH TMPDIR LANG TERM TZ PWD CODEX_HOME CARGO_HOME CARGO_TARGET_DIR RUSTUP_HOME GOPATH JAVA_HOME HOMEBREW_PREFIX SSL_CERT_FILE NODE_EXTRA_CA_CERTS DOCKER_CONTEXT`, every `LC_*`, `K3DM_*` and `BATS_*` name, and names listed in `K3DM_DISPATCH_ENV_KEEP` (space separated). Names containing `TOKEN`, `SECRET`, `PASS`, `KEY`, `CRED` or `AUTH` in any case are always removed, also if the keep list names them, and so are invalid environment names. Without the program, `start`, `resume` and `land` stop with `k3dm-clean-env not found`; without `scripts/etc/worker-shell/.zshenv`, they stop with `worker-shell/.zshenv not found`.

`bin/k3dm-clean-env` always sets `ZDOTDIR` to `scripts/etc/worker-shell`, so zsh workers read that folder instead of the operator's zsh start files. Its `.zshenv` saves `PATH`, and `.zprofile` restores it after macOS `/etc/zprofile`; `.zshrc` unsets `HISTFILE`. A bash login shell still reads `~/.bash_profile`. A worker can still read a file in the home folder on purpose.

Use `K3DM_DISPATCH_ENV_KEEP` when a project test needs another non-sensitive variable. `KUBECONFIG`, `DOCKER_HOST` and git variables are not passed unless they are kept by name. The filter does not cover credentials stored in `~/.codex/auth.json` or the Keychain.

## Work in another repo

Create and push a target branch in the work repository first. Then dispatch the spec from the
k3d-manager release checkout while naming the work repository checkout and target branch:

```bash
make codex-dispatch SPEC=docs/bugs/<file>.md REPO=~/src/gitrepo/personal/shopping-carts/<repo> BRANCH=fix/<slug>
```

The dispatcher validates and snapshots the spec in k3d-manager, and creates the task worktree from
`origin/<branch>` in the other repository. On landing, the operator checkout of that repository must
be clean and on the target branch. The dispatcher checks target movement, rebases, runs the requested
test command, and fast-forwards the target. It prints the push command; it never pushes for you.
The Agent Dispatch ledger and Per spec table identify the work repository by its origin repository
name.

### Registered projects (`--project`)

A repo that has its own releases is listed in `scripts/etc/projects.list`, one line per project:
`name|local path|github repo|release scheme|default branch`. The scheme is `branch` (k3d-manager: the
version comes from the release branch) or `tag` (for example dirused: the latest `v*` tag plus one patch).

```bash
bin/k3dm-codex-dispatch start --spec dirused:docs/plans/<file>.md --project dirused --branch <target-branch>
bin/k3dm-codex-dispatch open --project dirused --count
```

New task documents for a private project live in that project's own repository. Start one with its pushed branch revision:

```bash
bin/k3dm-codex-dispatch start --project tw-stock-demo --branch v0.0.21 --spec tw-stock-demo:docs/plans/<file>.md
```

The project name before the colon must match `--project`, and the document must be pushed to the named branch. A checkout on another branch with an older copy of the document is refused. The worker receives a snapshot of the exact pushed document.

`--project` needs `--branch`; the repository path comes from the registry, and a `--repo` that names a
different checkout is refused. `--version vX.Y.Z` overrides the computed version and is allowed only for a
non-k3d-manager project. Ledger events for these tasks carry `project`; verify, land, handoff, resume and
abandon find the task's version from the ledger. `status` lists project tasks, and `open` tags each row with
its project, filters with `--project` and prints only the number with `--count`. `--project k3d-manager`,
or no `--project`, behaves as before.

For an isolated clone, run tests only after reviewing the whole diff and always through
`bin/k3dm-codex-dispatch clone-tools --slug SLUG [--version VERSION] -- COMMAND ...`. This removes
ignored files from the clone, restores the tools listed in `scripts/etc/clone-tools.list` from the
registered checkout after checking their digests, then runs the command in the clone. Commits do the
same cleanup and restoration automatically before the registered pre-commit hook runs. A project
without a tool entry still gets ignored-file cleanup before its commit or command.

Dispatch start events snapshot spec complexity from the spec as it exists at dispatch: entries in
`## Files` and the `must`, `must_not`, and `evidence` item counts in `## Acceptance`, including live
evidence. Land events record the landed commit and the rebased task diff's changed-file count and
added-plus-deleted lines. Test paths are under `scripts/tests/` or named `test_*.py` / `*.bats`;
documentation paths are under `docs/` or `memory-bank/`, plus Markdown files; remaining paths are
code. Binary files count as changed files and contribute no lines. These are separate size measures,
not a combined complexity score. Missing spec sections and failed measurements stay blank. Specs
landed before this measurement shipped are not backfilled.

## agy (Gemini 4 Neon)

Use `make codex-dispatch SPEC=docs/plans/example.md AGENT=agy` to run a spec on agy. The default model is `gemini-4-neon-medium`; pass `MODEL=<id>` to select another model. The dispatcher checks the requested model against `agy models` before creating the task worktree. `AGENT` and `MODEL` are optional; omitting both keeps the existing Codex command.

agy runs inside the task worktree and can write its `.git` directory. The dispatcher compares the task branch with its recorded base when the worker exits. A commit creates a `scope_violation`, which status reports as `VIOLATION: agent committed` and land refuses. Leave changes uncommitted for review and landing.

Resume an agy task with `bin/k3dm-codex-dispatch resume --slug <slug> --prompt-file <path>`. The dispatcher resumes only with the conversation ID stored from that task's JSON output; if agy did not return one, start a new task. It never selects the latest conversation implicitly. `--network` is unavailable for agy.

For a side-by-side comparison, dispatch the same spec under separate slugs, such as `--slug example-codex` and `--slug example-agy`. Land only one. To replace already landed implementations, name each slug with a repeated `--superseding <landed-slug>` flag; one flag still works when replacing a single landing.

### Record local agy activity

`make agy-wrapper-install` symlinks `${AGY_WRAPPER_DIR:-$HOME/.local/share/k3d-manager/bin}/agy` to `bin/k3dm-agy` and prints `type -a agy`. Put that directory at the front of `PATH`, ahead of the real agy, and confirm the wrapper appears first. The install refuses to replace an existing `agy` there that is not the wrapper, because the agy installer itself puts the real binary in `~/.local/bin`; never point `AGY_WRAPPER_DIR` at the real binary's directory. `make agy-wrapper-uninstall` removes that symlink only when it still points to this repository's wrapper. The wrapper records run timing, exit status, mode, validated model and repo labels, an optional dispatch slug, and filtered token usage from print-mode JSON. It does not record arguments, prompts, output, or environment values. Interactive runs have no usage. Help and informational subcommands are passed through without recording. Only runs through the wrapper appear in the agy dashboard row.

### Stall watch

A live dispatch may report `stalled`. `status` and `stalled` cover running tasks of every version. `K3DM_DISPATCH_STALL_SECONDS` (default 2700) controls the silence threshold, and `K3DM_DISPATCH_STALL_MAX_PROCS` (default 200, provisional) controls the process threshold; zero disables the corresponding check. Install the watcher with `make install-dispatch-stall-watch`. In v1.44.1 it detects stalls and tells the operator; it does not stop anything.

### Stall diagnose

`bin/k3dm-dispatch-stall-diagnose <stall-dir>` sends one headless, tool-less `claude -p` turn the redacted evidence of a stalled dispatch (inlined in the prompt on stdin) and gets back a diagnosis and a correction prompt. The tool writes `diagnosis.md` and `correction.md` into the stall directory, appends one `stall_diagnosis` ledger event to `<root>/ledger.jsonl`, and posts a single Slack alert line when it cannot produce a correction. It never resumes a dispatch, never calls `codex-dispatch`, and never touches the dispatch worktree.

Configuration environment variables:
- `K3DM_STALL_DIAGNOSE_BUDGET_USD` (default `0.50`, maximum `5.00`)
- `K3DM_STALL_DIAGNOSE_MODEL` (default `claude-opus-5-5`; must be an allowlisted Claude model priced in `scripts/etc/agent/codex-model-prices.json`)
- `K3DM_STALL_DIAGNOSE_TIMEOUT_S` (default `300`, range 30..1800)

The tool reads the Anthropic API key from the macOS Keychain item `k3dm-anthropic-api-key` under account `k3dm` via `security find-generic-password`. If the key is missing or rejected with an API 401, the tool records status `key_rejected` and notifies Slack with a hint to rotate `k3dm-anthropic-api-key`.

Every status recorded in `<stall>/diagnose.status` is sticky across repeat invocations. To force a re-run on an existing stall directory, set `K3DM_STALL_DIAGNOSE_FORCE=1`.

To diagnose a stalled dispatch by hand, pass its stall folder:

```bash
bin/k3dm-dispatch-stall-diagnose ~/.local/share/k3d-manager/worktrees/v1.45.0/my-task.run/stall-20261118T000000Z
```
