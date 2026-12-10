# Architecture: k3dm-codex-dispatch

**Status:** architecture reference based on `k3d-manager-v1.43.9` (2026-10-26); the worker-agent and subcommand sections were refreshed on 2026-12-08  
**Implementation:** [`bin/k3dm-codex-dispatch`](../../bin/k3dm-codex-dispatch)  
**Operator procedure:** [`docs/howto/codex-dispatch.md`](../howto/codex-dispatch.md)  
**Design history:** [v1.43.0 worktree isolation](../plans/v1.43.0-worktree-isolated-codex-dispatch.md), [v1.43.7 cross-repo dispatch](../plans/v1.43.7-codex-dispatch-cross-repo.md)

## Purpose and ownership

The dispatcher translates a tracked spec or bug into an **isolated Codex implementation run** with durable local evidence, scoped changes, a guarded Git landing process, and metrics. It is not a general-purpose remote shell, a production deployment controller, or an autonomous merge-to-main service.

`start --agent codex|agy` picks the worker. `codex` (the default) runs `codex exec`; `agy` runs the `agy` CLI headless (`K3DM_AGY_BIN`, default `agy`) with `--sandbox`, the task worktree and the run state directory added, and the model checked against `agy models`. `--network` is rejected with `--agent agy`, and `resume` of an `agy` task does not take `--model`. The ledger `start` event records the agent and the worker vendor (`openai` for codex, `google` for agy).

The operator/Claude chooses the spec, reviews work and authorizes landing. Codex edits its own task worktree but does **not** commit or push. Landing, independent verification, live verification and release promotion remain separate lifecycle stages. These trust boundaries are as important as parallelism.

## Component and data-flow diagram

```mermaid
flowchart TD
    Operator["Operator / Claude coordinator"] -->|"make codex-dispatch SPEC=..."| Make["Makefile wrappers"]
    Spec["Tracked, pushed spec or bug<br/>## Files scope + tests"] --> Dispatch["bin/k3dm-codex-dispatch"]
    Make --> Dispatch
    Dispatch --> Preflight{"Branch, spec, scope,<br/>base and capacity preflight"}
    Preflight -->|refuse| Refusal["Refusal / diagnostics"]
    Preflight -->|pass| Worktree["Git task worktree<br/>task/version/slug"]
    Preflight --> RunDir["Private run directory<br/>prompt, state, logs, markers"]
    RunDir --> Worker["Detached Codex CLI<br/>workspace-write"]
    Worktree --> Worker
    Worker -->|"edited files"| Worktree
    Worker -->|"exit + output"| RunDir
    Dispatch --> Ledger["Append-only local ledger.jsonl"]
    Worker --> Status["codex-status / review"]
    RunDir --> Status
    Status --> Review["Claude / operator review<br/>commit in task branch"]
    Review --> Land["codex-land<br/>serialized landing lock"]
    Worktree --> Land
    Land --> Gates{"Scope, target-ref,<br/>rebase + tests"}
    Gates -->|refuse| Refusal
    Gates -->|pass| Release["Fast-forward release / target branch"]
    Land --> Ledger
    Release --> Push["Operator / supported wrapper push"]
    Release --> Verify["Independent verification<br/>live evidence if required"]
    Verify --> Ledger
    Ledger --> Metrics["bin/k3dm-dispatch-metrics"]
    Metrics --> Prom["Hub Pushgateway / Prometheus"]
    Prom --> Grafana["Grafana Agent Dispatch"]
```

This diagram separates the local **worker and ledger data plane** from the Git **integration control plane**. The Pushgateway path is telemetry, not authorization.

## Task isolation and persistent state

```text
~/.local/share/k3d-manager/worktrees/        # K3DM_WORKTREE_ROOT override
├── ledger.jsonl                             # append-only dispatch lifecycle
└── v1.43.9/
    ├── example/                             # isolated Git worktree
    │   └── branch task/v1.43.9/example
    └── example.run/                         # private run/evidence folder
        ├── prompt.md
        ├── codex.log
        ├── supervisor.log
        ├── last-message.md
        ├── start / pid / exit / codex-exit-ts
        └── state/                            # jobs, run, logs, tmp, port cache
```

The dispatcher supplies per-task `K3DM_REPO_ROOT`, `K3DM_JOB_DIR`, `K3DM_RUN_DIR`, `K3DM_STATE_DIR`, `K3DM_LOG_DIR`, `K3DM_TMP_ROOT`, `K3DM_PORT_CACHE_DIR` and `TMPDIR`. This keeps transient task state away from the live webhook and other tasks; it **does not** isolate CPU, RAM, network or all host resources. Network-enabled tasks have an additional exclusive scheduling restriction; normal tasks may overlap. A detached supervisor records start and exit markers so loss of the initiating shell does not itself imply task failure.

## End-to-end lifecycle

