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
