# Operator waiting queue

Run `bin/k3dm-waiting` to see items grouped under CI, dispatches, and PRs. Each waiting row says what action to take:

- CI lists failed newest check runs on the newest release branch from `git ls-remote`.
- Dispatches lists exited worker tasks that have not been landed or abandoned; review and verify roles are excluded.
- PRs lists open, non-draft release PRs from each repository in `scripts/etc/projects.list`.

Use `--json` for machine-readable items. `--offline` skips remote CI and PR sources and reports both as `skipped`.
`--branch k3d-manager-vX.Y.Z` selects a particular release branch for CI. The branch must exist on origin.

Run `bin/k3dm-waiting --notify-ci-red` to notify Slack about a red release head. The head SHA is deduplicated, and a
failed Slack send is retried on the next invocation. This command checks CI only; it does not schedule itself.
`K3DM_WAITING_NOTIFY_BIN` can select a test or alternate notifier. Notification state lives in
`${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/waiting/ci-red.json`.

If a source cannot be read, the queue shows `unknown` for that source with only the error class. This tool does not
edit repositories, dispatches, pull requests, or the operator's tmux configuration.

## Facts per repo

`bin/k3dm-trex-projects` adds a `projects` array to the `t-rex/v1` source document. Each row reports the latest version and release tag, the corresponding commit, CI state, configured deployment places, and promote checks. The collector reads GitHub facts from each local clone's `origin`; repositories without a usable GitHub origin are reported as unknown.

`bin/k3dm-trex-usage` prints token usage facts as a JSON list. The `t-rex/v1` source runs it with an 8-second limit and adds `usage.limits` for the 5-hour and weekly windows, plus `usage.coordinator` with today's totals by model. Dispatch items may include `tokens` with the worker's model and task totals; waiting dispatch items do not. Limit and coordinator values use explicit `no_data`, `old`, and `reset` states when their values cannot be shown safely.

Dispatch items may also include `exchange`, the last three rounds of brief excerpts from Claude's prompts and the agent's replies. Each round has a `round` number, `who` (`claude` or `agent`), `state` (`ok`, `working`, `none`, or `unknown`), and `text` and `ts` values that are null unless the excerpt is readable. Text is taken from the task's prompt and answer files, scrubbed, and capped at 240 characters. Other item types do not have this field.

The command caches remote answers under the k3d-manager state directory. Run it with `--offline` to use only cached answers. `hub-ref` places follow the cached remote refs; the configured `demo-host` place is read from the kgi-vm at most once every ten minutes. Promote state combines CI, finished build dispatches, and open P0/P1 bugs.

Each failed step has `why`: `what` names the failure, `ts` is its time, `text` is a fixed explanation when available, and `lines` holds up to six scrubbed log lines.
`recognised` says whether a known failure pattern matched. `read: ok` means the source was read, `unknown` means it could not be read, and `none` means no log applies.
The cache stores only these scrubbed hints and never stores a log body.

Each repo also reports the selected dispatch task and its plan, review, approval, code, build, promote, deploy, and live steps. A step is `unknown` when its evidence is missing, unreadable, invalid, or cannot be checked from this local clone; `waiting` means the plan explicitly awaits an operator decision or promotion is ready for the operator.

Each repo also reports `bugs`: open P0/P1 files with age, waiting word, and fix state; `more` counts additional urgent bugs beyond the 30 shown, and `no_priority` counts open files without a valid priority. `resolved` lists closed P0/P1 bugs whose build landed in the last day. `read` and `resolved_read` are `unknown` when their source could not be read.

## Questions asked in chat

Record an open question with `bin/k3dm-question add --project PROJECT --title TEXT [--suggest TEXT] [--why TEXT]`, list
questions with `bin/k3dm-question list` (or `list --json`), and remove one after it is answered with
`bin/k3dm-question close ID`. Questions are kept in
`${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/waiting/questions.json`. Answers are never stored. Secrets must not be
put in a question; credential-shaped text is filtered as a safeguard.