```mermaid
sequenceDiagram
    actor Captain as Operator / Claude
    participant D as k3dm-codex-dispatch
    participant Git as Git release/target branch
    participant W as Task worktree
    participant C as Codex process
    participant L as Local ledger
    participant M as Metrics / Grafana

    Captain->>D: start --spec tracked-file
    D->>Git: Fetch/validate pushed base, spec and scope
    alt Invalid branch, spec or scope
        D-->>Captain: Refuse and explain
    else Allowed
        D->>W: Create task branch and isolated working tree
        D->>L: Record start/dispatch
        D->>C: Launch detached run with isolated state
        C->>W: Edit only authorized paths
        C-->>D: Write terminal markers and output
        D->>L: Record codex_exit
        Captain->>D: status / review / optional resume
        Captain->>W: Verify and commit (Codex does not commit)
        Captain->>D: land --slug --test
        D->>Git: Recheck target and rebase task
        D->>W: Enforce frozen Files scope and run integration tests
        alt Rebase, scope or test fails
            D->>L: Record land_refused
            D-->>Captain: Keep task worktree for correction
        else Gates pass
            D->>Git: Fast-forward local release/target
            D->>L: Record land
            Captain->>Git: Push to origin
            Captain->>D: Record independent verify result
            D->>L: Append verification evidence
        end
        L->>M: Export bounded lifecycle metrics
    end
```

### States and authoritative evidence

| Stage | Source of truth | What it proves / does not prove |
|---|---|---|
| Dispatch accepted | Run directory + `start` ledger event | Task initialized; not implemented |
| Worker running / exited | `start`, `pid`, `exit`, `codex-exit-ts`, `supervisor.log` | Runtime outcome; zero exit does **not** imply accepted code |
| Review and scope | Frozen spec `## Files`, Git diff, required tests | Constrained implementation; not automatically live-verified |
| Landing | Git target SHA, `land` or `land_refused` event | Integrated code passed landing gates; may be awaiting push/review |
| Independent verification | `verify` event and verifier evidence | Review status; does not imply live verification |
| Operational evidence | Spec live-evidence metadata | Live verification only if required evidence is present and valid |
| Delivery dashboard | Aggregated `ledger.jsonl` / metrics | Observability with explicit unknown/coverage states, not authorization |

### Subcommands

The usage text in `bin/k3dm-codex-dispatch` (`_dispatch_usage`) lists these subcommands:

| Subcommand | Purpose |
|---|---|
| `start` | Create the isolated worktree and run, then start the worker (`--agent codex\|agy`, `--model`, `--network`, `--repo`/`--branch` for another repository, `--allow-overlap`) |
| `status [SLUG]` | Show run state |
| `stalled [--live]` | List runs that look stalled |
| `open [--version] [--project] [--count]` | List open dispatches (running, or exited and not landed); `--count` prints the number |
| `land` | Land a reviewed task under the landing gates; needs `--test CMD` or `--no-test` |
| `resume` | Send a follow-up prompt to an exited worker, with a stated reason |
| `handoff` | Record an acting coordinator change (telemetry only) |
| `verify` | Record an independent verification result (`pass` or `fail`) with evidence |
| `intervention` | Record an operator intervention with its reason |
| `abandon` | Abandon a run (needs `--yes`) |
| `close` | Close a landed or abandoned run, optionally removing it (`--remove`, `--yes`) |
| `prune` | Prune finished runs; removal needs `--yes` |
| `usage-backfill` | Backfill `codex_usage` ledger events from run logs that have a session id |
| `release-merged` | Record that a release PR merged (`--version`, `--pr`, `--merged-at`) |
| `gate-status` | Show the gate state of a task (`--json`, `--as-of`) |
| `mark` | Record a verification ladder state: `--state offline_tested\|deployed\|live_verified` with `--sha` (a commit of the task repository), `--evidence FILE` and `--by NAME`; `deployed` and `live_verified` evidence needs `artifact`, `environment` and `command` header lines, `rc: 0` and non-empty output after a `---` line |
| `gate-record` | Append a gate event (`--event EVENT` plus event-specific flags) |
| `gate-coverage-start` | Record where gate coverage begins |
| `link` | Link a task to a parent with a role (`build`, `review` or `verify`) |
| `combine` | Record the result of combining parts of a parent task |
| `schedule-metrics` | Request a metrics export (a lock plus a pending marker keep concurrent requests from overlapping) |

## Landing safety and concurrency

```mermaid
flowchart TD
    A["Completed Codex work + reviewed commit"] --> B{"Exclusive landing lock available?"}
    B -->|No| Wait["Wait / refuse without altering release"]
    B -->|Yes| C{"Clean target checkout<br/>and origin aligned?"}
    C -->|No| Reject["land_refused + preserve worktree"]
    C -->|Yes| D{"Base ancestry valid?"}
    D -->|rewritten target| Reject
    D -->|forward-only target movement| E["Rebase task on current target"]
    D -->|unchanged| E
    E --> F{"Frozen Files scope and<br/>memory-bank exclusion pass?"}
    F -->|No| Reject
    F -->|Yes| G["Run requested integration tests"]
    G -->|Fail| Reject
    G -->|Pass| H{"Target unchanged since rebase?"}
    H -->|No| Reject
    H -->|Yes| I["Fast-forward local target"]
    I --> J["Record landing; push separately"]
    J --> K["Independent review / live checks"]
```

Landing is serialized even though implementation may be parallel. It rechecks the actual target ref to prevent force-push/rewrite or intervening commits from silently invalidating review. `--allow-out-of-scope` is an explicit, reviewed exception, not the normal route. Instruction and hook files need the separate `--allow-instruction-files` flag because later agent sessions read or execute them. `memory-bank/**` remains prohibited in task changes. This process does **not** create or merge a PR into `main` or deploy Hostinger.

## Other repositories

With `REPO` and `BRANCH`, the spec remains in the k3d-manager release branch, while the implementation worktree, task branch and landing target belong to a separately pushed work-repository branch. The run folder persists work-repo, target, base and a frozen spec snapshot. Every lifecycle ledger event carries the work-repo identity; legacy task records without those fields retain their historical k3d-manager behavior. The same target movement, scope, and independent test gates apply.

## Operator commands and failure recovery

See the operator guide for exact usage and preconditions:

```bash
make codex-dispatch SPEC=docs/plans/<spec>.md
make codex-status
make codex-resume SLUG=<slug> PROMPT=/path/to/follow-up.md
make codex-land SLUG=<slug> TEST="bats scripts/tests/bin/codex_dispatch.bats"
make codex-land-pending SLUG=<slug> TEST="bats scripts/tests/bin/codex_dispatch.bats"
make codex-prune
make dispatch-metrics DRY_RUN=1
```

`codex-land-pending` is an explicitly documented operator escape hatch when Claude is unavailable: it requires a successfully exited worker and clean/synchronized checkout, lands and pushes, records **Claude review pending**, but does not mark the task verified. Do not conflate it with authorization to run a live `platform-ops`, `appsets-reapply`, or webhook restart.

Coordinator attribution is append-only telemetry. `start --primary-coordinator VENDOR/MODEL`
records the first primary identity and provenance independently from `worker_identity`; omission
records `unknown`. `handoff --acting-coordinator VENDOR/MODEL --reason REASON` adds a timestamped
acting identity without replacing the primary. Supported reasons are `quota_exhausted`, `manual`,
`unavailable`, `scheduled`, `other`, and `unknown`; quota exhaustion must be explicitly declared or
runtime-reported. `land` records a separately supplied landing actor, and
`codex-land-pending` records `review_pending` in addition to landing metadata. None of these events
is a verifier event. Legacy ledger events remain readable with unknown attribution.

Coordinator cost is blank without a distinct measured source; an explicitly measured zero is
exported as numeric zero. Worker token or API-equivalent spend is never used as coordinator cost.
Aggregate handoff counters use only the
bounded reason label. Vendor labels use a finite normalized set and model labels use a finite
allowlist (`other` for valid but unlisted models); per-task identity labels use validated
repository/task labels under the existing capped task-series contract. Prompts, transcripts and
session IDs are not added.

In an outage or quota-limited handoff, first inspect status, run directory, ledger and Git refs. Do not re-dispatch blindly, discard a worktree, force a target branch, weaken tests, or mark tasks verified from a Codex zero exit. Record any independent reviewer and live evidence before advancing release-readiness status.

## Operational and security limitations

- The execution isolation boundary is a Git worktree plus scoped writable runtime state; host CPU/memory and some dependencies remain shared.
- A `## Files` whitelist is enforced at landing, not an absolute prevention of unsafe commands while the worker runs; sandbox and tool permissions remain necessary.
- The ledger is local and append-only; out-of-band `codex exec` sessions are not automatically complete dispatcher events. Source coverage and `unknown` need to remain visible.
- The metrics path can lag a worker; a Grafana panel is a derived view, not a source of Git truth.
- Detached worker survival after terminal disconnection is not equivalent to survival after host restart, quota rejection, or process termination.
- As of this architecture version, this dispatcher operates on a local host; proposed M5/M4/M2 Git-backed distributed scheduling is **future planned work**, not an existing feature of `k3dm-codex-dispatch`.

## Architecture maintenance

Update this page when dispatcher lifecycle, scope gates, ledger schema, cross-repo targeting, pending landing, or metric semantics change. Keep the operator guide focused on commands and troubleshooting; keep acceptance and change history in the versioned `docs/plans` specifications. Ensure architecture diagrams continue to describe **implemented** behavior rather than proposals.
