# Changelog

## [Unreleased]

## [1.52.2] - 2027-01-02

**Summary:** Four bug fixes: a refresh no longer breaks the shop, the Argo CD scan tells its result, the end of a critical alert comes after minutes, and the embedding counter loses no counts.

### Fixed
- A refresh of a cluster keeps the labels of a namespace that exists already. Before, it removed the mesh label of the shop, and products, orders and basket failed until three services were restarted.
- The nightly scan of Argo CD tells its result: an alert comes when the newest version removes serious CVEs, or when no scan has succeeded for 36 hours. Before, its mails were never sent. The job no longer holds a mail or PagerDuty key and no longer downloads `kubectl`. A broken report ends the job.
- The end of a critical alert is told after about 5 minutes, not after up to 2 hours. It works after `make alertmanager-config` on the hub, and with `CONTEXT=ubuntu-hostinger` for Hostinger.
- The counter of the embedding requests keeps its counts while its database is busy. Before, it stopped for five minutes and lost them.

## [1.52.1] - 2027-01-01

**Summary:** Bug fixes and hardening: critical alerts also reach the mailbox and a private Slack, Hostinger tells when the hub is dead, a protected project is built in a closed copy, and a build starts only after a plain yes to exactly its checks.

### Security
- Before a commit or test run in the closed copy of a protected project, ignored files are deleted and its tools come back from the registered checkout with a checked sha256.
- A worker for a project on `projects-isolated.list` gets a copy with only the newest commit and cannot read the other files of the operator; a test with the real sandbox comes before each start.
- A new fixable bug in a system library (glibc, OpenSSL, musl) sends one message for each image; the known list stays silent.
- The document search database (pgvector) can no longer gain more rights through a setuid program.
- A new plan, bug, issue or idea of a private project is refused here and belongs in that project's own repository.
- A build starts only after the operator says yes to exactly these checks.

### Added
- `make alertmanager-config CONTEXT=ubuntu-hostinger` brings the alert settings to Hostinger too, so a critical alert there also reaches the mailbox; the Slack address stays on the hub.
- When the hub is dead, or runs but its alerts do not get out, Hostinger sends an e-mail after about 20 minutes and a text message after about 35. The operator installs it with `make install-hub-heartbeat` on the hub and `make hub-watch`.
- The hub loads validated Prometheus probes and rules from its private monitoring overlay; an alert warns when its loaded marker is absent.

### Changed
- The machine setup of the hub and the worker no longer installs `azure-cli`.
- A critical alert goes to the text message, the mailbox and the private Slack; before, only to the text message.
- Urgent alerts reach the SMS gateway after 30 seconds and the operator's private Slack conversation when its Hub-only Vault webhook is configured; other critical alerts keep their five-minute wait.
- The Window list of the agent dashboards starts with `1d`, `7d` and `30d`; they no longer stand between small versions.
- A roadmap-only push runs the focused Remote Login sentence check instead of the full web console SSH test suite.

### Fixed
- The hub no longer opens the local Argo CD address by itself; use the public name. A sandbox renews the certificate of its local address when less than 10 days are left.
- `make platform-ops` also updates the Keycloak password job where it is installed, and reports a failed look, apply or Vault role as an error.
- The OrbStack update alert and provider guide name the guarded hub upgrade command.
- Making, listing and deleting a vCluster always names the host cluster that was checked, never another one that happens to be active; without a known host cluster nothing is deleted.
- Hermes calls the webhook down only when it really gives no answer. A late health report has its own message, and no restart is offered while the webhook answers. A health report over 60 seconds leaves a log line with the time of each part.
- After a restart or `/clear`, a session records its name again and says when nobody listens to the message board for it.
- The terminal test of the hub promote gives a slow computer 60 seconds instead of 10, and says why when it stops a program.

## [1.52.0] - 2026-12-29

**Summary:** Five plans and the rest of three older ones: bug counts in Slack that say what they counted, a second Mac that runs our tests, a CVE check that notices when a repaired hole comes back, a recovery drill that runs by itself, reviews by Fable with a money limit, and one page for recent decisions.

### Security
- **Password jobs keep secrets out of program arguments.** The monthly jobs for Grafana, Keycloak and Argo CD and their notices hand secrets over by file or standard input; the Argo CD job stops when the new password hash is empty. Writes to Vault from a Mac do the same, and keep them out of the environment and the shell trace too.
- **A repaired CVE that comes back is noticed.** The daily scan remembers each confirmed fix per service and sends one Slack message for each result and each return.

### Added
- **Tests on the M2.** `make remote-test FILES="..."` runs Python and listed bats files in a sealed container on the second Mac, or here when the M2 cannot; `FAULTS=` also runs them against planted faults and says which ones the tests notice (`docs/howto/remote-test.md`).
- **Patch timeline.** The CVE dashboard shows when a CVE was found, when a fix was first seen and when ours was live, and lists fixed CVEs that are back.
- **Recovery drill without a person.** Schedules for the M2 (each Sunday at 05:00) and for publishing from the M4 (daily at 09:00): `make dr-drill-schedule`, `make dr-drill-publish-schedule`. One drill at a time, and a publish step that can be repeated.
- **Reviews by Fable on the API credit.** `bin/k3dm-fable-review` runs them one at a time, with a limit for each review and each day (`docs/howto/fable-review.md`).
- **Decision digest.** `make decision-digest` lists recent approvals, landings and what waits for the operator. Read-only.
- **Gemini embedding use.** The VectorDB dashboard shows today's requests, cache hits, outcomes and the age of the counter. Counting is local and best effort; a daily limit is shown when one is set.

### Changed
- **Bug counts in Slack.** A question that our own rules read completely gets its number at once. Free wording and Chinese go through the model, which only names the filters: release, priority and state are compared with the words of the question, and in doubt there is no number. The answer says what was counted and links the documents. Other questions become a document search with a clear note.
- **Alerts and other texts that Hermes sends by itself come in English;** `K3DM_HERMES_LANGUAGE` (`en`, `zh-TW`, `zh-CN`) changes that. `/ask` answers in the language of the question, as before.

### Fixed
- The Keycloak password job counts a failed write of the old value as a failed rollback, so the alert is sent.
- A bug question in Slack that repeats an agent name many times is answered at once.
- `--help` of the webhook and of the VectorDB publisher starts nothing; a second webhook start names the occupied port and leaves the jobs alone.
- A webhook command that runs out of time ends with all its child processes, and its temporary output file is removed.

## [1.51.2] - 2026-12-26

**Summary:** We closed all open P2 bug batches: a deploy, a landing, a drill or a move of secrets that goes wrong now stops before it does harm, and says so. Hermes sends its texts with iMessage, and only by day.

### Security
- **One command renews the webhook token everywhere.** `make rotate-webhook-token` renews all four places, the cluster included, and names the place that failed. Before, Alertmanager kept the old token and every alert analysis was refused.
- **A broken connection writes no secret.** `make machine-setup FROM=<old Mac>` checks the whole transfer before the first item goes to the Keychain. Both Macs need v1.51.2.
- **Tests of a landing cannot reach a cluster.** They run without a kubeconfig, and under the tripwire when the task has it.
- **wrangler has one fixed version** from a lock file, in the deploy workflow and on the Macs. Before, `npx` took the newest one while it held the Cloudflare token.

### Added
- **An e-mail when the webhook refuses the alerts,** so that a dead alert path is noticed.
- `make install-prometheus-auth-proxy` installs that LaunchAgent alone.

### Changed
- **Hermes texts.** They go out with iMessage from the hub, never between 11 PM and 7 AM; what is still open is texted at 7 AM. A repair offer gives one text and one reminder after 4 hours. A text that failed is tried again, and Slack says when texts do not work or the limit of the day is reached. The Gmail way and its Keychain items are gone. Slack posts are unchanged.
- **Alert analysis asks gemini first,** with its key from the Keychain; agy is second.
- After `/clear`, each agent session gets its own handoff.

### Fixed
- **Hub deploy:** it stops at a locked Keychain before anything changes; each step uses the promoted commit; a dry run of `make up` leaves the hub's monitoring and platform settings alone.
- **Cluster jobs in Slack:** one short sentence with the job id, without raw output or a traceback. An upgrade does not start beside another cluster job. The cleanup of a stale sandbox is a job of its own.
- **Bug questions in Slack:** "list the bugs of v1.51.1" gives the exact list. Hermes offers the repair of the signing key only when nothing but this key is missing.
- **Dispatcher:** `prune` works after the release branches are gone; a folder in the file list covers its files; a commit of the coordinator is no longer blamed on the agent. `prune` keeps a task when Git cannot compare its commits.
- **Recovery drill:** a cluster that stays after the teardown is an error, and so is a teardown that cannot be checked because Docker is away; a failed publish of the numbers can be repeated; the how-to makes a key that the restore accepts.
- **Monitoring:** `HubVmMemoryLow` watches only the hub; the bug dashboard opens with data and follows the lowest open release.
- **Macs:** one helper gives the short host name on every Mac; machine setup accepts an `agy` that Homebrew did not install; `find-similar-docs` asks the hub when there is no local way to the index; the battery watch reads macOS 27.3.
- `bin/ldap-bulk-import` uses the namespace `identity` by default.
- The nightly test of the web console no longer looks at the real service.

## [1.51.1] - 2026-12-24

Bug-fix release: the first four P2 bug batches, security first. By operator decision it also carries small additions that were already on the branch.

### Security
- **Workers start without the operator's login data.** Codex and agy workers, landing tests and the fast gate run through `bin/k3dm-clean-env`, which passes a short list of names and drops credential-shaped ones. zsh workers read start files of the repository, not the operator's. Checked live with both workers.
- **No secrets in program arguments.** Keycloak, `cluster-up`, Vault seeding, the shopping cart, observability, e2e, status, the webhook, Keychain writes and the ArgoCD login hand tokens and passwords over by standard input or files, because other programs on the Mac can read arguments. The Secret builder does the same for base64 values.
- **Secret argument check.** A commit that puts a secret variable into a program argument is refused; the places still open are in a list, each with its bug.
- Log redaction also hides a token that directly follows an escaped line break or tab, a colour code or a URL code.
- `/ask` reads path words the way bash does, for `=`, control characters, braces and here-documents.
- Dispatched Codex workers ignore saved rules and never ask to leave the sandbox.

### Added
- **Throwaway vCluster.** `make vcluster-up` and `make vcluster-down` run a disposable vCluster on its own k3d host, apart from the hub. NetworkPolicy resources inside it are enforced.
- **Claude sessions on the Agent Cost dashboard.** One line for each session of the last 7 days: name, project, model, tokens, cost and last activity. Claude Opus 4.8 has a price.
- Start dispatches from a private project repository using `--spec PROJECT:PATH`.
- `bin/k3dm-test-lock`: one heavy test run at a time on a Mac, with a wait of at most 30 minutes.
- `make process-size`: a monthly report on the size of the rules and the cost of each landed plan and pull request.

### Changed
- **tw-stock-demo hub removal.** Keep its ApplicationSet under `disabled/` and stop bootstrap from seeding its Vault credentials; the demo can be installed again by restoring the ApplicationSet and bootstrap seed after arranging private repository access.

### Fixed
- `status`, `stalled` and `open --count` account for running tasks and linked reviews across version folders.
- The land guard also covers the memory bank, the rules, session-start scripts and renamed files.
- The Hostinger frontend forward restarts when it listens but does not answer, and an edge refresh no longer writes ArgoCD and Keycloak forward scripts that exit at start.
- `make hub-deploy` stops under an old bash before it changes anything.
- The CVE record cleanup keeps the newest records.
- The agy quota comes from `agy usage --json`.
- The test lock no longer hangs on a command with many backslashes in an open quote, and hides such a quoted value whole (`docs/bugs/2026-12-24-test-lock-cleaner-slow-on-backslashes.md`).
- Release review: workers no longer get webhook addresses, age identities or kubeconfig paths; the argument check finds `$secret_key` and three more command forms; the Prometheus rotation stops when Vault refuses the new password (`docs/issues/2026-12-24-release-v1.51.1-neon-review.md`).

## [1.51.0] - 2026-12-20

### Security
- **Argo CD on the hub is v3.5.13** (chart 10.10.5), installed by a repaired `make argocd-upgrade`. The command looks for fields owned by another program before it changes anything, repairs a release that Helm left as failed, and `DRY_RUN=1` now really reads the cluster.
- **App clusters no longer get an Argo CD that nothing uses.** The hub's Argo CD manages them; the `platform-helm` ApplicationSet is removed.
- **The hub reaches the Hostinger k3s API through the ssh tunnel** instead of its public port 6443.
- **Admin commands run only as slash commands.** The same words sent to the events endpoint are refused.
- **Open P0 and P1 bugs are raised** at every Claude session start and once a day in Slack (P0 from one day old, P1 from three). `K3DM_HERMES_URGENT_BUGS_ENABLED=0` turns the Slack reminder off.
- Allow sandboxed Codex login refresh and safely persist refreshed credentials under Codex's lock.

### Added
- **Promote requests from a cloud session.** A cloud session can ask the hub to promote a commit; the promote authority checks it read-only and Slack shows a card with Approve and Deny.
- **Applied CVE fixes are checked against a full scan of the deployed digest**, and the result is shown on the CVE dashboard and in the notice: a healthy rollout no longer counts as a removed CVE by itself.
- **Data for the t-rex waiting page:** questions with stable ids, version, CI, place and promote state per repository, eight steps per repository, open and resolved urgent bugs, scrubbed reasons for a red step, tokens and limits, and the last short exchange of each task.
- Keep the public agent pages current with declared repository facts and approval-bound release publishing.

### Changed
- Validate roadmap Plans lines, staged plan membership and naming; derive plan dashboard releases from roadmap membership.
- The plans table rolls child plans up to their parent and reads the recorded intent approval.
- After a promote, `make hub-promote` names only the steps that the promoted change needs.
- `/ask` replies use Traditional Chinese as written in Taiwan by default, configurable with `K3DM_ASK_CHINESE_SCRIPT` (`zh-TW` or `zh-CN`); an explicit request in the question takes precedence.
- `/ask` thread context includes labelled earlier bot posts inside an untrusted-data fence, with per-post and total size limits.
- Web console capture kit: c8 adds, switches and removes its throwaway tunnel routes and DNS records itself through the Cloudflare API (version-checked writes, exact connector reload wait, pre-checks before sshd, cleanup on every exit); `stage` keeps its root-driver line in the scratch directory and `collect` offers filtered browser round files.

### Fixed
- A webhook child that ignores SIGTERM can no longer block every later `/ask`: the wait is bounded and ends with SIGKILL for its process group; a timed-out call returns 124.
- `/ask` accepts the shell prelude and quote form of Claude Code 2.1.347 and 2.1.348.
- `make hub-rollback` reads promotion tags from its own refs, so a fetch by another program cannot change its answer.
- The web console check and the capture kit accept how OpenSSH 10.6 prints its settings.
- The fast gate no longer runs unrelated suites for docs-only pushes.
- Tests: coreutils on every test machine, and the paper-cut timing budget follows the speed of the machine.

## [1.50.0] - 2026-12-14

- Add admin-only Slack phone notes, a validated laptop pull, optional fixed-text popup notices, and bounded t-rex paper-cut display items for the paper-cut loop.

### Security
- App-cluster Vault login switches now time out cluster calls, reject unknown auth modes, and warn when token cancellation or Kubernetes-mode cleanup checks fail.
- App-cluster Vault refresh now provisions a capability-checked limited orphan token, protects token handling from shell tracing, verifies secret refreshes, and retries failover after reconciliation errors.
- **Hermes approvals are bound to the offer that was shown.** A button pressed after its offer expired, after the readings or the Hermes revision changed, or after the fault cleared and returned is refused; before, a pre-approval re-sample renewed the offer and the checks passed. High-impact repairs (r5, r6, r9, r10) also stop accepting a button 12 hours after the first offer.

- **Hostinger and the hub can no longer be torn down from Slack.** Those commands are refused on every Slack path and name the console command to use; sandbox teardown still works. Every Slack lifecycle attempt that reaches the webhook is recorded with who sent it. The Slack preview option is removed
- **`/ask` can read the Vault seal status again.** The wrapper allows exactly one command, the seal-status read its instructions name, when it is run as written and on its own; every other `--raw` path, altered spelling, chain or wrapper is still refused (P2).
- **A fresh sandbox Vault gets its own random payment encryption key** instead of a fixed value published in this repo; setup stops rather than writing a malformed key, the key never appears in output or xtrace, and an existing key is kept. Two docs had credential values redacted (P2).

### Added
- Weekly paper-cut grouping, 90-day retention, and private repeat-offender drafts.
- **Paper-cut capture hook and local list.** Watched command failures and refusal markers are stored as validated, schema-only records outside the checkout; `bin/k3dm-papercut list` reads them without creating the store.
- **Dispatch paper-cut harvest and `log-papercut` skill.** Codex worker reports store only the number of listed snags and a report pointer; fixed-word skill entries capture snags at the moment they happen.
- `make vault-watchdog-on`, `vault-watchdog-off` and `vault-watchdog-status` turn the hub's Vault failover watchdog on or off and show its last result; refused on every Mac but the hub.

- Add private bug-draft intake and an operator command to review and promote drafts.
- Draft a private bug doc when an alert fires long enough or recurs, and link it from analyze notifications.
- Add architecture `covers:` checks and a weekly Hermes docs drift digest.
- Wire bounded, read-only incident evidence capture into Hermes reachability polling.

### Fixed

- **Hermes saves evidence for every outage.** It now notices when an outage ends, so later outages are captured too instead of stopping after three.
- **Outage evidence names the likely causes.** A capture now checks the failing sites' own services, the app cluster's API and how many apps are not ready, then lists likely causes by fixed rules and every check that could not run.
- **A site stuck in a redirect loop counts as down.** Hermes now records what each public site answers (a page, a login, a redirect, a loop), raises its own alert for a loop that lasts ten minutes, and shows every site's answer on the Hermes dashboard.
- The dispatch dashboard update does its shared work once per run instead of once per time window and release: the same numbers for about a sixth of the processor time.
- **CI Actions now pin full commits, checkout credentials are not persisted, and test jobs no longer receive the Copilot token or install its CLI.**
- Scheduled Hermes captures find `lsof` by its full path, so the tunnel's health is read instead of reported as unknown.
- Finished limited Vault calls now cancel their timer immediately, including when the timer ignores TERM.
- Agent Activity now shows a single remainder bar for repo totals and omits the unnamed category series from Codex sessions by mode.
- Vault root-token and unseal-key Secret writes and unseal requests now pass values through stdin without exposing them in process arguments or traces.
- Sandbox Vault seeding now stops on unreadable target or source keys instead of overwriting them or creating fallback values.
- **A repair is recorded before it runs, so a failed save or a crash cannot run it twice.**
- **Hermes no longer says 'resolved' and withdraws a repair whose fault is still there.** Offers end when their readings change, repairs that qualify on their own are offered without an incident, and a failed message is composed again from current state.
- **Hermes reports a full public outage as an outage.** The public check asked each address in turn and ran out of time when none answered, so it read `unknown`; it now asks all of them at once.
- **Tests:** the ask-docs date-mode test no longer fails on a release branch whose name contains `0.`.

## [1.49.0] - 2026-12-10

### Security

- **`/ask` agents get a read-only, hub-only kubeconfig** (P1). Every `/ask` agent runs kubectl through a dedicated read-only credential limited to the hub cluster; write verbs are refused by RBAC, not only by the text filter. Live-verified 2026-12-10.
- **`/ask` shell sandbox denies by default** (P1). Only the API port, the kube cache and system programs are reachable; the command-position first filter refuses respelled interpreters.
- **`/ask` codex network is limited to a per-job proxy** that allows only `chatgpt.com` (P1). Live-verified 2026-12-10.
- **`/ask` agent children get an allowlisted environment** and never inherit the webhook's secrets (P1).
- **One command log for every `/ask` command**; claude is confined to its tools and `docs/issues` writes, with no hooks (P1).
- `/ask` claude can run checked commands again (Claude Code's shell prelude is unwrapped before the scope check, P2); refusals are recorded in the job directory; `kubectl --show-labels` is allowed; job context is included only when asked.
- Slack `/ask` stays read-only by design (operator decision 2026-12-10): fix questions get a `/k3dm` command to run, never an action.

### Added

- Add a read-only hub component inventory report and bounded Pushgateway metrics for desired, installed and running versions.
- **Read-only hub host status.** `bin/k3dm-host-status` and `make host-status` report Hermes, webhook, cloud bridge and Cloudflare tunnel states from launchd, marker and loopback health probes. JSON output is available with `--json PATH`; the command requires the hub role.
- **Skill usage metrics and dashboard.** Dispatch metrics include allowlisted skill invocations, installed-but-unused skills, and missed-skill opportunities, with a Grafana dashboard.
- Add read-only `diagnose-vault-status` cloud diagnostics for Vault health on the hub and Hostinger.
- **Quiet prior-art lookup.** `POST /api/v1/make` accepts `quiet: true` for `find-similar-docs` (with optional `FORMAT=json`): the lookup skips the make-job lock (two quiet slots), never posts to Slack, and its status returns up to 64 KB of output. Plan 3 child A0a.
- **m4 webhook forward** (`bin/hub-cutover`): a third hub forward, m4 `127.0.0.1:19443` → hub webhook `7443`, for the dispatcher's prior-art lookup. The manifest gains an optional `local_port` field and is validated in full before any change. The forward key's `permitopen` set is kept equal to the manifest. The forward is probed without a token for the webhook's exact `401` response. Rollback renames a forward it created instead of deleting it. Live after a promote plus `make hub-cutover-forwards`. (`v149-p3-a0b`)
- **Prior-art lookup client for m4** (`scripts/lib/prior_art_client.py`): `lookup()` asks the hub for ranked prior-art docs through a loopback forward and returns them, or a short named reason, within its time budget. It never raises, polls within the webhook's shared rate limit, and sends the reader token only to `127.0.0.1`. A CLI prints one JSON line. It needs the A0b forward (pending) for live use. (`v149-p3-a0c`)
- **Scheduled component inventory.** Hermes runs `bin/k3dm-component-inventory --push` every 6 h (`K3DM_HERMES_INVENTORY_ENABLED`, `K3DM_HERMES_INVENTORY_INTERVAL_MIN`), with a 120 s process-group timeout; `ComponentInventoryStale` fires after 12 h without a fresh observation. Plan 5 child A2.
- **Feature flags, first slice.** flagd on the ACG sandbox with an optional basket `envFrom`, a rollout health dashboard with a basket ServiceMonitor, and `bin/k3dm-flag set`, which records each flag change as git commit trailers.
- **Advisory prior-art lookup on every build dispatch**, with `corpus_indexed_at` on `find-similar-docs --json` rows and in the m4 client.
- `bin/k3dm-bug-review-fill` proposes the `Introducing change reviewed` field from git and the dispatch ledger; finished review dispatches close as reviewed, not failed.

### Fixed

- **hub-cutover verify after the old cluster is deleted:** `HUB_OLD_CLUSTER_DELETED=1 make hub-cutover-forwards` lets verification pass when the old hub's cluster was removed, but only after the old host shows no matching context, no k3d cluster and no container. Without the variable, a missing cluster still fails.
- **Webhook AI analysis.** Defaults to `gemini-4-neon-medium` now that Flash is retired; fallback or total failure logs one timestamped line and keeps failed candidates in result metadata.
- **CVE promoter signature gate.** The `app-cve-scan` CronJob verifies each candidate's cosign signature again (`COSIGN_VERIFY=1`); an `install-cosign` init container installs cosign v2.6.1 into `/tools` after checking its pinned SHA-256, because the scanner image has none.
- **tw-stock-demo ArgoCD diff.** Ignore Kubernetes defaulted fields on the Postgres StatefulSet's volume claim template so the app does not remain OutOfSync.
- **Host status webhook probe.** The webhook probe waits 15 s instead of 2 s, longer than the webhook's own 8 s per-backend smoke timeout, so a healthy webhook is no longer reported down.
- **Component inventory host rows.** Host rows are collected once each, the Cloudflare tunnel's running version is read from the running binary (`lsof`), and a failing row names its id.
- **Webhook make-job lock** is released when setup or thread start raises.
- **DR drill host guard** accepts the LocalHostName and leftover cluster prompts instead of refusing.
- **Dispatch intent gate** uses the start date, not the Filed date; `make lint-python` also lints untracked, non-ignored Python files.

## [1.48.0] - 2026-12-04

### Added

- **Cloud-bridge offline test diagnostics (`test-run-diagnostics`).** A cloud agent asks once and gets, in seconds, the last recorded `test-all` run: passed, failed or incomplete, its counts, missing stages and the failing BATS cases with short, redacted reasons. No test runs remotely, a request cannot choose a file or command, and no credential, home path or raw log reaches the `cloud-requests` branch.
- **Webhook job ledger.** Every webhook job's status goes through one writer. After a webhook restart, a job whose process still runs shows as `detached` and keeps blocking other cluster and make jobs until it ends or hits its timeout. A job whose process is gone shows as `lost` (not `failed`) with its start time, process and the next command to run. A cluster-changing request (`up`, `down`, `refresh`, `resume`) that names no cluster is refused with the list of clusters to choose from, whether it came from the API, a slash command or a thread command. No token or request text is recorded.
- **Coordinator activity analysis (`bin/k3dm-coord-activity`).** Reads Claude Code transcript structure (usage, model, timestamps; never message text) and reports aggregate token use per activity, so the question "does a bug sweep use the weekly quota slowly?" has numbers. Subagent entries get their own row.
- **Operator "waiting on you" queue (`bin/k3dm-waiting`).** One read-only list of what waits on the operator: a red release-branch CI head, exited-not-landed dispatches and PRs waiting to merge, each with the next step; `--json` for machines, `--offline` skips the network sources. `--notify-ci-red` sends one notice per red head commit. It never edits the operator's tmux setup.
- **Commit-email allowlist guard.** Pre-commit, pre-push and one CI step refuse a commit or push whose author, committer or tagger email is outside an allowlist (the operator's personal address, GitHub noreply and GitHub's web-merge address). Refusal only, no history rewrite.
- **Slack agent dispatch, hub records and route policy (plan 6, child A1).** Dispatch records, the runner role and route policy, Worker `s` ids and the Approve card blocks are in place on the hub. The Slack routes, parser and M4 runner (children A2, A3, B, C) are not in this release.

### Fixed

- **e2e results reach the hub again.** m2's publish-back SSH ran a login shell instead of the forced command, so results stopped arriving. Live-verified 2026-12-04.
- **Hub Grafana share links** pointed at `localhost:3000`; they now use the public Grafana URL. Live-verified 2026-12-04.
- **password-bundle enrolment works on age 1.4.** age 1.4.0 makes post-quantum hybrid keys by default, and the bundle refused every one. Enrolment now makes a classic X25519 `age1…` key and checks it before the Keychain write; hybrid keys are still refused (offline-tested on age 1.4.0 and 1.1.1, bash 5 and 3.2; live check pending a laptop re-enrolment).
- **Tests:** `hub_deploy.bats` no longer races its own background checkout for `index.lock`, nor fails when `TMPDIR` contains `cloud-bridge`; the commit-email pre-commit test stubs `_agent_lint` in CI; the p4b probe's launchd label has a hub classification, so release-branch CI is green.

## [1.47.0] - 2026-12-02

### Added

- **Cloud bridge Tier 2 e2e verification (`make-e2e-sandbox`).** Cloud sessions can now request Tier 2 e2e verification against the live ACG sandbox (`k3s-aws`) and Stripe project via the scoped `cloud-runner` token, gated by human operator approval via an interactive Slack card. Unattended runs authenticate headlessly from the Keychain without requiring a TTY, and ACG extend runs fail closed without deleting the sandbox (`ACG_EXTEND_NO_GHOST_RECOVERY`). Concurrent execution is guarded by the single make-job lock (HTTP 409) and the exclusive sandbox lock. See [`docs/howto/cloud-session-requests.md`](docs/howto/cloud-session-requests.md) and [`docs/architecture/cloud-bridge.md`](docs/architecture/cloud-bridge.md).
- **agy (Gemini) as a dispatch agent.** `make codex-dispatch ... --agent agy` runs a Gemini worker or blind reviewer through the same start, land and ledger flow as Codex. The default model is `gemini-4-neon-medium`, and models are read from `agy models` at runtime, so a retired id is never hardcoded. The k3dm Agent Dispatch dashboard gains an agent filter.
- **Per-agent session windows on the cost dashboards.** Each agent's 5-hour and 7-day used percent, read from local Codex rollouts and the statusline usage cache (no API call, no credential). Each quota source shows fresh, stale (over 2 h) or no source, instead of reading a missing source as 0.
- **One build dispatch per file.** `codex-dispatch start` refuses a build task that declares a file already declared by an open build dispatch, with a sorted list of the conflicting files. Review dispatches don't count.
- **tw-stock-demo on the hub.** An out-of-band project wired in through an ArgoCD ApplicationSet (pinned release, resources preserved on deletion), Vault-seeded Postgres passwords via ExternalSecrets, and a read-only Grafana datasource.
- **web-claude-bridge capture kit (`wcb-capture`).** A root driver with isolation, a read-only API collector, a browser recorder and supervisor, and a one-ID API with client-side resolution, used to capture the evidence for the bridge's security plans.

### Fixed

- **ACG auto-login handles the two-step sign-in form** (lib-foundation v0.5.14). The identifier-first Pluralsight form no longer stalls unattended credential refresh. Live-verified on the m5 hub, 2026-12-01.
- **Promote mover trusts only its own refs.** It fetches only release, `main` and `deploy/hub` heads plus its own witness tags; a check set with no success counts as "none", not green (an all-skipped run could pass before); an unconfirmed push closes the approval.
- **Promote approvals:** root can cancel a request; cancelled and never-approved expired records no longer use the 3-per-hour budget; closed records older than 30 days are pruned safely. Promote pushes skip the pre-push fast gate, and a local promote needs a successful check.
- **Machine-secrets transfer file v2.** Exports are framed with a header and a SHA-256 trailer, so a wrong passphrase or a damaged file is always refused before any record is read, and the file is kept.
- **Stale sandbox cleanup ignores an ambient `CONFIRM`.** Webhook previews pass `--dry-run` with a scrubbed environment.
- **e2e:** `e2e_verify_sandbox` stops at the first failed phase under the dispatcher; order rate limits relax only for the single e2e test client; the GHCR pull secret goes in via a stdin manifest, never argv.
- **Retired agy models.** Dispatch defaults and the Gemini helper move from the withdrawn Argon models to Neon (`gemini-4-neon-medium`, then `-low`, then `gemini-4-hydrogen-medium`); Neon and Carbon workers are named on the dashboards instead of `other`.

## [1.46.0] - 2026-11-27

### Added

- **Automated operator acceptance test harness.** Runs isolated offline acceptance scenarios covering metrics publication, the `k3dm-tests` dashboard, webhook job output, and cleanup isolation (`make test-operator-acceptance`, `bin/k3dm-operator-acceptance`). Evaluated in pytest via `make test-pytest` under a 30-second budget on macOS. See [`docs/guides/operator-acceptance.md`](docs/guides/operator-acceptance.md).
- **Opt-in live acceptance profile.** Validates the cloud request execution pipeline and live hub Grafana panel freshness with a read-only Grafana Viewer token and single-instance serialization (`make test-operator-acceptance-live PROFILE=k3dm-tests`). Generates local deduplicated bug drafts for contract failures. See [`docs/guides/operator-acceptance.md`](docs/guides/operator-acceptance.md).
- **Cloud-request Slack notification routing.** Routable cloud requests (`make-*`, `sandbox-up`, `sandbox-down`) can pass an optional `notify_route` alias (`--notify-route ALIAS`) mapped via `K3DM_SLACK_NOTIFICATION_ROUTES` / Keychain `k3dm-slack-notification-routes` (`make update-webhook-slack-routes`) so job notices stay in the aliased low-audience channel without spilling to default channels. See [`docs/howto/cloud-session-requests.md`](docs/howto/cloud-session-requests.md) and [`docs/howto/webhook-operations.md`](docs/howto/webhook-operations.md).
- **Cloud bridge operator approval gate.** Cloud-runner requests (`sandbox-up`, `sandbox-down`, `make-e2e`, and `make-e2e-remote`) now wait for operator approval via an interactive Slack card before the bridge runs them. The bridge posts an interactive card to Slack, commits an interim `responses/<id>.pending.json` notice, and drains Approve or Deny decisions from the Slack relay. Single-instance flock (`bridge.lock`) prevents multiple bridges from running concurrently. See [`docs/howto/cloud-session-requests.md`](docs/howto/cloud-session-requests.md) and [`docs/architecture/cloud-bridge.md`](docs/architecture/cloud-bridge.md).
- **Tailscale break-glass access (operator-run).** A literal tailnet policy file ships with an offline test that pins its groups, tag owners, grants and tests exactly and rejects wildcards, CIDRs, auth keys, tailnet names or addresses and real logins (17 red fixtures). `make install-tailscale` wraps lib-foundation's `_install_tailscale_app` (v0.5.11) so the runbook installs the standalone app the same way on every Mac.

### Fixed

- **Hub test targets find pytest without touching system Python.** The webhook runs Homebrew Python, which has no pytest, so `make test-pytest`, `test-all` and the fast gate stopped at "no pytest found" on the hub. `make install-pytest-venv` (operator-run once per hub, no sudo) creates `~/.local/share/k3d-manager/pytest-venv` with pinned pytest 9.1.1 and PyYAML 6.0.3, rebuilding it if a Python upgrade breaks its interpreter; all five pytest lookups fall back to it after the existing ones. Live on m5: 3005 passed through the webhook. Two release-milestone drift tests that hid behind a developer machine's pytest now pass the running interpreter to their nested `make`.

- **Cloud sandbox SSH aliases use `~/.ssh/k3dm-sandbox.conf`.** AWS, GCP and Azure no longer edit the operator's main SSH config; GCP/Azure check for its Include before creating a VM.
- **Repo sync ignores CI-green commits whose content is already in `deploy/hub`.** Squash-merged release branches no longer keep `K3dmPromoteWaiting` active; new or reverted content remains promotable.
- **Hub deploy restarts changed webhook and cloud-bridge code.** Active queued or running webhook jobs defer the restart with exit 3 and a rerun hint; unchanged code does not interrupt the agents.
- **Stale sandbox cleanup removes only its dead ArgoCD ApplicationSet, and ambient reapply is opt-in.** The cleanup requires an explicit `--confirm` for ArgoCD deletion, checks sandbox reachability and Application ownership, and never deletes Applications or cluster secrets. Reapply paths skip `istio-ambient` by default; set `ISTIO_AMBIENT_APPSET_ENABLE=1` to opt in.
- **Cloud bridge watch-ledger validation and sandbox lifecycle tracking.** Entries in `ledger/watching.txt` from the public `cloud-requests` branch are strictly validated against malformed inputs and non-finite timestamps or timeouts, skipping corrupted lines instead of crashing or freezing the bridge. The bridge also tracks asynchronous sandbox lifecycle jobs (`sandbox-up`, `sandbox-down`) through terminal responses in the watch ledger. See [`docs/architecture/cloud-bridge.md`](docs/architecture/cloud-bridge.md).
- **Cloud `test-bin` and `test-all` limits match how long the suites take, and every stage reports its duration.** A timed run on the hub (2026-11-27) measured `test` 517 s and `test-bin` 2983 s against limits of 1200 s and 300 s, so every cloud `make-test-all` was killed at 1800 s partway through `test-bin`. Limits are now `test-bin` 4200 s and `test-all` 5400 s, and the acceptance live leg waits 6000 s (job plus bridge slack). Each `[test-all] stage-complete` line carries `seconds=<n>` when the stage finishes, and `k3dm-test-metrics` exports `k3dm_test_stage_duration_seconds{stage}` even from a cut-off log; `k3dm_test_suite_duration_seconds` is unchanged.
- **Unrouted cloud make jobs keep every Slack notice in one thread.** The fallback post that starts a thread now records its channel, so later notices reply in that thread instead of being dropped.
- **Cloud request helper works where Python lacks `POSIX_SPAWN_SETSID`.** Cloud session images raised `NotImplementedError` on every git call; the helper now retries with `setpgroup=0`, so its timeout still stops the whole process tree.
- **Pre-push hook skips the fast gate only for the `cloud-requests` data branch.** The helper's push diffed the whole tree against an unrelated base and hit its 120 s timeout; code refs and the `main` guard are unchanged.
- **e2e M2 preflight reads disk with POSIX `df -Pk`.** GNU `df` rejected `df -g`, so every Hermes slot skipped as out of disk; an unreadable disk is now `probe_failed` with a reason that Hermes carries into the skip message.

## [1.45.1] - 2026-11-25

### Fixed

- **istioctl pinned to 1.31.4 with SHA-256 verification.** `_install_istioctl` now pins istioctl to 1.31.4 (via lib-foundation v0.5.8, split into helpers in v0.5.9), downloaded from the official Istio release archive and checked against its published SHA-256; the master `downloadIstioCandidate.sh` path is gone. An existing istioctl of another minor is refused with an ERROR naming its version and path. Fix: `brew unlink istioctl` (or remove it from PATH) and rerun, or set `ISTIOCTL_VERSION` deliberately. Operator action before the next deploy on m2-air (Homebrew 1.32.0; m4-air already runs the pinned 1.31.4 in `~/.local/bin`, installed 2026-11-23): see the Rollout survey in [`docs/bugs/2026-11-23-dr-drill-hub-up-istioctl-1-32-rejects-k3s-1-32.md`](docs/bugs/2026-11-23-dr-drill-hub-up-istioctl-1-32-rejects-k3s-1-32.md).
- **The istioctl pin check no longer hangs.** It asks istioctl only for its client version (`version --remote=false`, lib-foundation v0.5.10). Before, with KUBECONFIG naming a cluster that does not exist yet (`make dr-drill`), the check waited forever. See [`docs/bugs/2026-11-24-istioctl-version-probe-hangs-on-unreachable-kubeconfig.md`](docs/bugs/2026-11-24-istioctl-version-probe-hangs-on-unreachable-kubeconfig.md).
- **The DR drill re-syncs the LDAP admin Secret from the restored Vault before its checks.** A restored Vault holds a different LDAP admin password from the live Secret, so V4 failed. The drill now regenerates a root token, rewrites the Kubernetes auth config, waits for the SecretStore to be Ready before forcing the ExternalSecret, then restarts OpenLDAP. A failed re-sync forces V4 false and still runs every check; a failing LDAP bind no longer exits the drill through `_err`. See [`2026-11-23-dr-drill-v4-ldap-admin-bind-err-exits-drill.md`](docs/bugs/2026-11-23-dr-drill-v4-ldap-admin-bind-err-exits-drill.md).
- **The DR drill refuses at once when the age identity is unreadable.** Over SSH the login Keychain is unavailable; the drill used to run for about 17 minutes and fail with `age: no identities found`. It now stops in preflight with the `security unlock-keychain` hint. See [`2026-11-23-dr-drill-restore-empty-age-identity-locked-keychain.md`](docs/bugs/2026-11-23-dr-drill-restore-empty-age-identity-locked-keychain.md).
- **`make install-web-console-sshd` works on macOS.** It called `/usr/bin/chmod`, which macOS does not have; it now calls `/bin/chmod`. See [`2026-11-24-web-console-sshd-install-usr-bin-chmod-missing-on-macos.md`](docs/bugs/2026-11-24-web-console-sshd-install-usr-bin-chmod-missing-on-macos.md).
- **Console TOTP enrolment shows a scannable QR code and keeps the recovery codes on screen.** See [`2026-11-24-console-totp-enrol-no-qr-and-recovery-codes-cleared-instantly.md`](docs/bugs/2026-11-24-console-totp-enrol-no-qr-and-recovery-codes-cleared-instantly.md).
- **The console gate accepts a pasted recovery code and the 0/1/8 lookalikes, and says why a code was rejected.** Bracketed-paste and escape sequences are filtered before the code is read. See [`2026-11-25-console-gate-recovery-code-paste-and-lookalikes-rejected-silently.md`](docs/bugs/2026-11-25-console-gate-recovery-code-paste-and-lookalikes-rejected-silently.md).
- **ArgoCD Degraded and OutOfSync alerts match cluster-prefixed Application names.** The rule regex missed every `ubuntu-hostinger-shopping-cart-*` Application, so those alerts could never fire. See [`2026-11-23-argocd-alert-name-regex-misses-cluster-prefixed-apps.md`](docs/bugs/2026-11-23-argocd-alert-name-regex-misses-cluster-prefixed-apps.md).
- **`make sync-branch` and `make sync-main` patch the services git generator by content, not by a fixed path that no longer exists.** See [`2026-11-23-make-sync-branch-patches-missing-appset-path.md`](docs/bugs/2026-11-23-make-sync-branch-patches-missing-appset-path.md).
- **`cluster-preflight` renames the services Applications again, and refuses a render that silently matches nothing.** See [`2026-11-23-preflight-services-appset-name-rename-no-longer-matches.md`](docs/bugs/2026-11-23-preflight-services-appset-name-rename-no-longer-matches.md).
- **Agent dashboards: the mode panels use the same headless/interactive labels for every agent, and the continuation-prompts panel counts human turns, not Claude's resumes of dispatched agents.** See [`2026-11-23-agy-dashboard-print-mode-label-unclear.md`](docs/bugs/2026-11-23-agy-dashboard-print-mode-label-unclear.md).
- **CI on Linux: the dr_drill secret-tool stub provides the age identity and the verifier test sets TMPDIR.** See [`2026-11-23-v1-45-1-ci-red-linux-age-stub-and-verifier-tmpdir.md`](docs/bugs/2026-11-23-v1-45-1-ci-red-linux-age-stub-and-verifier-tmpdir.md).

### Security

- **Root installers no longer source libraries from the operator-writable checkout.** A root-owned bootstrap, `/usr/local/libexec/k3dm/k3dm-verified-stage`, stages a commit reachable from `main` (or a named ref) into a root-owned tree and runs the installer from there, dropping the sudo ticket before and after. See `docs/howto/verified-stage.md`. See [`2026-11-23-root-installers-source-writable-checkout.md`](docs/bugs/2026-11-23-root-installers-source-writable-checkout.md).
- **The CVE scan and remediation verifier no longer pass the app-cluster bearer token on the kubectl command line.** They write a private per-run kubeconfig from the cluster Secret and call kubectl with `--kubeconfig` only. See [`2026-11-23-app-cluster-token-in-kubectl-argv.md`](docs/bugs/2026-11-23-app-cluster-token-in-kubectl-argv.md).
- **Console TOTP gate: escalating lockout instead of a flat silent one, a socket only the gate can reach, once-a-day decay and `rotate` clearing the lock level.** See [`2026-11-23-console-totp-gate-silent-lockout-and-socket-dos.md`](docs/bugs/2026-11-23-console-totp-gate-silent-lockout-and-socket-dos.md).
- **The CVE pin overlay ignores malformed pins, and the services ApplicationSet no longer trusts the `cve-pins/hub` branch without checks.** A push to that branch could pin a service to any digest or drop every service Application. See [`2026-11-23-cve-pins-branch-trusted-without-verification.md`](docs/bugs/2026-11-23-cve-pins-branch-trusted-without-verification.md).

## [1.45.0] - 2026-11-23

### Added

- **Remote promote approval.** A CI-green, not-yet-deployed commit can be approved from a Claude cloud session or a Slack button, and the hub moves `deploy/hub` itself. An approval store binds each request to its SHA and branch with a MAC, an expiry and a TOTP step (2a); `make hub-promote`/`hub-deploy` route through it (2b); a root-owned daemon on a 0600 peer-checked socket runs the reinstall with an isolated git environment and a fail-closed audit log (2c); a mover pushes the ref with `--force-with-lease` and a witness tag, after re-checking the approval (2d). See `docs/howto/promote-authority.md` and `docs/howto/hub-promote.md`.
- **CVE overrides pinned on `cve-pins/hub`.** The CVE scan records each promoted image digest in `pins.json` on its own branch instead of merge-patching live Applications, so a resync or a hub-promote cannot silently undo a remediation and Argo CD no longer flaps. A run without `GIT_WRITE_TOKEN`, or with a failed pin lookup, fails loudly (`PINSYNC: FAILED`) rather than skipping (2e). See `docs/architecture/cve-remediation-pipeline.md`.
- **Browser SSH console behind Cloudflare Access.** A loopback-only, certificate-only `sshd` reached through an outbound `cloudflared` connector, landing in a persistent tmux session, with a `revoke` emergency stop (part A), and a TOTP second factor in front of the shell with replay guard and lockout (part C). See `docs/howto/web-console-sshd.md` and `docs/howto/web-console-totp.md`.
- **Dispatch stall diagnosis.** When a dispatch stalls, headless Claude diagnoses it from the evidence and proposes a correction that the operator approves or denies in Slack before the run resumes (child C; detector A and dashboard D shipped in v1.44.1).
- **One-command laptop enrollment on the hub.** Add a recipient, publish for it immediately, and install the password bundle schedule with `make password-bundle-add-laptop`.
- **Bug metrics for registered projects.** The scanner publishes each project's bug inventory, verification and open history from its clone or legacy k3d-manager docs, with fetch and scan freshness metrics.
- **Encrypted travel password bundle.** Enrolled laptops can decrypt service passwords delivered through a shared folder; the hub republishes on changes and alerts when publishing is stale.

### Changed

- **Plan quotas beside Fable.** Codex and Claude weekly and 5-hour limits moved from Agent Activity to Agent Cost as gauge pairs beside Fable with neutral reset-time gauges, and quota reading age stats sit below them.
- **lib-foundation v0.5.7.** Subtree pulled for exclusive lock claims.

### Fixed

- Password bundle show and enroll now prompt to unlock a locked login Keychain in a terminal and explain how to allow item access. Enrollment prints the one-step hub command, and recipient errors identify the invalid NAME or KEY.

- **Agent Activity Codex panels stay aligned.** Untracked sessions, API prices, and unpriced sessions now share the top band above the four activity panels.
- **Codex quota panels keep real Codex numbers when newest record is `premium`.** The session reader ignores rate-limit records with `limit_id: "premium"` or null limits so they do not blank the 5h and weekly quota panels or drop quota-efficiency observations.
- **Web console sudo ticket check probes non-NOPASSWD commands.** `_wc_priv_open` and headless `_wc_revoke` verify sudo credentials with `/bin/sleep 0` and `/usr/bin/id -u` so hosts with k3d-manager's `NOPASSWD: /usr/bin/true` sudoers rule prompt for passwords at startup rather than proceeding without a ticket.
- **Dispatch metrics single-flight push, retries, and stale alert.** Ledger-event pushes route through the single-flight scheduler (`bin/k3dm-codex-dispatch schedule-metrics`), `bin/k3dm-dispatch-metrics` retries failed pushes with backoff up to 30s timeout, a 15-minute LaunchAgent (`com.k3d-manager.dispatch-metrics`) re-pushes metrics periodically, and `DispatchMetricsStale` alerts when metrics have not reached the hub for over 90 minutes while the M4 is reachable.
- **Slack job posts are tidier and safer.** Home paths show as `~/` and make output tails are scrubbed before posting.
- **Hermes messages stay accurate.** A resolved message clears its names, still-degraded and no-data sensors are reported, and the token-expiry advisory says to regenerate the fine-grained token.
- **Plan status is written at land.** `codex-dispatch land` sets the plan's Status, and pre-commit refuses an approved plan still marked DRAFT.
- **CI installs `age` and `ripgrep`.** A test now checks that CI installs every tool the BATS suites call.

## [1.44.2] - 2026-11-17

### Added

- **Hermes `vault_seal` sensor.** Hermes reads the Vault pod labels each cycle and reports Vault as unsealed, sealed (from the second sealed cycle) or unknown. It only reads labels: no exec, no Vault API call, no Secret read, and no repair can unseal.
- **`codex-dispatch` tracks other projects (multi-project M1).** `scripts/etc/projects.list` registers each repo with its release scheme. `start --project <name>` picks that project's version: the release branch for k3d-manager, and the latest `v*` tag plus one patch for tag-released repos such as dirused. Ledger events for those tasks carry `project`, the verify, land, handoff, resume and abandon steps find the task's version, and `open --project/--count` filter and count per project. k3d-manager tasks behave as before. Pulled forward from v1.45.0 by the operator.

### Fixed

- **Hermes no longer offers the cosign restore (r7) while Vault is sealed.** r7 now needs an unsealed Vault and at most 2 failing ExternalSecrets, and approval is refused if that changes. On 2026-11-17 it was offered for 19 of 20 failing ExternalSecrets during a planned Vault restart.
- **Hermes incident cards lead with "Root cause: Vault sealed"** while Vault is sealed, and skip the LLM summary for that incident.
- **Every Hermes repair card says whether to press Approve** ("Recommended: Approve — <when>. If you do nothing: <what>."), on both the Slack button card and the text card.
- **A resolved Hermes incident names each withdrawn proposal** and says nothing needs approving, so the old buttons are no longer left looking actionable.
- **Alert diagnoses check Vault first.** The webhook's ArgoCD alert analysis reads the Vault seal labels and the `vault-backend` ClusterSecretStore once per job. When Vault is sealed it says so and skips Gemini; otherwise Gemini sees both summaries. Before, it blamed app configuration and probes during a Vault seal.
- **Hub recovery rewrites the `vault-unseal` Secret from the restored shards (unseal watchdog stage 2).** `_hub_data_repoint_vault` cached the restored shards in the Keychain but left the Secret holding the replaced Vault's shard, so after a recovery the watchdog could not unseal the restored Vault (2026-11-15). The non-drill path now writes the whole Secret from stdin JSON (replaced if it exists, created if not, so no stale `shard-N` survives). No shard appears in argv, logs or `set -x` traces (the whole step runs under `_no_trace`), and a missing Secret or a failed write returns an error to the step instead of exiting recovery with no message (release-review fixes from the Argon and Fable diff reviews).
- **Review fixes to the Vault-sealed work.** The webhook drops kubectl `Warning:` lines before parsing the JSON, so a deprecation or throttling warning can no longer turn a sealed Vault into "state unavailable". It reports each pod on its own, so one pod without a label no longer hides a sealed one. The reads also carry `--request-timeout`, and `--` goes before the ArgoCD app name. Hermes reads an unknown `vault-sealed` label value as unknown, not unsealed, and no longer offers r7 when it has no Vault pod data. Its resolved text shows the time in UTC and names a repair that ran, and its incident text names ArgoCD only when ArgoCD contributes.
- **The stall-watch Slack notice shows the evidence path as `~/…`** instead of the full home-directory path, so the message no longer exposes the user name.

### Changed

- **Stall recovery dashboard reads in plain words.** Operator decisions and After resume show names like "Refused (state changed)" and "Stalled again" instead of `{decision="precondition_failed"}`, and the Incidents table has titled, fixed-width columns so the task name is no longer cut off.
- **The Stall recovery dashboard row is expanded by default**, its panels moved to the top level. Three bar gauges also got a fixed colour the nested layout had kept the colour check from seeing.

## [1.44.1] - 2026-11-17

Bug-fix release: the 12 bugs groomed into v1.44.1 on 2026-11-15, plus the CI split. Each fix was verified offline by Claude: its new tests fail on the pre-fix code and pass on the fix.

### Fixed

- **Security: Vault tokens and a ServiceAccount JWT off `kubectl exec` argv.** `test_eso`, the `test_vault` login and `bin/get-ldap-password` passed the root token, login token or SA JWT as command arguments, where they show up in `ps` and audit logs. They now go in on stdin or through the environment.
- **Security: hub CronJobs pinned to `alpine/k8s:1.33.13` by digest.** Six hub CronJobs ran `alpine/k8s:1.31.4`, which carries 27 critical and 218 high CVEs.
- **vectordb: pgvector pinned to `0.8.7-pg17` by digest** instead of the floating `pg17` tag, so a restart can no longer pull a different database build.
- **Vault unseal watchdog** logs the return code and a filtered Vault error when Vault rejects a shard, instead of replaying the shard silently. The installer now requires `envsubst`.
- **hub-promote containment** recognises squash-merged releases. `git cherry` cannot see squash merges, so the first promote of every release was refused. `BREAK_GLASS` is now separate from `SKIP_CHECK_RUNS`.
- **hub-promote push hooks** no longer inherit `REF`, `BREAK_GLASS` or the make flags from the promote, which made the pre-push refusal tests fail during a real promote.
- **repo-sync pushes to Pushgateway only from the hub host.** A dev machine running the sync left a stray `instance="m4-air"` group on the hub Pushgateway.
- **Hermes "CI unknown" page** names the repo, workflow and cause, and one repo failing no longer hides another.
- **Bugs dashboard release column** reads the `**Triage:**` and `**Release:**` lines before `**Branch:**`, so a triaged bug shows the release it was groomed into, not the one it was filed on.
- **spec-intent gate** checks evidence items written in YAML flow style (`- E1: {…}`) and refuses items it cannot read, where before it skipped them.

### Added

- **Dispatch stall detector (stage A).** A1: a status probe, a `stalled` listing and an OrbStack guard. A2: a watcher with a launchd agent and install targets that records a `stall_detected` ledger event and sends one Slack notice per incident. This also closes the bug where a dispatch could stay `running` with a silent log and raise no alert.

### Changed

- **CI:** lint runs separately from tests, and BATS is sharded across 4 matrix jobs plus a `test-python` job.

## [1.44.0] - 2026-11-15

### Added

- **Agent dispatch dashboard:** a collapsed *Stall recovery* row shows hangs detected, silence before detection, diagnoses and their cost, approve/deny decisions, outcomes and clean phase-2 approvals for the selected window.
- Add an isolated development vCluster on the hub with a memory quota, preemptible workload priority, read-only status and low-memory/quota alerts; run ArgoCD and Grafana inside it, sync only pushed-branch dashboards, and read hub Prometheus through a replicated Service.
- **One-command hub deploy:** `make hub-deploy REF=<commit-ish>` promotes `deploy/hub` and runs `appsets-reapply`, `appsets-check`, `platform-ops` and the exporter rollout check, stopping at the first failed step with the command to rerun.
- **Promote reminder:** the hub sync finds the newest CI-green release-branch commit `deploy/hub` lacks (`bin/k3dm-hub-promote is-green`), publishes `k3dm_repo_sync_promotable` and the backlog count, adds `promotable:` to the `hub-sync` summary, fires `K3dmPromoteWaiting` / `K3dmPromoteLookupFailed`, and shows a *deploy/hub behind* stat on k3dm Release Tracking.
- **Hermes Slack config sensors:** a `slack_app_config` sensor (hourly by default, `K3DM_HERMES_SLACK_CONFIG_INTERVAL`) and an unsigned relay probe, with the Slack config token pair in the Keychain and a documented regenerate procedure.
- Parallel offline test run: `make test-all PARALLEL=1` runs test suites concurrently through `_run_parallel` with per-job tripwire, failure retries, and timing cache; serial and parallel `test-all` both run all stages even when an earlier stage fails.

### Fixed

- **Hub Grafana:** pin the image to 12.4.15 by digest to address critical vulnerabilities in the chart's default image.
- **dev-hub-up:** when the vCluster syncer restarts mid-install and its background proxy dies, refresh the connection, recover the release and retry the Helm install once instead of failing; an unreachable vCluster after refresh points to `make dev-hub-status`.
- **Codex dispatch attribution:** use `K3DM_COORDINATOR` when `--coordinator` is omitted, include env-declared coordinators in metrics, and show the unreported share on Agent Dispatch.
- **App CVE scan:** normalize `UNKNOWN` findings from CVSS scores when counting deployed VulnerabilityReports and scanning candidates, and identify digest-pinned deployed images by digest.
- **Vault unseal watchdog:** retry up to 12 times (5-second interval) when Vault is unreachable (rc 1) during startup before skipping, preventing post-restart unseal delays.
- **PromQL tests:** install pinned promtool 3.1.0 through machine setup and CI, and fail affected checks with setup instructions when it is missing instead of falling back to Docker or skipping.
- **ESO after a Vault restart:** Vault's Kubernetes auth no longer stores a pod-bound `token_reviewer_jwt`; it reads and reloads its own ServiceAccount token, so deleting or rescheduling `vault-0` no longer makes every ExternalSecret fail with a 403 until the auth config is rewritten. Applies to `_vault_set_eso_reader`, `_vault_configure_secret_reader_role` and `_hub_data_repoint_vault`.
- **Hub checkout and promote guard:** the hub checkout follows `deploy/hub` with a backup ref, and the promote guard fails closed when it cannot decide.
- **Hub PrometheusRules:** applied through ArgoCD from `deploy/hub`, not from the checkout branch.
- **Repo sync:** pushes to Pushgateway only when `PUSHGATEWAY_URL` is set (no stray m4-air group on the hub); the `hub-sync` summary says `promotable: unknown` when the lookup failed instead of carrying an old SHA.
- **Hermes and Slack relay:** a refused card click keeps the card and says the decision was NOT recorded; every Slack token seen in a cycle is redacted; regenerate evidence leads with the hint.
- **Dashboards:** forecast tiles show the open release's Earliest/Latest (forecast table removed); agent cost counts every Fable version, prices Fable 5.2, and shows a neutral reset gauge.
- **Dispatcher:** `dev_hub_sync` and `hub_snapshot_capture` are reachable through `scripts/k3d-manager`, with a declaration guard.
- **lib-foundation v0.5.6** (subtree): `_run_command` works under macOS bash 3.2 (guarded empty-array expansions); the ACG login records which page it saw when auto-login fails.
- **Test hygiene:** the cluster-status test no longer rewrites the real LaunchAgent, and machine-secrets tests no longer touch the real Keychain under the tripwire.

### Security

- **Vault tokens off argv:** `test_vault` and its cleanup pass the root token to `kubectl exec` on stdin under `_no_trace`, never in the `sh -c` string, the EXIT trap text or xtrace (the remaining `test_eso` and `bin/get-ldap-password` sites are tracked as a v1.44.x bug).

### Process

- Release PR gate is a merge gate (open a normal PR, then CI, Copilot, Claude live smoke test and Claude scope check before merge); `LIVE-VERIFIED` is a recognized bug status; dead instructions removed after the 2026-11-15 prompt-debt audit (`docs/process/prompt-debt-audit-2026-11-15.md`).
- Independent verifier and blind two-reviewer process documented in `docs/process/verification-and-review.md`.

## [1.43.15] - 2026-11-12

### Fixed

- **Hub deploy ref:** three ApplicationSet appliers (cluster-preflight, the observability deploys, the Hostinger refresh) and Hermes repair r9 no longer re-target hub Applications from `deploy/hub` to the checkout branch; `hub-promote` no longer discards CVE-promoter image-pin commits, tags a promote that moves nothing, or force-moves `deploy/hub`; `hub-rollback` returns to the state live just before the last promote and lists the commits it removes before asking; hub-sync keeps following `deploy/hub` after its upstream branch is deleted and counts the promote backlog against a ref the hub fetches.
- **Hub timers:** the repo-sync LaunchAgent sets a Homebrew-first PATH, so the hub's `appsets-check` result is no longer always unknown; `install-*` with `K3DM_AGENT_LOAD=0` no longer boots out the live agent.
- **Security and approvals:** a Hermes approval runs the repair the card showed, not whatever it builds at click time; ask-bash refuses a respelled interpreter name; `land --allow-out-of-scope` no longer lands worker edits to agent instruction and hook files; the fast gate refuses commits authored with a fixture identity.
- **Cluster and CI:** cluster-up step 10d's realm-import port-forward no longer collides with the Keycloak browser agent on :18080; step 4.1 survives the launchd reload race; Linux CI is green again (`makefile_agent_load.bats` no longer runs the real `plutil`); BATS and the fast gate use the managed Python; the shopping-cart frontend rebuilds to pick up Alpine fixes (libxslt `1.1.43-r4`, live on Hostinger).
- **Dashboards and tooling:** Codex spend panels stop double-counting the per-mode total and show unpriced tokens as unpriced; Claude context floor and ceiling count every turn; Plans panel Blocked-by, Dispatch worker labels and E2E dates corrected; `codex-dispatch` lands a third round, abandons tasks from older releases, and accepts long `--parent` slugs; hub Loki has a retention limit.
- Rename the k3dm Bug Tracking dashboard to **k3dm Release Tracking**: it carries release plans, forecast and target state as well as bugs. The uid stays `k3dm-bugs`, so saved links keep working; the Agent dashboards' header link is renamed to match.
- Run CI on every push to a `k3d-manager-v*` release branch, not only on pull requests. `make hub-promote` requires green GitHub check runs on the commit it promotes, and release-branch commits had none until a PR opened, so the hub could not be promoted during development without `BREAK_GLASS=1`. The `lint` job's same-repository guard now also admits push events, which only the repository's own branches can produce.

### Added

- Approve plain-language intents before dispatch: every dispatched spec carries an operator-facing `intent` on each evidence item and `**Intent approved:**` in its header; `codex-dispatch start` refuses a spec without it, and a verification report answers each intent in a four-part format (what was checked, how, result, what is still unproven), so the operator approves outcomes rather than test names.

- Fast-forward each machine's configured checkouts on a five-minute timer; report hub sync lag, webhook restart needs, and pending hub deployment steps without running them.

- Add an Ubuntu Linux control-node setup path with pinned Homebrew installer verification and no secret or sudo setup.

- Add the `deploy/hub` promotion and rollback flow, status reporting, and platform-ops deployment from the promoted tree.
- Attribute Codex spend into mutually exclusive categories (`dispatch`, `dispatch_unrecorded`, `interactive`, `exec_untracked`, `other`), assign guardian review tokens and cost to parent sessions, export unpriced model tokens (`k3dm_codex_unpriced_tokens`), and replace Ledger coverage with Dispatch coverage (by cost), Codex spend by category, Ledger gaps, and Spend outside dispatch on the Agent Cost dashboard.

## [1.43.14] - 2026-11-07

- Export Claude context per turn, post-compaction floor and observed ceiling, active-day turn rates, and cache rebuild counts and cost; add the matching Agent Cost dashboard row and guide.

- Add a `control` machine role for local development on Macs that do not run a cluster.

- Handle null or missing Hermes e2e counts and report pre-test failures by phase.

- Clarify the security findings dashboard image ownership and label its firing place count as `firing in`.

- Use the absolute `scutil` path for launchd disk metrics and log sanitized publish failures from Hermes.

- Fix the Bugs dashboard Hub code behind field override to use Grafana 11.4's `byFrameRefID` matcher and guard dashboard matcher IDs.

- Remove the unused `scripts/playwright/acg_extend.js`, which still read the old login profile directory; `acg.sh` uses the lib-foundation copy.

- Add validated Cloudflare client IP and sanitized User-Agent fields to webhook request access logs.

- Require `K3DM_STATUS_CHANNEL_ID` during hub preparation, report its plist presence in `webhook-doctor --check`, and document analyzer delivery verification during M5 migration.

- Derive 30-day open-bug history from git commits on the release ref independent of Prometheus retention, publishing to Pushgateway group `k3dm-bug-open-history`, and add the "Open by priority, last 30 days (from git)" stacked bar chart to the Bugs dashboard.

- Collect agy session and token activity from local Antigravity transcripts when available, identify the reporting host and source, and warn in machine-check when the optional wrapper is absent.

- Explain open bug dependencies in the Bug Tracking table with a safe Waiting on column, export the waiting-since date, and clarify that open priority counts can include fixes awaiting a live check.
- Reject bug Status edits that the dashboard would silently misread as open, and document the recognized first words.
- Show healthy empty-state text on the CVE Auto-Patch critical-CVE and missing-report tables.

- Sort the Agent Dispatch Per run evidence table by version, slug and run newest first, and convert the run field to number so header clicks sort numerically.

- Give Trivy candidate scans a 10-minute timeout, log sanitized failure detail, and retain app CVE scan Job results longer.

- Add `make hub-sync` for guarded hub checkout catch-up, publish code lag and newest-release status, and show it on the Bugs dashboard.
- Resolve S1 `link` and `mark` versions from their ledger slug, and resolve `combine` from its parts.
- Make the Verification ladder table sortable, prevent clipped rows, and explain unknown status.

- Add `.github/dependabot.yml` for weekly GitHub Actions updates in workflows and composite actions; the lib-foundation subtree's npm dependencies are updated upstream.
- Pull lib-foundation through PR #77: `brace-expansion` 1.1.21 in the ACG lockfile clears three high DoS advisories.
- Keep release forecasts aligned with roadmap milestones, folded releases, and work in progress.

- Add `bin/cluster-up --trust-vault-ca` (`make trust-vault-ca`) with admin webhook endpoint and Slack command support; allow `sudo -n true` in sudoers and fall back to `sudo -n -l /bin/launchctl` in headless LaunchDaemon guards.
- Use provider-scoped SSH tunnel ports (`16443` for `k3s-aws`, `6443` for `k3s-hostinger`) and filter ArgoCD degraded apps by provider in webhook post-provision checks and cluster status.
- Skip System Keychain Vault CA trust in headless or SSH sessions with a manual remediation warning, update `/etc/hosts` through `/usr/local/bin/k3d-manager-update-hosts`, and remove the ineffective `security add-trusted-cert` sudoers rule.
- Require the recorded hub machine role before starting the local hub or running hub release operations.
- Record resume reasons, classify reviewed runs, and list open dispatch tasks.
- Retry observability LaunchAgent bootstraps across `bootout` teardown and avoid ephemeral `direnv` Python paths in auth-proxy plists.
- Report an actionable M2 SSH key-authentication error when publishing DR drill results.

- Require captured verifier evidence for dispatch passes and show legacy claims separately.

## [1.43.13] - 2026-11-01

Machine-setup and bug-fix release for the M5 hub. The five plans first planned for v1.43.13 moved to v1.43.14, and v1.43.14's plans moved to v1.43.15; no plan work ships here.

- Allow cross-repository task landings to use their required tests when the task repository has no executable fast gate.

- Add the Prometheus Community Helm repo before installing the sandbox Pushgateway on a new hub.

- Configure app-cluster Vault auth when KUBECONFIG contains multiple files.

- Check whether the marked CloudFormation stack exists before warning that a failed ACG bring-up left it billable.

- Split unknown dispatch run outcomes into unrecorded, superseded, open and stale ledger facts without changing coverage.

- Start Slack job threads with the bot when a channel is known, and log Slack API rejections through the webhook logger.

- Generate a per-node EC2 SSH key during hub machine setup and report it in machine-check.

- Include hub-read credentials in machine setup and report a missing or empty Slack role map in webhook diagnostics.

- Preserve Slack channel and thread context for cluster-up, cluster-down and cluster-resume job updates.

- Keep repo names readable in Agent Activity bar gauges by showing the top eight and an other total.

- Count Bash file reads and distinguish unchanged re-reads after compaction in the agent activity dashboard.

- Show the observed automatic compaction point beside the configured setting on the agent activity dashboard.

- Report an unloaded optional heartbeat without failing the hub machine check; candidate rendering failures remain errors.

- Report a locked login Keychain during machine setup and distinguish unreadable Keychain items in Argo CD secret sync.

- Reapply the Grafana and enabled LDAP credential rotators during platform-ops deployment, reporting each rotator's outcome.

- Install Antigravity CLI for hub and worker setup and require `agy` on the webhook PATH. Gemini is an optional fallback and is no longer installed by setup because its Homebrew formula is deprecated.

- Fix the LDAP password rotator's Slack URL decoding for BusyBox so it can send rotation notices.
- Log failed or skipped rotator Slack notices without failing a successful password rotation.
- Bound pseudo-terminal machine setup tests and fast-gate checks with timeouts that terminate hung processes and report the limit.
- Count ask-docs bugs at the fetched upstream ref by default, and identify a fallback to local HEAD when no upstream is available.
- Isolate fast-gate test Git commands from linked-worktree hook variables and detect changes to repository configuration, branches, and worktrees.
- Preserve each land test attempt’s log and show test counts and the first failure for refused runs.
- Preserve diagnostic prose when the AI reply filter withholds an inline command, and stop treating tool names in ordinary sentences as commands. Commands after short labels and stacked list, blockquote, shell prompt, or run markers are still withheld when disallowed.
- Bug-count replies fit whole links within the Slack limit and report the exact number of omitted open and fixed docs; named-release truncation suggests a priority filter.
- Preserve webhook Slack bot settings during setup, and flag missing bot configuration during hub migration and webhook diagnostics.
- Machine setup reported `brew:azure-cli missing` on the M5 and failed every run, because Homebrew now installs azure-cli as a cask while the check only asked `brew list --formula`; `brew install` could not repair it. A manifest entry with no `cask:` or `formula:` prefix now counts as present when either kind is installed, so the M5 (cask) and the M4 (older formula) both pass. Prefixed entries stay strict.
- Run a fast local gate on pushes and task landings to catch relevant lint and test failures early.
- Pass `K` to `make find-similar-docs` as its own argument; `K=10` was glued into `--k10--` and rejected.
- On the M5, direnv waited for an HTTPS credential prompt because setup had left managed GitHub remotes on HTTPS. Setup now switches those remotes to SSH when authentication works and restores HTTPS if verification fails. The M5 also had 10,585 group- or world-writable entries under `~/.zplug`, stopping compinit; setup repairs home completion permissions and reports insecure Homebrew paths. It preserves linked SSH configuration. The new interactive login-shell check catches these problems, which did not appear in the existing setup checks.

## [1.43.12] - 2026-10-31

M5 hub release. It also carries the v1.43.10 branch's verified-specs fix; the v1.43.10 plans themselves are not implemented and stay queued.

- Label the local Host Disk target from the Mac hostname, probe the other fleet Macs, and load the copied operator SSH configuration during machine setup.

- Re-point old-hub Pushgateway and Loki forwards during cutover, with standalone retry and rollback restoration; correct the platform-ops schedule message.

### Removed

- Retire the CI `stage2` and `detect` jobs, the `ci:cluster-tests` label and `scripts/ci/runner_lock.sh`. `stage2` ran against a long-lived cluster on the M2 that nothing else used or checked; it had drifted (no Vault, OrbStack stopped) and had not passed in weeks. The remote e2e on the M2 builds its own cluster per run and stays the live test path. A workflow test keeps self-hosted jobs out of `ci.yml`.

### Added

- Add `make hub-new` to rebuild the M5 as a fresh hub, verify its recovery and platform state, and prepare single-instance agent plists without loading them.
- `make machine-setup FROM=<host>` now also copies the files a role lists in `scripts/etc/machine/files.<role>.list` when they are missing (mode 600, never overwriting). For a hub these are the Cloudflare tunnel credentials and origin cert, so `make hub-new` no longer needs a manual copy first. It also takes the Hostinger tunnel target from `scripts/etc/hostinger/vars.sh` when `HOSTINGER_HOST` is not exported.
- Add `make hub-cutover` and `make hub-cutover-rollback` to move the classified single-instance agents between hubs with a recorded rollback path.
- Add `make hub-cutover-verify`, which re-runs the cutover verification without changing anything and records `pass` or `verify-failed`. A cutover whose verification failed on a transient check could not otherwise reach a passing report, so `make hub-cutover-forwards` refused it forever.
- **The old-hub push tunnels ignore `~/.ssh/config`.** The M4 config adds two `RemoteForward` relays for the M5. The Pushgateway tunnel took them first, and under `ExitOnForwardFailure=yes` the Loki tunnel exited 255 on every start, so `make hub-cutover-forwards` recorded `forwards-failed`. The tunnel now runs `ssh -F /dev/null` (`ClearAllForwardings` would also drop its own `-L`), and `make hub-cutover-forwards` depends on `make hub-cutover-verify`.
- **Re-pointing a forward waits for launchd to drop the old job.** `launchctl bootout` returns before a running job is gone, so the immediate `bootstrap` failed with `5: Input/output error` and left the Pushgateway forward unloaded. The installer now polls `launchctl print` for up to 15s before bootstrapping, and a forward that was not loaded (bootout rc 3) is installed instead of stopping the run. The same applies on rollback.
- Add Keychain secret migration for Mac setup: encrypted file export/import fallback and optional `FROM=<host>` streaming over SSH, with safe prompts and setup integration.
- Add role-based Mac setup and read-only checks, with role manifests, a reviewed-file bootstrap, and an operator cut-over guide.
- Add whole-system Claude and Codex API cost, live-verified unit cost, monthly run rate and replaced-plan comparison panels to Agent Cost.

### Fixed

- The nightly CVE rebuild could not pick up fixed packages: every app build uses the GitHub Actions buildkit cache, so a dispatched rebuild with unchanged sources replayed the old `pip install`, `apt-get upgrade` and base layers and produced an image as vulnerable as the last one. `app-cve-scan` now deletes the service repo's `buildkit-blob-*` and `index-buildkit-*` cache entries before it dispatches a rebuild, keeping trivy and other caches; a failed delete only warns. A new alert, `CriticalCVEFixAvailableNotRemediated`, fires when a fixable CRITICAL CVE on a `wilddog64/` image stays open for two days, across digest changes, so a stuck rebuild loop is no longer visible only as an empty dashboard panel.

- **Agent Cost: Claude cost per verified spec counts only real closes.** The verified-specs counter no longer counts a status backfill on an existing doc or a closed-to-closed status edit. Each counted doc carries a level label (live, verified, unverified), a cost-per-live-verified panel was added, and the per-spec panels aggregate Claude cost by window so they agree. (`docs/bugs/2026-10-29-claude-verified-specs-counts-status-backfill.md`)
- Port-forward installs wait for launchd to unload and protect cutover tunnels; `make hub-migrate HUB_OLD_HOST=<old>` combines the migration stages and records the old hub.

- **Bugs dashboard: "Open by priority over time" no longer looks like lost data.** Hub Prometheus keeps
  3 days (`retention: 3d`), so a 30-day range showed an empty chart with a spike at the right edge, which read
  as data lost in the M4 → M5 cutover. Nothing was lost: no hub ever held more than 3 days. The panel is now
  pinned to the last 3 days (`timeFrom: 3d`) and its description names the retention. A 30-day trend needs
  history derived from git, not a longer range.

- **`make hub-cutover` hands the Hostinger app cluster to the new hub's ArgoCD.** The cutover moved only
  the launchd singletons. The M5 ArgoCD had no `cluster-ubuntu-hostinger` registration, so it ran 13
  Applications to the M4's 33, and once the M4 cluster stopped nothing would have managed the shop. The
  cutover now scales the old hub's `argocd-application-controller` to 0 and waits for its pod to go,
  copies `~/.kube/hostinger.config` when the M5 lacks it, registers Hostinger with
  `refresh_registration` (which now merges a saved kubeconfig when the context is missing), and starts
  the M5 controller. Only one controller is active at a time while both hubs register Hostinger, so the
  two never sync the same Applications. Verify now also requires the labelled registration, a Synced
  and Healthy `ubuntu-hostinger-eso`, and the old controller still at 0. Rollback moves the controller
  back by scaling and never deletes a registration, because deleting one makes the ApplicationSets
  prune the generated Applications, the hub's ESO among them. hub-new also clones `shopping-cart-infra`
  on hubs, fails preflight without its `argocd-secret.yaml`, and fails verify without
  `cicd/argocd-oidc-secret`. On the M5 that ExternalSecret had been skipped with only a warning, which
  would have broken ArgoCD's Keycloak login after cutover. Every SSH call to the old hub now runs with
  `BatchMode=yes` and `ClearAllForwardings=yes`, and the cutover and rollback refuse up front when
  key login fails: the first M5 dry run prompted for the M4 password on each call and inherited a
  global `RemoteForward` that failed on every connection.
- **`hub-cutover` verify no longer asks kubectl for a Secret by name and label at once.** kubectl refuses
  that (`name cannot be provided when a selector is specified`), so on the first real cutover every
  verify attempt failed and the run told the operator to roll back a handoff that had worked. It now
  lists the `app-cluster` registrations and looks for `cluster-ubuntu-hostinger` among them. The test
  stub now refuses the same combination, with the real error, so the suite goes red on the old call.
- **The hub copy lists now carry the hub-data export key and the platform-ops PATs.** `files.hub.list`
  adds `~/.ssh/k3dm-hub-data-write` (and `.pub`) and the `~/.ssh/config.d/operator` fragment that defines
  the `github-k3dm-hub-data` alias; `secrets.hub.list` adds `platform-ops-app-rebuild` and
  `platform-ops-git-writer`. The M5 had none of them, so after cutover the `hub-data-export` agent could
  not push and `make platform-ops` could not create the two `platform-ops` Secrets the M4 runs with.

- **`make hub-new` runs the hub reconcile after the data restore, not before it.** The reconcile ran
  inside `hub-restore`, two stages before `data` restores the Vault PVC from the old hub. On the M5
  Vault was still empty, so `keycloak/admin` and `keycloak/clients` did not exist, the
  `keycloak-secrets` ExternalSecret never synced, `postgres-keycloak` sat in
  `CreateContainerConfigError`, and the identity hook replay failed after its 300-second wait.
  `hub-new` now passes `HUB_RESTORE_RECONCILE=skip` to `hub-restore` (Step 5 reports SKIP) and runs
  the reconcile as its own `reconcile` stage between `data` and `platform`. That stage points the
  smoke-user seed at the new hub's own Keycloak (`http://localhost:8880`) and the ArgoCD admin check
  at its own ArgoCD (`http://localhost:8080`); before cutover the public `*.3ai-talk.org` names still
  reach the old hub. `HUB_NEW_KEYCLOAK_URL` and `HUB_NEW_ARGOCD_URL` override them. A standalone
  `bin/hub-restore` still runs the reconcile.
  The `prepare-singletons` stage now runs after `reconcile`, because the reconcile writes
  `~/.cloudflared/config.yml` and the Cloudflare tunnel installer skips (writing no plist) without it.
  Stage order: `preflight machine-setup secrets-present hub-up hub-restore data reconcile
  prepare-singletons platform verify`.
- **hub-new's verify stage measures the Kine compaction window from the first logged cycle.** It
  required the last six `COMPACT deleted` lines to span 30 minutes, but Kine compacts every five
  minutes, so six cycles span 25 minutes and the gate could never pass (the M5 failed it with 24
  cycles logged). It now needs at least six cycles and 30 minutes from the first to the last. The
  test fixture's invented ten-minute gaps were replaced by lines captured from the M5's server.
- **The hub reconcile skips the Hostinger CVE reader seed when the app context is missing, instead of
  exiting.** `_hub_recovery_seed_app_cluster_reader` guarded the seed with `if ! _kubectl -- --context
  ubuntu-hostinger get namespace platform`, but `_kubectl` exits the process on a failed call unless it
  is given `--no-exit`, even as an `if` condition. A hub without that context (the M5 before cutover)
  lost the rest of the reconcile silently. The guard and the two frontend probes in
  `_hub_recovery_frontend_origin_provider` (which left the Cloudflare origin provider empty instead of
  falling through to the hub check) now pass `--no-exit`.

- **The hub reconcile no longer dies when there is no cosign key to restore.** `_hub_recovery_restore_signing`
  was meant to warn and continue when `signing_restore` fails, but `signing_restore` reports "no Vault key
  and no Keychain backup" through `_err`, which exits the process. On a new hub (the M5: empty Vault until
  the `data` stage, no `k3d-manager-signing` Keychain item) the whole `hub_recovery_reconcile` ended right
  after the Vault root-token sync, before the hub's ArgoCD registration, and hub-restore Step 5 failed
  with no reconcile error of its own. `signing_restore` now runs in a subshell, so its exit is caught and
  the existing "continuing recovery" warning applies.

- **`hub-restore` writes the ArgoCD and Keycloak port-forward wrappers when they are missing.** The
  wrappers were only ever written by the ACG `bin/cluster-up` path, so on a hub built with k3d alone
  (the M5) Step 8 failed with `wrapper ... missing; run make up once to generate it`, and `make up` on a
  k3d hub never generates them. Step 8 now renders them for the hub context with the same arguments
  `bin/cluster-up` uses (`cicd`/`svc/argocd-server` 8080:80, `identity`/`svc/keycloak` 8880:http). To
  make that possible without loading the whole ArgoCD plugin (which pulls in `vault.sh` and needs bash 4),
  `_argocd_write_port_forward_wrapper` moved unchanged to `scripts/lib/port_forward_wrapper.sh`, which
  `argocd.sh` now sources.

- **`hub-new` no longer runs observability and platform-ops before the hub has its data.** On a new
  machine Vault starts empty and is only filled by the `data` stage (`make hub-data-recover`), but the
  `hub-up` stage ran `make hub-up` (which also runs `make observability`, `make platform-ops` and the
  Pushgateway port-forward) and `hub-restore` ran both again and then checked Grafana and
  `alertmanager-smtp-secret`. On the M5 that failed with `configSecret alertmanager-smtp-secret, which
  does not exist`, because the Secret is rendered from Vault `secret/k3d-manager/alertmanager`. The
  `hub-up` stage now runs `bin/hub-up` only. `hub-restore` takes `HUB_RESTORE_PLATFORM=skip`, which
  reports its Observability and Platform ops steps and the Grafana and SMTP checks as `SKIP`; hub-new
  sets it. The `platform` stage, after `data`, already runs `make platform-ops` and `make observability`,
  and `hub-restore` Step 8 still installs the Pushgateway and Loki port-forwards. `make hub-up` and plain
  `hub-restore` are unchanged.

- **`deploy_observability` creates the `monitoring` namespace before applying the Grafana admin ExternalSecret.** On a fresh hub the namespace only appears once ArgoCD syncs `kube-prometheus-stack`, which races the observability step: the M5 `hub-new` run failed `namespaces "monitoring" not found` about 90 seconds before ArgoCD created it. The M4 hub always had the namespace. The later ServiceMonitor and scrape-timeout steps already wait for their CRDs. The new test fails on the pre-fix code and on a mutant that creates the namespace after the apply; it runs with a scratch `HOME` and a stubbed `curl`.

- **`deploy_argocd` no longer dies silently on a hub with no app-rebuild PAT in the Keychain.** When `platform-ops-app-rebuild` is absent, `argocd_sync_app_rebuild_secret` asks the cluster whether the Secret or the `app-cve-scan` CronJob already exists. Both checks were plain `_kubectl get`, which exits the whole run on a non-zero result, and their output went to `/dev/null` — so on a fresh hub (the M5) `hub-up` step 5 failed right after the webhook-token sync with no error printed. The M4 always had the Keychain item and never reached the checks. Both now use `_kubectl --no-exit`, and the optional-PAT path returns 0 as designed. Tests run the real `_kubectl`/`_run_command` against a fake `kubectl` that returns NotFound; the missing-Secret test is red on the pre-fix code and on a mutant missing either `--no-exit`.
- `deploy_argocd` now adds its chart repo (`argo`, `ARGOCD_HELM_REPO_URL`) with `helm repo add --force-update` before installing. It never added it, so `make hub-up` on a new Mac failed at step 5 with `Error: repo argo not found`; older Macs only worked because the repo had been added by hand.
- k3d install on a Mac (`~/.local/bin`) no longer fails with `k3d not found. Is ~/.local/bin on your $PATH?` when that directory is not on the caller's PATH, which made every `make hub-new` rerun reinstall k3d and ask for sudo again. The install directory is put on PATH, the upstream installer runs without sudo when the directory is writable, and any remaining sudo prompt names the host.

- Restore the platform-ops system-notice Slack URL from the hub login Keychain during deployment and warn when it is missing. (`docs/bugs/2026-10-24-platform-ops-notifications-slack-url-lost-on-hub-rebuild.md`)
- Add `AGENTS=skip` for pre-cut-over machine setup, copy the Hermes GitHub and Slack credentials, and keep the webhook token rotator out of machine setup until its consumers can be updated together. (`docs/bugs/2026-10-30-machine-setup-installs-hub-agents-before-cutover.md`)
- Serialize the self-hosted CI `stage2` job with remote e2e by sharing the M2 runner lock; CI waits up to 30 minutes and remote e2e keeps failing fast. (`docs/bugs/2026-10-30-ci-stage2-ignores-m2-e2e-runner-lock.md`)
- Sort the PR Checks tables so each pull request's rows stay together: the sort was a `sortBy` key inside `organize`, which Grafana ignores, so rows came out grouped by check. Both tables now sort on the hidden `repo:pr:check` join key before `organize`, and Checks per PR orders its columns Repo, PR, Check, Duration, State. (`docs/bugs/2026-10-30-pr-checks-checks-per-pr-sort-ignored.md`)
- Unlock this Mac's login Keychain before a secrets pull when it is locked, and add `SECRETS=skip` to machine setup so new Macs can copy existing credentials without running missing-secret setup commands. (`docs/bugs/2026-10-30-machine-secrets-pull-fails-on-locked-local-keychain.md`)
- Link the fixed docs in an `/ask-docs` bug count: a named-release or last-N count now lists each fixed doc of the asked priority as a Slack link (capped at ten, with an "and N more" line), so a release where every bug is fixed no longer answers with a bare number and `Sources: none`. Open-only and all-releases counts stay short. (`docs/bugs/2026-10-30-ask-docs-bug-count-does-not-link-fixed-docs.md`)
- Fix machine setup on a real terminal: the manifest loops read their lists on fd 3 so secret prompts, setup scripts, `brew install` and `sudo` see the terminal; install output goes to `~/.local/state/k3d-manager/machine-setup.log` instead of `/dev/null`. The setup guide adds OrbStack's first launch.

### Security

- Fence untrusted webhook logs and cluster diagnostics before AI analysis, validate failure-analysis reply format, and withhold links and commands outside the read-only allow-list.

## [1.43.9] - 2026-10-29

### Added

- Add `make webhook-doctor` for read-only diagnostics and `DRY_RUN=1` for its probe plan. The doctor reports bounded, redacted local health checks and is covered by offline fixture tests; recovering the webhook and verifying a live incident remain separate operator actions.
- Add a bounded, read-only Cloudflare HTTPS/TLS posture and preflight helper with allowlisted snapshot/API values, redacted redirect observations, conservative TLS error classification, and offline fixture tests; live setting changes and endpoint acceptance remain operator-controlled.

- App CVE candidate resolution reports GHCR authentication failures separately, publishes bounded resolution metrics, and keeps registry credentials out of curl arguments.
- App CVE candidate scanning now fails closed on Trivy, registry, or malformed-result errors, skips unsafe per-service decisions, and reports an unsuccessful Job if any candidate scan is unknown.
- Agent Dispatch records explicit primary coordinator assignments, append-only coordinator handoffs, and landing actors independently from implementation workers. The Per spec table shows Primary coordinator, Acting coordinator, Landed by, handoff count, and whether primary cost is measured; legacy identities stay unknown when absent.
- Agent Dispatch records spec size at dispatch and changed files and lines at land, with per-spec columns and release totals.
- Add an operator-approved OrbStack upgrade command with hub preflight, Vault and host-network recovery, health verification, JSON reporting, and Hermes notices.
- The Host Pod IP Pool dashboard splits kept reservations into in use, starting (grace period) and held without a sandbox, with the age of the oldest held reservation. The Hostinger sweep writes the skipped counts, and `HostCniIpamOrphanNotReclaimed` fires when a reservation stays held without a sandbox for over an hour. Before this, the dashboard showed how full the pool was but not whether the sweep was keeping up.
- VectorDB drift is published by kind (missing, stale hash, deleted) with the age of the oldest drifted document in each kind, kept in a first-seen state file. The net `drift_docs` count could read 0 while documents were wrong, because missing and deleted documents cancel and stale hashes do not change the row count. `VectorDBIndexDrift` now fires when any kind stays drifted for over two hours.

### Changed

- The Grafana dashboards guide is now an index with one page per dashboard: Agent Run Log, Agent Cost and Agent Activity have their own pages, and the Release plans, Release forecast, Host Disk and CVE triage notes moved to the pages of the dashboards they describe.

- The webhook LaunchAgent now runs as `ProcessType Interactive`. With the key unset, launchd applies its default CPU and I/O throttle, and the ask-docs bug tally's Git children inherit it. The same tally took 0.85 s at normal priority, 13–59 s at background priority and 130 s I/O-throttled, so Slack count questions hit the 30 s deadline. Only the webhook changes; every other k3dm LaunchAgent keeps the default throttle, and a BATS guard enforces both.

- Bug Tracking metrics recognize typed live investigation proof for closed recovery records without attributing a causal fix commit.

- Release forecast keeps the Target state blocker reason readable with explicit supporting text sizing in the existing panel.

- Webhook doctor gives aggregate health checks a 15-second budget and treats a timeout with a listening socket as inconclusive rather than recommending a restart.

- Webhook doctor distinguishes Keychain interaction requirements from missing reader credentials, gives a safe next step and omits unwarranted restart actions.

- Webhook doctor waits for a bounded command exit after its output closes, avoiding premature credential-lookup termination.

- Correct webhook doctor and heartbeat default probes to port 7443; doctor honors the loaded LaunchAgent port without exposing its environment.

- Release Plans now shows separate status-only Verified and Live verified indicators derived from the plan verification label.
- Clarify Release plans dispatch approval versus ledger task state and flag landed plans with stale documentation status.
- VectorDB Health colors a fresh daily retrieval probe green, an age of 24 hours or more yellow, and an age of 48 hours or more red, matching the stale-probe alert boundary.
- Add optional independent outbound heartbeat probes for m4 services and Hostinger, with protected local credentials, maintenance suppression, launchd/systemd render support, and advisory Hermes/cloud-bridge freshness markers. No checks are installed or enabled by default; live alert delivery remains operator-verification work.

## [1.43.8] - 2026-10-25

### Added

- Agent Dispatch shows a release's calendar span to merge (or latest land) and unioned active time; `codex-release-merged` records the PR merge timestamp in the local ledger.
- Schedule weekly Sunday 02:30 hub snapshots and retain verified snapshots by age with a three-snapshot floor.

### Changed

- Bug Tracking's Release tile and Bugs filed/open/fixed summaries now follow Auto or Manual release selection; the scheduled-later and untriaged counts are labeled repository-wide.
- Alert analyses without a Slack response URL are posted to `K3DM_STATUS_CHANNEL_ID` by the bot, with the incoming webhook as fallback.
- Bug Tracking plans now show dependency waves, timing notes, undeclared Component overlaps, separate spec and dispatch approval, actionable dependency links, and dispatch blockers.
- Bug Tracking and Agent Dispatch columns and stats are sized so their headers, sort icons and titles fit (Plans value columns, Per spec Release/Spec columns, the Undeclared plan overlaps stat).
- The Hostinger public-path plan moved from v1.43.8 to v1.43.10: it waits for the 2026-10-29 hub rebuild.

## [1.43.7] - 2026-10-25

### Changed

- **Every hub dashboard refreshes every five minutes by default** (was 1m on some). A `refresh=` value in the URL still overrides it.
- **Bug Tracking and Agent Dispatch tables fit a laptop-width panel without horizontal scrolling** (a Magic Mouse has no wheel to scroll sideways). Per spec spans the full width with a smaller minimum column width; Bugs, Plans and Remaining releases use narrower fixed widths. Bugs' Verified at and Live-verified at, and Remaining releases' forecasts, show the date only; the forecast columns are headed Earliest, Expected and Latest; Plans drops the Dispatch task column, which repeated the plan name, and gives Dispatch room for its full status.
- **Bug Tracking's nine summary tiles sit on one row**, and the narrow tiles no longer repeat the release-mode description that crowded out their titles.
- Agent Dispatch Per spec now displays `unknown` when worker or coordinator identity is absent, preserving unknown provenance for legacy ledger rows.
- Agent Cost and Agent Dispatch read better: **Claude cost per verified spec** is wider and as tall as its neighbours so its title fits, the per-day Claude bars use larger value labels, **Claude per landed spec** and **Claude tokens per landed spec** say *Release window only* instead of *No data* under a time window, and **Human continuation prompts** shows `continue` instead of a cut-off `continue_prompt`.

### Added

- Agent Dispatch separates total dispatch-to-land elapsed time from the final worker-exit-to-land gap and records explicitly reported operator continuation prompts with a coverage start marker.
- Agent Dispatch records worker vendor/model identity per execution and separate coordinator identity with provenance; missing or unverified identities remain explicit in ledger-derived metrics.
- Agent Dispatch can run a spec against a target branch in another repository, guard target movement during landing, and expose the repository on per-task metrics and the Per spec table.
- Pin the hub Argo CD chart at 10.10.5 and add a snapshot-backed, guarded in-place upgrade command with dry-run and post-upgrade health checks.
- Hermes publishes OrbStack version and update availability metrics hourly; warning alerts and the Host Disk dashboard expose pending updates and version changes. The "OrbStack upgraded" marker fires only when the version differs from one seen in the previous day, not when the metric first appears or returns after a gap.
- Agent Cost adds **Claude tokens by kind**, splitting the selected window's Claude tokens into cache reads, cache writes, uncached input and output, so the per-day token bars (about 98% cache reads) are not read as cost.
- Agent Cost adds daily Claude tokens and Claude API-equivalent cost panels split by cache kind, showing which token classes drive daily volume and price.
- Bug Tracking now defaults to **Auto (current)**, keeping the filed-in bug summaries and table aligned with the selected repository's current-release metric while preserving historical and All filtering in Manual mode.

### Fixed

- **Bug Tracking Plans: a landed plan no longer reads `awaiting land`.** The dispatch state was taken from the task's newest ledger event of any kind, so an `intervention`, `verify` or late `codex_usage` entry recorded after the land hid it. The state now comes from dispatch lifecycle events only. See `docs/bugs/2026-10-25-plans-dispatch-shows-awaiting-land-after-land.md`.
- Agent Dispatch records the model reported in each Codex attempt and accepts an explicit `COORDINATOR=<vendor>/<model>` identity for dispatch and resume metrics.
- Bug Tracking's **Fix commit** now prefers a bug doc's **Fix commit:** header, including headers with a trailing note or a comma-separated SHA list; it falls back to the commit that marked the bug fixed.
- Agent Dispatch Claude usage rollup: overlapping cache saves now use private temporary files, and a failed save reports the error while allowing metrics export to continue.
- Agent Activity now maps Codex dispatch worktree sessions to their dispatched repository, keeping their session and token totals out of `other`.
- Agent Activity bar gauges: names still truncated after the left-placement fix; narrow gauges now put names above the bar and every gauge uses fixed font sizes. Rows holding a narrow gauge are 8 units high so six repo rows keep their values legible. Tokens by repo and agy tokens use the short unit (593 Mil, not 593275830).
- Agent Dispatch Human continuation prompts: a labelled bar per reason plus tracked tasks, instead of a 30-day time series whose only points sat at the right edge and whose legend was cut off.
- Agent Dispatch Per run evidence: the slug link opened a GitHub 404 because the organize step dropped the `doc` field the URL reads; `doc` is now hidden instead of excluded, and Tokens sits after run.
- **Agent Dispatch: open each run's test log from the Per run Log column.** Redacted `land-test.log` output is shipped to hub Loki and linked to a run-filtered Grafana dashboard; Codex transcripts are never shipped.
- **Agent Dispatch: show each run's test result and log path.** Per run evidence now summarizes land-test output and exposes the local log path in an inspectable Log column. See `docs/bugs/2026-10-25-dispatch-run-evidence-column-names-a-file-you-cannot-open.md`.
- **Agent Dispatch: rejected-attempt Codex tokens show zero when no run was rejected.** Counted windows with no objectively rejected run now export `0`; windows with no runs or only rejected runs whose token increments are unknown remain unavailable. Abandoned runs still do not count as objective rejections.

- **Release forecast respects scheduled live windows and names blockers.** Milestones can set a `not_before` date that moves that and later forecasts; the Bug Tracking row now identifies the blocked milestone, exposes the floor date, and describes release cadence accurately.
- **Vault: rejected unseal cache cannot trigger a destructive reinitialization.** Initialized Vaults now refuse reset without `K3DM_VAULT_ALLOW_REINIT=1`; failed data-path resets also preserve the unseal cache and Secrets.
- **Agent Dispatch: export agent-neutral tokens, runtime and runs.** Per-spec metrics now include totals from agy's `agent_exit` usage and time across Codex and agy exits; per-run evidence includes each agy run's token total. Existing Codex-only series remain unchanged. See `docs/bugs/2026-10-25-dispatch-per-spec-blank-for-agy-landed-specs.md`.
- **Agent Dispatch: Per spec names the agent.** A spec landed by agy showed only Time to land, because the Codex columns are Codex-only, and nothing said which agent ran it. Per spec now has an Agent column, read from the `agent` label the spec series already carries. See `docs/bugs/2026-10-25-dispatch-per-spec-blank-for-agy-landed-specs.md`.
- **Agent Dispatch: Run outcomes labels and Per run evidence table.** The Run outcomes bars were vertical, which truncated `accepted`, `progress` and `unknown`; they are now horizontal with names beside each bar. Per run evidence showed Prometheus plumbing (`__name__`, `job`, `window`, and `Value #A`, the outcome series' constant sample value of 1) and never joined in the run's Codex tokens, because the two queries differed on `__name__`. Both queries now aggregate to the join labels and merge into one row per attempt with a `Codex tokens` column, and each slug links to its plan or bug spec on GitHub. First-pass live verification now sits beside the table, with fixed font sizes so `pass` and `fail` read in full. See `docs/bugs/2026-10-24-agent-dispatch-run-evidence-table-unreadable.md`.

## [1.43.6] - 2026-10-24

### Added

- Split Agent Dispatch into three linked dashboards — Agent Dispatch, Agent Cost and Agent Activity — with an **Agents** link bar that carries the time range and Window between them. Every panel keeps its query, units and options; Agent Activity offers only the 1d/7d/30d windows its data supports.
- Export all Codex session activity and quota samples, expose agy sessions through the opt-in `bin/k3dm-agy` pass-through wrapper, and add activity and quota-efficiency coverage panels to Agent Dispatch.

- Record independent dispatch verification and report delivered-spec Codex token cost, awaiting verification, unknown specs, and review rework in the Agent Dispatch metrics and dashboard.
- Export Claude context compaction, post-compaction re-read, verified-spec, context-incident, and auto-compact threshold metrics from `bin/k3dm-dispatch-metrics`, and add the **Claude context and compaction** row to the Agent Dispatch dashboard (`docs/metrics/context-window-experiment.md`).
- Run dispatch specs on agy (Gemini 4 Argon) through the task dispatcher and record agent identity and usage in the dispatch ledger and metrics.

### Fixed

- Agent Activity: **Codex at API prices, all sessions** never showed a value, because one unpriced session (Codex's built-in `codex-auto-review` model has no public rate, and some sessions end before writing usage) hid the whole mode's cost. The exporter now sums the priced sessions and publishes `k3dm_codex_unpriced_sessions{window,mode,reason}` beside it; no price is invented.
- VectorDB dashboard: **Rows vs corpus docs** showed fractional document ticks on narrow ranges, and the corpus series hid the rows series when they were equal. Counts now render as whole numbers, rows as a line and corpus as points on top, with both values in the tooltip.
- Agent Activity: panel titles in the **Claude context and compaction** row and the series names under each bar were cut off, and the row started with an empty four-column gap left by the dashboard split. The row's stats are now 8 columns wide and its bar gauges 12, and every bar gauge on the dashboard is horizontal with the full name to the left of each bar.
- `make agy-wrapper-install` could overwrite the real agy binary with the wrapper; it now refuses to.
- Bug Tracking dashboard: the "Release (filed in)" dropdown took its options only from bug docs, so a new release with no bugs filed yet (v1.43.6 on the day it was cut) could not be selected. It now also reads the release labels of `k3dm_plan_release_docs`, so every release with plans or bugs is listed. The saved default moves to `v1.43.6`.

## [1.43.5] - 2026-10-24

### Fixed

- CI: the `lint` job installs a checksum-verified `promtool` 3.1.0, so the Bug Tracking and Agent Dispatch PromQL tests run against real promtool instead of falling back to `docker run`, which the tripwire blocks.
- Tests: the Grafana Overview PromQL parse guard expands `$__rate_interval` and template variables before `promtool check rules`; with promtool installed, it had rejected every valid rate panel.
- Tests: the cluster-up thread-dispatch test stubs `_analyze_failure`, so its failing-exit case no longer calls the real `agy`/`gemini` CLIs, which the tripwire blocks and fails the pytest run on.
- Lint: cleared 8 Ruff errors that CI reached once the earlier steps went green — a dead `thread_source` read in `_notify_job`, plus unused imports and placeholder-free f-strings in four test files.
- CI: the `lint` job is pinned to `ubuntu-24.04`. `ubuntu-latest` moved to Ubuntu 26.04, whose sudo-rs `visudo` rejects the wildcard argument in the macOS `chmod` sudoers rule, so the `install-sudoers.sh --dry-run` syntax check failed on every PR. The rules target classic sudo, which 24.04 still ships, so the check now runs against it.
- `hub_snapshot_list` now lists every verified and incomplete snapshot, and pruning removes all verified snapshots older than the newest configured keep count. SSH calls no longer consume the remote-name loop's standard input.
- `ask-docs` bug counts: a question about one state ("how many bugs fixed") led with that state's count and then the full breakdown, so the reply read "75 closed bug docs — 75 fixed, 6 open", as if 75 were the whole release. It now names the total it is part of: "75 closed bug docs of 81 — 75 fixed, 6 open". Counted answers also ended with `Sources: none` although they come from `scripts/bug-tally.py` over `docs/bugs/`; they now cite the tally script. The footer "Counted from docs/bugs/ at HEAD" now also names the commit it counted at ("at HEAD `5a31cf25`"), so a reply can be matched to the tree it describes; when `git rev-parse` fails the SHA is left out rather than printing the error.
- Bug Tracking: a bug doc whose Status starts with `LANDED` now counts as fixed. The status parser in `scripts/lib/hermes/prior_art.py` knew `FIXED`, `VERIFIED` and `IMPLEMENTED` but not `LANDED`, the word Claude's reviews write after landing Luna's fix, so those bugs showed as Open with no fix commit, and `make bug-tally` counted them open (plans already accepted `LANDED`). The usage-backfill P1 also records its fix commit and the 2026-10-23 live E2 in the `**Fix commit:**` / `**Live evidence:**` form the dashboard reads, so it now shows as live-verified.
- Agent Dispatch: the Claude panels now sit second from the top, under the first row of stats, so they show without scrolling. Three of them were broken. **Claude tokens per landed spec** always showed No data: `sum()` dropped the Pushgateway's `job`/`instance` labels, so the division matched nothing. It now uses `sum by (window)` and `on(window)`. **Claude data since**, **Claude at API prices** and **Claude per landed spec** used Grafana's default thresholds, which turn red at 80 (an epoch value, or any total over $80); they are now a fixed colour. **Claude tokens per day** plotted one bar against a numeric axis, because `groupingToMatrix` names its first column `date\model`, not `date`; it is renamed back so `xField` finds it, and a `merge` runs first, because an instant table query returns one frame per series and `groupingToMatrix` only reshaped the first one. Its options were also misnamed (`row`/`column`/`value` instead of `rowField`/`columnField`/`valueField`), so Grafana fell back to grouping by `Time` and plotted one bar against an epoch axis. The Claude panel descriptions and the dashboard reference now say the per-spec figures are time-overlap attribution, not what Claude spent on each Codex dispatch. `k3dm_dispatch_claude_api_cost_per_landed_usd` and the new `k3dm_dispatch_claude_tokens_per_landed` are published for releases only: in a time window they divided all Claude work, including spec writing and discussion, by landed specs.
- `bin/k3dm-dispatch-metrics`: a release's Claude cost counted only its 50 oldest landed specs, because the 50-row display cap also limited which specs were attributed. v1.43.5 has 92, so it showed $5.31 instead of $72.50. The total now counts every spec. The per-spec Claude rows stay capped at 50, but they are now the newest 50, the same specs the Per spec table shows. Claude rates for Opus, Sonnet and Haiku 5.5 come from Anthropic's pricing page (2026-10-24). Haiku uses its rate for prompts up to 100k tokens.
- `scripts/plugins/observability.sh`: post Prometheus rotation notices using the hub's
  `platform-ops-notifications` Secret when `SLACK_WEBHOOK_URL` is unset, without exposing the URL
  in curl arguments.


- `make restart-webhook` reloads the webhook LaunchAgent definition from its plist so environment changes take effect.

- Slack bot post failures now log the rejected channel and Slack error code, or the transport exception class.

- The status smoke check now reports ArgoCD's HTTP rejection code instead of calling a rejected
  password "HTTP unavailable"; `make argocd-admin-resync` revalidates the Vault copy and repairs
  it only when ArgoCD rejects it.

- The shared `observability-acg` ApplicationSet now generates per-cluster monitoring Applications for Hostinger and the ACG sandbox, preserving Helm release names and other clusters during sandbox teardown.

- Unscoped `tunnel_start` now requires an explicit SSH host and refuses to repoint existing tunnel agents without `TUNNEL_FORCE_HOST=1`; Hostinger reconcile sets that override for its recovery path.

- `make status` now shows stale hub snapshot age in hours, explains the seven-day threshold and
  snapshot command, and labels an unparseable timestamp as `age unknown`.

- Agent dispatch API cost time windows now use Codex session start time, and Projected / month
  scales by the days covered by the ledger rather than assuming a full seven days.

- The Agent dispatch dashboard's By model panel now uses an instant query, and Ledger coverage names its percentage "in the ledger".

- The cloud bridge journals request claims before execution and retries saved responses from a
  local outbox after push failures, so failed publication or a bridge restart never repeats an action.

- Codex usage backfills now schedule one metrics export, and dispatch metrics exports run single-flight with a pending rerun for events received during an export.

- Updated cluster teardown regression tests for the confirmed-teardown-first contract: failed or
  unverified AWS teardown preserves hub registration, and provider tests cover teardown ordering
  and unreachable hub behavior.

- Denied `e2e-remote` runners now point operators to `e2e-sandbox` or `e2e` as appropriate, and Slack help and the slash-command guide explain where each E2E command runs.

- Hostinger and sandbox SSH tunnel logs now prefix stderr lines with UTC timestamps, rotate above 5 MB, and use a 10-second SSH connect timeout. `cluster-down` preserves the running Hostinger tunnel logs.

- **Bug dashboard summary strip no longer truncates Fixed, Deferred and Scan age.** Nine stat
  panels shared 24 grid columns, so three were 2 columns wide and showed `Fix...`, `De...` and
  `Sc...`. The four open-priority panels, which only show a small number, are now 2 columns wide
  and titled `P0` to `P3`; every other panel is at least 3 columns.

- The CVE Auto-Patch dashboard now exposes running `wilddog64/*` images without VulnerabilityReports, alerts after six hours, and removes the ACG scan-job TTL that starved the single scan slot.

- Added `make codex-prune` to preview and remove landed task worktrees and branches across releases while preserving dispatch run data.

- Slack notifications for thread commands now reply in the originating thread before falling back to a slash-command response URL.

- `ask-docs` truncates long replies at a safe line boundary with a marker, and bug tallies omit zero deferred counts.
- Agent Dispatch dashboard panels now use explicit neutral colours, with green landed outcomes and orange refusal reasons.

- Bug counts now treat IMPLEMENTED documents as closed and label DEFERRED documents separately in Slack.

- Active Alert Instances now show a dash for missing alert labels; the empty-table explanation is in the panel description.

- The k3dm Bug Tracking table's **Bug** title column can now be filtered from its header while preserving the existing repository, release, and verification query selections.

- Fixed unbalanced PromQL parentheses in the Active Alert Instances dashboard queries and added
  offline validation for dashboard query expressions.

- Cloud-request diagnostic reports now include the webhook job ID so operators can match Slack
  results to the HTTP 202 response.

- `ask-docs` thread follow-ups now inherit the parent job's Slack routing context, so answers
  stay in the originating channel thread.

- App-cluster registration now continues when the existing Secret role-label lookup fails,
  applying the Secret without a role label instead of exiting silently.

- Slack thread-started jobs now record the Slack user ID in the actor field instead of only the
  user's role.

- Slack thread replies sent with **Also send to channel** are now routed to the webhook
  instead of being silently ignored.

- Slack `cleanup-stale-sandbox` now accepts only `confirm` for mutating runs and labels queued
  cleanup work as `confirm` or `preview`.
- Added a read-only preview for `e2e-sandbox-provision`; without `confirm`, the Slack target now
  reports ACG auth, hub readiness, and whether `ubuntu-k3s` would be reused or provisioned.

- Hermes PR Checks now cover the seven shopping-cart repositories in addition to k3d-manager and
  lib-foundation.

- **Bug Tracking now requires live proof to name its fix commit.** Newly LIVE-VERIFIED bug
  documents must include a **Fix commit:** header, and at least one evidence commit must contain
  that fix; this prevents valid pre-squash release-branch proof from being reported as stale.

### Added

- Offline Bug Tracking dashboard query coverage against producer-shaped metrics using real PromQL.

- API-origin cluster status, Hostinger status and diagnostics reports can start a thread in the
  configurable `K3DM_STATUS_CHANNEL_ID`; slash-command reports keep their original destination.

- Agent dispatch's Per spec table has a totals row: Codex tokens, Codex time, Codex runs and API
  equiv. are summed over the selected window or release. Time to land is left out, since the Time
  to land stat already shows its mean. By model bars now start at zero, so the smaller model's bar
  is no longer drawn empty.

- Agent dispatch's Per spec table links each task name to its plan or bug document on the task's release branch.

- The Bug Tracking Release plans table shows each plan's implementation order and prerequisite plans, with rows sorted numerically by order.

- The Agent dispatch ledger records cumulative Codex session input, cached-input and output tokens;
  its dashboard estimates API-equivalent costs by task, scope and model, plus ledger coverage and
  subscription costs. Prices are explicitly maintained in `scripts/etc/agent/codex-model-prices.json`.

- The k3dm Agent dispatch dashboard's Window selector now lists each release from v1.43.0 (the start of the
  dispatch ledger) after 1d, 7d and 30d. A release scope counts that release's lands and refusals whenever
  they happened, so a release's totals stop shifting as time windows roll over; the time-window output is
  unchanged. The Bug Tracking Plans table's Dispatch cell opens Agent dispatch on that release, Agent
  dispatch's Release cell opens Bug Tracking on it, and each dashboard links to the other at the top.

- The cloud bridge accepts `diagnose-pods-all` (`provider` only), the bridge form of `/cluster-diagnose <provider>`: it sends the webhook's fixed `get-pods-all` action and returns `kubectl get pods --all-namespaces -o wide` through `job-status`.

- `make codex-land-pending SLUG=... TEST=...` lands a finished Codex task while Claude is away. It commits with the spec's commit message, lands and pushes, then marks the spec `LANDED — Claude review pending`; it refuses a task that has not exited successfully and never marks anything verified.

- The k3dm Bug Tracking dashboard forecasts remaining release ranges from tagged release cadence and an explicit milestone inventory. The forecast sits between the plan tiles and the Plans table; its Remaining releases table lists only unshipped milestones (the plan count no longer adds rows for shipped releases) and hides the `job` and `instance` labels. The table follows the dashboard's Release selector; the tiles stay whole-path.

- The k3dm Bug Tracking dashboard now inventories release plan documents with separate execution, verification, approval, and dispatch states. Each plan name links to its document, and the top tiles now read Bugs filed / open / fixed; hidden metadata columns use `custom.hidden`, because `hideFrom` does not hide a table column.

### Changed

- E2E failure tables now expose source run dates and current matching-run status, with shared
  service/tier/runner filters and exact Run ID selection. The guide clarifies instant-query,
  retention, and row-cap semantics.

## [1.43.4] - 2026-10-18

### Added

- **Bug Tracking records live-verification evidence.** Bug docs can record the date, run,
  environment, scenario, proving commit, and Acceptance IDs for each live proof. Metrics expose
  whether that proof is current, stale, missing, unchecked, historic, or not applicable; the
  pre-commit guard and `make check-bug-evidence` flag newly LIVE-VERIFIED docs without evidence.
  See `docs/plans/v1.43.4-bug-live-evidence-record.md`.

- Added admin-confirmed `e2e-sandbox-provision`, which provisions a missing or dead disposable
  ACG sandbox through the `k3s-aws` lifecycle before running Tier 2, while reusing healthy sandboxes.

- **Bug Tracking table shows the fix and verification commits.** `k3dm_bug_info` gains `fix_sha`
  and `verified_sha`, shown as Fix commit and Verified commit after Fixed in.

- **Bug Tracking table shows when a bug was verified and live-verified.** `k3dm_bug_info` gains
  `verified_at` and `live_verified_at`: a date written right after the `VERIFIED` / `LIVE-VERIFIED`
  keyword in the Status line, otherwise the UTC time of the first commit that set that Status. The
  table shows each one in its own column next to its status: Verified, Verified at, Live-verified,
  Live-verified at (`2026-10-16 21:35Z`, or `—` when not verified). The
  existing `verified` / `live_verified` labels, the summary tiles and the Hide live-verified filter
  are unchanged, and a git failure falls back to `true` rather than dropping the series.

### Fixed

- `make down` on `k3s-aws` now removes sandbox Pushgateway and frontend browser launchd agents
  even when the Hub is kept; see `docs/bugs/2026-10-17-make-down-keep-hub-leaves-sandbox-pushgateway-forward.md`.

- Bug Tracking now keeps Open for counting fixed bugs until they are LIVE-VERIFIED; see
  `docs/bugs/2026-10-17-bug-table-open-for-stops-at-fix-not-live-verify.md`.

- Tier 2 now uses the hub's sandbox deployment and switches Stripe on with a per-cluster profile
  label, resetting the registration to mock mode when the run exits.
- `make down` / `bin/cluster-down` on AWS now prints a cloud-teardown summary and exits 1 when the
  CloudFormation stack lookup or delete fails, instead of reporting success; invalid credentials
  stay exit 0 but are reported as UNVERIFIED, not "sandbox already removed". See
  `docs/bugs/2026-10-15-aws-cluster-down-unverified-teardown-success.md`.

### Changed

- Bug Tracking now opens on the current release, sorts rows by release then priority before status,
  and defaults Verified fixes to Show all.

## [1.43.3] - 2026-10-16

- Added: Hermes now publishes per-check CI status for open k3d-manager and lib-foundation PRs,
  with a dedicated k3dm PR Checks Grafana dashboard.
- Added: the Bug Tracking dashboard now tracks lib-foundation bugs with a Repo selector and
  lib-foundation's own release tags.
- Added: the Bug Tracking dashboard counts fixes under the release that changed each bug to fixed,
  including fixed-in metrics, a priority chart, and a Fixed in table column.
- Added: the Agent Dispatch dashboard now shows readable token averages, per-spec Codex cost and
  run counts, and mean Codex and wall-clock time to land, with a bounded per-spec table.
- Fixed: `cluster-up` keeps the fallback ACG TTL watcher out of the terminal and leaves ownership to launchd.
- Fixed: a slow VectorDB metrics publish no longer marks a completed index run as failed, and bug
  metrics read tracked documents in batches.
- Security: lib-foundation v0.5.3 (subtree). On macOS, `_secret_store_data` no longer puts the
  stored value (Vault unseal shards, signing keys) on the `security` command line where any
  same-user process could read it, reports a failed Keychain write instead of returning success,
  and keeps the existing item when a write fails.
- Fixed: `e2e-sandbox` now reuses the Argo CD installed by `cluster-up` in `cicd` instead of
  attempting a second Helm installation that conflicts with existing CRD ownership.
- Fixed: the Bug Tracking table no longer drops its Fixed in, Verified and Live-verified columns
  when the selected release has only open bugs. Unfixed bugs now carry a `-` placeholder on those
  labels, shown as a dash, and the Hide live-verified filter keeps them.

## [1.43.2] - 2026-10-16

### Added

- The k3dm Bug Tracking dashboard now classifies bug documents by status and live verification,
  shows a per-release Open/Fixed/Verified/Deferred summary, and includes fixed documents in its table.
- The k3dm Bug Tracking dashboard now lists open bug documents with priority, title,
  filed date, age, and links to the scanned branch.
- The k3dm Bug Tracking dashboard can filter open bugs and priority stats by filed-in release.
- Added Hermes Kine compaction-age persistence, Pushgateway gauges, and the
  `HubKineCompactionStalled` warning alert so a dead compaction loop is detected
  without relying on Slow SQL or a short log window. The alert directs operators
  to a planned rebuild and warns not to restart the k3s server.

### Changed

- The k3dm Bug Tracking dashboard now separates VERIFIED from LIVE-VERIFIED with a dedicated label, column, tile, and filter. The Verified column reads "✓ verified"; only Live-verified reads "✓ live".

### Fixed

- E2E failure panels now count a run that fails before any test runs as one `aborted at <phase>` failure group while keeping Top failing specs empty.
- `make smoke` now discovers the shopping-cart target from ArgoCD and refuses ambiguous or mismatched application/context selections instead of silently checking the infra context.
- The k3dm Bug Tracking dashboard now orders releases newest first by version in its table and dropdown.
- `make hub-recover-all` now approves first, tears down the existing hub and exact-name
  k3d leftovers, rebuilds it, and resumes the selected data export, including when the hub is absent.
- Offline suite case-count alerts now apply only to complete `test-all` runs, and
  incomplete runs are reported separately when a stage stops before later suites execute.
- `E2EVerificationStale` now checks the latest successful e2e run across
  all runners, so an idle runner cannot make a recently verified service look stale.
- `make e2e-republish RUNNER=m2` restores retained runner E2E results after a hub rebuild,
  and `E2EResultsMissing` alerts when the hub has no E2E results.
- The Agent Dispatch dashboard's Landing success panel now aggregates
  both sides of its PromQL ratio, so the 7d success percentage renders instead
  of showing No data.
- The Checkout Load Test dashboard is now deployed to app clusters only; the ACG
  dashboard ApplicationSet excludes its empty copy from the hub.
- `DR_DRILL_KEEP=1` now preserves the drill kubeconfig with the kept cluster and prints
  the exact `kubectl` command for inspecting it; deleted or never-started drills still remove it.
- The DR drill's Vault checks now run under `nounset`, preserving their true or false
  result instead of masking unbound-variable failures with temporary `set +u` wrappers.
- Hermes Kine evidence now puts the compaction age first and formats ages and
  `state.db` sizes with human-readable units, reducing noisy per-poll sensor labels.

## [1.43.1] - 2026-10-11

- Changed: the DR drill's Keychain guard now defaults to `enforce`: a call outside the scoped allowlist exits 44 before it reaches `security`. The audit drill on the M2 after the unseal-cache fix reported no unexpected calls, which was the condition for the flip; `DR_DRILL_CREDENTIAL_POLICY=audit` still records without refusing.
- Fixed: DR drills now isolate Vault unseal-key caches under `k3dm-vault-unseal-drill` and clear them at teardown, preventing overwrites of the host cache.
- Fixed: v1.43.1 hub-data recovery now resumes from slurped checkpoints,
  restores the approved export from one run-local clone, pins verification to
  the selected context, preserves resume failures in the report, and makes
  `hub-recover-all` return refused approval status 2.
- Added: attended `make hub-data-recover` and `make hub-recover-all` flows with
  target validation, resumable checkpoints, shared drill verification and an
  auditable restore report.
- Added: the DR drill now audits Keychain service/account access through a redacting allowlist
  shim and refuses restore or teardown targets that are not the isolated `dr-drill` cluster.

## [1.43.0] - 2026-10-11

- Fixed: the first live daily-export run pushed and verified its export, then failed the prune,
  and `make hub-data-export-setup` failed its self-test. The "legacy export" notice was sent
  through `_err`, which exits in lib-foundation, so a warning stopped the prune; it is now a
  warning. Setup's self-test listed Vault while `_vault_login`'s admin session was still set, and
  that session's token is injected on stdin ahead of the list call's own token and path; setup now
  drops the session before the self-test, so it runs exactly as the unattended export does. The
  hub_data test harness stubbed `_err` without exiting, which hid both; it now exits like the real
  one, and that surfaced two more of the same kind (restore's exit 2 for a missing context, and the
  manifest check swallowing its caller's context message), both fixed.
- Added: the hub data export now runs daily and unattended (launchd, 03:30 on the M4), which cuts
  the worst-case data loss from a week to about a day. It no longer generates a Vault root token
  from the Keychain unseal shards: it lists Vault with a list-only Kubernetes login
  (`make hub-data-export-setup` creates the service account, policy and role once), so nothing
  unattended reads the shards. Each run pins the hub context, checks every file against a manifest
  that now covers `pv-pvc.yaml` and `inventory.json` before uploading, confirms GitHub holds the
  exact commit and that a fresh download of the new export verifies, and only then records success
  and prunes. Prune removes exports older than five days but always keeps the newest and the last
  one a drill proved good, rewrites the `snapshots` branch with `--force-with-lease` so the repo
  actually shrinks, and refuses when it cannot read the drill results or verify a kept export.
  Exports made before this change verify as legacy. The run takes a lock that records its owner,
  so a run killed mid-export does not block later ones. Metrics go to the hub Pushgateway (job
  `k3dm-hub-data-export`), with `HubDataExportFailed`, `HubDataExportStale` (36 h) and
  `HubDataExportNeverRan` alerts.
- Added the attended weekly hub disaster-recovery drill: durable Vault shards,
  encrypted claim exports, isolated M2 restore, result publishing, freshness
  checks, and DR alerts. Architecture and diagrams: `docs/architecture/hub-dr-drill.md`.
- The E2E dashboard's Recent runs table now shows each run's date and a "Status now" column
  (`passed`, `still failing`, or `fixed: passed <date>`), newest first. Before, an old failed run
  stayed in the table with no date and no sign that a later run had passed, which read as a
  current failure.
- Fixed: `vault operator init` now runs detached inside the Vault pod and writes its output to a
  file there, which the caller reads back with retries. Before, a dropped `kubectl exec` stream
  during the raft election lost the only copy of the keys while Vault itself had initialised, which
  failed the DR drill at Phase 2 twice. If the output cannot be read back, the keys stay in the pod
  and the error says where.
- Fixed: the hub data export never wrote `inventory.json`. It counted Keycloak users as Postgres
  role `postgres` (the hub's role is `keycloak`) and LDAP entries with an anonymous search under
  `dc=shopping-cart,dc=local` (the hub refuses anonymous binds and its base is `dc=home,dc=org`).
  The export ignored the failure and pushed anyway, so every drill would have failed at restore.
  Both counts now use the pod's own credentials (`$POSTGRES_USER`; LDAP over `ldapi` as the server's
  uid), the drill's V3/V4 checks share them, and the export stops before pushing when the inventory
  fails.
- Fixed: `make dr-drill-publish` refused every real result with "refusing unexpected M2 result
  path". The M2's shell expands `~` before `find` prints, so the path was
  `/Users/<user>/.k3dm/dr-drill/<ts>.json`, but the check compared it to a literal `~/` prefix. The
  test stub printed the literal `~` form, which ssh never returns, so the tests passed. The script
  now lists from inside the result directory, accepts only `./<ts>.json`, and reads that name by a
  path relative to the M2 home. The stubs print the real shape, and a new test refuses a listing
  from a subdirectory.
- Fixed: `make hub-data-export` could never generate its Vault root token, which is why the run 15
  export's Vault listing was empty. `__vault_exec_kubectl` declared `local stdin_payload` with no
  value and read it on calls that send no stdin (the first `generate-root -generate-otp`). Under the
  export's `set -u` that aborted with "stdin_payload: unbound variable". The drill ran the same
  code under `set +u`, so it never failed there. The variable now starts empty, and a test runs
  the no-stdin path under `set -u`; it fails on the old line.
- Fixed: DR drill check V2 passed without checking anything (drill run 15). The export recorded
  `"vault_paths": null` because its `secret/` listing came back empty and the export ignored that:
  its "non-empty" check expected `{"data": [...]}`, but `vault kv list -format=json` prints a bare
  array, and its exit status was never read. V2 then iterated `null` inside an unchecked process
  substitution, never checked the root token, and passed with zero paths. The export now stops
  before pushing, saying whether the root token or the listing failed. V2 fails on an inventory
  with no paths and on an empty token, lists the restored `secret/` once, and names any recorded
  path that is missing. (It used to run `kv list` on each name as if it were a full path, which
  could not have worked.) The test stubs now print Vault's real array shape.
- Fixed: the DR drill never unsealed the restored Vault (drill runs 13 and 14). It piped the shard
  into `vault operator unseal -`, but `operator unseal` has no stdin form: it sent a literal `-` as
  the key, and Vault answered "'key' must be a valid hex or base64 string" whatever the Keychain
  held. The drill now sends the shard with `vault write sys/unseal key=-`, which does read stdin,
  so the shard still never appears in any argv. The test stub had accepted `unseal -` as a stdin
  read; it now fails the way real Vault does, so the old command turns the green-run tests red.
  `operator generate-root` and `-decode` do document `-` as stdin and are unchanged.
- Fixed: a malformed DR unseal shard reached Vault, which refused it with "'key' must be a valid
  hex or base64 string" (drill run 13). The DR shard import stored whatever line it read, with no
  check and no `\r` strip, unlike the normal unseal cache. Import, export and the drill now strip a
  trailing `\r` and refuse any shard that is not base64 or hex, naming the shard number but never
  its value. A bad copy now fails at import instead of in the drill.
- Fixed: when `vault operator unseal` failed, the DR drill threw away its output, so a shard Vault
  rejected looked the same as a failed `kubectl exec`. The drill now prints the error lines from
  that output (at most five), and drops any line that contains the shard.
- Fixed: the DR drill's unseal failed with no message when the M2 Keychain had no shard count, a
  count that was not a number, or a missing shard. Each case now prints which Keychain item is
  wrong (never its value), and a rejected shard names the unseal step.
- Fixed: the DR drill unsealed the restored Vault the moment the restore scaled it back up. The new
  `vault-0` was still pulling its image (55 s on a node that had not run it), so the exec failed and
  the drill reported `failed: unseal` with no reason, although the restored Vault was fine
  (initialised, sealed, 1 of 1 shares). The drill now waits up to `DR_DRILL_VAULT_START_S` (300 s)
  for `vault-0` to be Running and its API to answer, and says which wait ran out.
- Fixed: the DR drill restore exited silently at the second claim. It applied Keycloak's manifests
  from `../shopping-cart-infra`, a path that exists on neither Mac, ignored that failure, and then
  scaled the missing `deployment/postgres-keycloak` to 0 with its error sent to `/dev/null`. The
  raw manifests could not have started postgres anyway: they need a kustomize-generated ConfigMap
  and an ExternalSecret the drill never applies. The drill now applies its own
  `scripts/etc/dr/postgres-keycloak.yaml` (postgres only, 0 replicas, no password: the restored
  data directory is already initialised) before any claim is touched, and a scale failure prints
  which workload failed.
- Fixed: the DR drill's default-deny egress policy also blocked the drill cluster's own API server.
  Vault writes its init state to its pod labels through the API server and holds the
  `operator init` response until that write gives up, so the CLI timed out ("context deadline
  exceeded") after Vault had initialised, and the keys were lost. `bin/hub-up` now adds a
  `dr-allow-apiserver-egress` policy in each drill namespace: TCP to the cluster's `kubernetes`
  endpoint only, as a /32. The internet stays blocked, and V0 still checks that.
  The same policy also blocked traffic between drill pods, so ESO could not log in to Vault and the
  LDAP step timed out waiting for `openldap-admin`. Egress to pods in the `secrets` and `identity`
  namespaces is now allowed.
- Fixed: the DR drill tests pinned their export to 2026-10-09T12:00Z and began failing the 26 h
  freshness check on 2026-10-10 at 14:00Z; the fixture now uses the current time.
- Added: `bin/k3dm-codex-dispatch` (`make codex-dispatch`) runs each Codex spec in its own git
  worktree with isolated state, so several specs can be implemented in parallel without touching the
  operator checkout. `land` checks scope against the spec's `## Files` table before it fast-forwards.
  It takes exactly one of `--test CMD` or `--no-test`; the test runs in the rebased task worktree,
  so two tasks that rebase cleanly but break each other are refused. A landing lock stops two lands
  racing, only one networked task runs at a time, and `resume` sends a follow-up prompt to the same
  Codex session. The scope comes from the spec as it was dispatched, not the task's working copy, so
  a task can no longer widen its own allowlist by editing the spec. `start` detaches from the
  caller's stdout. A ledger (`ledger.jsonl`) records start, exit, land, refusal, resume and abandon
  events; `bin/k3dm-dispatch-metrics` turns it into 1d/7d/30d throughput, landing, intervention and
  token gauges for the new k3dm Agent Dispatch dashboard. See `docs/howto/codex-dispatch.md`.
- Added: bug priority as metadata. Every new `docs/bugs/` file carries `**Priority:** P0`–`P3`
  directly under `**Status:**` (urgency, separate from Severity), and a pre-commit hook checks the
  staged file. The three status formats in use are parsed into one state, the archive is excluded,
  and priority and state appear in `/ask-docs` answers, in Pushgateway metrics and on the Bugs
  dashboard. `make bug-tally` counts bugs per release, and count questions ("how many P1 bugs in
  v1.42.0") are answered from that tally before any model runs. All 30 open bug docs were
  backfilled with a priority.
- Added: Hermes R10, an approval-gated repair that deletes a failed Job whose CronJob spec has since
  changed, so `KubeJobFailed` stops firing for a failure the current spec can no longer produce. A
  new `superseded_jobs` sensor finds them: failed, not active, owned by a CronJob in `identity`,
  `monitoring` or `cicd`, with a container fingerprint (names, images, commands, args) that differs
  from the CronJob's template. Hermes proposes the deletion; a human approves it in Slack.
- Changed: `make appsets-reapply` rolls out in two stages. Every ApplicationSet manifest carries
  `k3dm.k3d.io/rollout-stage` (`hub` or `app-cluster`), and an unlabelled or unknown stage refuses
  before anything is applied. The hub stage is applied and confirmed first (its own Applications on
  the branch, none `Degraded`), then the app-cluster stage. `APPSETS_STAGE=hub` stops after the hub
  so it can soak. The confirmation now waits for the ApplicationSet controller instead of reading
  stale state, the shared preparation runs once, and each stage line names its scope.
- Fixed: Hermes stopped with exit 78 and no alert after a Homebrew upgrade removed
  `/opt/homebrew/bin/python3`. The Hermes, webhook and cloud-bridge LaunchAgents now run
  `/opt/homebrew/opt/python@3.14/bin/python3.14`, the installers refuse when it is missing, Hermes
  pushes a heartbeat after every poll, and `HermesNotRunning` fires when it is older than 15 minutes.
- Fixed: the scheduled vector-store index never pruned renamed or deleted docs, because Hermes
  always passes `--limit` and the prune was disabled under it. A safety valve refuses to prune more
  than max(20, 5%) of the store, and `VectorDBIndexDrift` explains a row-count mismatch.
- Fixed: the vector-store dashboard showed an expired index pause (2026-10-05) next to a `success`
  result; a successful run now clears the pause from state and metrics.
- Fixed: the k3dm Alertmanager Delivery dashboard counted 39 upstream-image Trivy findings and a
  down ACG sandbox as 41 warnings, hiding the actionable ones. It now separates actionable,
  security and synthetic alerts.

- Fixed: the k3dm Bug Tracking dashboard stacked every panel in one narrow column with raw label
  legends and a red Scan age at a healthy 400 s, and it could not show bugs per release. Hermes now
  also publishes per-release counts (`k3dm-bug-releases`: the current release branch and the five
  shipped releases before it, from `scripts/bug-tally.py`). The dashboard is laid out in three rows:
  the current release, stacked bar charts for the six releases by priority and by open vs fixed,
  and the all-time open counts. Each priority and state keeps one colour whatever
  the data order, empty segments are dropped in the query rather than labelled `0`, and counts are
  in the hover tooltip, because Grafana drew stacked labels on the wrong segment and hid small ones.
- Fixed: the first scheduled hub data export (03:30, 2026-10-11) failed with `missing age recipient:
  ./scripts/etc/dr/age-recipient.txt`. The plugin's repo-file defaults were relative to the caller's
  directory, which was right for every manual run from the repo and wrong under launchd, which starts
  in `/`. They now resolve from the plugin's own path. The `HubDataExport*` and `DRDrill*` alerts had
  never loaded either: `prometheusrule.yaml` is not synced by ArgoCD, so the how-to now applies it
  explicitly and proves the schedule with `launchctl kickstart`. The data repo's drill freshness
  workflow ran a k3d-manager path that does not exist in that checkout; it now runs the installed
  `drill-freshness.sh`.
- Fixed: `/ask-docs` bug counts ignored ranges such as "last two releases" and listed every
  release since v1.1.0 out of version order. Count questions now accept `last N releases` and
  `this release`, counting back from the current release branch, and all-release answers are
  sorted newest first, skip releases with no match and show at most ten.

## [1.42.0] - 2026-10-09

### Added
- **Expired ACG sandboxes are cleaned off the hub automatically.** A new launchd agent (`make install-sandbox-reaper`) checks every 10 minutes; once every app of a `k3s-aws` registration has been Unknown for 30 minutes and AWS confirms the sandbox is gone (stack deleted or credentials dead), it removes the registration and its Applications with `bin/cleanup-stale-registration` and posts a Slack notice. Covers expiries that `make down` never saw.
- Added `make appsets-reapply` and `make appsets-check` for the release ApplicationSet reapply step.
- The Hermes host disk-space sensor now probes the Hostinger node root filesystem.
- The **CVE Auto-Patch** dashboard has an **Open critical CVEs in our images (not remediated)** table. The remediation status tables only show CVEs that auto-patch acted on, so a critical with no newer fixing image (CVE-2026-47884 in payment, whose fix needs Spring Boot 4) was invisible there.
- The **k3dm Alertmanager Delivery** dashboard has a **Firing alerts** table that lists every alert firing now (the always-on `Watchdog` and `InfoInhibitor` meta-alerts excluded; `InfoInhibitor` had shown up as a confusing `none` severity in the count) with its severity, cluster, namespace and, for Trivy alerts, the image. The existing stat only counted alerts by severity, so seeing which 40 warnings were firing meant opening Prometheus.
- `make prometheus-rules` applies only the hub PrometheusRules (`scripts/etc/prometheus/rules/*.yaml`, with the same `CF_DOMAIN` substitution as `make observability`) so a new or changed alert rule, such as the host disk-space alerts, can go live without a full observability redeploy. Dashboards already sync from git; rules did not.
- Added the Hermes host disk-space sensor, Pushgateway gauges, Grafana dashboard, and low/critical/stale alerts.
- `make snapshot` automatically prunes verified snapshots after a successful capture (disable with
  `K3DM_SNAPSHOT_AUTO_PRUNE=0`) and checks M2 free space before upload via
  `K3DM_SNAPSHOT_MIN_FREE_GB`.

### Security
- **Every relayed Slack slash command is capped at the caller's mapped role.** The relay forwarded the
  command and the webhook trusted the role it was told, so a reader-mapped Slack user could reach an
  admin command. The webhook now resolves the role from the Slack caller itself and can only narrow it.
- **`/ask` keeps `ask-bash` inside its file scope** for shell strings as well as argv, with an OS-level
  read boundary, and passes the prompt after `--` so a dash-led prompt cannot be parsed as a CLI option.
- The relay acknowledges Slack bot-echo events at the edge instead of forwarding them to the webhook.
- The Slack-triggered infra ArgoCD upgrade (`/api/v1/argocd-upgrade`) requires an explicit
  confirmation, so shared infrastructure cannot be mutated by an accidental command.

### Fixed
- A webhook-run `make test-all` publishes its fallback Grafana metrics again. The publisher
  referenced an undefined `REPO_ROOT`, and the caller's broad `except` reduced the `NameError` to a
  log warning, so the fallback never ran ([PR #138 findings](docs/issues/2026-10-09-copilot-pr138-review-findings.md)).
- Slack events larger than 4 KB were truncated before signature verification, so every large
  event failed it; the webhook now verifies the full body (up to 64 KB, `413` above).
- **Slack replies stay in their thread.** Top-level jobs, `/cluster-status`, `/cluster-diagnose`,
  stale-sandbox cleanup and three other commands now open a thread and keep every follow-up in it,
  with the source channel preserved; handled thread commands no longer fall through to
  "unknown command", authorization failures are reported, and namespace-first pod diagnosis is accepted.
- `/ask` replies drop the CLI preamble before the answer marker; `/ask-docs` propagates model
  failures instead of answering empty, and redaction no longer mistakes ISO dates for phone numbers.
- `cleanup-stale-sandbox` no longer boots out Hostinger's Pushgateway port-forward, and reports its
  own failures.
- **k3dm Tests dashboard:** cloud and local `test-all` runs publish failed-case details, a run
  classification, the Make exit code and a last-success time that survives a failed run; stale
  failure series are removed, a **Failures in selected time range** table keeps earlier failures
  visible after a passing run, and the **Last run** stat is neutral-coloured instead of always red.
- Hub snapshots capture claims as in-node tar streams, map PV hostnames to the logical node, drop
  the Trivy cache claim and rename a snapshot only after it verifies; the hub-deletion guard
  returns instead of exiting and performs real reads under `DRY_RUN`.
- Hermes counts stale values-branch Applications separately from source references.
- The e2e runner refreshes mutable images and keeps result cleanup best effort; the recording
  fixture extraction is stateful.
- The vectordb reachability panel drops its unlabelled sparkline; the disk sensor's default M2
  path is `k3dm-snapshots` and its free-space panel shows bytes.
- Hostinger frontend is repinned to main `05ec17e3` (login-callback timeout, Tailwind v4) and
  payment to the clean Spring Boot 4 image.
- `/ask-docs` now lists newest matching bug, issue, plan/spec, or retro documents by date for kind-specific recent questions, filters done statuses when requested, and renders CommonMark bold as Slack bold.

- **The k3dm Host Disk dashboard had no tags**, so it was the only k3dm dashboard missing from tag filters in the Grafana dashboard list. It now carries `k3dm` and `disk`, and a new BATS guard fails when any provisioned dashboard (`platform-ops/grafana-dashboard-*.yaml`, `grafana/dashboards/*.yaml`) ships with no tags.

- `make down` now deregisters sandbox Applications matched by their ArgoCD destination server.
- `make down` preserves the Hub Vault LaunchAgent when the Hub is kept.
- ArgoCD ApplicationSet live overrides now resolve Istio CNI directories for the live destination cluster, so a Hostinger destination cannot inherit the shell's sandbox cluster provider.
- Added the warning-level `ArgoCDAppProgressingStuck` alert, which fires after 30 minutes for any ArgoCD app that remains Progressing.
- Kept the GHCR PAT out of `kubectl` argv when minting shopping-cart pull secrets by applying an in-shell dockerconfigjson manifest on stdin.
- Guarded the preflight wait-loop app-status read so empty or newline-less kubectl output keeps polling instead of tripping `set -e`.
- The watchdog now recovers a Ready node whose kubelet tunnel is dead (API server 502 dialing `:10250`) after `K3DM_NODE_TUNNEL_THRESHOLD` consecutive ticks (default 6), while a slow `/healthz` stays advisory; see [the dead kubelet tunnel bug](docs/bugs/2026-10-09-node-health-watch-ignores-ready-node-with-dead-kubelet-tunnel.md).
- `make cleanup-stale-registration CLUSTER=<name>` works again. The target passed
  `--cluster <name>` as two words, but `bin/cleanup-stale-registration` only accepts
  `--cluster=<name>`, so every run (even the dry-run preview) exited 2 before reading anything.
  The script's own tests called it directly, so nothing covered the Makefile wiring; a new BATS
  case now runs the make target against a stubbed `kubectl`.
- `make test-all` now records and publishes its pass or failure result to the `k3dm Tests`
  Grafana dashboard while preserving the original test exit code; `make test-metrics` remains
  an always-zero compatibility wrapper.
- Hub deletion now requires a fresh verified M2 snapshot unless the operator explicitly sets
  `DISCARD_HUB_DATA=1`; `make status` reports local snapshot freshness and
  `make hub-retain-pvs` applies the operator-run PV safety net.
- Hub snapshot pruning now keeps the newest verified snapshots instead of deleting them.
- Alertmanager now sends SMS recovery texts, has a Docker-backed pytest suite for notification
  deduplication, repeats, recovery, routing guards, and resolved-template rendering, and supports
  `make alertmanager-config` to re-render and apply only its hub Secret.

### Changed

- Retired the orphaned osixia LDAP PVC claims from Hub snapshots and stopped
  `cluster-up` from adding the `identity/ldap` source to the identity Application;
  see [the OpenLDAP CVE bug](docs/bugs/2026-08-02-openldap-legacy-image-cve-and-trivy-alert-grouping.md).
- **The "Trivy Operator Job Reconcile Errors" panel is readable now.** Errors are rare, so the
  old line chart drew isolated dots labelled `{}` (an unnamed `sum(...)`), with a bucket size
  that changed with the zoom level. The panel now draws one bar per hour, names the series
  `errors / hour`, and has a description that explains what a burst usually means. The query
  is unchanged.

## [1.41.0] - 2026-10-06

### Added

- `make acg-watch`, `make acg-watch-stop` and `make acg-watch-check` wrap the sandbox TTL watcher:
  install or remove the launchd agent (`acg_watch_start` / `acg_watch_stop`), and print the
  sandbox's remaining minutes without extending it (`acg-extend-test --check`). Reinstalling the
  agent was the step needed to pick up lib-foundation v0.5.1's 30-minute interval, and it had no
  make target. `URL=` is optional on all three. See `docs/bugs/2026-10-06-acg-watch-make-targets.md`.

- Python agent-audit protection via lib-foundation v0.5.0, plus the hermetic pytest guard for host
  executables, remote Git, and non-loopback network calls.

- Added `make embed-cache-backup` and `make embed-cache-restore`. Backups use a consistent SQLite
  snapshot and atomic replacement; restores merge by content hash and never overwrite existing vectors.
  The cache now records model, dimension, task type, content hash and last use (schema v2), rejects
  incompatible rows on read, and `make embed-cache-stats` / `make embed-cache-prune` show and trim it.
  Prune deletes only vectors that are both stale and unused for 90 days; rows carried over from v1 or
  from a restore are stamped on arrival, so the first prune cannot empty an existing cache.
- `make embed-cache-seed` fills the cache from the hub store without Gemini calls.
- Embed-cache backups and restores may use `host:path` scp destinations, with atomic remote backups; each ssh/scp
  step retries a dropped link twice.

- `make hub-restore` / `make hub-recover` restore rebuilt Hub credentials and local agents from one
  GUI-backed Terminal session.

- Added `make hermes-approvals-kv`, `make hermes-drain-token`, `make hermes-approvers`, and
  `make hermes-approvals-setup` for opt-in Slack approvals. The drain token reaches `security`
  through `security -i` stdin, never argv; it is read back and compared before being pushed, and
  the approver allowlist is validated before Cloudflare credentials are read.

- `make up CLUSTER_PROVIDER=k3d` and `make hub-up` now rebuild the local hub only.

- Cloud bridge throughput: slow health calls run off the polling loop, and queued Make jobs are followed to `.final.json` responses with artifacts.

- Cloud sessions can bring the disposable ACG sandbox up or down through provider-bound, fixed `sandbox-up` and `sandbox-down` actions; the hub and Hostinger cluster remain unreachable.

- Webhook and cloud-bridge log levels (`error`, `warn`, `info`, `debug`) with
  redaction-safe request lines; use `make webhook-log-level LEVEL=debug` to
  update the LaunchAgents.
- Make jobs now stream local output to a capped `make.log`; inspect it with
  `make job-log ID=<job_id>` without publishing it as job-status output.
- The daily cleanup agent now prunes finished webhook jobs and rotates oversized
  `k3dm-*.log` files while preserving active jobs and the original log inode.
- Failed webhook jobs now create redacted prior-art notes; `make harvest-job-failures`
  copies them into the tracked corpus with recurrence deduplication.
- `find-similar-docs` results now include clickable GitHub links, pinned to the checked-out release
  branch (or `main`), with `K3DM_DOCS_BRANCH` and `K3DM_DOCS_REPO_URL` overrides.

### Changed

- CI now installs Ruff, runs `make lint-python`, and validates Kubernetes manifests with
  `make validate-manifests` after the pytest suites.

- `index-docs` keeps a local, content-addressed embedding cache keyed by model, dimension and task
  type, so a lost Hub store is rebuilt without Gemini calls. Cache misses embed the newest dated
  docs first, and the summary reports cache hits.

- `scripts/lib/agent_rigor.sh` is now a shim to the lib-foundation copy, bringing in the
  `# agent-audit: remote-sudo` marker. The local fork had drifted since v1.8.0, and `_agent_lint`
  (opt-in) now also covers staged `*.js` and `*.md`.

- ACG sandbox critical alerts now email through `platform-warning`; only hub critical alerts
  continue to use the SMS gateway.

- `make down` now preserves the long-lived local Hub by default; pass `DELETE_HUB=1` only when the Hub and its access layer should also be deleted, reducing the blast radius of routine sandbox teardown.

- Cloud-session round trips now poll every 5 seconds while active and skip a redundant bridge
  fetch, reducing the typical 30–90 second latency caused by the old 60-second bridge tick and
  30-second client poll.

### Fixed

- The hub's `federate-acg` scrape timed out on every attempt, so no sandbox metrics reached the
  hub and `TargetDown` fired for the whole sandbox lifetime. k3s exposes the embedded apiserver,
  etcd and scheduler metrics on the kubelet endpoint, so the `job="kubelet"` match federated
  about 50,000 control-plane histogram series — a 37 MB response that took 15 s against a 10 s
  timeout. The match now excludes `apiserver_`, `etcd_`, `scheduler_` and `workqueue_` (75,583 →
  23,777 series) and the job's timeout is 30 s. See
  `docs/bugs/2026-10-06-federate-acg-scrape-exceeds-timeout-k3s-control-plane-histograms.md`.
- The Makefile's default `URL` still pointed at Pluralsight's retired
  `cloud-playground/cloud-sandboxes` route, so `make help`, `docs/howto/makefile.md` and the
  `docs/howto/acg.md` examples showed a dead address, and `make up` / `make creds` worked only
  because lib-foundation rewrites that path. The default and the examples now use
  `hands-on/playground/cloud-sandboxes`. Filed 2026-07-19 for v1.18.0 and never implemented. See
  `docs/bugs/2026-07-19-makefile-stale-acg-sandbox-url-default.md`.
- `bin/*` scripts, the Makefile and the tests sourced `scripts/lib/system.sh`, a stale local copy of
  lib-foundation's system library, while the dispatcher loaded the subtree copy. The stale
  `_run_command` lacked the no-TTY `-n` guard and lib-foundation's system-path fix, so `make up` Step
  10g and `refresh-edge` ran GNU coreutils `install` under sudo and stopped at a `Password:` prompt.
  `scripts/lib/system.sh` is now a shim that loads the subtree copy and defines only the kubeconform
  helpers. See `docs/bugs/2026-10-05-sudo-prompt-stale-system-sh-gnubin-install.md`.
- Step 10g adds the `127.0.0.3` loopback alias with `--prefer-sudo` and no `--soft`. When sudo was
  not cached, that call failed as a non-root user and `_run_command` exited. The intended warning
  never ran, and `make up` aborted with the stack still running. The call now uses
  `--interactive-sudo --soft`, like the daemon install beside it. It prompts on the TTY and, if it
  still fails, warns and continues.
- A bare `make down` now proceeds when the only other live provider is Hostinger, since it always
  targets the `k3s-aws` default and cannot reach Hostinger; it still refuses with two sandbox
  providers live, and `make status` is unchanged because a bare status resolves to Hostinger first.
- `cluster-up` no longer restarts the single-replica hub CoreDNS deployment when repairing the
  `host.k3d.internal` alias. The hosts plugin's `reload` picks up the patched NodeHosts file, so
  the restart was unnecessary; it opened a DNS gap, and the subsequent ArgoCD controller restart
  could land inside it, leaving its sidecar unable to reach istiod and refusing every outbound
  connection from the pod.
- E2E verification alerts now aggregate away exporter pod identity, so an exporter rollout does
  not re-page for an unchanged red run; their service subject uses the exported service label
  instead of the colliding exporter `service` label.
- Hub Trivy now skips the ephemeral e2e `vclusters` namespace, whose synced pods can disappear
  during a scan; those images remain covered on the app clusters and by `app-cve-scan`.
- Added `OfflineSuiteRunMissed`, which alerts when no nightly test run has been pushed for 26h;
  a non-fatal metrics push failure is now visible instead of leaving stale healthy-looking values.
- The Argo CD CVE scan now treats finding CVEs with no newer chart as a finding, not a failure.
  Exiting 1 made Kubernetes retry the scan twice and made `KubeJobFailed` fire and then resolve
  every night through the Job TTL; an Artifact Hub lookup failure still exits 1.
- Sandbox Trivy scans now skip `kube-system` and run one scan job at a time, preventing a single
  seven-container `cilium` scan pod from growing far beyond its scheduled requests; k3s nodes now
  reserve memory for the system and kubelet so a burst is OOM-killed inside the pod instead of
  taking the node's kubelet down.
- Sandbox `cluster-up` now reports the data-layer Application's last sync operation and any NotReady
  app-cluster nodes at both wait timeouts, and no longer logs a false "connected" message after an
  ArgoCD reconnect timeout.
- Hermes now re-indexes a rebuilt vector store from the embedding cache and reports cache reloads
  separately from embeddings API calls.
- Hermes quota pauses now resume at 00:05 Pacific, after the Gemini daily quota reset.

- The LaunchAgent template now carries the Hermes approval drain URL, so a reinstall no longer turns approvals off; the opt-in is now the Keychain drain token, which also stops buttons appearing that cannot do anything.
- `make alertmanager-secret` now backs up the Gmail app password in the Keychain for Hub restores.

- Webhook cluster jobs now have hard deadlines, and sandbox `make up` fails fast when the server node does not answer SSH.
- **k3dm Tests dashboard duration is now real.** `make test-metrics` now times the whole `make test-all` run and passes `--run-duration` to `bin/k3dm-test-metrics`. Before, the exporter pushed `k3dm_test_run_duration_seconds` as a literal `0` and published `0` for every suite with no parsed time, so the panel showed only the unittest files' millisecond timings against a roughly 15-minute run. The exporter now also reads pytest's summary time and omits suites with no reported duration. The panel is renamed "Run duration over time" and shows the whole run, and "Cases by suite" is renamed "Failing cases by suite", because an empty panel there is the healthy state.
- Sandbox `make up` now resolves the hub host alias with the container's `nslookup` output and waits for the app-cluster PrometheusRule CRD before applying ACG rules.

## [1.40.0] - 2026-10-02

### Fixed

- Grafana Overview — Readable: Firing Alerts now reads `grafana_alerting_alerts` (the old
  `grafana_alerting_result_total` does not exist in Grafana 11) and shows 0 instead of No data; Request Rate by
  HTTP Status uses `rate(…[$__rate_interval])` instead of an empty `irate(…[1m])`; Build Info shows the pod name
  instead of a truncated job and pod IP ([bug](docs/bugs/2026-10-02-grafana-overview-firing-alerts-and-request-rate-no-data.md))
- `/ask-docs` sources are now GitHub links at the webhook's checked-out branch (override with
  `K3DM_ASK_DOCS_LINK_REF`), in both answers and `--sources` mode; the 3000-char reply budget counts the full
  links so none is cut ([bug](docs/bugs/2026-10-02-ask-docs-sources-not-linked.md))
- `/cluster-status` in the bot channel now posts only its verdict line top-level and puts the per-check report in
  that line's thread, so repeated runs no longer bury the channel. The relay forwards `channel_id`; other channels
  and thread replies keep the old delivery, and a failed bot post falls back to the response URL
  ([bug](docs/bugs/2026-10-02-cluster-status-report-not-threaded.md))
- The `k3dm-smoke-user` login credentials now live in Vault (`secret/keycloak/smoke-user`) and are recreated
  by an ExternalSecret in shopping-cart-infra, so a hub rebuild no longer leaves `/cluster-status` with two
  smoke-token warnings. The seed reuses the Vault password, then a legacy Secret, before generating one, and passes
  the token and password over stdin only.
  ([bug](docs/bugs/2026-10-02-smoke-user-secret-lost-on-hub-rebuild.md))
- `/cluster-status` on k3s-hostinger now passes the public Prometheus endpoint on an
  unauthenticated 401 (`auth enforced`) instead of warning on every healthy run, and fails on a 200
  (`auth proxy bypassed`). The local `localhost:19190` probe still expects 200.
  ([bug](docs/bugs/2026-10-02-cluster-status-warns-on-intended-prometheus-401.md))
- `/ask-docs` answers questions about recent items: recency words switch to a 50-doc pool sorted
  newest first, and excerpts and `--sources` show each doc's date.

- `ask-docs` typed as a reply in a Slack thread now answers in that thread instead of being
  silently dropped.

- Cloudflared backup and restore no longer expose tunnel credentials, `cert.pem`, or the Vault
  root token in process arguments; Keychain restores decode legacy hex items and create mode-600 files.

- Hub recovery now selects the public frontend Cloudflare origin from the app cluster's
  frontend deployment, with an explicit override and a safe Hostinger fallback.

- `/ask` and `/ask-docs` answers are threaded in `SLACK_CHANNEL_ID` when the bot can post there;
  other channels retain response-URL delivery.

### Changed

- README architecture diagram redrawn for the current system: operator laptop (webhook, Hermes,
  cloud bridge, cloudflared), hub, app clusters (Hostinger, ACG, vCluster) and GitHub/Slack. The
  stale Azure Key Vault sync is gone.

### Fixed

- Hub and app Grafana dashboard ApplicationSets no longer compete for the readable Overview
  ConfigMap; the app-cluster set excludes its copy only for the in-cluster hub server.

- Grafana Overview Build Info now uses a positive field allowlist and presents only Version,
  Edition, Job, and Instance in both dashboard copies.

- `cluster-up` now tracks CloudFormation stacks created by the current run and warns with the
  exact `make down` reclaim command when a later failure leaves one billable.

- Hermes `data_layer` unknown records now retain distinct evidence for unavailable credentials,
  empty or ungraded webhook checks, missing/ungraded data-layer checks, and fetch errors without
  exposing exception messages.

- `make restart-webhook` now also restarts the cloud bridge; `make restart-cloud-bridge` safely
  skips an uninstalled bridge and is documented for operator use.

- Seven bare `! cmd` BATS assertions added this release could never fail under `set -e`; they now
  use `run` + a status check, and `bats_negation_lint.bats` is green again.

### Added

- `make cloudflared-config` renders, checks, and optionally installs the repo-managed tunnel config with provider-aware drift detection.

- Added `make gh-secret` and `make gh-secret-sync-relay` to safely manage the allowlisted
  GitHub Actions secrets used by the Slack relay workflow.

- `/ask-docs --sources` returns matching document scores and paths without calling the summary model.

- Added reader-only Slack `/ask-docs <question>`, which searches bounded, redacted documentation
  excerpts and returns advisory answers with source paths. The provisional retrieval floor is
  configurable with `K3DM_ASK_DOCS_MIN_SCORE`.

- Cloud bridge: `make-test`, `make-test-bin`, `make-test-python`, `make-test-all` and six read-only
  `diagnose-*` actions (pods, describe-pod, logs, apps, app, appsets) at reader tier. The `test*`
  targets now run behind `scripts/tests/tripwire.sh`, which blocks real cluster, cloud and keychain
  tools and fails the run on any non-read call; see
  `docs/issues/2026-10-01-offline-test-sweep-tripwire.md`.
- Cloud-request diagnostic artifacts: the first `job-status` response that sees a job finish
  carries an `artifacts` array — `summary.json` plus a credential-scrubbed `junit.xml` for
  `make-test-pytest` — committed with the response and pruned to `K3DM_CLOUD_ARTIFACT_KEEP` (50).
  Raw job output is still not published. See `docs/howto/cloud-session-requests.md`.
- Cloud bridge e2e dispatch: added scoped `make-e2e-remote` and `make-e2e` actions using the
  unranked `cloud-runner` capability and reporting the remote lock holder on contention.

### Fixed

- Hermes Grafana findings now expose failed hostnames and clickable CI run links, while status
  history explains the 0/1/2 encoding and carries evidence in its legend.
- Grafana ServiceMonitors now carry the release labels selected by Prometheus, restoring metrics
  for the overview dashboard in both the hub and ACG observability stacks.
- `make fix-sync` and `make fix-force-sync` now share `bin/argocd-app-sync`, probe ArgoCD sessions
  server-side, re-mint stale authentication when needed, use plaintext gRPC-web, and clean up the
  temporary tunnel; failed tunnel/login diagnostics now remain visible.
- The sync login path now matches the repository's working ArgoCD login flags and reports CLI
  authentication errors without exposing the password.
- `fix-sync` now captures both stdout and stderr from ArgoCD login failures so the root cause is
  visible instead of returning only a generic make error.
- The sync fallback uses the ArgoCD session API and `ARGOCD_AUTH_TOKEN`, avoiding the unsupported
  CLI `--stdin` flag and keeping the admin password out of argv.
- The sync fallback resolves the ArgoCD admin password from `ARGOCD_ADMIN_PASSWORD`, Vault, then
  the Kubernetes Secret, avoiding stale initial-admin credentials after rebuilds.
- Fixed the embedded session-login Python newline escape so passwords are passed unchanged to
  ArgoCD.
- Added a source-controlled `Grafana Overview — Readable` dashboard with readable HTTP-status and
  latency legends for both app-cluster and hub Grafana while preserving the existing metrics and
  dashboard variables.
- The k3dm-tests dashboard now presents the make exit code as informational data, with the Failed
  cases panel remaining the pass/fail health signal.

- Hermes CI sensor data now preserves the first timed-out, cancelled, or stuck check for R4 reruns
  while retaining run URLs for pure failures.

### Added

- Hermes now measures application aggregate health against liveness/readiness probe groups through
  the API-server service proxy, filing debounced deltas as app-health bug triage while disabled by default.

- `make validate-manifests [FILES=…]` validates manifests, custom resources included, with kubeconform
  against the Datree CRD catalog pinned to a commit. It installs kubeconform when it is missing: Homebrew
  first, else the pinned v0.7.0 release into `~/.local/bin`, verified by SHA-256 (`_ensure_kubeconform`).
  The default set (platform-ops, Prometheus rules, dashboards, ApplicationSets) validates 72/72, and it
  rejects the PrometheusRule that `29b7f55c` broke.
- VectorDB metrics now publish to a dedicated hub Pushgateway on port 19094, with the dashboard
  moved to the hub platform-ops set; app-cluster Pushgateway jobs are unchanged.

- Hermes now detects Applications left on an older k3d-manager release branch and proposes the
  approval-gated R9 ApplicationSet reapply with the expected branch pinned.

- Hermes now re-indexes changed documentation from the tracked Git ref every poll, with quota-aware
  backlog draining, VectorDB ingestion metrics, dashboard panels and failure/drift alerts.

- Grafana dashboard **k3dm Alertmanager Delivery** (hub, `k3dm-alertmanager-delivery`): delivery rate,
  failures and latency only for integrations that have actually sent in the last 30 days, plus firing
  alerts by severity with the SMS/email routing spelled out. The chart's Alertmanager / Overview draws a
  panel for every integration Alertmanager supports and cannot be disabled on its own in chart 67.9.0.
- Hermes now reports a separate `data_layer` sensor for the webhook Data layer check.
- Hermes R7 proposes the approval-gated `make signing-restore` repair only when the Hub `cosign-public-key` ExternalSecret has been degraded for two cycles.
- `make signing-restore [CONTEXT=…]` restores the cosign signing key (from the Keychain backup, only
  if Vault lacks it) and the ESO `cosign-verify` grant on one cluster, then resyncs
  `cosign-public-key`. It pins the cluster through a temporary kubeconfig and never generates a key.
- `/cluster-diagnose <provider>` with no verb lists every pod in every namespace on that cluster
  (`kubectl get pods --all-namespaces -o wide`, webhook action `get-pods-all`). The provider is
  required; bare `/cluster-diagnose` still prints usage. It reads pod names and status only.
- The diagnostics namespace allowlist now includes `shopping-cart-payment` and
  `shopping-cart-data`, so `pods`, `describe-pod` and `logs` work there.

### Fixed

- Empty `mktemp` results can no longer make the shopping-cart tests write into the repository root:
  the join helper rejects an empty kubeconfig, BATS fixtures use `BATS_TEST_TMPDIR`, and
  `make check-doc-links` rejects root debris.

- Hermes R2 now kickstarts the Prometheus auth proxy that serves the cloudflared ingress port,
  rather than the backend port-forward behind it.

- Webhook AI analysis now falls back between agy and gemini-cli, classifies unavailable
  candidates, and never posts raw authentication or model errors (including OAuth URLs) as analysis.

- `scripts/plugins/argocd.sh`: suppress shellcheck's SC2317 false positive on the sourced-or-executed
  `return 1 2>/dev/null || exit 1` idiom, the only SC2317 finding outside the foundation subtree.
- Automatic re-indexing no longer hangs on a real-sized corpus (`git cat-file --batch` was fed every
  object ID before any output was read), drift is counted at the indexed ref rather than the working
  tree, and the `VectorDBIndexStale` rule's annotations are restored, which had invalidated the whole
  vectordb PrometheusRule.
- `/k3dm find-similar-docs Q=…` from Slack accepts a sentence: after `Q=`, words run to the next
  `KEY=value` or `confirm` (`/k3dm find-similar-docs Q=mac scheduler cannot find tools K=10`). The
  relay rejected every query longer than one word. Character validation is unchanged in the webhook.
- `node_pressure` now reads node Ready and pressure conditions directly from configured clusters instead of aggregating webhook service failures; R2 no longer double-counts unrelated ESO or service failures.
- Hub recovery and node-health-watch now detect host-network pods stranded on stale node IPs and recycle only DaemonSet-owned pods after recovery; other owners are logged and skipped.
- Hub recovery and newly created Hub bring-up now restore existing cosign signing material after Vault/ESO setup; a missing Keychain backup warns and continues without generating or rotating a key.
- Hermes status publishing works: the `hermes-status` ConfigMap label was spliced into the YAML as
  `key=value`, which made `metadata.labels` a string and failed every apply since v1.34.0, so the
  Hermes Status dashboard never had data. The manifest is now built as JSON with a real label map.
- Hermes now logs why its status ConfigMap publish failed — the failing `kubectl` step
  (`create`, `apply`, `label` or `exec`), the context, namespace and payload size, and the
  scrubbed, bounded stderr — instead of returning `False` silently. The Hermes Status dashboard
  had been empty with no error anywhere.
- `cluster-down` now removes the per-provider active marker through the provider-state helper
  instead of hardcoding the legacy scalar marker path. The old teardown cleared the resolver's
  tie-break while leaking the per-provider set entry, leaving a torn-down provider registered
  indefinitely and sending provider-scoped probes at a kube context that no longer existed.
- Webhook authorization no longer assumes every token role is ranked. A token role outside
  `_ROLE_LEVELS` is returned unchanged by `_request_role` (an `X-K3DM-Role` header cannot widen or
  narrow it), is allowed only the policy names in its `_ROLE_CAPABILITIES` set, and is refused when
  it has none. Previously such a role raised `KeyError` inside authorization. The thread-command
  refusal now names the fail-closed role (`reader`) instead of `admin`.
- `/cluster-diagnose describe-pod` now masks the literal values of sensitive variables
  (`*PASSWORD*`, `*SECRET*`, `*TOKEN*`, `*API_KEY*`, `*CREDENTIAL*`, `*DSN*`, `*_URL`) inside
  `kubectl describe` `Environment:` blocks, keeping the names and the `<set to the key ...>`
  references, before the shared credential scrubber runs over the whole output.
- `/api/v1/make` jobs now write their full output to the job's `output` file, through the
  registered-secret redaction and the shared credential scrubber, before the terminal status is
  written. `job-status` previously returned `""` for every make job.
- Diagnostics output now scrubs credential-shaped values, including unregistered bearer tokens,
  JWTs, URL passwords, sensitive key/value pairs, Vault, Stripe and GitHub tokens before writing
  job output or posting it to Slack.
- Diagnostics redaction now also handles JSON and quoted values, `Basic` authorization, empty-user
  connection strings, and `Bearer` values nested inside sensitive key/value fields.
- `bin/k3dm-cloud-request` now fetches `cloud-requests` before filing on its tip, so a fresh clone
  no longer fails while reading an object it has not downloaded, and derives its action choices and
  argument validation from the bridge's shared allowlist so all thirteen permitted actions remain
  available.

### Added

- Hermes now reports host-network IP drift and proposes the approval-gated R8 repair `bin/k3dm-hostnet-drift --fix` when a drifted pod is DaemonSet-owned.
- **`make argocd-hermes-token`** re-mints the Hermes ArgoCD API token and stores it in the Keychain,
  replacing a five-command manual procedure whose every step had a trap. The target mints through the
  ArgoCD API (session and account-token calls, secrets passed by environment so nothing lands in
  `argv` or shell history), writes the item with `-U`, reads the value back, proves it against
  `/api/v1/applications`, and restarts the Hermes agent. It never prints the token.

  Three guards encode failures already paid for. It **refuses to run without a TTY**, because minting
  a credential must not happen unattended and because a Keychain write with no terminal stores an
  empty value at exit code 0 — a silent failure that reads as success. It **updates the item in place
  rather than deleting and recreating it**, because a recreated item gets a default ACL that can make
  a non-interactive launchd read prompt for authorization, after which Hermes fails silently. And it
  **verifies against the live endpoint before reporting success**, so a green result means the sensor
  will work rather than merely that an item exists.

  Both API calls send an explicit `User-Agent`. `urllib` otherwise announces itself as
  `Python-urllib/<ver>`, which Cloudflare rejects with **HTTP 403 and `error code: 1010`** before the
  request ever reaches ArgoCD. The first live run failed exactly this way, and a 403 on a session call
  reads as a rejected password or a missing `accounts.hermes=apiKey` — sending the operator after two
  causes that were both fine. The target's own error hint now names the 1010 case first, and a BATS
  guard fails if the header is ever dropped.

  `expiresIn` is sent as a JSON **integer**. The ArgoCD swagger types it `integer/int64`, so the
  quoted `"0"` the target first used failed to unmarshal and grpc-gateway answered **HTTP 400**
  before any ArgoCD logic ran — a second failure that again looked like an account or permission
  problem. `https://<argocd-host>/swagger.json` is served unauthenticated and settles these shape
  questions directly; a BATS guard rejects a quoted value.

  Motivating incident: the `argocd` sensor had been reporting "credential rejected" since the
  2026-09-20 ArgoCD rebuild. The error was `token signature is invalid` — neither an expiry nor a
  revocation. Every token and CLI session is signed with `server.secretkey` from `argocd-secret`, and
  the rebuild regenerated that key, invalidating every previously issued credential at once. A token
  documented as having "no expiry" is really bounded by the lifetime of the signing key, so
  re-minting now belongs in the post-rebuild checklist. `docs/guides/hermes.md` gains a
  **Re-minting the ArgoCD token** section covering the target, the signature-invalid signature, and
  how to date the cutoff from `argocd-secret` metadata without reading any secret value.

  Covered by `scripts/tests/bin/makefile_argocd_hermes_token.bats` (8 tests), mutation-tested by
  removing the TTY guard, swapping `-U` for delete-and-recreate, and echoing the token — each turns
  the intended test red.

- **`bin/k3dm-vectordb-metrics` is documented** in the Health verification section of
  `docs/guides/vector-store.md`. The guide described "the metrics publisher" without ever naming the
  script, so nothing told a reader how to invoke it, what it emits, or how it fails. The new
  subsection names it, tables the six gauges against the `k3dm-vectordb-status` fields they come
  from, records `K3DM_PUSHGATEWAY_URL`, and states the two properties that make its failures hard to
  read: an absent status field is **omitted rather than zeroed**, so "No data" on a panel means
  undetermined and not zero; and every failure path is deliberately non-fatal and exits 0, because
  both call sites (`make index-docs` and the Hermes tick) must not fail. A silent publisher is
  therefore the expected symptom of a broken one, and blank Grafana panels most often mean it has
  never run rather than that the store is unhealthy.

### Fixed

- **Hermes `eso` could remain permanently `unknown`.** A kubeconfig error whose text contained
  `not found` was classified as resource absence, making every app-cluster ESO row neutral, while
  the `Hub ESO *` rows the sensor never read carried a real unsynced-ExternalSecret finding.

- **`VectorDBMetricsStale` could never fire.** The alert was
  `absent(k3dm_vectordb_last_index_timestamp_seconds)` with `for: 1h`, intended to catch "no
  VectorDB metrics published for an hour". But Pushgateway **retains gauges after a publisher
  stops**, so once a single publish had happened the series never disappeared again and `absent()`
  could not go true — the one condition the alert existed to detect was the one condition it was
  structurally incapable of detecting. The dashboard meanwhile keeps rendering the retained values,
  so a dead publisher looks exactly like a healthy one. Confirmed live: with the last push 3.9 hours
  old and no producer scheduled, the old expression returned an empty result while the new one
  fired. The expression now also compares `push_time_seconds{job="k3dm-vectordb"}` against `time()`
  with a one-hour threshold, keeping the `absent()` branch for the never-published case, and `for`
  drops to `15m` so the hour is not counted twice. `scripts/tests/plugins/vectordb_rules.bats`
  asserts the push-age term is present and fails with an explanation if the expression is ever
  reduced to `absent()` alone.


- **Three BATS suites ran in no `make` target and no CI job.**
  `observability_keep_list.bats`, `observability_resume_layer.bats` and
  `test_install_sudoers.bats` sat at the `scripts/tests/` root. The dispatcher
  discovers suites under `scripts/tests/{lib,core,plugins,etc}` at
  `-maxdepth 1`, and `make test-bin` globs `scripts/tests/bin`, so the repo root
  is outside every search path: the 16 tests passed on demand and were never
  run by `make test`, `make test-all` or CI. Moved the two observability suites
  into `scripts/tests/plugins/` and the sudoers suite into `scripts/tests/bin/`
  (renamed `install_sudoers.bats` to match its 26 siblings), and fixed the
  `BATS_TEST_DIRNAME` relative paths for the new depth. A suite in a directory
  nobody globs is indistinguishable from a suite that does not exist — the
  failure mode is silence, not a red build.
  `scripts/tests/core/suite_discovery.bats` now fails, naming the file, if any
  `.bats` suite sits outside a globbed directory — including one nested a level
  too deep — so the next one cannot go unnoticed.

## [1.39.0] - 2026-09-27

### Added

- Hub blackbox-exporter probes for all seven Cloudflare public hostnames, with separate UI and
  authenticated modules, explicit User-Agent headers, and critical alerts for endpoint failure,
  full tunnel failure, and probe silence. See `docs/howto/public-endpoint-alerts.md`.
- The embeddings credential has a fourth source: `secret/embeddings/gemini` in the hub Vault, tried
  after the environment and the two keychain items. The keychain cannot always serve a value —
  `gemini-cli-api-key` was created by the Gemini CLI with an ACL trusting only its own binary, so any
  other process gets rc 36 (`errSecInteractionNotAllowed`) even with the keychain unlocked, and a
  launchd context has no session to unlock anything. Vault covers those cases without circularity,
  because its root token comes from the `vault-root` Kubernetes Secret read with kubectl rather than
  from the keychain. It is tried last on availability grounds: it needs a reachable hub, while the
  keychain answers locally. Neither the root token nor the API key ever reaches an argv — the token
  goes to the Vault pod on stdin, and the secret path is passed as a positional argument rather than
  interpolated into the `sh -c` string.
- Hermes now watches vectordb health and publishes index freshness. Nothing previously watched this
  rebuildable component, and the ExternalSecret condition that can prevent its pod from starting is
  not scrapeable today; the read-only probe, Pushgateway gauges, stale-index alerts and Grafana
  dashboard expose that failure chain and the quieter stale-index defect.
- Similarity search over the docs corpus, closing a gap the exact-slug dedup check could not: the
  glob only matches a slug someone already guessed correctly, so the same ESO defect was refiled
  under a name it could not match. `make index-docs` embeds the tracked `docs/bugs`, `docs/issues`,
  `docs/plans` and `docs/retro` trees (1,705 documents) into the pgvector store, and
  `make find-similar-docs Q="..."` ranks prior art against a query. Both are reachable from Slack
  (`find-similar-docs` at reader tier, `index-docs` at operator tier) and `find-similar-docs` is
  also a cloud-bridge action, so a cloud session can check prior art before filing.

  Only each document's title, leading prose paragraph and `##` headings are embedded — about 3% of a
  typical file, since the bodies are shell transcripts that dominate the token count and carry
  almost no topical signal. Rows are keyed by a hash of exactly that embedded text, so a re-run with
  no doc changes makes zero embedding calls and an edit confined to a transcript re-embeds nothing.
  Retrieval is advisory everywhere: a missing credential, an unreachable store or an empty index
  reports on stderr and exits 0, because the dedup check must never become a new way for filing to
  fail. Retrieval quality is UNMEASURED until the v1.40.0 eval.

  No Postgres driver is introduced: SQL is piped to `psql` inside the pod with the argument vector
  carrying a literal `$POSTGRES_USER` for the pod's own shell to expand, so the database password
  never reaches argv, a log or this host's history. The embeddings key is read from
  `K3DM_EMBEDDINGS_API_KEY` or the keychain at call time and sent only as a request header, so there
  is no sensitive CLI flag to register. The Slack `Q` argument excludes every shell metacharacter
  because it reaches a Makefile recipe where `$(Q)` expands into a command line.
- A hub platform component deploys single-instance pgvector Postgres into the `vectordb` namespace
  as a rebuildable cache on local-path storage, not a system of record; its index is not durable and
  losing it costs one re-index. The retriever's quality is UNMEASURED until the v1.40.0 eval runs.

- **`/k3dm smoke` runs the smoke gate from Slack** (`operator` role, optional
  `SMOKE_ONLY=offline|cluster`, 900s timeout). `make smoke` already existed; only the Slack
  surface was missing. It is `operator` rather than `reader` because the cluster half reads Vault
  secrets and performs real logins, and the timeout is raised from the 300s default because the
  Vault, ESO and login stages run serially behind three retries.

- **Offline test-suite metrics and staleness alerting.** `bin/k3dm-test-metrics` parses a
  captured `make test` or `make test-all` log and pushes bounded metrics to Pushgateway via the
  opt-in `make test-metrics` target, which leaves the `test` and `test-all` recipes untouched.
  `k3dm_test_cases_failed` is the health signal, not the exit code: the same green suite exits 2
  or 0 here depending on whether `test-pytest` finds a real `pytest`, so an exit-code-driven
  panel would report a healthy run as broken. Because Pushgateway retains the last value
  indefinitely, a stopped push is indistinguishable from a passing one — so the `k3dm-tests`
  dashboard leads with a freshness panel and five new rules cover failures, a vacuous suite, a
  case-count drop and staleness. `origin` is part of the grouping URL rather than a body label,
  since a body label would let a green CI push silently overwrite a red local one.

  The rules live in `scripts/etc/prometheus/rules-acg/k3dm-tests.yaml` under
  `release: acg-kube-prometheus-stack`, deliberately apart from every other rule file in this
  repo, which is hub-side. Only the app cluster has a Pushgateway and only its Prometheus scrapes
  it; the hub's `federate-acg` job selects
  `{job=~"node-exporter|kubelet|kube-state-metrics|istiod|envoy"}` and so pulls back none of the
  `k3dm_test_*` series. A rule for these metrics on the hub stack matches nothing and can never
  fire, which is not distinguishable from a healthy suite. `DeploymentMetricsStale` moved out of
  the hub rule for the same reason — it had been inert since it was written.

### Changed

- The embeddings credential resolution order is documented as a preference order rather than a set of
  copies, and `rc 36` now names the fix that does not duplicate anything. The guide previously told
  the operator to create a dedicated `k3dm-embeddings-api-key` holding a copy of the key the Gemini
  CLI item already held — two items in one keychain on one machine, sharing a lock state and a
  failure domain, so the copy doubled what rotation had to touch and survived nothing the original
  would not. `errSecInteractionNotAllowed` is an access-control problem on a single item, and the
  remedy is widening that item's partition list (`security
  set-generic-password-partition-list -S apple-tool:,apple:`), or its trusted-application ACL through
  Keychain Access when the partition list is not the restriction. Exactly one keychain slot holds a
  value; `k3dm-embeddings-api-key` stays empty except on a host with no Gemini CLI. The hub Vault
  copy is unaffected — it is a different failure domain (locked keychain, launchd with no session,
  another host), which is the distinction that makes it worth having and a second keychain item not.

### Fixed

- **Launchd-driven cluster lifecycle runs now find k3d.** `cluster-up` previously failed loudly at
  the Hub preflight when launchd supplied its minimal `PATH`, while `cluster-down` silently skipped
  the Hub teardown and reported that no cluster existed. The root cause was launchd not reading the
  operator's shell profile, leaving `~/.local/bin` — where `k3d` lives — out of the child process
  `PATH`. Both entry-point scripts now normalize `PATH` themselves, so the fix travels with the
  code and is not dependent on changing the host-specific plist.

- **The webhook LaunchAgent template no longer omits `~/.local/bin` from `PATH`.** Normalizing
  `PATH` inside `cluster-up` and `cluster-down` fixes those two entry points, but every other
  binary launchd starts through that plist — `istioctl`, `k3d-manager`, `agy`, `secret-cli` — was
  still unreachable. `scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl` now leads its `PATH`
  with `{{HOME}}/.local/bin`. The fix belongs in the template rather than the generated plist
  because `k3dm-webhook-setup` regenerates the latter, which would silently reinstall the defect
  over any host-side edit. `docs/howto/launchd-daemons.md` also records that applying such a change
  needs `launchctl bootout` + `bootstrap`: `make restart-webhook` uses `kickstart -k`, which reuses
  launchd's cached service definition and so restarts the process without picking up a new
  environment — a restart that exits 0 and changes nothing.
- **The same `PATH` defect is fixed in the `cloud-bridge` and `prometheus-credential-rotator`
  LaunchAgent templates, and worked around for `hermes`.** `install-cloud-bridge` was also missing
  the `s|{{HOME}}|$(HOME)|g` substitution its template now needs — without it the placeholder would
  have been written into the plist verbatim, which is worse than the original omission, so the
  Makefile target and the template had to change together. `hermes` cannot be fixed the same way:
  its plist is rendered by `_install_hermes_agent` in the lib-foundation subtree, which substitutes
  only `{{HERMES_BIN}}`, `{{K3DM_REPO_ROOT}}` and `{{HERMES_LOG}}`, and that subtree is edited
  upstream rather than here. `bin/k3dm-hermes` therefore prepends `~/.local/bin` to its own
  `PATH` at import time — the same defence-in-depth pattern `bin/cluster-up` uses. New suite
  `scripts/tests/bin/launchd_plist_path.bats` asserts the template `PATH` strings, the Makefile
  substitution and the Hermes normalization, closing the untested surface that let the original
  defect ship.

- **`/cluster-up` and `/cluster-down` no longer act on a cluster the operator did not name.**
  `resolveProvider` returned a per-command default for any text it did not recognize, which made two
  defects out of one function. The defaults were asymmetric — bare `/cluster-up` meant `hostinger`,
  the permanent app cluster, while bare `/cluster-down` meant `aws`, the sandbox — so the two
  commands with no argument acted on different clusters. Worse, the fallback applied to *unrecognized*
  tokens and not just empty ones, so `/cluster-down hostigner` silently tore down `aws` and
  `/cluster-up awz` silently provisioned `hostinger`, each acknowledged with a confidently worded
  reply naming the cluster the operator had not asked for. A typo was enough to retarget a
  destructive command. Both commands now resolve through `resolveProviderStrict`, which requires an
  exact provider or alias and replies with usage instead of relaying; the read-only commands keep
  their defaults, where a wrong guess costs nothing. Covered by four cases in
  `workers/slack-relay/test/relay.test.mjs`, two of which fail against the pre-fix source.
- **`/k3dm help` now lists the cluster lifecycle commands.** `/k3dm help` enumerates all 24 make
  targets and is the only self-describing command surface in Slack, but the seven `/cluster-*`
  commands are separate slash commands routed to `/api/v1/cluster` and appeared in no in-Slack
  listing at all. An operator reading the help output could not discover the commands that record a
  deployment, because `_run_cluster` — not the Makefile — is what carries the running-job guard, the
  stall timer and the Pushgateway push. They are listed for discoverability only and remain
  unrunnable as make targets, which `test_cluster_commands_are_not_make_targets` pins.
  See `docs/bugs/2026-09-27-k3dm-help-omits-cluster-lifecycle-commands.md`.
- **`make test` no longer writes fabricated deployment metrics into the live Pushgateway.**
  `scripts/tests/lib/webhook.bats` was careful about isolation — port, token, `HOME`, `PATH`
  (stubbing `make` and `kubectl`), `K3DM_JOB_DIR` and `K3DM_RUN_DIR` — but never set
  `K3DM_PUSHGATEWAY_URL`, which `scripts/lib/webhook/config.py` defaults to
  `http://localhost:9091`, the live ACG Pushgateway forward on a dev host. Every suite run
  therefore pushed three `k3dm_deployment_*` groups (`up-gcp`, `up-aws`, `down-aws`) from its
  own `/api/v1/cluster` cases, each reporting a zero-second duration because the harness stubs
  `make` to `exit 0`. The damage was not the three stray rows: `DeploymentMetricsStale` was
  watching the test suite's last run rather than any deployment, so it was structurally
  incapable of firing while the suite ran regularly — the same vacuous-signal class as the
  misplaced `k3dm-tests` rules fixed above, with the producer wrong instead of absent. The
  harness now exports an empty `K3DM_PUSHGATEWAY_URL`, taking the existing
  `if not PUSHGATEWAY_URL: return` early exit in `_push_metrics()`, and asserts it in-suite.
- **The k3dm Deployment Metrics panels aggregate `job_id` away.** `_push_metrics()` stamps
  `k3dm_deployment_duration_seconds` and `k3dm_deployment_success` with the job's own `job_id`,
  so the stat panels drew one tile per deployment in the dashboard window rather than one per
  `(action, provider)` — fifteen identically-labelled `aws (failed) 0 s` tiles, and a time
  series legend repeating `up/aws (failed)` once per job. All five queries now wrap in
  `max by (...)` over the meaningful labels, and a new BATS suite keeps them that way.
- **The webhook smoke gate requests the bounded `?quick=1` health variant** instead of the
  unbounded full sweep it could never complete inside its own 90s cap. The gate asked for every
  stage serially behind three retries with a ten-second sleep between them, so a single slow
  endpoint guaranteed a timeout the gate then reported as a service failure. It now also reports
  curl's exit code: `-w '%{http_code}'` already prints `000` on a transport failure, and the
  `|| echo "000"` fallback appended a second one, so the operator saw `HTTP 000000` — a code that
  does not exist — in place of `curl exit 28 (timeout)`. A probe that cannot connect at all is
  additionally named as a missing host-side forward rather than reported like a service outage,
  which is what made the two endpoints with no port-forward on this host read as real reds.

- **`bin/smoke-test-cluster-health` resolves the app-cluster context from the checked ArgoCD
  Application's `destination.name`** instead of a hardcoded default, so a cluster-registration
  rename can no longer make it check apps on one cluster and pods on another. `make smoke` reported
  `0 passed, 2 failed` on a healthy cluster with no code change behind it: the hub's app-cluster
  registration had been renamed to `k3d-cluster` and the name `ubuntu-k3s` re-pointed at the
  separate AWS cluster, so the six `ubuntu-k3s-shopping-cart-*` apps deploy there while
  `APP_CONTEXT` still defaulted to the hub. `ARGOCD_APP_PREFIX` and `APP_CONTEXT` were two
  independent guesses at one fact; the prefix already names the cluster, so the context is now
  derived from the Application itself and the two cannot disagree. This is the third rot of the same
  hardcoded default — the hardcoding was the bug, not the value. An explicit `APP_CONTEXT` still
  wins, and a destination that is not a local kubectl context falls back to `INFRA_CONTEXT`.

- **`make index-docs`: a spent daily quota now reports `paused`, not `unavailable`.** The cold index
  is ~1,705 calls against a free-tier ceiling of roughly 1,000 requests/day, so a run that stops
  partway through is the expected outcome, not a fault — but it printed `index-docs: unavailable`,
  the same word used when the store is unreachable or no credential resolves. That reads as
  breakage and invites exactly the wrong response: lowering `EMBED_MIN_INTERVAL` or adding retries,
  which spends the next day's allowance on retries and makes the stop less legible. The mid-run
  handler now recognises a per-day `quotaId` and says the daily quota is spent and that a re-run
  after the reset resumes from there. The test was proved red against the pre-fix source, which
  emitted the old `unavailable` line verbatim.
- **`docs/guides/vector-store.md` described a run that cannot happen.** It called the quota
  "per minute" and put a cold index at "roughly half an hour", which is true only of the per-minute
  bucket the pacing already handles. The real cold start took two days — 900 documents, a 429 that
  survived 62s of backoff, then the remaining 805 the next morning with no 429 at all, which is a
  per-day allowance resetting at the day boundary and not a throttle. The guide now documents both
  quotas, that only one can be paced around, and that a free-tier cold start is two sittings. The
  corpus count is also corrected to 1,705 throughout, matching `git ls-files`.
- **Prior-art embeddings: a 429 now says which quota it hit.** The second live run committed 900 of
  1,705 documents across nine clean batches, then failed with `embeddings API returned HTTP 429` —
  a message that cannot distinguish a per-minute throttle, which clears in seconds, from a spent
  per-day allowance, which cannot clear until the quota resets. The difference decides whether to
  re-run immediately or resume tomorrow, and it had to be inferred from batch timings instead of
  read off the error. The detail was in the response body all along: the body was parsed only for
  `retryDelay`, and only on the paths that go on to retry, so the one message a human actually sees
  — the exhausted-attempts path — was raised *before* the body was ever read. `_server_retry_delay`
  is now `_error_detail`, which reads the body once (it can only be read once) and returns both the
  delay and the `QuotaFailure` violation's `quotaId`, which is appended to the error as
  `HTTP 429 (quota ...)`.

- **Prior-art embeddings: a 429 no longer abandons the whole index.** The first live run after the
  `embedContent` port failed on its very first request with `embeddings API returned HTTP 429`,
  committing 0 of 1,705 documents. Rate limiting is not an outage: one request per document against a
  *per-minute* quota makes a 429 an expected step in a healthy run, and the old policy — three
  attempts with a 2s/4s backoff — gave up six seconds in and discarded the run. `_embed_one` now
  retries six times and honours the delay the server names. That delay arrives in a `RetryInfo`
  detail in the response body (`"retryDelay": "31s"`), not in a `Retry-After` header, so a
  header-only reader misses it entirely and falls back to guessing; both are read, header first.
  `embed_batch` also spaces requests by `EMBED_MIN_INTERVAL` (default `0.6s`, overridable with
  `K3DM_EMBEDDINGS_MIN_INTERVAL`) so the loop stays under the free tier's 100 requests/minute
  instead of sprinting into the limit, which costs about 90 seconds per 100-document batch. Both
  new tests
  were proved red against the pre-fix source; the retry test showed the old code sleeping its
  guessed `2.0s` in place of the server's `31s`.
- **Prior-art embeddings: ported off the withdrawn `batchEmbedContents` endpoint.** `make index-docs`
  failed every run with `embeddings API returned HTTP 404`, which reads like a credential problem and
  is not one — `api_key()` raises before any HTTP call when nothing resolves, so a 404 proves the key
  authenticated. The cause was the endpoint, not the credential: `text-embedding-004` has been
  withdrawn, and the current embedding models (`gemini-embedding-2`, `gemini-embedding-2-preview`)
  expose `embedContent`, `countTokens` and `asyncBatchEmbedContent` only. `batchEmbedContents` is gone,
  so changing the model name alone would have reproduced the identical 404. `_embed_request` now
  targets `:embedContent` with a single `content`, and `embed_batch` loops per text while keeping its
  backoff, ordering and dimension guards; `EMBED_BATCH` now sizes the commit chunk rather than an API
  call, so a full cold index is 1,705 requests instead of 18. `outputDimensionality: 768` is sent
  explicitly because `gemini-embedding-2` defaults wider than the `embedding vector(768)` column. Two
  tests pin the request shape — endpoint and dimensionality — so this cannot silently regress to a
  retired endpoint, and both were proved red against the pre-fix source.
- **`docs/guides/vector-store.md`: the two meanings of a zero-length keychain read.** `wc -c` printing
  `0` is a missing item (rc 44, with a stderr line) or a genuinely empty stored value (rc 0, silent),
  and the widening remedy above only fixes the first. The non-TTY `-w` trap is also documented for
  `-U`, not just for creation: an update without a TTY exits 0 having stored nothing, advancing `mdat`
  while leaving the value empty.
- `make index-docs` now commits each batch of 100 documents in its own transaction instead of
  embedding the whole corpus into memory and writing once at the end. A failure on the last batch
  used to discard every embedding call already paid for, and a mid-run store read showed `rows: 0`
  whether the run was healthy or dead — indistinguishable, which is how a failed run went
  undiagnosed. A re-run now resumes, because the content-hash comparison sees what landed. Pruning
  removed documents is a separate final transaction, so a failed run prunes nothing and leaves the
  store a superset of the corpus rather than a truncated one.
- ArgoCD bootstrap now seeds the vectordb Postgres credential inside the Vault pod when the
  path is absent, so a hand-written credential is reproducible after a hub rebuild. The seed is
  idempotent and skips an existing entry rather than rotating it, because the initialised
  database would reject a newly published password.
- The ArgoCD values-branch gate no longer reports a clean result it did not verify. The drift
  detector had used one empty-stdout channel for no drift, unparseable input, and zero references,
  while the caller discarded its exit status; it now distinguishes those outcomes, fails closed on
  parse or vacuous-query failures, skips confirmation during dry runs, and checks manifest sources
  as well as `$values` sources while explicitly excluding and counting sources that track `HEAD`.
- Vault and vector-store failures now report the pod's own error instead of kubectl's exit-code
  trailer. `kubectl exec` appends `command terminated with exit code N` as the last line of stderr,
  so reading the last line reported the exit code and discarded the message: a read of an unwritten
  Vault path said `exit code 2` rather than `No value found at secret/data/embeddings/gemini`. The
  same defect applied to every `psql` error surfaced through the store.

## [1.38.0] - 2026-09-25

### Added
- The offline test suites are now reader-tier targets: `test-pytest` and `test-python-unit`
  are reachable from the Slack `/k3dm` command and, as `make-test-pytest` and
  `make-test-python-unit`, from the cloud bridge. Both take no arguments. `make test` and
  `make test-bin` stay unexposed until the `scripts/tests/` live-mutation sweep is complete.
- The cloud bridge now exposes the six reader-tier `make` targets as separate fixed actions:
  `fix-list`, `fix-status`, `status-public`, `observability-status`, `vuln-scan` and
  `e2e-runner-health`, with no optional arguments in phase 1.
- A two-token read-only cloud session path: `bin/k3dm-cloud-bridge` polls the untrusted
  `cloud-requests` branch from a bare clone, validates four fixed actions, calls the local
  webhook with the reader credential, and commits a response plus replay ledger entry.
  `bin/k3dm-cloud-request` files and optionally waits for those requests without exposing a
  credential or building a command from branch content.
- A committed `.claude/settings.json` granting a cloud session permission to run
  `bin/k3dm-cloud-request` (and the `python3`-prefixed form), so it can exercise the bridge without
  a per-session approval prompt. `.gitignore` now excludes `.claude/*` with a `!.claude/settings.json`
  negation instead of `.claude/`, because git cannot re-include a file under an excluded directory —
  the previous pattern would have accepted the commit request and tracked nothing.
  `.claude/settings.local.json`, `projects/` and `worktrees/` stay ignored.
- `make init-cloud-requests`, `make install-cloud-bridge` and `make uninstall-cloud-bridge`.
  The first seeds `origin/cloud-requests` as an **orphan** commit via git plumbing, so it never
  touches the worktree, moves `HEAD`, or runs a pre-commit hook, and the branch carries no repo
  code for a compromised cloud session to modify. The installer refuses to bootstrap until the
  reader token is in the Keychain and the remote branch exists, because the bridge's
  `--force-with-lease` requires the remote ref to be present.

### Fixed
- `make init-cloud-requests` no longer names its throwaway git index with `mktemp -u`, which
  prints a path without reserving it and left a symlink-attack window in a world-writable
  directory. The obvious remedy does not work: git rejects a pre-created zero-byte index with
  `index file smaller than expected`, so dropping `-u` would have made the target fail at rc 128
  on the one run it ever gets. It now reserves a private `mktemp -d` directory (`drwx------`) and
  places the index inside it, so the path is unguessable and the file still does not exist when
  git opens it.
- The `test-python-unit` vacuous-run guard used `grep` basic-regex alternation (`\|`), a GNU
  extension that is not POSIX and that this repo relies on across both BSD and GNU grep — a guard
  whose entire purpose is to fail closed was itself non-portable. Now `grep -Eq` with an escaped
  ERE, re-mutation-tested so it still goes red on a bare-`test_` file with no main hook.
- The webhook is addressed as `http://127.0.0.1:7443` rather than `https://` in the how-to and in
  two places in the cloud-session spec. The listener is a bare `ThreadingHTTPServer` on loopback
  with no `wrap_socket` and no certificate, so the `https://` form sent readers looking for TLS
  errors that cannot occur. The spec's not-chosen cloudflared ingress rule was wrong for a second
  reason: an ingress `service:` addresses the local origin, and Cloudflare terminates TLS at its
  edge.
- The cloud request path could not complete a single round trip: both ends assumed a local
  `refs/heads/cloud-requests` that nothing maintains. `git fetch origin cloud-requests` with a
  bare branch name makes git **ignore the configured refspec and write only `FETCH_HEAD`**, so in
  the bridge's bare clone the branch ref stayed at the seed commit while `parent` advanced, and
  `update-ref <new> <old>` failed its old-value check on every tick — logging
  `is at <seed> but expected <parent>` and never calling the webhook. `bin/k3dm-cloud-request`
  failed the mirror image in a fresh clone, where the local ref does not exist at all
  (`unable to resolve reference`), which is exactly the state the documented cloud-side
  `git fetch origin cloud-requests` leaves. The bridge now fetches an explicit
  `+refs/heads/cloud-requests:refs/heads/cloud-requests`, and the helper drops its pointless local
  `update-ref` — the push already carries an explicit lease. The helper's no-remote-branch case
  also leased against the empty *tree* SHA, which no remote ref can ever equal; it now leases
  against the empty string, which git defines as "must not exist".
- `bin/k3dm-cloud-request --wait` could never observe a response from a shallow or single-branch
  clone — the shape a cloud session actually runs in, and the only environment the helper exists
  for. The poll read `origin/cloud-requests:responses/<id>.json` but refreshed with
  `git fetch origin cloud-requests`, a bare branch name that writes only `FETCH_HEAD`. A clone
  made with `--depth 1 --branch main` has `remote.origin.fetch` covering just `main`, so nothing
  ever creates `refs/remotes/origin/cloud-requests` and every poll raised
  `invalid object name`, exiting 5 after the full timeout with the response sitting on the branch.
  A full clone hid this, because `git clone` writes every remote-tracking ref up front. The poll
  now fetches an explicit `+refs/heads/cloud-requests:refs/remotes/origin/cloud-requests` and
  reads the response from that same ref. This was the third distinct instance of the bare-branch
  fetch defect in this feature; both ends now name their refs explicitly.
- Bridge LaunchAgent template: `KeepAlive` replaces `StartInterval 60`. `main()` is a long-running
  daemon with its own 60s loop, so the interval was the one-shot idiom applied to a persistent
  job — it worked, but recovery from a crash waited out the interval instead of being immediate.
- `GET /api/v1/health` answers again instead of dropping the connection. The v1.37.0 webhook
  decomposition (`925c43e7`) moved `_smoke_test_services` into `scripts/lib/webhook/smoke.py`
  and dropped its closing `return results`, so the default non-quick path returned `None` and
  every caller that iterated it raised `TypeError: 'NoneType' object is not iterable`. Both
  `/api/v1/health` branches and the post-provision Slack check were affected; `?quick=1` returns
  inside the early-exit branch and kept working, which is how a release shipped over it. Adds a
  regression test that exercises the non-quick path, which no test previously did.
- `cluster-up`'s failure cleanup no longer tears down the Cloudflare tunnel it did not start.
  `_acg_up_cleanup` ran an unconditional `launchctl bootout` of
  `com.k3d-manager.cloudflare-tunnel` on any non-zero exit, but `cluster-up` does not install or
  bootstrap that tunnel until ~line 1809 — far past Step 10b, where all three observed failures
  happened. Each one took all 7 public hostnames down (`edge-down`, every host 530) until the
  agent was manually re-bootstrapped; the plist lives in `~/Library/LaunchAgents` with
  `KeepAlive=true`, survives reboots, and serves the hub's public ingress independently of any ACG
  sandbox. The bootout is now gated on `_ACG_TUNNEL_PLIST_CREATED`, set only where the run
  installs the plist and none existed beforehand, so "clean up what you created" still holds.
- `cluster-up` Step 10b fails fast when the data layer is blocked on an image pull instead of
  polling out the full 300s + force-sync + 180s window. A `quay.io/minio/minio` 401 surfaced as
  eight minutes of `data-layer not yet Synced — waiting...` followed by a force-sync that could
  not possibly help, because the ArgoCD operation was still `Running`, `waiting for healthy state
  of apps/StatefulSet/minio`. Both sync waits now call `_acg_data_layer_abort_on_image_pull`,
  which reports the offending pod, container, reason and message. Fires on `ImagePullBackOff`,
  `ErrImagePull`, `InvalidImageName`, `ErrInvalidImageName` and `RegistryUnavailable`, in init
  containers too, and only after three consecutive polls so an in-progress pull is not mistaken
  for a failure; `ContainerCreating`, `CreateContainerConfigError` and `CrashLoopBackOff` stay
  non-fatal since they can still clear on their own.
- The `k3s-aws` SSM-to-SSH fallback is no longer dead code. `ssm_wait` and
  `_provider_k3s_aws_wait_ssm_registered` ended their registration timeouts with `_err`, which
  calls `exit 1` — so the process died at the timeout and the `return 1` on the next line, plus
  every caller's SSH fallback branch, was unreachable. All three fallback sites in
  `scripts/lib/providers/k3s-aws.sh` were written correctly and none of them could ever run; a
  first-time ACG provision aborted at `[ssm] Instance <id> did not become Online after 300s`
  right after logging `SSH fallback armed`. Both waits now `_warn` and return, so an SSM
  registration timeout costs a detour instead of the whole run. The existing BATS coverage was
  green over the bug because it stubbed `_provider_k3s_aws_wait_ssm_registered` with a function
  that *returns* 1 where the real one *exits*; the new tests drive the real functions and were
  mutation-proven to fail against the pre-fix source. Documented in `docs/howto/acg.md`,
  including the underlying 28m50s `amazon-ssm-agent` credential backoff that makes both waits
  unreachable on a first provision, and why raising the timeouts is the wrong fix.

## [1.37.0] - 2026-09-24

### Added
- `make acg-recover` chains the whole sandbox recovery: `chrome-cdp`, `acg-restart`, then a
  recursive `make up` with `K3DM_RESUME=` forced empty so an exported `K3DM_RESUME=1` cannot make
  `cluster-up` reuse checkpoints from the dead sandbox and skip provisioning.
- `make acg-restart` wraps `acg_restart`, the recovery path for an already-expired ACG sandbox
  (delete, recreate via Playwright/CDP, re-extract credentials). It was the only ACG recovery
  function without a make target, which is the one you reach for under pressure. Accepts
  `URL=` and `PROVIDER=`; needs `make chrome-cdp` and a real TTY for the first login.
- `scripts/tests/bin/webhook_agent.py` covers the AI agent's cluster-mutation gate,
  prompt-injection filter, filing/fix intent, and observation parsing.
- Tier 2 ACG preflight now fails early on an empty sandbox URL or a missing
  `k3dm-acg-pluralsight` credential account, refuses
  `K3DM_ACG_SKIP_SESSION_CHECK=1`, and documents the no-MFA auto-login setup.
- Webhook Phase 1 policy extraction: `scripts/lib/webhook/policy.py`, explicit API route tables, and route-policy regression tests.
- `make e2e-sandbox` invokes the Tier 2 ACG/Stripe harness (`e2e_verify_sandbox`), giving
  Tier 2 the same make entry point Tier 1 has had via `make e2e`. `DIGEST=` is optional and
  passes through as the candidate digest; the target must be run from a real terminal because
  the preflight's one-time interactive ACG login needs a TTY.
- Tier 2 preflight now gates on the **sandbox kubecontext**, not just credentials. `ubuntu-k3s`
  must exist and answer `/readyz` before the harness touches the browser. Previously a missing
  or expired context surfaced three phases in as a bare `context was not found for specified
  context: ubuntu-k3s` from kubectl, after the ACG extension step had already run. The two
  states are now distinguished: absent from the kubeconfig (never provisioned) vs present but
  unreachable (left over from an expired sandbox — ACG sandboxes last 4h and take their node
  addresses with them).
- `e2e-sandbox` is also reachable from Slack `/k3dm` as an `operator` target with an optional
  `DIGEST` and a 3600s timeout, matching `e2e-remote`. Unattended, it can only use an already
  valid ACG session and otherwise fails closed with `ACG_SESSION_EXPIRED`.
- A unified `make smoke` target with offline and reachable-cluster tiers, per-check logs, and explicit PASS/FAIL/SKIP reporting.
- Hub snapshot capture, M2 offload, verification, listing, and retention targets.
- Keycloak monthly admin credential rotator, which preserves `db_password` and deliberately does not force-sync the ArgoCD-managed `keycloak-secrets` ExternalSecret.
- `make app-cve-scan` triggers the app-cluster CVE scan CronJob, waits for its manually created Job, and exposes the additive operation to `/k3dm` for operator-role users with an enumerated `CRONJOB` choice.
- `scripts/check-repo-root-debris.sh` + `make check-repo-root`, wired into `.githooks/pre-commit` over **staged files only** so pre-existing strays cannot block an unrelated commit. Mutation-proven: staging `.join-failures.999` fires the gate.

### Changed
- `scripts/lib/foundation/` vendors lib-foundation **v0.4.18** (`023f76e5..2f244ee4`, 8 files). The vendored tree hash equals upstream `main`, which is the proof the subtree pull is faithful. Carries the ACG session-check observability: `ACG_SESSION_OK path=` reporting, credential-store health without value exposure, and the `K3DM_ACG_REQUIRE_CREDENTIALS=1` fail-closed gate.
- Webhook Phase 4 separates long-running cluster orchestration into `webhook.lifecycle` and
  read-only reporting/formatting into `webhook.status`. Runtime dependencies owned by the
  entrypoint are injected, and `/k3dm` validated argv reaches `make` without a shell.
- The AI agent invocation and `/ask` orchestration now live in `webhook.agent`, including
  the role-gated cluster-mutation decision and prompt-injection filter; extraction preserves
  the existing regexes, length cap, role floor, model handling, and Slack/job output paths.
- The browser-emulating SSO and service smoke client now lives in `webhook.smoke`; the
  webhook entrypoint imports only the smoke checks it calls, with no change to their
  endpoints, retry behavior, or credential redaction paths.
- Webhook authorization and request policy now live in `webhook.policy`; API routes declare their handler and minimum role in one table. Existing dynamic policy resolutions remain unchanged.
- The shopping-cart stack is now **opt-in per app cluster**. `data-git` and `services-git` require `k3d-manager/shopping-cart: "true"` in addition to `k3d-manager/role: app-cluster`, and `register_app_cluster` emits that label from `ARGOCD_APP_CLUSTER_SHOPPING_CART` (default `false`, boolean-validated). A hub registered as its own app cluster — the designed single-cluster mode — therefore keeps its External Secrets Operator install and ACG Grafana dashboards while no longer syncing the shopping-cart data layer or payment stack onto itself. The `eso` and `grafana-dashboards-acg` ApplicationSets are deliberately left selecting on the role label alone: `eso` generates the hub's entire ESO install (3 Deployments, 21 CRDs, 5 ClusterRoles) and carries the ArgoCD resources finalizer, so removing the registration Secret — the approach this replaces — would have deleted the `externalsecrets` and `clustersecretstores` CRDs, every ExternalSecret CR in the cluster, and the owner-referenced Secrets behind Grafana admin, Keycloak, LDAP, `ghcr-pull-secret` and all postgres / redis / rabbitmq / minio credentials. `docs/architecture/shopping-cart-deployment.md` gains a section on why `ubuntu-k3s` is a role alias rather than a place, the four ApplicationSets that select the role label, and how they differ in `preserveResourcesOnDeletion`.

### Fixed
- `hub_recovery_reconcile` now registers the hub under its own cluster name (`k3d-cluster`, overridable via `HUB_RECOVERY_HUB_CLUSTER_NAME`) instead of `ubuntu-k3s`. Two cluster Secrets claiming the same name made every `destination.name`-keyed ApplicationSet unresolvable, so `data-git`, `services-git` (all six services) and `grafana-dashboards-acg` reported `ErrorOccurred` while `ParametersGenerated` stayed True — the ACG application tier could never be generated, and the hub's own ESO Application was silently retargeted to the ACG cluster
- `bin/cluster-up` now passes `ARGOCD_APP_CLUSTER_PROVIDER` and
  `ARGOCD_APP_CLUSTER_SHOPPING_CART=true` when registering the ACG app cluster. It previously
  passed only the token, so `register_app_cluster` applied its defaults and the sandbox was
  registered with `provider: unknown` and `shopping-cart: "false"`. The `data-git` and
  `services-git` ApplicationSets select on `shopping-cart: "true"`, so no
  `ubuntu-k3s-data-layer` Application was ever generated and Step 10b/14 waited ~8 minutes for
  an Application that could not exist, failing the provision and taking the Keycloak + LDAP
  identity stack and ACG observability with it. Third instance of this defect on the same two
  labels — the previous two were fixed only on the hostinger caller.
- `bin/cluster-up` now restarts the ArgoCD browser HTTPS listener when its **wrapper** changes,
  not only when the plist does. The plist names the wrapper path but never its contents, so it
  stays byte-identical across any wrapper rewrite and the `diff -q` short-circuit skipped the
  `launchctl bootout`/`bootstrap` pair that makes a rewrite take effect. After the v1.35.0 TLS
  path unification (`e259c718`) moved the cert dir to the provider-scoped path, a listener
  daemon that had been running since Sep 4 kept resolving the legacy flat dir — now empty — and
  socat failed with `SSL_CTX_use_certificate_file(): No such file or directory` against certs
  that existed. Step 4c/12 then aborted the whole provision, so the identity stack, data layer,
  app-cluster registration and ACG observability never deployed. The wrapper is now hashed
  either side of the rewrite and a content change forces the reinstall.
- The Tier 2 ACG preflight now gates on **credential readability, not Keychain existence**. An
  existence check (`security find-generic-password` without `-w`) succeeds in two states that
  break unattended login: a **locked login keychain** (the value read fails with `User
  interaction is not allowed`) and a **value stored empty** (a bare `-w` write with stdin not a
  TTY reads EOF and silently stores an empty value at exit 0). The preflight now calls
  `_secret_load_data` — the same loader `_cdp_ensure_acg_session` uses — and discards the value
  to `/dev/null`, so readability is the claim under test and the secret never enters a shell
  variable. It also exports `K3DM_ACG_REQUIRE_CREDENTIALS=1` to arm the upstream fail-closed
  gate, and only after the sandbox-URL and `K3DM_ACG_SKIP_SESSION_CHECK` guards pass, so a
  refusal reads no credential at all. The no-`-w` form is retained in the guide for operator
  diagnostics, where *not* reading the secret is the point. 14 BATS cases, mutation-gated
  against the previous implementation; the proof requires a fake `security` **executable on
  `PATH`**, because a shell-function stub is invisible to a loader that runs `security` inside
  `bash -c`.
- `scripts/etc/playwright/vars.sh` pointed `PLAYWRIGHT_AUTH_DIR` at the sibling `profile`
  directory while the live CDP Chrome, `cdp.sh`'s fallback and the lib-foundation copy all use
  `pw-profile` (measured: `pw-profile` 711M written minutes earlier, `profile` 600M last touched
  2026-08-21). Because `_cdp_profile_in_use` is evaluated against `PLAYWRIGHT_AUTH_DIR`, the
  drift would report the profile free while Chrome held a live session, and a launch could
  replace a signed-in browser with one on the dead profile — recoverable only by a human signing
  in. Latent rather than active (nothing in-repo sourced the file), now aligned with upstream.
- `$(mktemp)` returns an empty string when `TMPDIR` is unwritable and nothing checked it, so
  every derived path lost its directory and resolved against the CWD — the repo root during a
  test run, where three files appeared while the suite reported `1237 ok / 0 not ok`.
  `_k3sup_join_agents_parallel` now refuses an empty kubeconfig instead of deriving a relative
  path, and the OCI stub builds its SSH key under `BATS_TEST_TMPDIR`. Reproduced before fixing,
  because the tests pass either way. The six `_vault_hdr=$(mktemp)` sites are the same unchecked
  call and are deliberately left for their own spec.
- The Tier 2 ACG preflight now checks the `username` and `password` accounts individually
  instead of matching the Keychain service alone, so a credential stored under an account name
  the loader never reads no longer satisfies the gate; the error names which accounts are
  missing. The e2e harness guide documents the account-name convention this service deviates
  from, and the two environment traps that make population fail silently.
- Webhook authorization now normalizes unknown actor roles to `reader` while preserving the
  requirement-side `admin` default, preventing unknown callers from satisfying role checks or
  being misreported as administrators in the audit trail.
- Webhook POST authorization now enforces each route table's `min_role` floor and audits
  every request exactly once, including requests with no dynamic policy; the effective
  requirement is the strictest of the route floor and the per-request policy.
- Corrected the Hostinger Pushgateway service name and provider visibility checks so the local
  port-forward survives access-layer refreshes and deployment metrics reach the app-cluster
  Prometheus; failed Pushgateway status is now an error rather than optional.
- Hostinger registration now sets `k3d-manager/shopping-cart: "true"` by default, preserving
  the shopping-cart Applications selected by `services-git`; `app-cve-scan` now skips a missing
  ArgoCD Application without aborting the scan or emitting a false remediation event.
- Hostinger app-cluster registration now sets the `k3s-hostinger` provider label, and ambient CNI
  resolution warns on unknown providers while refusing generic directories for all specific
  substrates.
- `deploy_argocd_applicationsets` now derives Istio ambient CNI directories from the target substrate before consulting live ApplicationSet values, and refuses generic CNI paths for k3s targets.
- Warning alerts now route to `platform-warning` by default, observability deploys fail when an Alertmanager CR references a missing config Secret, and Hermes monitors the read-only delivery path.
- A hub rebuild no longer drops the `ubuntu-hostinger` app-cluster registration — `bin/cluster-up` and `hub_recovery_reconcile` reconcile every cluster declared in `scripts/etc/argocd/app-clusters.tsv`, and `make status` reports a `REGISTRATION GAP` when one is missing
- Warning-severity `KubeJobFailed`, `KubeJobNotCompleted`, E2E, and Prometheus self-health alerts now reach the `platform-warning` email receiver instead of being silently dropped by Alertmanager's default-deny root route; the route follows `severity = critical` so SMS delivery is unchanged.
- `deploy_argocd_applicationsets` no longer hides why an ApplicationSet failed to apply. The apply piped both streams to `/dev/null`, so a rejected manifest produced one context-free warning line inside an otherwise reassuring `Successfully deployed N/N` summary, and the function returned success regardless of how many files failed. It now captures kubectl's stderr and echoes it, counts failures, and returns non-zero when any set did not apply. `((deployed_count++))` was also replaced with an arithmetic assignment — as a post-increment from zero it evaluates to 0 and returns exit status 1, which would abort the loop under `set -e`.

- Prometheus reseeding now distinguishes unreachable Vault from an absent entry, and the reseed security assertions are effective rather than bare-`!` no-ops.
- The Alertmanager secret test now asserts the error the recipe actually emits and stubs `security`, so it can no longer reach a live Vault.
- Platform-ops rotators use BusyBox-compatible `base64 -d`; `--decode` silently emptied every Slack notification, including the Keycloak rollback-failure alert.

## [1.36.0] - 2026-09-21

### Added
- `docs/howto/rotate-service-credentials.md` — operator guide for the three monthly credential rotators (Grafana, ArgoCD, Prometheus): the Vault-first ordering invariant and why rotating by hand desyncs Vault from the service, how to trigger one on demand after an exposure, why the jobs emit no logs, how to verify with a login probe **and a negative control**, and why `secret/keycloak/admin` cannot be rotated the same way (its ExternalSecret is a bootstrap-only input, so Vault + restart leaves a value that no longer opens the console). Previously this procedure existed only inside plan specs and had to be reverse-engineered from YAML.
- `docs/guides/vcluster-e2e-harness.md` gains a full **Failure classification** section: the five kinds and the deliberate ordering (`auth` before `contract-drift`; `404`/`500` stay assertions), the `service_for` / `repo_for` routing table, the Tier 1 vs Tier 2 port split that makes a Tier-1-only map silently degrade Tier 2 attribution, the redact-before-truncate rule and which artefacts are redacted, and how to extend the labelled corpus.
- `auth` failure class; `service_for` / `repo_for` routing table; a labelled triage corpus under `scripts/tests/fixtures/e2e-corpus/`.
- `scripts/check-doc-links.py` + `make check-doc-links` — validates every relative link and heading anchor in the repo's Markdown (1,725 files), wired into `.githooks/pre-commit` over **staged files only** so pre-existing debt cannot block an unrelated commit (`K3DM_SKIP_DOC_LINKS=1` bypasses). Handles the three false-positive classes that would make such a gate useless: markdown-shaped regexes inside inline code, this repo's clickable `path:line` references, and `github-slugger`'s per-space hyphenation (`/claude / /gemini` → `claude--gemini`, doubled). Covered by `scripts/tests/bin/test_check_doc_links.py` (23 pytest cases, including a live-tree gate). Closes a gap open since 2026-04-06.

- `docs/guides/grafana-dashboards.md` — a guide covering all seven shipped Grafana dashboards (ArgoCD/Image-Updater, CVE Auto-Patch, E2E Verification, Hermes Status, k3dm Deployment Metrics, Trivy Security, Checkout Load Test): panel-by-panel queries, the producer chain feeding each series (exporter / Pushgateway / promtail / trivy-operator), and a `No data`-by-cause triage table assembled from past incidents. Closes a "guide per major tech" gap — dashboard knowledge previously existed only scattered across ~25 plan/bug/issue docs, and `grafana-dashboard-hermes.yaml` was referenced by none of them.

- Tier 2 `e2e_verify_sandbox` runs the Stripe Playwright flow in a self-contained ACG sandbox without hub registration, applies the proven sandbox substrate overrides at deploy time, and emits shared `tier: sandbox` / `project: stripe` summaries. Tier 2 is opt-in and periodic, never a blocking per-candidate gate.

### Changed
- E2E failure classification now has one implementation (`hermes.e2e_triage`); the duplicate inline classifier in `scripts/plugins/e2e.sh` is gone.
- `docs/architecture/webhook-server.md` roadmap replaced with measured per-phase status:
  Phases 2–5 are **not started** (none of `server.py`, `routes.py`, `commands.py`,
  `dispatch.py`, `jobs.py`, `diagnostics.py` exist), and the monolith has grown from 2,953
  lines after Phase 1 to 4,008 today (+36%) — the plan is being outrun by the code it meant
  to shrink.
- `docs/guides/hermes.md` now enumerates all six Hermes Status panels (it described four),
  names the dashboard source file and applier, and documents the `k3dm.k3.io` label trap.
- Architecture docs realigned with the current webhook server: `docs/architecture/webhook-server.md`
  now records the real size (4,008 lines, not ~2,950), the `webhook/make_targets.py` module,
  corrected monolith line ranges for every area, the four `/k3dm` authorization gates, and the
  pytest allowlist suite; `docs/architecture/cloudflare-slack-relay.md` gains the five routes
  added since it was written (`/api/v1/make`, `-cve-remediate`, `-hostinger-status`,
  `-cleanup-stale-sandbox`, `-analyze`), a min-role column, and the Worker `ALLOWED_COMMANDS` set.

- Converted the remaining ASCII flow diagrams in the live docs to Mermaid: the webhook request
  flow and module dependency graph, the Pushgateway metrics path, the vCluster e2e harness, the
  `/ask` defense-in-depth chain, and the ESO secret flow and dual-cluster observability layout in
  `systemPatterns.md`. File trees, the LDAP DIT, shipped plans and bug records were left as ASCII
  on purpose.

### Fixed
- Hermes misattributed Tier 2 E2E connection failures to `host-8081` / `host-8082` instead of `order` / `product-catalog`, because its port map covered only Tier 1.
- E2E failure detail text was written to the run summary and published to the hub result event without redaction; a token appearing in a Playwright assertion diff could reach a cluster ConfigMap and a Grafana panel. The raw `<run_id>.log` stays unredacted by design (local-only, needed for debugging).
- every credential `make show-service-passwords` prints now sits behind a `password:` label — the Keycloak block previously emitted four secrets on `user:`-prefixed lines, which defeats any consumer redacting on the `password:` convention; the three realm SSO users now say they are not provisioned on the hub instead of printing a bare `N/A`, and `bin/get-keycloak-password` no longer passes the Vault root token in a `kubectl exec` command string
- a Vault rebuild no longer leaves `k3d-manager/prometheus-basic-auth` permanently unseeded — the auth-proxy refresh reseeds the canonical entry, recovering the existing password from the local cache rather than rotating it, and `show-service-passwords` falls back to `argocd-initial-admin-secret` for the ArgoCD display
- `make show-service-passwords` probes Vault via `auth/token/lookup-self` instead of the optional `secret/argocd/admin` display mirror, so a missing mirror no longer blocks all four credentials
- Standing docs still told readers to run `bin/acg-up` / `acg-down` / `acg-refresh` / `acg-status` / `acg-sync-apps` and the `/acg-*` Slack commands, all renamed to `cluster-*` in **v1.7.1** (`0c9b2707`). 48 occurrences corrected across README, `docs/architecture/cloudflare-slack-relay.md`, `docs/howto/makefile.md`, `docs/howto/launchd-daemons.md`, `docs/guides/grafana-dashboards.md`, `memory-bank/projectbrief.md` and `memory-bank/systemPatterns.md`. Historical records (the README/`docs/releases.md` release tables, `docs/bugs/`, `docs/issues/`, `docs/retro/`, `memory-bank/archive/`) keep the old names — that is what shipped. The `acg-sync-apps-argocd-pf` state-file constant inside `bin/cluster-sync-apps` is deliberately unchanged, per `docs/plans/v1.7.1-rename-acg-to-cluster-binaries.md`.
- `docs/architecture/cloudflare-slack-relay.md` quoted a 409 Slack message the webhook does not emit (`use /acg-status to check progress`); replaced with the real text from `bin/k3dm-webhook`.
- 13 broken doc links found by the new checker. Retargeted in standing docs: `vault-pki-setup.md` → `guides/security/04-vault-pki.md` (twice), a dead `README.md#jenkins-authentication-modes` → `guides/jenkins-authentication.md`, `../bin/get-ldap-password` → `../../bin/…`, and `#create-slack-app` → `#1-create-slack-app`. In four historical issue docs and one archived plan the dead links were unlinked to inline code rather than repointed, so the record still reads without a false promise of a working link.
- README listed the vCluster E2E harness guide **three times**, twice labelled "(Tier 1)", and all
  three links pointed at the bare file — the Tier 2 entry led to the Tier 1 title. Root cause: the
  guide's own H1 still read `# vCluster E2E Harness (Tier 1)` after it gained a Tier 2 section, so
  there was no Tier 2 anchor to link to. The guide is now titled for both tiers with a tier table
  up top, Tier 1 has an explicit `## Tier 1: per-candidate vCluster gate` heading (its four former
  H2 sections demoted under it) so the two tiers are parallel, and the README's How-To entries
  deep-link to the right section. All four anchors verified against GitHub's slug rules.

- `docs/howto/acg-credentials-flow.md` — the sequence diagram failed to render on GitHub. A
  semicolon in message text terminates a statement in Mermaid sequence diagrams; replaced with an
  em dash. All 29 Mermaid blocks in the repo now parse.

- `memory-bank/techContext.md` and `memory-bank/systemPatterns.md` rewritten against the live tree.
  Both dated from v1.24.0 (2026-08-11) and had drifted: techContext listed 15 BATS files against 117
  and 1118 cases, two plugins against 26, and three cluster providers against nine; systemPatterns
  had duplicate section numbers and two sections — agent role boundaries and the agent commit
  protocol — that stated the opposite of current practice.
- `memory-bank/activeContext.md` compressed 1783 → 1337 lines; the settled 2026-09-01→09-04 v1.28.0
  block moved to `memory-bank/archive/activeContext-2026-09-21.md`.


- The GHCR pull credential was validated for authentication but never for authorization, so the
  system converged on a permanently broken PAT with every layer reporting green. All three loaders in
  `scripts/plugins/shopping_cart.sh` gated on `GET https://api.github.com/user`, which returns 200 for
  any token that authenticates and never checks `read:packages` — the only scope GHCR enforces. A
  scope-less token passed validation, and `shopping_cart_load_ghcr_pat_from_gh` then *persisted* it to
  `secret/github/pat`, so the Vault loader found it on the next run, probed `/user`, got 200, and never
  escalated to the operator prompt. The fallback chain is built to escalate on a bad credential; this
  defect made the bad one look good at every level. `ghcr-pull-secret` existed and its ExternalSecret
  reported `SecretSynced True` throughout, which only ever meant "ESO copied what Vault holds" — four
  `shopping-cart-apps` deployments sat in `ImagePullBackOff` for 11h with `403 Forbidden` until the
  resulting `ServiceDown` critical paged the operator. Every loader now gates on a real GHCR token
  exchange plus a pull-scoped `tags/list` call, which is authoritative for classic *and* fine-grained
  PATs (the latter return an empty `X-OAuth-Scopes`, so header parsing would have rejected valid
  credentials). No loader persists a credential that has not passed that probe, and
  `shopping_cart_prompt_ghcr_pat` — which previously stored the pasted value with no validation
  whatsoever — now validates first. The three duplicated Vault writes collapse into one helper that
  passes the token by header file and the body on stdin per the secret-hygiene rule, and encodes the
  PAT with `jq -n --arg` rather than interpolating it into a JSON literal, which also fixes invalid
  JSON when a PAT contains a quote or backslash.

- `make show-service-passwords` never restarted the Vault port-forward it announced it was
  restarting, and failed with `Error: invalid function name: '—'` instead. The recipe used
  `$$(MAKE)`, which expands to a literal `$(MAKE)` handed to the *shell*, so the shell performed
  command substitution instead of invoking the recursive make. On macOS APFS is case-insensitive, so
  `MAKE` resolved to `/usr/bin/MAKE` and really ran `make`; with `.DEFAULT_GOAL := help` that printed
  the help text, whose captured stdout was then word-split and executed as a command. The help's
  first line contains a UTF-8 em-dash, so the dispatcher was invoked with `—` as a function name and
  rejected it. The visible error was only the symptom: the real damage was that
  `install-vault-port-forward` never ran, so the credential lookup could not recover and the target
  died on its own retry guard. Now `$(MAKE)`, which make expands to the running make binary.

- `make alertmanager-secret` could only ever run from a real terminal, and the one recovery path
  that did not need a terminal could not succeed. All three values came from `read -r -p`, so
  running the target anywhere without a TTY — a `!` shell, a script, an agent session — silently
  read three empty strings and aborted with `all three values are required`. Meanwhile
  `make restore-google-app-password` backs up only `gmail_app_pw` to Keychain, so after the Vault
  PVC was lost it failed its own `Vault missing gmail_from,sms_gateway` guard: the two fields it
  needed had no backup anywhere. Each value now resolves from env (`ALERTMANAGER_GMAIL_FROM`,
  `ALERTMANAGER_SMS_GATEWAY`), then Keychain, then an interactive prompt only when stdin is a TTY,
  and the error names each unresolved field and where to supply it instead of lumping all three
  together. On success the target backs `gmail_from` and `sms_gateway` up to Keychain, and
  `restore-google-app-password` reads all three from Keychain so a future PVC loss is a
  single-command rebuild. The target also validates shape before writing: it reported three success
  lines when handed the literal placeholder text `...` from a copy-pasted command, storing garbage
  in both Vault and Keychain, so `gmail_from` must now look like an email address and `sms_gateway`
  like `10digits@gateway.domain`. The Vault root token now travels by environment variable rather than in a
  `curl -H` argument visible in the process table, matching the sibling target.

- The 45s apiserver `scrapeTimeout` never survived on the cluster. `kube-prometheus-stack-apiserver`
  is an ArgoCD-managed ServiceMonitor (`argocd.argoproj.io/tracking-id`) and the observability
  ApplicationSet runs `selfHeal: true`, so the out-of-band `kubectl patch` was reverted within
  seconds while `_observability_ensure_apiserver_scrape_timeout` reported success against a value
  that no longer existed — the live config stayed at `scrape_timeout: 10s` through two deploys.
  Chart 67.9.0 exposes `kubeApiServer.serviceMonitor.interval` but no `scrapeTimeout`, so the patch
  is the only lever; the ApplicationSet now declares `ignoreDifferences` for
  `/spec/endpoints/0/scrapeTimeout` plus `RespectIgnoreDifferences=true` (without which
  `ignoreDifferences` suppresses the diff but a sync still overwrites the field), and the function
  reads the value back after patching and warns instead of claiming success.

- Critical-alert SMS bodies could not identify what broke. The body was
  `{{ .Annotations.summary }}` alone, which discarded the alert name, severity, cluster,
  namespace, component labels and start time — and for `KubeAPIDown` and `KubeletDown` that
  summary is the identical shared constant `"Target disappeared from Prometheus target
  discovery."`, so the message could not name the failing component even in principle. The body
  now leads with alertname, severity and cluster, prefers `description` over `summary`, appends the
  locating labels and `StartsAt`, and iterates `.Alerts.Firing` so resolved entries cannot pad it.
  The root route also gained an explicit `group_by` — with none set, Alertmanager groups every
  alert into one group whose `GroupLabels` is empty, so the `[ALERT] {{ .GroupLabels.alertname }}`
  Subject rendered as `[ALERT] ` regardless of whether the SMS gateway kept it. Hub Prometheus now
  sets `externalLabels: {cluster: hub}`, matching the ACG values, so upstream rules are
  cluster-attributable; and `KubeAPIDown`/`KubeletDown` are disabled via `defaultRules.disabled`
  and re-shipped in `scripts/etc/prometheus/rules/kubernetes-control-plane.yaml` with summaries
  that name their component and descriptions stating that a scrape slower than `scrape_timeout` is
  indistinguishable from an absent target. Spec:
  `docs/bugs/2026-09-20-sms-alert-body-is-unidentifiable.md`

- Port-forward wrapper resolved its kubectl context once at process start and silently
  substituted a different cluster on miss, leaving the keycloak-browser-http daemon
  forwarding against the wrong cluster indefinitely; the context is now re-resolved every
  supervisor iteration and the substitution logs a WARNING naming both contexts.
- Port-forward wrapper swept listeners by port alone, killing an unrelated healthy forward
  bound to a different address on the same port; the sweep and the in-use probe are now
  scoped to the address the wrapper itself binds.
- `bin/cluster-up` only regenerated the keycloak-browser-http wrapper when its launchd plist
  was missing, so template fixes never reached the deployed script; it is now regenerated
  unconditionally.

- `bin/cluster-status --full` (`make status-full`) no longer aborts on `PLUGINS_DIR: unbound variable`. It sources `scripts/plugins/observability.sh` directly rather than through the dispatcher, so it must supply the two layout variables `scripts/k3d-manager:64-65` exports; under `set -euo pipefail` the unbound expansion killed the script at source time, before a single check ran. Summary mode was unaffected because it `exec`s `cluster-status-summary` and never reaches the source — which is why this stayed hidden while `make status` kept working, even though a failing summary prints `Details: make status-full` and sent the operator straight at the broken command. `SCRIPT_DIR` is reassigned from `bin/` to `scripts/` (the plugin resolves `${SCRIPT_DIR}/etc/...` throughout its function bodies, so the `bin/` value would have been wrong even once bound) and placed after the summary early-exit, the only other consumer of the original value. Spec: `docs/bugs/2026-09-20-cluster-status-full-unbound-plugins-dir.md`

- The monitoring port-forward supervisor no longer kills a healthy forward on one slow health probe. `_hostinger_write_monitoring_port_forward_wrapper` previously restarted the forward on a *single* failed `curl -fsS --max-time 3`, with no consecutive-failure tolerance, so one slow response or a transient 503 destroyed a working forward. Grafana's `/api/health` was measured at a ~0.2s median with a tail past 3s and occasional 503s while provisioned dashboards reload, which produced five restarts in two minutes on a fully healthy rebuilt hub; each restart drops the listener for ~2s, which is exactly what cloudflared reports upstream as a 502. The probe now requires `K3DM_PF_HEALTH_THRESHOLD` (default 3) consecutive failures and uses `K3DM_PF_HEALTH_TIMEOUT` (default 8s), resetting the counter on every success, so a genuinely broken SPDY stream is still caught in ~15s. This is the host-side port-forward instance of a disease family already documented for pods (`2026-08-27-keycloak-restart-loop-tight-probes.md`), nodes (`2026-08-28-node-health-watch-restart-loop-slow-node.md`) and Grafana's own liveness probe (`2026-07-06-grafana-repeatedly-killed-by-liveness-probe-under-argocd-image-updater-dashboard-load.md`). Spec: `docs/bugs/2026-09-20-pf-supervisor-kills-healthy-forward-on-single-slow-probe.md`

- Vault seeding now preserves existing or canonical payment encryption, Stripe, and PayPal secrets, restoring the Stripe test key from the Keychain before using the placeholder fallback.

- Alertmanager CPU limit raised from `50m` to `500m` (requests `10m` -> `50m`, memory `32Mi/64Mi` -> `64Mi/128Mi`). The `50m` limit left the container 83-87% CFS-throttled, so notification batches blew past Prometheus's 10s notifier timeout and `PrometheusErrorSendingAlertsToAnyAlertmanager` fired continuously.

- Hermes now re-pages when a new sensor joins an active incident, and the public endpoint probe counts authenticated 401/403 responses as reachable while preserving the reported status code.

- Tier 2 sandbox E2E Jobs now use the deployed Service names, emit the result markers consumed by the summary parser, and provision the GHCR and Stripe Secrets idempotently before execution. The Stripe test key is read from Keychain via stdin and missing credentials fail loudly.

- Hub observability now patches the existing apiserver ServiceMonitor with a 45s endpoint scrape timeout, preventing slow 8.36 MB `/metrics` scrapes from making `KubeAPIDown` flap against the inherited 10s timeout.

- `istiod` Prometheus scraping now keeps only the `http-monitoring` endpoint port in the hub and ACG values, preventing non-metrics ports from holding `TargetDown` open.

- 42 BATS assertions across 8 suites no longer `grep -F` a whole line of source code. The affected suites assert against Bash (`scripts/plugins/*.sh`), Python (`bin/k3dm-webhook`, `scripts/lib/webhook/config.py`), JavaScript (`workers/slack-relay/index.js`) and rendered `*.sh.tmpl` wrappers, so this is not a shell-only pattern. A test that pins an entire statement fails when that statement is reformatted, reordered, or extended — it gates the *spelling* of an implementation rather than its behaviour, and its red tells you nothing about whether the requirement still holds. The audit classified all 355 `grep -F` sites in `scripts/tests/` into three populations and changed only the defective one: 198 sites match a short token against a **runtime artifact** (the correct idiom — the artifact is the output under test), 71 match a short token against source where the token *is* the contract (`kind: ClusterRole`, a flag name), and 45 pinned a whole line or long statement against source. Of those 45, three are deliberate keeps documented in the spec; the other 42 became one of three narrower forms — a `grep -E` over the semantically meaningful tokens, a per-element membership assertion for a collection literal, or a `declare -F` check against the loaded definition where the suite already sources the file. Every narrowing preserves each original semantic requirement; only the formatting dependency is dropped. Proven by mutation testing rather than by a green run: 13 targeted mutations were each confirmed to redden the narrowed gate, including the decisive **additive** case — adding a compatible fourth webhook role, which the old whole-line assertion rejected and the new membership assertion correctly accepts. Suite totals are unchanged at 947 passing (`make test`) and 108 passing (`make test-bin`), identical to `main`. Spec: `docs/bugs/2026-09-18-bats-whole-line-grep-assertion-audit.md`

## [1.35.0] - 2026-09-18

### Added

- Deterministic `make test-bin`, `make test-python-unit`, `make test-pytest`, `make test-python`, and `make test-all` entrypoints close the coverage gap for the previously orphaned bin BATS and Python test suites
- CI now runs the previously dark suites: `make test-bin` and `make test-python-unit` in the `lint` job, plus the 120 pytest tests under `scripts/tests/hermes` and `scripts/tests/bin/test_smoke_logins.py` behind a pinned `pytest==9.1.1` install step. None of these had been executed by any automated path before

### Changed

- CI now runs the Makefile's complete offline BATS discovery through `make test`, including `scripts/tests/etc`, so new suites are gated without a hand-maintained file list

- `docs/api/functions.md` now documents all 13 public E2E functions. `e2e_prune_images` and the 11 public functions in `scripts/plugins/e2e_remote.sh` (`e2e_runner_preflight`, `e2e_runner_bootstrap`, `e2e_runner_status`, `e2e_runner_dispatch`, `e2e_runner_health`, `e2e_runner_replay`, `e2e_runner_unlock`, `e2e_runner_publish_back`, `e2e_runner_publish_replay`, `e2e_result_publish`, `e2e_result_publisher_install`) had never been listed, so the remote-runner surface — including the SSH forced command that is the sole writer of the hub e2e-result ConfigMap — was undiscoverable from the API reference


### Fixed

- Provider helpers are now a declared dependency rather than an implicit global. `scripts/plugins/argocd.sh` sourced `lib/provider.sh` behind an `if [[ -r ]]` guard while requiring `_acg_provider_state_dir` to resolve `ARGOCD_BROWSER_TLS_DIR`, so a silent no-op would have placed Vault-PKI-issued TLS material at the absolute path `/argocd-browser-https-tls/` — it now fails fast. `scripts/lib/providers/k3s-hostinger.sh` used `_acg_provider_state_dir` without sourcing it at all, working only because the dispatcher happened to load it first; it now sources it explicitly like its other two dependencies. Making that dependency explicit immediately reddened `provider_contract.bats:241`, which had been passing only because `setup()` leaked the real function into the BATS process — its sandbox now provides the real `provider.sh`. Both found by Copilot on PR #128 (`docs/issues/2026-09-18-copilot-pr128-review-findings.md`)

- The Makefile declared no `SHELL`, so every recipe ran under `/bin/sh` — **dash** on Debian/Ubuntu, where `set -euo pipefail` is an illegal option. Five recipes use that line, so `make test-bin`, `make test-python-unit` and `make test-pytest` died on the CI runner with `/bin/sh: 1: set: Illegal option -o pipefail` while passing on macOS, whose `/bin/sh` is bash in sh mode. The two live AWS fleet targets `fleet-render` and `fleet-plan` carried the same latent defect and would have failed identically on any Linux host. `SHELL := /bin/bash` is now declared explicitly; bash was already a hard dependency of the dispatcher. Reproduced deterministically with `make SHELL=/bin/dash test-bin` before the fix

- Three BATS suites depended on the maintainer's workstation rather than the repository, and were dark in CI until `6064796c` gated the full discovery. `argocd_reclaim_release_ownership.bats` and `argocd_appset_live_overrides.bats` invoked `rg` (ripgrep), which is not a dependency of this repo and is absent on `ubuntu-latest`; `keycloak.bats` copied a realm fixture from a **separate checkout** (`shopping-carts/shopping-cart-infra`) that CI never clones. All `rg` calls are now `grep`, and the keycloak case skips with an explicit reason when the sibling fixture is unreachable while still running its real assertions when it is present. Two of the `rg` call sites were `run rg …` followed by `[ "$status" -ne 0 ]`, so on CI a missing binary (exit 127) *satisfied* the assertion — those two cases were not merely red, they were silently vacuous. The fixture is deliberately not vendored: it is owned by `shopping-cart-infra` and a copy would drift from the realm actually deployed

- The vCluster readiness gate now probes `/readyz` at least once before enforcing its timeout, preventing an integer-second clock boundary from reporting not-ready without a probe
- ArgoCD browser TLS material now uses provider-scoped state directories for the plugin and Hostinger listener wrapper, preventing one provider from overwriting another provider's certificate and key
- `make test` had been red since v1.34.0 while CI stayed green: `_e2e_kustomization_images pairs newName with newTag from the real substrate` asserted a hardcoded count of 3 images against the real E2E substrate, which gained a fourth app (`shopping-cart-payment`) in `978ea60f`. The gate now derives the expected count from `scripts/etc/e2e/kustomization.yaml` itself and checks per line that every emitted reference is tagged, so adding a fifth app cannot redden it again. CI never saw the failure because `scripts/tests/plugins/e2e_image_prune.bats` is not in CI's hand-maintained BATS file list — that drift is tracked separately
- Three `cluster_down.bats` tests exercised the `if _is_mac` launchd block without stubbing `uname`, so they passed on a macOS workstation and would have failed on the Linux CI runner. They now declare the OS under test via a shared `_stub_uname_darwin` helper, making `make test-bin` portable enough to gate in CI
- `bin/cluster-down` now deletes the ArgoCD browser TLS material from the legacy flat state directory as well as the provider-scoped one. `bin/cluster-up` and `bin/cluster-refresh` source `scripts/plugins/argocd.sh`, whose `ARGOCD_BROWSER_TLS_DIR` default is flat, while `cluster-down` does not source it and so resolved the provider-scoped path instead — meaning teardown removed a directory nothing had ever written, and the Vault-PKI-issued `tls.key` survived every `cluster-down --confirm`. Removal stays limited to the four named cert files, never a wildcard or a directory
- The webhook now registers its own control token for redaction: `_auth` wraps `_get_token()` in `_register_secret`, so the bearer token that authorises every `/run`, `/ask` and make-target dispatch can no longer pass through job output unscrubbed. `_register_secret` also counts values it declines to register (`None`, non-string, shorter than 4 characters) in `_REDACT_SKIPPED` by reason, never by value, so a renamed Vault key no longer fails registration silently. Note: redaction remains fetch-scoped — secrets arriving from a subprocess (`kubectl get secret -o yaml`, pod logs, `bin/cluster-status`) are structurally invisible to the registry

## [1.34.0] - 2026-09-17

### Changed

- `app-cve-scan` now runs daily at 01:00 America/Los_Angeles (was 00:00 UTC on the 1st and 15th), with `startingDeadlineSeconds: 3600` and CPU/memory requests and limits; a rebuild dispatch per service is rate-limited by `REBUILD_COOLDOWN_SECONDS` (default 3 days, state in ConfigMap `platform-ops/app-cve-scan-rebuild-state`), so an unfixable candidate no longer triggers a GitHub Actions rebuild and warning every night

- `argocd-cve-scan` now runs daily at 01:30 America/Los_Angeles (was 00:00 UTC on the 1st and 15th), with `startingDeadlineSeconds: 3600`, 30 minutes after `app-cve-scan` so the two Trivy jobs do not overlap


### Added

- Grafana **Hermes Status** dashboard (`grafana-dashboard-hermes.yaml`): Hermes publishes a redacted snapshot of every sensor finding, and the exporter surfaces it as a findings table (Sensor, Finding, Status, Target namespace) plus poll-age and per-status stat panels. Regular sensors publish even while the optional `status_checks` schedule is disabled

- E2E Grafana drill-down: bounded root-cause **failure groups** (`e2e_failure_group_info`) and **test-level failure details** are published by the E2E result pipeline, so a failed run can be traced from run → owning service → cause → individual spec without opening the M2 run files

- E2E Grafana trend panels: failure trend by service, failure causes by service, and top failing specs, placed above the run and failure tables. Recent runs reports a `Failure ratio (failed/total)` such as `33/102 (32.4%)` in place of the former boolean pass field

- Hermes can run `bin/cluster-status --json` inline on a ~40-minute gate inside its existing 300-second poll, debounce failed status checks, rule-triage stable check ids, file new status bugs, and notify on new/recovered groups with a daily local-time reminder. Enable with `K3DM_HERMES_STATUS_ENABLED=1` after verifying the Prometheus probe-authentication dependency; the schedule defaults off. `bin/k3dm-hermes status` forces one JSON status sample. Status records are redacted before output, and unknown status sources remain non-paging so the existing webhook detector owns that incident.

- Hermes scheduled E2E runs: the existing poll now dispatches M2 E2E every Wednesday and Saturday at 02:00 local time (with same-day catch-up and bounded preflight retries), rule-triages redacted failures, and files new or recurrent groups from its own worktree as unverified `docs/bugs/` records with a Slack summary. Run `bin/k3dm-hermes e2e now` for an immediate operator check.

- Hermes SMS pager texts the operator (Gmail SMTP to the carrier SMS gateway, Keychain `k3dm-hermes-sms-from`/`-to` plus the existing `k3dm-alertmanager-gmail-app-password`, off until provisioned) when the webhook is down for 2 polls, any other sensor is stuck `unknown` for 6 polls, the Hermes poll job fails twice, or a new critical/high CodeQL/Dependabot alert opens; each page texts once down and once on recovery, mirrors to Slack, and is capped by `K3DM_HERMES_SMS_DAILY_BUDGET`. The `argocd` sensor now names a rejected credential in its evidence

- `make restore-google-app-password` restores the Alertmanager Gmail App Password from the Keychain backup (`k3dm-alertmanager-gmail-app-password`) into Vault `secret/k3d-manager/alertmanager`, changing only `gmail_app_pw` (and failing if `gmail_from`/`sms_gateway` are missing), then runs `make observability` to rebuild `alertmanager-smtp-secret`; the token and password travel via env, never argv

- `/k3dm <target> [KEY=value …] [confirm]` Slack command runs allowlisted Makefile targets (`fix-*`, `e2e-remote`, `e2e-runner-health`, `e2e-replay`, `e2e-runner-unlock`, `vuln-scan`, `status-public`, `observability-status`, `sync-apps`, `monitoring-pause`/`monitoring-resume`) through a new `/api/v1/make` webhook endpoint; each target has a minimum role enforced against the caller's mapped Slack role, variables are regex-validated and passed as argv, destructive targets require `confirm`, and one job runs at a time

- `argocd_reclaim_release_ownership [--context <ctx>] [--confirm]` reports, and with `--confirm` removes, ArgoCD Application ownership (`argocd-controller` managedFields and `argocd.argoproj.io/instance` labels) on the ArgoCD Helm release's own ConfigMaps/Secrets/ServiceAccounts, plus orphan ServiceAccounts; it clears the SSA conflicts that made `helm upgrade argocd` fail on the hub after `ubuntu-k3s-platform` rendered argo-cd 7.8.1 into `cicd`


### Fixed

- Grafana dashboards no longer stall the browser on large result sets: the E2E dashboard refreshes on 5m/24h with detail tables capped at 100/200/300 rows and automatic trend-point density, and both raw CVE tables use `topk(500, ...)` — `trivy_vulnerability_inventory` carries 7,409 live series and was sending every row to Grafana

- Grafana tables no longer display Prometheus scrape metadata as data: the exporter's `container`, `endpoint`, `pod` and scrape-target `service` labels are hidden, E2E failure rows show the owning application service (`exported_service`) instead of the duplicate exporter service, the CVE tables drop the non-informative Service column, and Hermes top stat panels aggregate to a scalar with instant evaluation and no legend so `instance`/`job` are not rendered as values

- The Hermes poll-age metric omits unparseable timestamps instead of publishing them: a legacy manual snapshot with `updated_at: "now"` rendered in Grafana as an age of `56.7 years`

- `prometheus.3ai-talk.org` now terminates basic authentication in a local reverse proxy on port 19090 before forwarding to the raw Prometheus port-forward on 19091, so the public endpoint no longer exposes metrics without the Vault-backed operator credential.

- `make status` now tests the operator-facing Keycloak admin, frontend SSO, ArgoCD password and SSO, Prometheus, Alertmanager, and Grafana paths using the same credential sources and public URLs as `make show-service-passwords`; the retained synthetic token/API probes are explicitly labelled as smoke checks.

- Remote E2E now loads the M2 publish-back host from the operator-only `~/.config/k3d-manager/e2e-remote.env` when launchd has no environment override, retains a bounded per-test failure sidecar, and copies the run summary and failures back beside the M4 dispatch transcript for Slack diagnostics.

- E2E's Tier 1 substrate now deploys the payment service, including its isolated `payments` database and encryption key, so the API and flow payment checks target `payment:8084` instead of localhost. The payment image is pinned to `sha-a672ee42f79db703f632baca3b05bf4f2b4d8718`; RabbitMQ remains omitted because the service has no broker listener or startup connection.

- `e2e-remote RUNNER=m2` now prepares an e2e-owned clean M2 clone pinned to the dispatched M4 commit, instead of running the operator's hand-synced checkout; dispatch refuses unpushed commits and malformed repository URLs before connecting

- `make update-webhook-slack` no longer prints the Slack bot token or passes it in argv: it reads the token from Keychain `k3d-manager-slack-bot-token-bot` (or an exported `SLACK_BOT_TOKEN`), keeps the plist's existing `SLACK_CHANNEL_ID` unless one is exported, backs up the plist, and writes it via Python `plistlib` with the token in env

- `make update-webhook-slack-secret` no longer passes the Slack signing secret in argv (PlistBuddy) and now fails closed: a missing or locked Keychain `k3dm-slack-signing-secret` stops before touching the plist, where the old `( ...; exit 1)` subshell let it write an empty secret and restart the webhook; the plist is backed up and written via Python `plistlib` with the secret in env

- Hub Prometheus no longer stores every node-exporter/kubelet/kube-state-metrics/istiod/envoy series twice: `federate-acg` scrapes `host.internal:19090`, which serves the hub's own Prometheus whenever no ACG sandbox holds that port, so the self-scraped copies (labelled `cluster="acg"`) duplicated alerts such as `KubeJobFailed`/`TargetDown`; the job now drops samples that do not carry the ACG Prometheus's own `cluster` external label, and the ArgoCD dashboard's Image Updater replica stats aggregate with `max()`

- `_acg_lock_acquire` now creates the lock's parent directory, so a first `make up` on a machine without `~/.local/share/k3d-manager` no longer spins silently for the full 600 s hub-bootstrap lock timeout; this was also the cause of the hanging `cluster_up.bats` dry-run test

- `make status` (webhook `/api/v1/health`) now reports hub ESO health as `Hub ESO ClusterSecretStore` / `Hub ESO ExternalSecrets` alongside the app-cluster rows; previously only the app cluster was sampled, so a hub with 24/25 failing ExternalSecrets still printed `ESO ExternalSecrets: 20/20 synced`

- BATS suites no longer use bare `! cmd` assertions, which `set -e` ignores anywhere but the last line of a test: 42 lines across 14 suites now use `run …; [ "$status" -ne 0 ]` (13 were silently ineffective, and the `signing.bats` wildcard-imageReference guard could never fail), and a new lint test rejects the pattern; the now-effective secret-hygiene guard caught `_signing_restore_vault_from_keychain` passing a key-file path to `cosign public-key --key`, which now reads `env://COSIGN_KEY`

- `deploy_argocd_applicationsets` now keeps each live ApplicationSet's destination cluster and istio-cni dirs when it re-pins the values branch (falling back to the `deploy_istio_ambient` CNI resolver for sets not yet applied); previously one `APP_CLUSTER_NAME` and the Cilium CNI defaults were applied to every set, which renamed the `istio-*-ubuntu-k3s` Applications and retargeted `observability-acg`. Set `ARGOCD_APPSET_IGNORE_LIVE=1` to retarget deliberately

- App-cluster Prometheus port-forwards moved from `localhost:19090` to `19190` + provider offset, so they no longer collide with the hub's KeepAlive `prometheus-port-forward` agent (which keeps `19090` for `prometheus.3ai-talk.org`); hub federation, the `acg-prometheus` Grafana datasource, the webhook ACG smoke check and the load-test Prometheus default follow the new port, and `bin/cluster-refresh` now applies the per-provider offset it previously ignored

- `deploy_observability` now creates the ArgoCD ServiceMonitors from the live Helm release once the ServiceMonitor CRD exists, and applies promtail and the ArgoCD dashboard before any Vault-dependent step; on a fresh hub the CRD arrives after `deploy_argocd`, so ArgoCD metrics were never scraped and Loki received no logs

- `argocd-cve-scan` can run again: its `aquasec/trivy` image ships neither `kubectl` nor `curl`, so the Hub chart-label lookup silently returned empty and every run failed with `cannot read the Hub Argo CD chart label` (first daily run 2026-09-14 08:30Z, BackoffLimitExceeded); the scanner now fetches kubectl with BusyBox `wget` and uses `wget` for artifacthub lookups, matching `app-cve-scan`

- `make observability` logs in to the hub Vault before checking for the Grafana admin credential; the unauthenticated check read as "absent", attempted to seed a fresh password, and aborted the deploy with `failed to seed Grafana admin credential in Vault`

- `argocd-cve-scan` now scans the image the Hub is actually running (`argocd-server`'s container image, e.g. `quay.io/argoproj/argocd:v3.5.2`) and fails loudly when the image or the trivy run cannot be resolved; it previously grepped a non-existent `appVersion` field from artifacthub (exiting 0 without scanning) and would have scanned the non-existent Docker Hub `argoproj/argocd` tag, reporting "No HIGH/CRITICAL CVEs" from the pull error

- `argocd-cve-scan` no longer auto-upgrades a remote Argo CD across a major chart version: a jump such as hostinger's `7.8.1` → `10.9.1` is held with a `warning` notification (manual upgrade required) unless `ARGOCD_ALLOW_MAJOR_UPGRADE=true`; same-major upgrades still patch the cluster Secret label

- `argocd-cve-scan` CronJob sets `HOME=/tmp` so trivy (running as UID 65534) can write its vulnerability DB cache; every scan failed with `mkdir /.cache: permission denied`

- `argocd-cve-scan` no longer reports "ArgoCD upgrade complete" / "CVEs resolved" when every stage was held or skipped; it logs `Done: no cluster patched to <chart>` and sends the info notification only when a cluster was actually patched

- Alertmanager now loads `alertmanager-smtp-secret`: `configSecret` moved under `alertmanager.alertmanagerSpec` with `useExistingSecret: true` in both kube-prometheus-stack values files (the top-level key was ignored since v1.5.0, so critical-alert SMS never sent); `TrivyCriticalVulnerabilityDetected` routes to `null` ahead of the SMS route

- `make alertmanager-secret` refuses empty input (a non-interactive run stored three empty strings and still printed "Credentials stored"), and `make observability` treats empty Alertmanager Vault values as absent instead of rendering a config prometheus-operator rejects with `missing to address in email config`

## [1.33.0] - 2026-09-13

**Theme: Hermes Slack approvals, Kine circuit breaker, hub recovery hardening.** Hermes gets interactive Slack incident proposals (opt-in pull model via `k3dm-slack-relay` worker, inactive by default), a read-only hub-datastore circuit breaker to detect Kine stalls and gate ArgoCD pause (explicit opt-in), and major hub-recovery hardening (19 bug fixes including hub restore Vault role policy merge, Keycloak admin secret fallback, istiod HPA replica churn, platform-ops OutOfSync, Loki chart validation, smoke tests on right cluster/context, and provider-aware service discovery).

### Added

- Hermes Slack approvals (opt-in, pull model): incident proposals carry Approve/Deny buttons; the `k3dm-slack-relay` worker verifies the Slack signature, an approver allowlist and a 24h `/hermes-auth` re-auth before recording an approval in Cloudflare KV, and Hermes drains it on its next poll into the unchanged `repairs.approve()`; inactive until `K3DM_HERMES_APPROVAL_DRAIN_URL` and the relay KV/secrets are configured
- `make refresh-registration CLUSTER_PROVIDER=k3s-hostinger` re-registers Hostinger with the hub ArgoCD only (additive; no GitOps reapply, no edge changes) — restores the `ubuntu-hostinger-*` apps lost in the hub restore
- **Hermes Kine circuit breaker** — a read-only hub-datastore sensor detects
  stalled Kine compaction from `state.db` size plus K3s slow-SQL/compaction
  signals. The only automatic response is explicit opt-in
  (`K3DM_HERMES_AUTO_KINE_GUARD=1`) and requires the exact stale ACG
  registration signature before pausing the hub ArgoCD application controller
  once per incident (the registration check base64-decodes the ArgoCD cluster
  Secret data, which is never plain text). It never deletes Kine rows or performs SQLite maintenance.

### Fixed

- `make show-service-passwords` showed the Keycloak master admin password as `N/A` on the hub: it read `keycloak-admin-secret`/`password`, but the hub Keycloak is fed by the ESO-synced `keycloak-secrets`/`KEYCLOAK_ADMIN_PASSWORD`; it now reads that first and falls back to the old secret
- `_signing_grant_eso_read` no longer logs "granted cosign-verify read" when the Vault role read returns non-JSON (wrong kube context / missing auth mount) or the role write fails; it now warns "ESO read grant NOT applied", skips the write on an unreadable role (which would have wiped the role's policies and SA bindings), and `signing_init` / `signing_rotate_key` / `signing_restore` return non-zero
- Vault ESO role writers (`configure_vault_app_auth`, `_vault_configure_secret_reader_role`) now merge their policies with those already on the role instead of replacing them, so a rebuild or hub recovery no longer silently strips the `cosign-verify` grant and breaks the `cosign-public-key` ExternalSecret with a Vault 403
- `bin/k3dm-node-health-watch` no longer restarts a healthy agent when the host cannot reach the API server (e.g. a broken k3d serverlb): a NotReady result only counts toward the restart threshold when `/readyz` answers, otherwise it logs an advisory and resets the streak
- `hub_recovery_reconcile` now checks the k3d serverlb upstream list first and, when it has drifted from the k3d server/agent containers (e.g. the empty image default left by a rebuild), rewrites `/etc/confd/values.yaml` by container name, restarts only the LB, and waits for the host API — an OrbStack restart no longer leaves host `kubectl` failing with `EOF`
- istiod HPA no longer churns 1→5→1 replicas on the hub: `istio-ambient` caps it at 2 replicas with 120s scale-up / 900s scale-down stabilization (CPU request stays 50m for the 2-CPU hostinger node)
- `register_app_cluster` no longer labels in-cluster registrations for `platform-helm`, which had installed a second ArgoCD into the hub `cicd` namespace
- `platform-ops` ApplicationSet enables `ServerSideDiff=true` so `hub-platform-ops` no longer sits OutOfSync on ESO-defaulted ExternalSecret fields
- `bin/smoke-test-cluster-health` defaults to the live `ubuntu-hostinger` context and `ubuntu-k3s-` ArgoCD app names, and reports kubectl failures instead of exiting 1 silently
- `bin/smoke-test-cluster-health` checks pull secrets and pods on the same cluster its ArgoCD apps deploy to (`APP_CONTEXT` defaults to `INFRA_CONTEXT`, since the hub is its own app cluster)
- `hub_recovery_reconcile` mirrors the verified ArgoCD admin password into Vault `secret/argocd/admin` when missing (`make show-service-passwords` ArgoCD N/A after hub restore)
- Keycloak smoke-user/realm-provision RETURN traps no longer leak into callers (`hub_recovery_reconcile --confirm` exited 1 with `wd: unbound variable`)
- ACG cluster-up/cluster-refresh no longer overwrite the hub Grafana port-forward agent (recurring grafana.3ai-talk.org 502/401)
- deploy_istio_ambient picks CNI conf/bin dirs from the target's provider label (k3d hub no longer gets Cilium paths)
- hub recovery reconcile — in-cluster registration, eso-apps policy, CVE reader seed, Vault root token Keychain backup, OpenLDAP scale-up, identity hook replay, smoke user, provider-aware Cloudflare origins
- **hub-loki never rendered** — Loki chart 18.2.0 fails validation when
  `lokiCanary.enabled=false` while the chart-default `test.enabled=true`;
  `loki-values.yaml` now also disables the Helm test, so the hub and ACG
  observability ApplicationSets can deploy Loki again.

## [1.32.1] - 2026-09-13

**Theme: security hotfix — clear the open Dependabot alerts on `main` without shipping the in-progress v1.33.0 milestone.** Squash subtree pulls of lib-foundation up to `023f76e` into `scripts/lib/foundation/`; nothing outside the subtree changes. The vendored tree is byte-identical to lib-foundation `023f76e`.

### Security
- Vendored acg lockfile (`scripts/lib/foundation/scripts/lib/acg/package-lock.json`): `browserslist` 4.28.2 → 4.28.9 (GHSA-73wf-gq98-2v4g, Dependabot #9, high) and `baseline-browser-mapping` 2.10.34 → 2.11.22 (GHSA-w5vr-8v7q-w6rv, Dependabot #10, medium), plus `brace-expansion` 1.1.16 → 1.1.18 (GHSA-mh99-v99m-4gvg, GHSA-rgw5-rvv9-x895) and `js-yaml` 3.15.1 → 3.15.2 (GHSA-2883-xcg3-v3hh). All are dev/build-time transitives of jest/babel in the acg module, not reachable from runtime paths. Upstream: lib-foundation #47, #53.

### Changed
- Subtree also carries lib-foundation v0.4.16 / v0.4.17 and the post-v0.4.17 `[Unreleased]` changes already vendored on `k3d-manager-v1.33.0`: ACG Pluralsight signed-in/signed-out detection fixes, the sign-in wait no longer targeting a dead identity host, the chrome-cdp launchd agent pointed at the real browser/profile, the STS probe no longer restarting a sandbox because the aws CLI is broken, the GCP username masked in provider debug logs, and the acg package identity renamed `lib-acg` → `lib-foundation-acg`. See `scripts/lib/foundation/CHANGE.md`.

### Fixed
- Vendored acg (lib-foundation #54, found by Copilot on this PR): `acg_chrome_cdp_install` no longer exits 1 silently when node/playwright is missing — the "Playwright-managed Chromium not found — run 'npm install'" error now fires; `acg-credential-test` reports an uninstalled aws/az CLI as "not installed or not on PATH" instead of "present but cannot run". Both paths still fail closed.

## [1.32.0] - 2026-09-07

**Theme: Hermes gains a monthly security conscience, and the `/ask` webhook is hardened for the Slack-driven control that's coming.** Two threads land together. First, a **read-only monthly security-audit report** for Hermes: once per calendar month (state-deduped inside the existing poll, no new launchd job) it posts a Slack digest of open CodeQL alerts, open Dependabot alerts, branch-protection posture, and credential expiry, plus an optional repo-local security-regression bats subset. It is a **report, not an actuator** — no proposals, no repair path, `repairs.py` untouched, and every check **degrades gracefully to "unavailable"** on a missing scope rather than fabricating a clean bill of health. Second, three **webhook-server audit fixes** (F1/F2/F3) close privilege-escalation, SSRF/exfil, and sandbox-escape vectors in `/ask` before its audience is widened for interactive Slack approval (v1.33.0).

### Added
- **Hermes monthly security audit** (`scripts/lib/hermes/audit.py`, `bin/k3dm-hermes audit`) — a dependency-injected, read-only audit that mirrors `preflight.py`. **Group A** (API-only): open CodeQL alerts by severity, open Dependabot alerts by severity, branch-protection posture (`enforce_admins`, required reviews, "main" ruleset), and a credential-expiry sweep. **Group B** (optional, gated by `K3DM_HERMES_AUDIT_RUN_BATS=1`): runs the F1/F3 security-regression subset of `scripts/tests/lib/webhook.bats` (filter `role|fix mode|Slack host`), TAP-parsed to pass/fail. Cadence is a once-per-calendar-month state gate (`state["last_security_audit_month"]`) inside the existing poll via `monthly_audit_advisory(...)` — no new launchd job — plus a manual `bin/k3dm-hermes audit` subcommand that prints the digest + JSON with no dedup write. Uses a dedicated read-only fine-grained `k3dm-hermes-audit-token` (Code scanning, Dependabot, Administration, Metadata — all Read); the audit is optional and degrades gracefully if the token is absent. `audit.py` stays pure (the bats subprocess runner lives in `bin/k3dm-hermes`). Guide: `docs/guides/hermes.md#monthly-security-audit`. Spec: `docs/plans/v1.32.0-hermes-monthly-security-audit.md`.

### Fixed
- **`/ask` fix-mode privilege escalation (webhook audit F1)** — fix mode (write-capable agent, `K3DM_FIX_MODE=1`) is no longer decided by the question text alone. Because `_FIX_RE` matches diagnostic phrasing too ("restart", "resync"…) and `ask` is `reader`-scoped, a reader could previously unlock state-changing operations (make `fix-*`, `kubectl rollout restart`, `argocd app sync`) just by phrasing the question. The caller's role is now threaded into `_run_cluster_ask` and gated through `_fix_mode_enabled(question, role)`, which requires `operator+`. A reader's fix-phrased question is **downgraded to read-only** (not rejected — the regex is broad) with a one-line notice. See `docs/bugs/2026-09-07-webhook-ask-fix-mode-role-gating.md`.
- **`response_url` SSRF / output exfil (webhook audit F3)** — `_slack_post` now rejects any `url` that is not `https://` on a Slack host (`hooks.slack.com` / `slack.com`) via `_is_allowed_slack_url`. Previously it POSTed job output to whatever `response_url` the request body carried, enabling output exfiltration and a blind-SSRF POST primitive against loopback services (Vault, ArgoCD, k8s API). See `docs/bugs/2026-09-07-webhook-ask-fix-mode-role-gating.md`.
- **`/ask` sandbox hardening (webhook audit F2)** — dropped credential/system diagnostic paths and blocked outbound egress plus shell-escape vectors. See `docs/plans/v1.32.0-ask-bash-sandbox-hardening.md`.

## [1.31.0] - 2026-09-07

**Theme: Hermes learns to watch its own credentials.** This release closes the loop on the one Hermes dependency it cannot self-repair — the `k3dm-hermes-gh-token` PAT. A new `bin/k3dm-hermes preflight` verifies the three Hermes secrets are present and that the PAT actually carries Actions **read and write** scope (the R4 rerun path), and a **token-expiry advisory** posts a once-per-day Slack reminder when the PAT is within a configurable window of expiring — going silent again the moment it is renewed to a no-expiration classic PAT. It also retires the dead R4 GitHub App auth experiment: the App could not obtain the required Actions permission on a personal repo, so R4 stays on the least-privilege PAT.

### Added
- **`bin/k3dm-hermes preflight`** (`scripts/lib/hermes/preflight.py`) — a dependency-injected credential + Actions-scope preflight. It confirms the webhook, ArgoCD, and GitHub secrets are all present in the Keychain, then probes the PAT against the live GitHub API for Actions **read** (list runs) and **write** (`rerun-failed-jobs` on a prior successful run), reporting a missing write scope by keying on `"resource not accessible"`. Exits non-zero on any missing secret or scope.
- **Hermes GitHub token-expiry advisory** (`scripts/lib/hermes/sensors.py`, wired in `bin/k3dm-hermes`) — a standalone once-per-day Slack advisory (intentionally **not** a correlator sensor — a lone signal would be swallowed by the correlator's `>=2`-degraded, edge-triggered gate) that warns when `k3dm-hermes-gh-token` is within `K3DM_HERMES_TOKEN_WARN_DAYS` (default 14) of the expiry reported by the `github-authentication-token-expiration` response header, deduped per day via `state`. A classic no-expiration PAT sends no such header, so the advisory stays silent — exactly the desired end state once the token is renewed.

### Removed
- **Dead R4 GitHub App installation-token auth** — the GitHub App path added earlier in this cycle could not obtain the required Actions permission on a personal repo, so it was dropped; Hermes R4 stays on the least-privilege `k3dm-hermes-gh-token` PAT (`actions:write` only). See `docs/plans/v1.31.0-hermes-token-expiry-advisory.md`.

## [1.30.0] - 2026-09-06

**Theme: Hermes stops only watching and starts — carefully — repairing.** Phase 1 gave Hermes read-only eyes; Phase 2 gives it a **closed, code-defined allowlist** of four repairs and a human-approved execution path. The poll cycle only **proposes** — it writes proposals to state and Slack and mutates nothing — until the operator runs `bin/k3dm-hermes approve <action-id>` at their own shell, which re-validates the precondition, executes exactly one allowlisted action, and re-samples afterward. There is no auto-execution path anywhere in the codebase (grep-proven invariant-1). Three of the four repairs need **no new privilege** — R1 restarts the webhook via a make target, R2 kicks a zombie port-forward via `launchctl`, R3 refreshes the Hostinger edge via a lib-foundation function — and only R4 (rerun a transient CI run) gains a remote scope: a fine-grained `actions:write` PAT that holds no `contents:write`, no branch-protection, and no PR/merge.

### Added
- **Hermes Phase-2 allowlisted, approval-gated repairs** (`scripts/lib/hermes/repairs.py`) — four repairs behind a structured-signal precondition: R1 restart-webhook, R2 kick zombie port-forward, R3 refresh Hostinger edge, R4 rerun transient CI. The poll cycle calls `propose()` only; execution is gated behind `bin/k3dm-hermes approve <action-id>` (with `list` to see pending proposals), which re-checks the precondition, runs a single action, and re-samples. Proposal `action_id` is a stable sha1 of key+command (no timestamp), so re-proposing the same repair is idempotent and `pending_repairs` stays bounded. Scope + invariants: `docs/architecture/hermes-phase2-repair-scope.md`.
- **R4 CI-rerun via a least-privilege `actions:write` PAT** — R4 reruns a failed workflow run through the real `gh` code path using the Hermes Keychain token (`k3dm-hermes-gh-token`), which carries only `actions:write`. `approve()` refuses (skips) rather than falling back to the laptop's ambient `gh` OAuth when the token is absent, and missing-scope detection keys on `"resource not accessible"` only — so a business-logic 403 (`"This workflow run cannot be retried"`) falls through to `failed` instead of being misreported as a missing scope.

## [1.29.0] - 2026-09-06

**Theme: watch the platform without touching it, and stop losing secrets on rebuild.** This release lands **Hermes Phase-1** — an optional off-hub monitoring agent that runs on the laptop like `bin/k3dm-webhook`, samples cluster/CI health only through existing **read-only** interfaces, and posts a single Slack summary on sustained, multi-signal degradation. Hermes is **reports-and-stops by design**: there is no mutation path in the codebase, the k3d-manager webhook stays authoritative, it holds only three read-only credentials (a GET-only webhook bearer, a get-only ArgoCD `hermes` local account, and a read-only GitHub PAT) with **no direct kube-apiserver credential and no kubeconfig**, and it uses an LLM only as a budgeted last resort with a deterministic fallback. Alongside it, **self-healing Vault seeders** close a recurring rebuild exposure — a cluster rebuild wipes the Vault raft, and grafana + cosign KV had no bring-up seeders — so those now regenerate/restore on bring-up. This release also adds a **durable per-release ApplicationSet reapply entrypoint** so the required values-branch re-pin is a single repeatable command instead of an ad-hoc render.

### Added
- **Hermes Phase-1 read-only monitoring agent** — five stdlib-only sensors (ESO sync, ArgoCD per-app health via a get-only local account, public-endpoint reachability, node/data-layer via the webhook, GitHub Actions), a deterministic multi-signal correlator with anti-flap debounce, and a bounded Slack summarizer that posts only on sustained multi-signal degradation. Off-hub launchd agent (`bin/k3dm-hermes`, `bin/k3dm-hermes-setup`, `com.k3d-manager.hermes.plist.tmpl`) installed via lib-foundation **v0.4.15** `_install_hermes_agent`/`_uninstall_hermes_agent`, with a bounded `StartInterval` and jitter. Read-only access model captured in `scripts/etc/argocd/values.yaml.tmpl` (ArgoCD `hermes` get-only account + live argocd-cm/rbac-cm drift). Guide: `docs/guides/hermes.md`. Scope: `docs/architecture/hermes-phase1-monitoring-scope.md`.
- **Self-healing Vault bring-up seeders** — `observability_seed_grafana` (public wrapper; fresh-generate-if-absent) and a hardened `signing_restore` so grafana + cosign KV self-heal after a cluster rebuild wipes the Vault raft. Specs in `docs/plans/` and `docs/bugs/`.
- **`deploy_argocd_applicationsets`** — a public dispatcher entrypoint that surgically reapplies **all** ApplicationSets so each `$values` source is re-pinned to the current release branch, then self-verifies with `argocd_check_values_branch` (`--no-verify` to skip). Unlike `deploy_argocd_bootstrap` it does not redeploy the image updater or platform-ops. This is the durable per-release values-branch reapply step (see CLAUDE.md).

### Fixed
- **Hermes webhook sensors** — use `http` on the loopback webhook and tolerate a slow health check (scheme + timeout fix), so all five sensors return real data under launchd instead of `unknown`.
- **`signing_restore` unusable standalone** — it never called `_vault_login` (every restore-path Vault call 403'd) and the grafana seed had no public entrypoint; both fixed, plus a graceful skip of the cosign public-key ExternalSecret when the Kyverno admission namespace is absent (self-heal is safe to run anytime). See `docs/bugs/v1.29.0-bugfix-signing-restore-no-login-grafana-seed-no-public-entry.md`.

## [1.28.0] - 2026-09-04

**Theme: parallelize multi-cloud provisioning, and land the first Hermes Phase-1 deliverable.** Multi-cloud app-cluster provisioning and join now run concurrently rather than serially (Phase 1–3b), cutting bring-up wall-clock across providers. This release also ships `bin/public-endpoint-probe` — a standalone read-only reachability probe that later becomes the reachability sensor Hermes Phase-1 consumes. The originally-scoped platform **zero-downtime rollouts** work was deferred (hardware-gated, awaiting the Mac Mini M5) and did **not** ship in this tag.

### Added
- **Parallel multi-cloud provisioning (Phase 1–3b)** — app-cluster provisioning and join execute concurrently with per-target readiness and collected failures, instead of one provider at a time.
- **`bin/public-endpoint-probe`** — a read-only public-endpoint reachability probe; the first Hermes Phase-1 deliverable, later wired in as a Hermes sensor (v1.29.0).

### Deferred
- **Platform zero-downtime rollouts** — hardware-gated (awaiting the Mac Mini M5); carried forward, not shipped in this tag.

## [1.27.0] - 2026-09-03

**Theme: close the CVE loop with cryptographically verifiable image provenance, and make the platform observably cheaper to run.** This release lands a **three-latch supply-chain gate** — images are **signed and get a vulnerability attestation at BUILD**, the **PROMOTE** step refuses to advance a candidate that cannot present a cosign-verifiable vuln attestation, and **ADMIT** (Kyverno `verifyImages`) requires a first-party image to carry both a signature and a vuln attestation signed by our key. All three latches ship **inert by default** and are enabled in a staged Audit→Enforce ladder. Alongside the signing work: an **adaptive checkout load-testing** harness (k6 stage-ladder controller with stop-condition hysteresis), a **foundation-managed vCluster CLI** (single contract resolves the pinned binary), the **M2 remote E2E runner** (dispatch the Tier-1 suite to a remote substrate with restricted result publishing), several **observability cost controls** (monitoring-pause/resume, layered resume, reduced federation scrape), and **Dependabot automation**. The signing key handling survived a multi-repo `COSIGN_KEY` corruption incident (macOS `security -w` hex-encoding of multi-line PEMs) that is now documented and guarded.

### Added
- **Image signing plugin (`scripts/plugins/signing.sh`)** — `deploy_image_signing` seeds/rotates a cosign keypair into Vault, mirrors the public key through ESO, and installs a read-only Vault policy; `--app-cluster` mode deploys the verify gate without requiring hub Vault. Status/seed/rotate subcommands, `signing.bats` coverage, and a signing guide.
- **CVE-loop BUILD latch** — CI signs first-party images and attaches a cosign **vuln attestation** (`type: https://cosign.sigstore.dev/attestation/vuln/v1`) at build time (Stage C).
- **CVE-loop PROMOTE latch** — the promoter refuses to advance a CVE-remediation candidate unless it passes `cosign verify` **and** `cosign verify-attestation`; default-off behind `COSIGN_VERIFY=1` **and** `COSIGN_VERIFY_ATTESTATION=1`.
- **CVE-loop ADMIT latch** — a Kyverno `verifyImages` ClusterPolicy (Stage D) whose `attestations:` block requires the vuln attestation beside the signature `attestors:`; ships in `Audit`, with Enforce gated behind `SIGNING_ALLOW_ENFORCE=1` and a clean Audit dashboard.
- **Adaptive checkout load testing** — a k6 checkout generator (Slice F) driven by an adaptive controller (stage ladder, stop-condition hysteresis, opt-in guard) with a wired dashboard; see `docs/plans/v1.27.0-adaptive-checkout-load-testing.md`.
- **Foundation-managed vCluster CLI** — `vcluster_*` now resolve the pinned CLI through a single `foundation_ensure_vcluster_cli` contract instead of ambient `PATH`, with self-healing connection refresh and hub deregistration on destroy; see `docs/plans/v1.27.0-foundation-managed-vcluster-cli.md`.
- **M2 remote E2E runner** — `e2e-remote RUNNER=m2` bootstraps and preflights a remote substrate, runs the Tier-1 suite there, and publishes results back through a restricted M4-side publisher with runner provenance threaded through the summary, result event, exporter, Grafana, and alerts; see `docs/plans/v1.27.0-m2-remote-e2e-runner.md`.
- **Observability cost controls** — `make monitoring-pause/resume` scales the monitoring stack to zero (reclaiming ~1.1 cores) while keeping Grafana up; layered resume (`LAYER=1` lite / `LAYER=2` full); reduced hub federation scrape frequency; the Vault unseal watchdog auto-installs with `deploy_vault`.
- **E2E image GC** — `e2e_prune_images`, a dry-run-default Docker image garbage collector scoped to the E2E working set.
- **Dependabot automation** — reusable update/automerge surface; see `docs/plans/v1.27.0-dependabot-automation.md`.

### Fixed
- **CVE remediation reporting** — cached CVE metrics are served without a scrape timeout; `superseded`/`deployment_advanced` events stay in audit history but are excluded from the Current Remediation Status table; Trivy-vs-remediation `image_repository` label mismatch and multi-arch index-digest false negatives are corrected.
- **`COSIGN_KEY` corruption across repos** — macOS `security -w` hex-encodes any multi-line value (PEM keys); the key is now decoded correctly and the failure mode is documented as a guard.
- **Hub stability under load** — probe/CPU tuning and layered monitoring resume keep control-plane and monitoring workloads from restart loops during expensive CVE queries.
- **Keycloak realm churn** — shopping-cart realm provisioning is codified to cut hub CPU churn.
- **Pre-PR BATS gate** — stale source-grep guards and vCluster test-harness bugs on the milestone branch were corrected (test-only; production code unchanged); the local suite is green except four pre-existing local-macOS-env failures that pass in CI (`docs/issues/2026-09-03-bats-preexisting-local-macos-env-failures.md`).

## [1.26.0] - 2026-08-21

**Theme: ephemeral fleet lifecycle, a trustworthy E2E promotion gate, and safe reclamation of dead app-cluster registrations.** This release makes the k3s-aws app-cluster fleet **count-agnostic** (any number of agents provisions and joins the same way, replacing the two hardcoded agents), turns the Tier 1 vCluster E2E harness into a real **promotion gate** with durable pass/fail artifacts and Grafana/Alertmanager observability, and lets stale, expired managed sandbox registrations be **reclaimed without touching unrelated live Applications** — each verified end-to-end on a live ACG sandbox and the hub. Two further v1.26.0 scopes (the foundation-managed vCluster CLI and the M2 remote E2E runner) remain scoped as specs in `docs/plans/` for a follow-up; two deferred defects are tracked in `docs/issues/2026-08-21-*`.

### Added
- **Fleet node lifecycle (count-agnostic)** — the k3s-aws provider now derives agent hosts and total node count from `ACG_AGENT_COUNT` and fans the shopping-cart agent joins out in parallel with per-node readiness, collected failures, and idempotent skips over both SSH and SSM. The CloudFormation fleet is generated for N agents by the lib-foundation `v0.4.12` awk emitter (dynamic `Agent*PublicIP` discovery, validate-before-AWS), and `make fleet-render|fleet-validate|fleet-plan|fleet-up` provide an offline-to-live verification ladder. Live-verified at `ACG_AGENT_COUNT=4` (1 server + 4 agents = the 5-node ACG cap): all agents joined concurrently and every node reached `Ready`. See `docs/plans/v1.26.0-fleet-node-lifecycle.md`.
- **E2E promotion gate + observability** — an E2E run now writes a durable exit-code-faithful JSON artifact under `$E2E_REPORT_DIR` **and** an in-cluster result-event ConfigMap (`k3dm.k3d.io/e2e-result=true`); the `vulnerability-inventory-exporter` reads those events and emits `e2e_run_info`, `e2e_last_run_pass`, `e2e_last_run_timestamp_seconds`, `e2e_last_run_duration_seconds`, and `e2e_last_success_timestamp_seconds`, surfaced by a new E2E Grafana dashboard and `E2EVerificationFailing` / `E2EVerificationStale` alerts. Proven live end-to-end: a failed run was captured faithfully and drove `e2e_last_run_pass=0` → dashboard red → alert.
- **Managed sandbox registration cleanup (v1.26.0 foundation)** — ArgoCD cluster registrations can carry provider, release, sandbox, and expiry metadata; `make cleanup-stale-clusters` previews and, with explicit confirmation, removes only expired, managed k3s-aws registrations after an API-failure grace period. Hostinger/permanent registrations are skipped, generated Application resources are never pruned, and JSONL audit decisions are retained.
- **Safe local cache retention** — the existing daily `com.k3d-manager.cleanup` LaunchAgent now removes only unreferenced Packer ISO/lock artifacts older than 30 days and stale port markers older than 7 days; active caches and unrelated OrbStack data are untouched.
- **Tier 1 E2E verification harness** — `e2e_verify_vcluster` (`scripts/plugins/e2e.sh`) stands up the shopping-cart stack (postgres + redis + product-catalog/basket/order + seed) in a throwaway vCluster via a self-contained kustomize bundle (`scripts/etc/e2e/`, zero Vault/ESO/ArgoCD dependency, `OAUTH2_ENABLED=false`, all images pinned), runs the Playwright `api`+`flows` suite as an in-cluster Job against ClusterIP DNS, writes an exit-code-faithful JSON summary to `$E2E_REPORT_DIR/<run_id>.json`, and tears the vCluster down on success **and** failure. Optional arg overrides the service-under-test image with a candidate digest. Structural + exit-code-contract coverage in `scripts/tests/plugins/e2e.bats`; learning guide `docs/guides/vcluster-e2e-harness.md` — see `docs/plans/v1.25.0-e2e-harness-tier1-impl.md`. (Part 1, the publishable `shopping-cart-e2e-tests` image + `workflow_call` surface, is a companion change in that repo.)

### Fixed
- **Stale-cluster cleanup no longer hangs** — `bin/cleanup-stale-clusters --confirm` now deletes the cluster registration Secret **first** (stopping ApplicationSet regeneration and letting ArgoCD fast-path finalizer removal), then force-removes any lingering generated Applications with a finalizer-null patch and non-blocking `kubectl delete --wait=false`. The previous order deleted Applications first against a dead cluster and blocked forever on the re-added `resources-finalizer`; a hub-only re-verify now completes in ~3s with zero orphans. Live-accepted on a real expired sandbox (23 unrelated survivors exact-match, hostinger untouched) — see `docs/bugs/2026-08-21-lifecycle-e2e-live-acceptance-findings.md`.
- **Fleet live-verification fixes** — `_k3s_agent_is_ready` now resolves each agent's private IPv4 over SSH and does an exact InternalIP-column match (`kubectl get nodes -o wide`) instead of matching the SSH alias/public IP, killing a false-negative that failed `fleet-up` on a healthy 5-node cluster; `make fleet-plan` was rewritten to `aws cloudformation create-change-set --change-set-type CREATE` against a throwaway plan stack with all required parameters and a cleanup trap — see `docs/bugs/2026-08-21-fleet-phaseb-live-verification-findings.md`.
- **js-yaml DoS advisory (CVE-2026-59870, dev-only transitive)** — closed via the lib-foundation `v0.4.11` subtree bump (`3.15.0`→`3.15.1`, within the existing `^3.13.1` range); the Dependabot alert clears once this branch reaches `main`.
- Remediation events classified as `superseded` or `deployment_advanced` now remain in audit history but
  are excluded from the Current CVE Remediation Status table, avoiding rows that have no applied timestamp.
- **Monitoring stability under load** — raised the local Prometheus/Grafana CPU budgets and bounded the
  monolithic Loki workload so liveness probes do not restart Prometheus during expensive CVE queries;
  see `docs/issues/2026-08-17-grafana-no-data-control-plane-load.md`.
- `make down CLUSTER_PROVIDER=k3s-aws` now deregisters the sandbox cluster and generated hub Applications, while local-provider dry-runs load the command bridge before launchd teardown (`469a3427`) — see `docs/bugs/v1.25.0-bugfix-dry-run-phase3-make-down-deregister.md`

- Standardized lifecycle dry-run handling on `DRY_RUN` (while retaining the legacy alias), completed per-operation teardown guards, and added stubbed cluster-up/down coverage (`d2263cc2`) — see `docs/bugs/v1.25.0-bugfix-dry-run-phase2b-standardize-and-complete.md`

## [1.24.1] - 2026-08-13

**Theme: make cluster status legible — one concise service-health view for the terminal, Slack, and automation.** A point release on top of v1.24.0. `make status` used to dump a long multi-section report that was hard to consume; it now defaults to a **concise, color-coded service-health summary** (with `make status-full` for the old detailed report and `make status-json` for a stable machine-readable summary), follows the **active cluster provider**, and takes `SERVICE=<name>` for focused per-service diagnostics. The same summary now reaches **Slack**: `/cluster-status` renders an emoji-severity one-liner (`:x:` / `:warning:` / `:white_check_mark:` + `N ok / N warn / N fail`) instead of a wall of ANSI-derived text. The CVE remediation dashboard is split into a live **Current CVE Remediation Status** table and a **Remediation History (audit)** table, with the exporter marking superseded / deployment-advanced events, and both dashboard and inventory tables hide repeated Prometheus scrape metadata behind concise column headers. Verified live on the hub: `make status-json` returns `overall=healthy` for `k3s-hostinger`, and the Slack path renders `:white_check_mark: *Cluster status: HEALTHY* — \`k3s-hostinger\` (13 ok / 0 warn / 0 fail)` from real cluster data.

### Added
- Concise color-coded `make status` service-health output (new default) plus `make status-full` (the detailed pod/diagnostic report) and `make status-json` (stable JSON summary for Slack/CI); `SERVICE=<name>` focuses a single service; new `bin/cluster-status-summary` and `--summary`/`--full`/`--json` flags on `bin/cluster-status` (`7ed82b89`) (`Makefile`, `bin/cluster-status`, `bin/cluster-status-summary`, `scripts/tests/bin/cluster_status_summary.bats`) — see `docs/plans/v1.24.1-status-output-contract.md`
- Slack `/cluster-status` (hostinger) renders as a concise emoji-severity summary with no ANSI, via `bin/cluster-status --json` fed through a shared `_format_status_summary_slack` (raw-report fallback retained) (`5b9442cf`) (`bin/k3dm-webhook`) — see `docs/bugs/v1.24.1-bugfix-slack-cluster-status-summary-wiring.md`
- CVE remediation dashboard splits **Current CVE Remediation Status** from **Remediation History (audit)**; the `vulnerability-inventory-exporter` exposes `current` and marks `superseded` / `deployment_advanced` failed events with a `display_reason`, so stale failed rows no longer read as current state (`d471d075`, `a119fdde`) (`scripts/etc/argocd/platform-ops/grafana-dashboard-cve-autopatch.yaml`, `scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml`)

### Fixed
- `make status` and `make status-json` follow the **active provider** (from `~/.local/share/k3d-manager/active-provider`) in every mode instead of defaulting to `k3s-aws`, and classify an optional Pushgateway connection refusal as a warning rather than a failure (`2758e626`, `7c000254`) (`Makefile`, `bin/cluster-status-summary`)
- The status source reads the webhook token from the **keyed** Keychain account (`k3dm-webhook-token`/`k3dm`) so the summary tool authenticates to `/api/v1/health` (`15579e7a`) (`bin/cluster-status-summary`, `bin/k3dm-webhook-setup`)
- The login smoke checks use **current** Vault-sourced ArgoCD/Grafana credentials (post-rotation) and hub-scoped Keycloak credentials, and the LaunchAgent renderer substitutes the real `$HOME` in `KUBECONFIG`, so ArgoCD/Grafana/Keycloak logins stop false-failing after a credential rotation (`a729e8ce`) (`bin/k3dm-webhook`)
- The CVE dashboard and CVE-inventory tables hide repeated Prometheus scrape metadata (`service`, `container`, `endpoint`, exported labels) and use concise headers (`CVEs`, `Affected service`, `Image`, `Requested`, `Applied`, `State`, `Reason`) (`199621e1`, `91b13fe3`) (`scripts/etc/argocd/platform-ops/grafana-dashboard-cve-autopatch.yaml`)

## [1.24.0] - 2026-08-11

**Theme: platform hardening — reconcile live drift into git, automate credential rotation, and make CVE remediation durable.** This release closes four seams where the live cluster had drifted ahead of git or where a security control was one boundary deep. The internet-facing k3dm webhook now **fails closed** on malformed Slack signature input and enforces the Slack `user`→role allowlist as real code (the helper was dead until this release), so a present-but-invalid identity resolves to reader, never admin. Istio-ambient and hostinger-CNI fixes that had only ever been applied to the live cluster (committed to the archive branch) are reconciled **onto the release branch** so a rebuild reproduces them. Two persistent credentials gain **recurring rotation**: a least-privilege in-cluster ArgoCD admin rotator (monthly CronJob, bcrypt fed via stdin, no argv leak, sidecar-excluded so the Job can complete) and a host-side Prometheus basic-auth launchd timer — and the weak `admin/password` Prometheus default is removed at the source. The CVE remediation promoter stops **live-patching** the ArgoCD Application (lost on rebuild) and instead **persists the pinned digest to git** on the app's tracked branch, so a remediation survives a cluster recreate. Verified live on the hub: a one-shot ArgoCD rotation advanced `argocd-secret` mtime, wrote a clean bcrypt, and the new Vault password logged into `/api/v1/session`; the promoter's git-persist path was dry-run end-to-end (clone → awk-pin → `push --dry-run` authenticates) leaving the remote untouched.

### Added
- Monthly **ArgoCD admin credential rotator** — an in-cluster CronJob (namespace `cicd`) that generates a new password, writes it to Vault (`secret/argocd/admin`), bcrypts it via `argocd account bcrypt` over **stdin** (never `--password` argv), and patches `argocd-secret`; a least-privilege `Role` with pinned `resourceNames` (no wildcard, no cluster-admin) and a `sidecar.istio.io/inject: "false"` annotation so the Job isn't deadlocked by the mesh proxy (`3db193cb`, `84232cc0`) (`scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml`, `scripts/plugins/argocd.sh`, `scripts/tests/plugins/argocd.bats`) — see `docs/plans/v1.24.0-credential-rotation-automation.md`
- Host-side **Prometheus basic-auth rotation** — a launchd timer (`com.k3d-manager.prometheus-credential-rotator.plist.tmpl`) driving `observability_rotate_prometheus_basic_auth`, which regenerates a strong bcrypt and re-applies `prometheus-web-config` (the `alpine/k8s` image has no htpasswd/openssl, so rotation is host-side, not a CronJob) (`3db193cb`) (`scripts/plugins/observability.sh`, `scripts/etc/launchd/com.k3d-manager.prometheus-credential-rotator.plist.tmpl`)
- **Git-persisted CVE remediation promoter** (task #18) — `_git_persist_promotion` clones the app's tracked `targetRevision` branch, awk-pins the remediated `digest:` in `services/shopping-cart-<svc>/kustomization.yaml`, and commits+pushes as `k3dm-cve-promoter`, so a promotion is durable in git instead of a live Application patch lost on rebuild; `GIT_WRITE_TOKEN` is `optional: true` — absent, the promoter falls back to live-patch-only (`3df62fbf`) (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`, `scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml`, `scripts/plugins/argocd.sh`) — see `docs/plans/v1.24.0-order-remediation-promoter.md`

### Changed
- `make show-service-passwords` reads the ArgoCD admin credential from Vault (`secret/data/argocd/admin`) instead of the install-time `argocd-initial-admin-secret`, which goes stale after the first rotation and no longer logs in (`33e42905`) (`Makefile`)
- The hostinger status report keeps its header and per-service health sections when long — truncation now preserves head+tail instead of dropping the tail wholesale (`8eb8cc34`) (`bin/k3dm-webhook`) — see `docs/bugs/v1.24.0-bugfix-hostinger-status-report-truncation.md`

### Fixed
- The Prometheus basic-auth generator no longer seeds the weak `admin/password` default — both weak-hash fallback references are removed and credentials are generated via stdin-fed `htpasswd -i` (`e1256d0a`) (`scripts/plugins/observability.sh`) — see `docs/bugs/v1.24.0-bugfix-prometheus-weak-basic-auth-default.md`
- Four latent ArgoCD-rotator defects the structural test missed, caught in live verify: `argocd account bcrypt` fed via `printf '%s'` (no newline) → `fatal EOF`, fixed with `printf '%s\n'`; the tool prints its `Password: ` prompt to **stdout**, corrupting the captured hash, stripped with `sed 's/^Password: //'`; the CronJob's istio sidecar in the injected `cicd` namespace deadlocked the Job (`BackoffLimitExceeded`), fixed with `sidecar.istio.io/inject: "false"`; and the Prometheus rotator's launchd plist templated a nonexistent `bin/k3d-manager` (the dispatcher is `scripts/k3d-manager`) (`84232cc0`) (`scripts/etc/argocd/platform-ops/argocd-credential-rotator.yaml`, `scripts/plugins/observability.sh`, `scripts/tests/plugins/argocd.bats`) — see `docs/bugs/v1.24.0-bugfix-argocd-rotator-bcrypt-and-istio-sidecar.md`
- Istio-ambient and hostinger drift reconciled onto the release branch: `istio-ambient.yaml` gains a `ServerSideDiff=true` compare-option and `ignoreDifferences` for the istiod `ValidatingWebhookConfiguration` caBundle/failurePolicy (controller-owned runtime state); `k3s-hostinger.sh` sets `AMBIENT_CNI_CONF_DIR`/`_BIN_DIR` pointing the Istio CNI DaemonSet at the k3s/flannel paths (not Cilium defaults) (`357edf52`) (`scripts/etc/argocd/applicationsets/istio-ambient.yaml`, `scripts/lib/providers/k3s-hostinger.sh`, `scripts/etc/argocd/projects/shopping-cart.yaml.tmpl`) — see `docs/plans/v1.24.0-istio-hostinger-drift-reconcile.md`
- The webhook's headless CVE alert analysis stops auto-denying — `_call_gemini` prepends a headless tool-suppression guard to every prompt (single choke point) and detects the `"headless mode"…"auto-denied"` string, so a TrivyCritical Slack alert now returns real analysis text from context instead of the raw jetski permission-denied string (`69e21e15`) (`bin/k3dm-webhook`) — see `docs/bugs/v1.24.0-bugfix-webhook-gemini-headless-permission.md`

### Security
- The webhook Slack signature verification **fails closed** on malformed timestamp/body input (try/except around the sig verify) instead of throwing an unhandled error, and the Slack `user`→role allowlist is enforced in `bin/k3dm-webhook` (import + reject block) rather than sitting as dead code — an unknown or invalid Slack identity resolves to reader, never admin (`3fddcf3e`) (`bin/k3dm-webhook`, `scripts/lib/webhook/auth.py`, `scripts/tests/lib/webhook.bats`) — see `docs/plans/v1.24.0-webhook-auth-reconcile.md`
- The ArgoCD and Prometheus rotators keep the plaintext credential out of process argv — bcrypt/htpasswd read the new password from **stdin**, and the ArgoCD rotator runs under a namespace-scoped `Role` with pinned `resourceNames` (no cluster-admin, no wildcard verbs) (`3db193cb`, `84232cc0`)

## [1.23.0] - 2026-08-09

**Theme: make CVE remediation observable and self-verifying.** v1.20.0 made the auto-patch loop *run*; this release makes it *trustworthy*. A CVE inventory dashboard and a vulnerability-inventory exporter show **what** is vulnerable and **where** (real namespace, image, resource); the remediation verifier stops guessing from the pod's runtime `imageID` — which containerd aliases to a different OCI index digest for multi-arch images, producing false `ready_pod_digest_mismatch` on images that were in fact patched — and instead confirms the **Deployment-pinned spec digest** plus readiness, and it now looks in each service's real namespace (`payment` runs in `shopping-cart-payment`, not `shopping-cart-apps`). Stale remediation state clears itself (the event ledger is garbage-collected to the newest N terminal events per service), and the alert stream stops re-paging about images already being fixed (a new `CVERemediationInFlight` alert inhibits `TrivyCriticalVulnerabilityDetected` for the same image during an active auto-patch, and the analyze route caps re-notification at 12h). Two Bitnami-removal outages are closed by re-pinning the remediation verifier and LDAP rotator off the deleted `bitnami/kubectl` image, and the pulled-forward **Grafana admin credential rotation** (Vault-sourced + monthly rotator) is made to actually run end-to-end after four latent blockers. Verified live end-to-end on the hub: the verifier flips matching-digest payment events `promotion_requested → applied`, and Alertmanager suppresses the paired TrivyCritical during an in-flight remediation and lifts it on completion.

### Added
- CVE inventory Grafana dashboard (four tables — platform/shopping-cart unique CVEs, recent remediations, firing critical CVE alerts) driven by a new `vulnerability-inventory-exporter` that emits `trivy_vulnerability_inventory` / `cve_remediation_state` / `cve_remediation_event_info` series; both are applied by `deploy_argocd_platform_ops` so they survive a rebuild (`43ece528`, `06a0416e`) (`scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml`, `scripts/etc/argocd/platform-ops/grafana-dashboard-cve-autopatch.yaml`, `scripts/plugins/argocd.sh`)
- CVE remediation event garbage collection — `_gc_events` keeps the newest `REMEDIATION_EVENT_KEEP_PER_SERVICE` (default 5) **terminal** events per service (never touching `promotion_requested`), using the name-embedded `YYYYMMDDHHMMSS` for ordering, so the dashboard stops showing all-time stale `manual_review` rows (`9168edd7`) (`scripts/etc/argocd/platform-ops/cve-remediation-verify.sh`) — live: event ConfigMaps dropped 70→15
- `CVERemediationInFlight` alert (fires while `cve_remediation_state{state="promotion_requested"}`) inhibits `TrivyCriticalVulnerabilityDetected` for the same image during an active auto-patch; the `k3dm-analyze` route caps re-notification at `repeatInterval: 12h` instead of inheriting the Alertmanager global default (`ed52cf0c`, `72be9383`) (`scripts/etc/argocd/platform-ops/prometheusrule.yaml`, `scripts/etc/argocd/platform-ops/alertmanager-config.yaml`) — see `docs/bugs/v1.23.0-bugfix-cve-alert-inhibit-and-repeat-interval.md`
- Grafana admin credential sourced from Vault with a monthly rotator CronJob (Vault write → ESO force-sync → k8s secret → Grafana DB reset) — pulled forward onto this release after a leaked admin password (`5b418dd7`) (`scripts/etc/argocd/platform-ops/grafana-admin-externalsecret.yaml`, `scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml`, `scripts/plugins/vault.sh`, `scripts/plugins/observability.sh`, `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`)

### Changed
- The remediation verifier CronJob, its `cve-remediation-verify.sh` script, and RBAC are carried onto the release branch and wired into `deploy_argocd_platform_ops` (the verify-script ConfigMap is built from the working tree), so the every-5-minute remediation-state loop is part of the durable platform-ops deploy instead of living only on the archive branch (`33b151ba`) (`scripts/etc/argocd/platform-ops/`, `scripts/plugins/argocd.sh`)
- `make show-service-passwords` reads the Grafana admin credential from Vault (`secret/data/observability/grafana`) instead of the post-rotation-stale k8s secret (`31db9732`) (`Makefile`)

### Fixed
- The remediation verifier confirms the **Deployment-pinned container spec digest** (plus the readiness gate) instead of the pod's runtime `imageID` — containerd reports a multi-arch pod's `imageID` as whichever OCI **index** digest it first cached the platform child under, so a byte-identical patched image string-compared as a `ready_pod_digest_mismatch` false-negative; payment/product-catalog now verify correctly (`33b45a41`) (`scripts/etc/argocd/platform-ops/cve-remediation-verify.sh`) — see `docs/bugs/v1.23.0-bugfix-cve-remediation-verify-multiarch-index-digest.md`
- The remediation verifier looks up each service in its real namespace via a `_namespace_for` map (`payment-service` → `shopping-cart-payment`, others → `shopping-cart-apps`) instead of a hard-coded `-n shopping-cart-apps`, which had mis-verified payment (`8a8566e8`) (`scripts/etc/argocd/platform-ops/cve-remediation-verify.sh`)
- The `CVERemediationInFlight` source alert normalizes `image_repository` with `label_replace` (strips the `ghcr.io/` registry host) because `cve_remediation_state` is host-qualified while `trivy_vulnerability_inventory` is bare `org/repo` — without it the inhibit rule's `equal: ["image_repository"]` join matched nothing (caught by a live hub check) (`72be9383`) (`scripts/etc/argocd/platform-ops/prometheusrule.yaml`)
- `TrivyCriticalVulnerabilityDetected` no longer fires on an empty `image_repository` (transient VulnerabilityReports for ephemeral job pods can carry an empty `artifact.repository`, paging with an unactionable empty app name): the alert selector gains `image_repository!=""` and the exporter skips empty-repository reports in both the hub and app loops (`5302ea54`) (`scripts/etc/argocd/platform-ops/prometheusrule.yaml`, `scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml`) — see `docs/bugs/v1.23.0-bugfix-trivy-critical-empty-image-repository-alert.md`
- CVE inventory attributes to the real workload namespace — the exporter ServiceMonitor uses `honorLabels: true` so Prometheus stops overwriting the metric's `namespace` with the scrape target's `platform-ops` (`43ece528`) (`scripts/etc/argocd/platform-ops/`); the summary panels were subsequently restored to group by `namespace` to match the shipped Codex dashboard 1:1 (`06a0416e`)
- The Grafana monthly rotator runs end-to-end for the first time — four latent blockers fixed: the pod could never start (`runAsNonRoot: true` on a root `alpine/k8s` image with no `runAsUser` → `CreateContainerConfigError`) is fixed with `runAsUser`/`runAsGroup: 65534` (`a66463e1`); `openssl` is absent from `alpine/k8s` so password generation uses `/dev/urandom`+`od` (`4557cdeb`); `kubectl rollout status` needs `deployments` **list/watch** (a ListWatch informer, for which `resourceNames` is ignored) so a separate verbs-only rule is added alongside the name-scoped get/patch (`a0bb46c2`); and the rotated password is applied to Grafana's sqlite DB via `grafana cli admin reset-admin-password --password-from-stdin` while the webhook status smoke reads the **hub** `grafana-admin-credentials` instead of the absent hostinger `acg-…` secret that had produced a false-red 401 (`816835fd`) (`scripts/etc/argocd/platform-ops/grafana-credential-rotator.yaml`, `bin/k3dm-webhook`)
- The remediation verifier and LDAP password rotator are re-pinned off the removed `docker.io/bitnami/kubectl:latest` image (deleted in Bitnami's Aug 2025 catalog migration → `ImagePullBackOff`) to the maintained `docker.io/alpine/k8s:1.31.4` (`33b151ba`, `ddc68c90`) (`scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml`, `scripts/etc/ldap/vars.sh`)
- The webhook rate limiter runs **after** authentication/signature checks (a single global bucket per channel let an unauthenticated flood `429` the one legitimate caller) and both POST sites guard `Content-Length` through `_content_length` (`400` on a non-numeric header instead of a traceback) (`ee32837d`) (`bin/k3dm-webhook`, `scripts/tests/bin/webhook_request_hardening.py`) — see `docs/bugs/v1.23.0-bugfix-webhook-ratelimit-order-and-content-length.md`
- The webhook alert-analysis default model and the `gemini.sh` fallback chain are retired off the removed `gemini-2.5-flash` id to current `agy` model ids (`gemini-3.5-flash-medium` / `3.6-flash-medium` / `3.1-pro-low`), with `antigravity.bats` assertions updated in lockstep, so a TrivyCritical Slack alert no longer analyzes with an `invalid model selection` error (`8e7a5c79`, `612ca86d`) (`bin/k3dm-webhook`, `scripts/plugins/gemini.sh`, `scripts/tests/plugins/antigravity.bats`)
- `TrivyCriticalVulnerabilityDetected` no longer floods Slack with non-actionable upstream CVEs: a live hub check found 39 firing alerts but only 1 (`wilddog64/shopping-cart-payment`) auto-remediable — the other 38 were third-party images (`hashicorp/vault`, `grafana/grafana`, `istio/pilot`, `library/postgres`, `keycloak/keycloak`, …) the app-cve-scan loop cannot rebuild, yet all carried `remediation: cve-auto-patch` and routed to the remediate + analyze webhooks. The alert is split by image ownership: only `wilddog64/*` keeps `remediation: cve-auto-patch`; upstream images get a `tier: upstream` rule routed to a new `k3dm-quiet` blackhole receiver (still visible on the CVE inventory dashboard, no Slack). namespace is not a usable discriminator — the exporter attributes every image to `platform-ops`, so a namespace exclusion would suppress the one real alert. Also fixed the analyze Slack title rendering the wrong label (`labels["name"]` → empty for Trivy alerts, arriving as `TrivyCriticalVulnerabilityDetected — ''`), now falling back to `app`/`image_repository` (`scripts/etc/argocd/platform-ops/prometheusrule.yaml`, `scripts/etc/argocd/platform-ops/alertmanager-config.yaml`, `bin/k3dm-webhook`) — see `docs/bugs/v1.23.0-bugfix-trivy-critical-upstream-image-alert-noise.md`

### Security
- `make show-service-passwords` no longer passes the Vault root token on the `curl` command line (visible in process listings) — the Grafana and Prometheus credential lookups now write the token to a `mktemp` header file and pass it via `-H "@<file>"`, matching the existing `observability.sh` pattern (Copilot PR #112) (`Makefile`)
- The `vulnerability-inventory-exporter` gains a writable `/tmp` `emptyDir` so `readOnlyRootFilesystem: true` no longer breaks cert-based app-cluster scraping, where `exporter.py` materializes client cert/key via `tempfile` (Copilot PR #112) (`scripts/etc/argocd/platform-ops/vulnerability-inventory-exporter.yaml`)
- `_vault_configure_secret_writer_role` quotes `mount_path` with `printf %q` before the `vault secrets enable` command string crosses `_vault_exec`'s `sh -lc` boundary, closing a shell-injection surface in the reusable helper (Copilot PR #112) (`scripts/plugins/vault.sh`)

## [1.22.0] - 2026-08-07

**Theme: migrate OpenLDAP off the retired Bitnami image to the Symas chart.** Bitnami's `bitnamilegacy` OpenLDAP images are no longer maintained; this release moves the directory service to the community `jp-gouin/openldap-stack-ha` chart (4.3.3) and reconciles every consumer so the cutover is transparent. Admin/config passwords are now generated delimiter-safe so the chart's `sed`-based templating can't corrupt them, the platform `admin`/`developer`/`operator` users survive the chart swap (Vault-seeded bootstrap made durable), and Keycloak's LDAP federation plus the password-rotator labels are reconciled to the new `openldap.identity.svc.cluster.local` service. Verified live: the Symas chart is running, `developer` login succeeds through Keycloak, and Jenkins LDAP auth is reconciled. Pure-logic BATS `ldap_chart_passwords` 2/2 green; shellcheck clean on all changed shell.

### Changed
- OpenLDAP migrated from the retired `bitnamilegacy` image to the Symas `jp-gouin/openldap-stack-ha` chart (4.3.3); Keycloak LDAP federation and Jenkins LDAP auth reconciled to `openldap.identity.svc.cluster.local` (`0b23884b`) (`scripts/plugins/ldap.sh`, `scripts/etc/ldap/values.yaml.tmpl`, `scripts/etc/ldap/vars.sh`, `scripts/etc/keycloak/vars.sh`, `scripts/plugins/keycloak.sh`, `scripts/plugins/jenkins.sh`, `scripts/etc/jenkins/values-ldap.yaml.tmpl`)

### Fixed
- LDAP chart admin/config passwords are generated delimiter-safe (hex), so the Symas chart's `sed`-based value templating can no longer corrupt them (`7fb1ad28`) (`scripts/plugins/ldap.sh`, `scripts/tests/plugins/ldap_chart_passwords.bats`) — see `docs/issues/2026-08-05-openldap-chart-password-sed-delimiter.md`
- Platform `admin`/`developer`/`operator` users are preserved across the Symas migration — the Vault-seeded bootstrap is now durable instead of one-shot (`c6195bb2`) (`scripts/plugins/ldap.sh`, `scripts/etc/ldap/bootstrap-basic-schema.ldif`)
- Keycloak policy and password-rotator labels reconciled to the new OpenLDAP service so consumer wiring survives the cutover (`e9fa00cc`) (`scripts/plugins/keycloak.sh`, `scripts/etc/ldap/ldap-password-rotator.sh`, `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl`) — see `docs/issues/2026-08-05-openldap-consumer-reconciliation.md`

## [1.21.0] - 2026-08-03

**Theme: harden the k3dm webhook auth surface.** A security review of the internet-facing webhook (Cloudflare Worker → tunnel → `127.0.0.1:7443`) found the bearer token was the only real boundary — and it grants full admin. This release adds defense-in-depth so a leaked token, a Slack user without an explicit role, or a crafted `/ask` payload can no longer reach admin operations. The Slack command path now enforces the same RBAC as the HTTP path, roles fail **closed** instead of open, the `/ask` bash sandbox blocks interpreter and shell escapes, and the server gains a rate limiter, guarded JSON parsing, a bounded event-id cache, and a token-file permission check. Verified live on a restarted `:7443` instance (health 200; no-token → 401; invalid role → 403 fail-closed to reader; malformed JSON → 400; sustained GETs trip the 429 rate limiter) and by `bin/smoke-test-webhook` (13/13 health checks) with 49/49 BATS green. **Owner deploy note:** populate `K3DM_SLACK_ROLE_MAP` (env or Keychain `k3dm-slack-role-map`) before deploy, or every Slack user is treated as reader-only.

### Security
- Slack command path enforces RBAC — a `user`→role allowlist (`K3DM_SLACK_ROLE_MAP` env / Keychain `k3dm-slack-role-map`, unknown user → reader) plus a minimum-role check in `_handle_thread_command`, so Slack no longer bypasses the role gate the HTTP path enforces (`490756e1`) (`bin/k3dm-webhook`, `scripts/lib/webhook/auth.py`)
- Roles fail **closed** — a present-but-invalid role header now resolves to reader instead of admin (an absent header is still the direct-token admin path, unchanged) (`490756e1`) (`scripts/lib/webhook/auth.py`)
- `/ask` bash sandbox blocks interpreters, nested shells, and redirection in `k3dm-ask-bash`, closing the denylist-bypass paths in the read-only sandbox (`490756e1`) (`bin/k3dm-ask-bash`)
- Fixed-window rate limiter returns `429` on sustained request bursts; guarded POST `json.loads` returns `400` on malformed bodies instead of tracing back; the Slack `_seen_event_ids` dedup cache is bounded (OrderedDict cap 2048); a `TOKEN_FILE` with over-permissive mode is rejected; the `GEMINI_CLI_TRUST_WORKSPACE` workspace-trust escape hatch is dropped (`490756e1`) (`bin/k3dm-webhook`)

### Fixed
- `make show-service-passwords` shows the current Keycloak user passwords (`21cf3a38`) (`Makefile`)
- `stale_test_refs.bats` guards its three fixture tests with a commit-reachability `skip` so a fresh CI clone stays green — the hard-coded historical SHAs (`f03df202`/`4c89dabb`/`e3a75f1f`) were orphaned by the v1.20.0 branch cleanup and are unreachable in CI even under `fetch-depth: 0` (`scripts/tests/lib/stale_test_refs.bats`)

## [1.20.0] - 2026-08-01

**Theme: make the CVE auto-patch loop actually run.** v1.18.0 wired up the Trivy→webhook→`app-cve-scan` detect→patch loop; this release fixes the many ways it broke in practice. `app-cve-scan` now targets ArgoCD Applications by their cluster-prefixed name (26 remediation jobs had been failing on the bare service name and never patched anything), resolves multi-arch image digests through OCI image-index media types, authenticates registry reads with the scan pod's BusyBox `wget`, and exits 0 when a scan completes — a still-pending per-service remediation no longer marks the whole CronJob Failed, which had a triage bot looping on a misleading "Trivy exits 1 on CRITICAL" diagnosis. Failed scan pods no longer accumulate, the Hub chart is read from live deployment metadata instead of a guessed path, and `make up` reconciles platform-ops so the CVE stack is present after a cold bring-up. (v1.19.0 was a shopping-cart-only Dependabot milestone with no k3d-manager changes — no tag.)

### Changed
- `make up` reconciles the platform-ops stack after the cluster comes up, so the CVE scan and dashboards are present on a cold bring-up instead of needing a manual `make platform-ops` (`0a316fb6`) (`Makefile`)

### Fixed
- `app-cve-scan` patches ArgoCD Applications by their cluster-prefixed name instead of the bare service name — root cause of 26 remediation-job failures that ran but patched nothing (`9f7cdfe0`) (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`)
- `app-cve-scan` accepts OCI image-index media types in the manifest `Accept` header, so multi-arch `latest`/`sha-*` digests resolve instead of silently failing candidate resolution (`17f5f0e0`) (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`)
- `app-cve-scan` authenticates registry reads with the scan pod's BusyBox `wget --header` instead of the GNU-only `--config`, which BusyBox `wget` does not support (`47c2e2d7`) (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`)
- `app-cve-scan` exits 0 when the scan completes — a per-service unresolved-digest or failed-rebuild-dispatch state now emits a warning notification instead of poisoning the Job exit code; only a run that matched zero VulnerabilityReports fails the Job. Both scan CronJob pod templates carry `app` / `app.kubernetes.io/name` labels so alerts render the workload name instead of `app ''` (`03fe5684`) (`scripts/etc/argocd/platform-ops/`)
- CVE scan no longer retries a service whose immutable candidate image cannot be resolved this run — it notifies and moves on instead of spinning the batch (`0136571f`) (`scripts/etc/argocd/platform-ops/app-cve-scan.sh`)
- CVE scan CronJobs bound `backoffLimit` and `ttlSecondsAfterFinished`, so failed scan pods no longer accumulate in `platform-ops` (`bda65d5c`) (`scripts/etc/argocd/platform-ops/`)
- Hub CVE scan reads the target chart from live deployment metadata instead of a hard-coded path, so it keeps working when the Hub chart layout changes (`699da11b`) (`scripts/etc/argocd/platform-ops/cve-scan.sh`)
- LDAP password seeds are verified during cluster bring-up, so identity login self-heals instead of silently seeding an unusable credential (`bb5b5653`) (`bin/cluster-up`)

## [1.18.0] - 2026-07-28

**Theme: close the first-mile CVE gap.** A Trivy vulnerability report on a running app now drives an automatic patch end-to-end: the Trivy alert fires a webhook that re-runs `app-cve-scan`, and — for the app dependencies Trivy can't rebuild — Dependabot is enabled on all five shopping-cart repos so dependency CVEs self-heal into PRs. The platform-ops stack (CVE scan + dashboards + webhook-token sync) now deploys from bootstrap so it survives a rebuild, a hub Grafana dashboard makes the auto-patch loop observable, and the webhook token has a Keychain→Secret disaster-recovery path. Ships lib-foundation **v0.4.8** via subtree (brace-expansion CVE fix).

### Added
- Event-driven CVE auto-patch — a Trivy vulnerability alert fires the k3dm webhook, which re-runs `app-cve-scan` for the affected workload, closing the detect→patch loop without manual intervention (`1684190c`) (`bin/k3dm-webhook`, `scripts/plugins/`)
- Hub Grafana dashboard visualizing the event-driven CVE auto-patch loop — Trivy reconcile health, alert dispatch, and scan outcomes (`29a087cf`) (`scripts/etc/helm/observability/`)
- Webhook-token disaster recovery — the `k3dm-webhook-token` Secret auto-syncs from the macOS Keychain on every platform-ops deploy, and the Keychain→Secret sync is generalized so the app-rebuild `gh-token` follows the same DR path (`b0bc5a21`, `907f6259`) (`scripts/plugins/argocd.sh`)
- `make status` reports ApplicationSet values-branch drift so a set frozen on a stale release branch is visible instead of silently inert (`3e847b26`, `c704d669`) (`scripts/plugins/argocd.sh`, `Makefile`)
- Dependabot version + security updates enabled on all five shopping-cart repos (`basket`, `frontend`, `order`, `payment`, `product-catalog`) so app-dependency CVEs self-heal into PRs, with branch protection made Dependabot-mergeable (real required checks replacing the phantom `Go CI`, `required_approving_review_count: 0`) (`595f6750`, `b6df96af`, `0df2b0a5`)

### Changed
- platform-ops (CVE scan, dashboards, webhook-token sync) now deploys from the ArgoCD bootstrap path so it survives a cold rebuild instead of needing a manual reapply (`8537f27e`) (`scripts/plugins/argocd.sh`)
- Alertmanager `matcherStrategy: None` so a cluster-wide CVE alert routes to the webhook receiver regardless of namespace labels (`5af5e3a7`) (`scripts/etc/helm/observability/`)
- Every Trivy version pinned explicitly on the newest matched values set — no floating tags (`f428225f`) (`scripts/etc/helm/observability/`)
- lib-foundation subtree synced to **v0.4.8** (`79294e89`) (`scripts/lib/foundation/`)

### Fixed
- `app-cve-scan` authenticates ghcr reads with `GH_TOKEN`, so it can pull vulnerability reports for private packages instead of silently seeing nothing (`191d9f4a`) (`scripts/plugins/`)
- CVE scan matches Trivy vulnerability reports on the registry-less repository path, so reports keyed without the registry prefix are no longer missed (`43e63b53`) (`scripts/plugins/`)
- Keycloak LDAP federation component is created when absent, so login self-heals on a cluster rebuild instead of staying broken (`989dc8e4`) (`scripts/plugins/keycloak.sh`)
- `make show-service-passwords` displays the correct dev users (`admin`/`Shopping1!`, …) instead of the stale `alice`/`test1234` (`ad96c028`) (`Makefile`)
- Trivy reconcile Grafana panel — fixed a query that matched zero lines, corrected `timeFrom`, and converted the render to a per-container bar gauge on an instant Loki query so it actually shows data (`9fde2c43`, `a7d230f2`, `1d33df99`, `cf0901e6`, `67f018a7`, `bf32a000`) (`scripts/etc/helm/observability/`)

### Security
- brace-expansion bumped to 1.1.16 via the lib-foundation v0.4.8 subtree, clearing the transitive DoS advisory (`79294e89`) (`scripts/lib/foundation/`)

## [1.17.0] - 2026-07-24

**Theme: the smoke test proves real logins.** `make status` used to false-green because the health smoke only fetched health URLs — a Keycloak stale-session page returns HTTP 200 and counted as a pass. The smoke now performs credentialed logins (token mint / authed request) against Keycloak, the frontend, ArgoCD and Grafana, seeding its own Keycloak client and user so it never depends on app-owned client configuration.

### Added
- k3d-manager seeds its own `k3dm-smoke` Keycloak client + user via `keycloak_seed_smoke_user`, storing the generated credential in the `identity/k3dm-smoke-user` Secret — the app-owned `frontend` client has `directAccessGrantsEnabled=false`, so a password grant can never succeed against it (`647b4181`) (`scripts/plugins/keycloak.sh`)
- Login smoke auto-discovers ArgoCD and Grafana admin credentials from their in-cluster Secrets instead of requiring the operator to export env vars (`cdeebfa6`) (`bin/k3dm-webhook`)

### Changed
- Health smoke verifies **real logins** rather than health pages — a credentialed token POST for Keycloak, an authed request for the frontend, and credentialed logins for ArgoCD/Grafana, so a stale-session page can no longer report green (`843e643a`) (`bin/k3dm-webhook`)

### Fixed
- Seeded smoke user now receives the Keycloak 24+ declarative User Profile attributes that are required by default (`email`, `firstName`, `lastName`, `emailVerified`), and repairs them idempotently on re-run, so the direct-access-grant token mint no longer fails `invalid_grant "Account is not fully set up"` on a fresh cluster (`950998aa`) (`scripts/plugins/keycloak.sh`)
- Frontend login smoke attempts the authed `/api/cart` request when falling back to the `k3dm-smoke` client instead of unconditionally skipping it — 2xx passes, a smoke-client `401`/`403` skips (audience-strict deployment), anything else fails (`2a55f0be`) (`bin/k3dm-webhook`)
- `_ambient_install_cilium` builds `ssh_cmd` as an array instead of a string, so all three remote invocations quote the key path and user@host correctly (`05d74f6c`) (`scripts/plugins/shopping_cart.sh`)

### Removed
- Dead `_argocd_configure_post_deploy` — orphaned since the deploy path was restructured — along with the `enable_vault` local it was the only consumer of (`ac729e14`, `db26dd61`) (`scripts/plugins/argocd.sh`)

## [1.16.0] - 2026-07-23

**Theme: ambient mesh comes to the app tier.** Migrate the hostinger shopping-cart workloads from sidecar injection to Istio **ambient** (ztunnel + istio-cni, HBONE/mTLS with zero sidecar containers), make the ambient path durable across `make refresh` and cold `k3s-aws` rebuilds, harden multi-cluster ArgoCD so a second app cluster no longer clobbers the first, and right-size control-plane/observability CPU for the 2-CPU hostinger node. Ships lib-foundation **v0.4.7** via subtree.

### Added
- Ambient dataplane on the app tier — the `shopping-cart-apps` namespace is enrolled via `istio.io/dataplane-mode=ambient` (ztunnel HBONE + mTLS, no `istio-proxy` sidecars); verified live carrying real traffic on hostinger (`ebf27de3`) (`services/shopping-cart-namespace/namespace.yaml`)
- `cluster-status` now reports service-mesh mode, CNI substrate, and ambient-namespace enrollment so mesh/CNI health is visible at a glance (`da67e2bf`) (`bin/cluster-status`)
- Ambient CNI conf/bin dir variables defaulted and exported in the ArgoCD bootstrap path (`AMBIENT_CNI_CONF_DIR`/`AMBIENT_CNI_BIN_DIR`) (`a08911b3`) (`scripts/etc/argocd/vars.sh`)
- shopping-cart `AppProject` so data-layer and services Applications can sync, including the `secrets` namespace for the vault-bridge (`e118f664`, `64168cc7`) (`scripts/etc/argocd/`)

### Changed
- istio-cni conf/bin dirs are now CNI-substrate aware — resolve to the Cilium defaults (`/etc/cni/net.d`, `/opt/cni/bin`) or the k3s/rancher paths as appropriate instead of a single hardcoded assumption (`9c0e336a`, `ce4d83f0`) (`scripts/etc/argocd/applicationsets/istio-ambient.yaml`, `scripts/plugins/istio_ambient.sh`)
- `istiod` and `ztunnel` CPU requests right-sized for the 2-CPU hostinger node (`1af15217`); the built-in Trivy server scheduling reservation trimmed `200m`→`50m` on both the hub and the app-cluster (`acg`) observability values so `product-catalog` can schedule (`7345b24a`, `45381c7d`) (`scripts/etc/helm/observability/`)
- ArgoCD appsets derive `APP_CLUSTER_NAME` from the active cluster instead of hardcoded hostinger, and `services-git` Application names are keyed by cluster, so a second app cluster no longer collides with the first (`896d08ad`, `18b92cd2`) (`scripts/etc/argocd/applicationsets/`)
- lib-foundation subtree synced to **v0.4.7** — `acg_restart` shell entrypoint for the orphaned recovery script, stale `playwright-artifacts-*` temp-dir sweep, and `acg_check_ttl`/wrapper node-exit captures made `set -e`-safe (`40d4c42d`) (`scripts/lib/foundation/`)

### Fixed
- hostinger `make refresh` now reapplies the `istio-ambient` ApplicationSet instead of dropping it, so the ambient dataplane survives a refresh (`470ef7d8`) (`scripts/lib/providers/k3s-hostinger.sh`)
- `k3s-aws` cold rebuild — node-ready and SSM-register wait loops made `set -e`-safe (assignment form, not `(( var++ ))`), `k3sup --k3s-version` pinned so provisioning survives an `update.k3s.io` channel outage, and `K3S_AMBIENT_MESH=true` defaulted in the up flow so Cilium installs for ambient (`520621a9`, `5be42ae4`, `bca7d59a`) (`scripts/lib/providers/k3s-aws.sh`)
- ArgoCD appset `envsubst` now fails loudly on an unset variable instead of substituting an empty string that silently mis-renders a manifest (`2966a3b9`) (`scripts/lib/providers/`)
- app CVE scan dispatches via `wget` (with matching bats coverage) and fails loudly when the infra cluster secret is absent instead of scanning nothing (`89c2efd6`, `5fcc3f89`) (`scripts/plugins/`)
- trap-guarded the bare `mktemp` sites in `shopping_cart.sh`/`argocd.sh` so temp files are cleaned on RETURN even without an interrupt (`319762b9`) (`scripts/plugins/`)
- hub k3d k3s image pinned to `v1.32.0-k3s1` to satisfy the istioctl precheck floor (`1cc55252`) (`scripts/lib/cluster.sh`)

## [1.15.0] - 2026-07-13

**Theme: security & multi-cluster provider hardening.** Close a dev-dependency DoS advisory via the lib-foundation subtree, end Trivy Standalone scan-job cache-lock failures by moving to a shared built-in Trivy server, and harden multi-cluster registration (per-context hub-Vault connectivity, safer default provider with a reachability preflight).

### Changed
- Per-context hub-Vault ClusterSecretStore connectivity — hub-Vault CSS overrides are now keyed per app context so registering a second app cluster no longer clobbers the first cluster's connectivity profile (`46f400b9`) (`scripts/etc/vault/vars.sh`)
- Default cluster provider demoted off `k3s-aws` with an added reachability preflight, so a bare invocation no longer defaults to an AWS cluster and an unreachable target fails fast instead of hanging (`2f74acf3`) (`scripts/lib/provider.sh`)
- lib-foundation subtree synced to v0.4.4 — ACG Extend sandbox-tab routing fix plus the js-yaml advisory bump below (`999edb81`) (`scripts/lib/foundation/`)

### Fixed
- Trivy scan-job cache-lock — migrated the Trivy Operator from Standalone to ClientServer mode via the chart's built-in shared Trivy server, eliminating the per-job vuln-DB `cache may be in use by another process: timeout` failures under concurrent scans (`855a06e4`) (`scripts/etc/helm/observability/trivy-operator-values.yaml`, `trivy-operator-acg-values.yaml`)

### Security
- js-yaml DoS advisory closed — dev-only transitive `js-yaml` bumped `3.14.2`→`3.15.0` via the lib-foundation v0.4.4 subtree, resolving Dependabot GHSA-h67p-54hq-rp68 (medium) once merged to the default branch (`scripts/lib/foundation/`)

## [1.14.0] - 2026-07-12

**Theme: observability & multi-cluster reliability hardening.** A reactive hardening sprint from operating the observability stack and the multi-cluster (laptop / Hostinger / OCI / ACG) fleet under real load — 21 bug specs in `docs/bugs/`, of which 19 shipped as `fix(...)` commits.

### Changed
- Vault per-context app-cluster auth mount (Workstream 3 Phase 1) — `configure_vault_app_auth_for_context` now derives a per-cluster Kubernetes auth mount `kubernetes-<sanitized-context>` via a new `_vault_app_auth_mount` helper and threads it through all three env-driven mount sites (`configure_vault_app_auth`, the shopping-cart ClusterSecretStore auth block, and the ESO remote-Vault SecretStore), so registering a second app cluster no longer overwrites the single shared `kubernetes-app` mount and invalidate the prior cluster's ESO auth (last-cluster-wins). An explicit `APP_K8S_AUTH_MOUNT` override pins the legacy single-cluster path for migration (`scripts/lib/core.sh`, `scripts/plugins/vault.sh`, `scripts/plugins/shopping_cart.sh`, `scripts/plugins/eso.sh`)
- lib-foundation subtree synced to v0.4.3 (v0.4.1/v0.4.2 pulled en route — ACG headless CDP auto-login + reclaim/reuse) (`scripts/lib/foundation/`)

### Fixed
- Grafana stability — raised the Grafana memory limit to stop frequent restarts and liveness-probe kills (`1af49f44`) (`scripts/plugins/observability.sh`)
- Prometheus durability — hub Prometheus TSDB moved off `emptyDir` onto a PVC with a raised `retentionSize` (`6ae2f758`); app-cluster Prometheus given its own PVC and 15d retention so it no longer keeps only 2h (`23e5d67f`) (`scripts/plugins/observability.sh`)
- Grafana public route — `grafana.3ai-talk.org` routed back to the hub Grafana so hub CVE/Trivy/Image-Updater dashboards resolve to the hub instance (`65dcf6e8`)
- Trivy hub dashboard correctness — object-level drilldown links + visible in-viewport banner (`f4560d56`/`d0a2d92f`/`76752337`), finding explanations (`44488f88`), actionable alert summaries (`a95fda82`), ownership classification and fixed-state (`215a4157`/`68b71222`/`44488f88`), active-finding + zero-value compliance-row dedupe (`215a4157`/`68b71222`/`ae088b34`), and Image Updater processing-log counter parsing (`06813683`) (`scripts/plugins/observability.sh`, `scripts/etc/argocd/platform-ops/grafana-dashboard-argocd.yaml`)
- Loki logs panels — filtered and formatted so they no longer render empty or raw JSON (`7e39ffaa`) (`scripts/plugins/observability.sh`)
- Trivy scan-job OOMKills — raised the scan-job scanner memory limit 512Mi→1Gi and request 64Mi→256Mi in both hub and ACG values files to stop `exit 137` OOMKills on heavier Standalone-mode scans (`d434e289`); `operator.resources` unchanged (`scripts/etc/helm/observability/trivy-operator-values.yaml`, `trivy-operator-acg-values.yaml`)
- Hostinger Grafana port-forward regenerated for the ACG service (`14fd68b2`) (`scripts/lib/providers/k3s-hostinger.sh`)
- ACG sandbox lifecycle — seed Vault address resolved at call time to stop the `exit-22` empty-port freeze (`ac5e3fde`); `_vault_kv_put` surfaces the KV write HTTP status on seed failure instead of swallowing it (`44c1aec8`); an absent sandbox is classified separately from tunnel loss (`e2c79595`); `k3s-oci` mapped to its own kube context (`80ac1ba0`); tunnel mode auto-selects SSM vs SSH by probing `iam:CreateRole` (`2834e1d3`) (`scripts/plugins/acg.sh`, `scripts/plugins/vault.sh`, `scripts/lib/cluster_provider.sh`)
- Hub-Vault profile state scoped by app context so a per-cluster profile is no longer shared across clusters (`e7fc432e`); the shopping-cart rerun Vault helper scope resolved for LDAP password seeding (`df74e754`) (`scripts/plugins/vault.sh`, `scripts/plugins/shopping_cart.sh`)

## [1.13.0] - 2026-07-05

### Added
- Isolated webhook-server smoke gate — `bin/smoke-test-webhook` boots a throwaway `k3dm-webhook` instance against an overridden `K3DM_JOB_DIR`/`K3DM_RUN_DIR` and smoke-tests `/api/v1/health`, so CI and pre-restart checks can exercise the server without clobbering the live `:7443` job dirs (`bin/smoke-test-webhook`)
- Post-refactor webhook-server architecture doc — documents the `bin/k3dm-webhook` monolith plus the `scripts/lib/webhook/` module layout after the v1.13.0 modularization, the request flow, and the remaining extraction phases (`docs/architecture/webhook-server.md`)

### Changed
- Webhook modularization Phase 1 — pure, low-risk helpers extracted verbatim from the `bin/k3dm-webhook` monolith into an importable `scripts/lib/webhook/` package: `config.py` (constants, paths, `_safe_job_dir`), `render.py` (Slack output helpers), `proc.py` (the fork-safe `os.posix_spawn` capture primitive), and `auth.py` (Keychain lookup, bearer-token resolution, Slack signature verification). No change to command behavior or the external Slack/Worker contract (`bin/k3dm-webhook`, `scripts/lib/webhook/config.py`, `render.py`, `proc.py`, `auth.py`)

### Fixed
- Vault token hygiene — `VAULT_TOKEN` is delivered to Vault commands via stdin instead of process argv, so it can no longer leak through the process table or shell history (`scripts/plugins/vault.sh`)
- Trivy Operator RBAC — chart pin realigned with the `0.31.2` operator image to restore the PV/PVC RBAC the version skew had dropped, ending the reconciler crashloop (`scripts/etc/argocd/applicationsets/observability.yaml`, `scripts/etc/argocd/applicationsets/observability-acg.yaml`)
- Trivy ServiceMonitor — the acg Trivy release gets its own `release` label so its ServiceMonitor stops colliding with the platform Trivy and Grafana scrapes both (`scripts/etc/argocd/applicationsets/observability-acg.yaml`, `scripts/etc/helm/observability/trivy-operator-acg-values.yaml`)
- Webhook BATS isolation — the suite now stubs `make`, `K3DM_GEMINI_BIN`, and `kubectl` in `setup_file`, isolates `K3DM_JOB_DIR`/`K3DM_RUN_DIR`, and serializes cluster-queue tests on a per-test cluster-idle wait, so running tests no longer launches live `make up`/Chrome/`agy`, mutates a live cluster, pollutes the live run dir (false Slack orphan-job alerts), or flakes with `409 cluster job already running` on fast CI runners (`scripts/tests/lib/webhook.bats`)

## [1.12.0] - 2026-07-03

### Added
- App-image CVE auto-update pipeline — ArgoCD Image Updater watches shopping-cart app images (`basket`, `order`, `product-catalog`), gates promotion on Trivy vulnerability reports, writes back immutable SHAs (not `latest`), and dispatches rebuilds; Image Updater is installed during bootstrap so it survives cluster rebuilds, with a `ghcr-pull-secret` provisioned in `cicd` for GHCR auth (`scripts/etc/argocd/applicationsets/services-git.yaml`, `scripts/plugins/argocd.sh`)
- App CVE visibility in `make status` and Grafana — status surfaces the app CVE scan plus Trivy VulnerabilityReport and infra-security summaries; a hub Grafana dashboard (auto-refresh 5m) shows Image Updater readiness, watched-app churn, and Loki-backed logs (`bin/cluster-status`, `scripts/plugins/observability.sh`, `scripts/etc/argocd/platform-ops/grafana-dashboard-argocd.yaml`)
- Remote operator access over Slack/Cloudflare — the relay assigns per-command roles and forwards `X-K3DM-Role`/`X-K3DM-Actor`/`X-K3DM-Source-Command`; `bin/k3dm-webhook` enforces minimum roles (returns `403`), writes a JSONL audit trail under `~/.local/share/k3d-manager/audit/`, and adds a read-only `/cluster-diagnose` path (allowlisted verbs, repo-owned namespaces only) (`workers/slack-relay/index.js`, `bin/k3dm-webhook`)
- Public Alertmanager access — exposed via Cloudflare behind a credential-rereading basic-auth proxy (`feat(observability): add alertmanager basic auth proxy`, `expose alertmanager via cloudflare`) (`bin/alertmanager-auth-proxy`, `scripts/plugins/observability.sh`)
- Trivy Operator observability — scan-job failures and infra-security findings surface in Grafana with new Prometheus alert rules routed to the analyzer webhook (`scripts/etc/argocd/applicationsets/observability*.yaml`, `scripts/etc/argocd/platform-ops/prometheusrule.yaml`, `alertmanager-config.yaml`)

### Changed
- Debug artifacts moved out of `/tmp` — script-owned output now lands in `~/.local/share/k3d-manager/run`; `bin/k3dm-cleanup` prunes those artifacts and age-prunes stale repo-owned `/tmp` leftovers safely (`bin/k3dm-webhook`, `scripts/plugins/acg.sh`, `bin/k3dm-cleanup`)
- ArgoCD alerts grouped and broadened — rules carry a shared `group: argocd` label and cover watched apps; Image Updater flapping raises a dedicated `ArgoCDImageUpdaterFlapping` alert (`scripts/etc/argocd/platform-ops/prometheusrule.yaml`, `alertmanager-config.yaml`)
- Webhook failure analysis defaults to the Antigravity CLI (`agy`) instead of the retired Gemini CLI (`bin/k3dm-webhook`)

### Fixed
- Hostinger `refresh` hardening — refresh is idempotent, reapplies GitOps/observability/data ApplicationSets to the hub context, clears stale `ubuntu-hostinger-platform` app ownership generically, restores the Alertmanager access layer, re-resolves frontend nginx upstream DNS, and self-heals the `shopping-cart-apps` GHCR pull secret (`scripts/lib/providers/k3s-hostinger.sh`, `scripts/plugins/shopping_cart.sh`, `scripts/plugins/vault.sh`)
- Vault token hygiene — refresh no longer inlines Vault tokens in auth commands or logs; the app-cluster policy is rewritten every refresh, the GitHub PAT is seeded into the app Vault, and canonical secrets (redis/rabbitmq/minio/ldap/keycloak) seed from the source Vault for parity (`scripts/plugins/vault.sh`, `scripts/plugins/shopping_cart.sh`)
- Slack `/cluster-status` reliability — the relay acks immediately and relays in the background; the webhook accepts the `provider` kwarg on the hostinger status path; the worker smoke-tests after deploy and fails fast when the Cloudflare token is missing (`workers/slack-relay/index.js`, `bin/k3dm-webhook`, `bin/k3dm-worker-setup`, `Makefile`)
- Trivy operator rendering — pinned to a released chart version with a public operator image override after ArgoCD refused to render `0.31.2` on Kubernetes 1.36 (`scripts/etc/argocd/applicationsets/observability*.yaml`, `scripts/etc/helm/observability/trivy-operator-values.yaml`)
- Loki/Grafana wiring — hub Loki release name kept promtail-compatible, simple-scalable targets disabled in monolithic mode, Fluent Bit ships container log paths, and Image Updater dashboard datasource UIDs pinned (`scripts/plugins/observability.sh`, `scripts/etc/argocd/platform-ops/*`)
- ACG watcher and bootstrap — `make up` bootstraps the Playwright module before cluster-up, and the ACG watch LaunchAgent reloads after its log paths are retargeted to the run dir so the change takes effect on the live agent (`bin/cluster-up`, `bin/cluster-refresh`, `scripts/plugins/acg.sh`)
- Frontend GHCR pulls — Deployment patched with `imagePullSecrets: [ghcr-pull-secret]` to fix anonymous GHCR `401 Unauthorized` (`services/shopping-cart-frontend/kustomization.yaml`)
- Alertmanager status — `make status` self-heals missing local Alertmanager LaunchAgents and falls back to the local proxy, and the auth proxy rereads credentials on every request so rotation takes effect without a restart (`scripts/plugins/observability.sh`, `bin/cluster-status`, `bin/alertmanager-auth-proxy`)

## [1.11.0] - 2026-06-28

### Added
- Tier 3 P3 canonical-source Vault seeding — `vault_seed_hub_into_context` operator plus idempotent seeding of `redis/*` and `rabbitmq/default` from a canonical source (re-runnable without drift), with retargeted inner seed helpers (`scripts/plugins/vault.sh`, `scripts/plugins/shopping_cart.sh`)
- Tier 3 P4 assisted-failover watchdog — `vault_failover_hub_into_context` (probe the hub Vault → on sustained failure flip `HUB_VAULT_PROFILE` and persist it → re-seed the in-cluster Vault → reconcile the app-cluster ClusterSecretStore), the `vault_install_failover_watchdog` installer, a `com.k3d-manager.vault-failover` LaunchAgent (StartInterval 300s) with its plist template, and the `bin/k3dm-vault-failover` wrapper (`scripts/plugins/vault.sh`, `scripts/etc/launchd/com.k3d-manager.vault-failover.plist.tmpl`, `bin/k3dm-vault-failover`)

### Fixed
- Failover watchdog hardening — the wrapper prepends the Homebrew prefixes (`/opt/homebrew/bin:/usr/local/bin`) to PATH so it finds `kubectl`/`helm`/`jq` under launchd's minimal PATH, and the re-seed call runs in a subshell so an unreachable laptop source degrades to warn-and-continue instead of aborting the failover before the CSS reconcile (`bin/k3dm-vault-failover`, `scripts/plugins/vault.sh`)
- Failover watchdog now sources `vars.sh` before reading the active profile, so the persisted `HUB_VAULT_PROFILE` from the state file is honored in the watchdog dispatch path while explicit env still wins (`scripts/plugins/vault.sh`)
- App-cluster Vault auth targets the in-cluster Vault context under the `hostinger` profile instead of the laptop hub (`scripts/plugins/vault.sh`)
- Audience bound on the app-cluster `eso-app-cluster` kubernetes-auth role so ESO token review succeeds (`scripts/plugins/vault.sh`)
- `deploy_eso` skips the Helm install when ESO is externally managed (ArgoCD-owned), preventing an install conflict during the in-cluster cutover (`scripts/plugins/eso.sh`)
- `k3s-hostinger` `refresh` now runs `launchctl enable` before `bootstrap` so it heals previously disabled launchd agents (`scripts/lib/providers/k3s-hostinger.sh`)

### Changed
- `.gitguardian.yaml` migrated to the v2 schema and the ggshield cache is now ignored (`.gitguardian.yaml`, `.gitignore`)

## [1.10.0] - 2026-06-27

### Added
- Provider-agnostic app-cluster Vault auth keyed on kube-context (`configure_vault_app_auth_for_context`) — the Kubernetes auth wiring is now portable across providers (EKS/AKS/ACG/Azure/OCI/Hostinger) instead of being pinned to Hostinger (`scripts/plugins/vault.sh`)
- `HUB_VAULT_PROFILE` endpoint seam (`laptop` | `hostinger`) selecting the hub-Vault `server:` URL written into the app-cluster ClusterSecretStore and whether the reverse-tunnel/socat bridge is stood up; default `laptop` keeps today's behavior byte-for-byte (Tier 3 P1, `scripts/etc/vault/vars.sh`)
- In-cluster auto-unseal watchdog CronJob for a relocated hub Vault — replays the Shamir shard from the in-cluster `vault-unseal` Secret on a `vault status` exit-code trigger; pinned image, namespace-scoped, no RBAC; self-contained and behavior-preserving (nothing auto-calls it) (Tier 3 P2a, `scripts/plugins/vault.sh`)
- `vault_deploy_hub_into_context` wrapper to provision the hub Vault inside an app cluster (current-context save/restore idiom; `HUB_VAULT_INCLUSTER=1` guard bypasses the `CLUSTER_ROLE=app` early-return), plus a least-privilege `app-cluster-reader` Vault policy (7 `secret/{data,metadata}/*` prefixes, no wildcard) and a kubernetes-auth ClusterSecretStore variant selected by `HUB_VAULT_CSS_AUTH` (`laptop`→token, `hostinger`→kubernetes); default profile stays `laptop` so the cutover is P3-gated (Tier 3 P2b, `scripts/plugins/vault.sh`, `scripts/plugins/shopping_cart.sh`)

### Fixed
- Hostinger `refresh` now ensures the `vault-port-forward` LaunchAgent is present so the laptop→Hostinger Vault bridge survives a refresh (`scripts/lib/providers/k3s-hostinger.sh`)
- ArgoCD `data-layer` ApplicationSet ignores controller-injected `volumeClaimTemplates[]` fields (`.status`, `.apiVersion`, `.kind`) so StatefulSets stop showing a permanent cosmetic `OutOfSync` (`scripts/etc/argocd/applicationsets/data-git.yaml`)

## [1.8.0] - 2026-06-26

### Added
- ESO operator install on app clusters via an ArgoCD ApplicationSet cluster generator (`scripts/etc/argocd/applicationsets/eso.yaml`) — selects `k3d-manager/role: app-cluster`, installs the `external-secrets` chart `1.0.0` with CRDs into the `secrets` namespace using server-side apply; portable across host OS and CPU arch (install runs in-cluster, not from the local CLI)

### Changed
- lib-foundation subtree synced to v0.4.0 — absorbed lib-acg, added `_ensure_agy_cli` and the extensible cluster-provider hook (`scripts/lib/foundation/`)
- ACG module now sourced from lib-foundation: the `acg.sh`, `gcp.sh`, and `gemini.sh` stubs repoint to `scripts/lib/foundation/scripts/lib/acg/` (Phase 2 of the lib-acg absorption); `bin/cluster-up` / `bin/cluster-refresh` npm-prefix and `acg-credential-test` paths follow
- `gemini.sh` browser automation retargeted from the retired `@google/gemini-cli` to the Go-based Antigravity CLI (`agy --dangerously-skip-permissions`); `_ensure_gemini` now provisions `agy` instead of npm-installing gemini-cli; public `gemini_*` function names retained (backend-only swap)

### Fixed
- shopping-cart data-layer routing: the app-cluster ArgoCD cluster secret now carries the `k3d-manager/role: app-cluster` label so the `data-git` ApplicationSet generator matches it (`scripts/lib/providers/k3s-hostinger.sh`, `scripts/etc/argocd/cluster-secret.yaml.tmpl`)
- Slack webhook: `cluster-up`/`cluster-down`/`cluster-resume` are now accepted as top-level standalone commands (were thread-reply-only); provider allowlist on all three now includes `hostinger` and defaults to `hostinger` instead of `aws`, so a bare or unrecognized provider no longer silently starts an ACG AWS sandbox run (`bin/k3dm-webhook`)
- `k3s-hostinger` reconcile now provisions `ghcr-pull-secret` on the Hostinger context (best-effort with a warning), so shopping-cart pods stop sitting in `ImagePullBackOff` after a deploy/refresh
- `k3s-hostinger` app-cluster registration uses CA-verified TLS and ensures the `argocd-manager` ServiceAccount exists before registering with the hub ArgoCD
- `k3s-hostinger` provider-aware `refresh` restored — re-bootstraps ESO, restarts the keycloak public port-forward, restores the repo-managed cloudflared tunnel, and is now bash 3.2-safe with rebuilt browser wrappers
- `k3s-hostinger` ArgoCD access layer hardened on refresh — kills stale argocd wrappers, clears stale 8080 listeners, and restarts the argocd port-forward
- provider state precedence: a live Hostinger cluster now wins over a stale active-provider state file, and the active-provider state stays in sync across Hostinger switches (no more falling through to AWS defaults)
- `make status` / smoke probes are provider-aware for Hostinger — preflight apps are reported separately and the Hostinger access layer is restarted
- preflight vcluster is now deregistered from the hub ArgoCD on destroy; stale preflight stack retired and app-cluster role relabeled on the hub
- observability: ACG monitoring secrets are created against the resolved active app-cluster instead of a stale context

### Removed
- standalone `lib-acg` subtree (`scripts/lib/acg/`) and its git remote — fully absorbed into lib-foundation

## [1.7.0] - 2026-06-13

### Added
- `k3s-hostinger` cluster provider — single-node k3s app cluster on a permanent Hostinger KVM VPS via SSH/k3sup (no VM lifecycle); env-overridable `HOSTINGER_HOST` default via `scripts/etc/hostinger/vars.sh`
- `k3s-hostinger` app cluster registration with the hub ArgoCD via mTLS cluster secret (`cluster-ubuntu-hostinger` in `cicd`)
- `bin/hostinger-status` — read-only full status report (app nodes/pods, API health, hub ArgoCD registration, ArgoCD apps/applicationsets); wired into `make status CLUSTER_PROVIDER=k3s-hostinger`
- `APP_CLUSTER_NAME` envsubst parameter for ApplicationSet destination (default `ubuntu-hostinger`) — retargets shopping-cart + observability workloads off the retired ACG `ubuntu-k3s` cluster

### Fixed
- `k3s-hostinger` make `up` arm passes `--confirm` so the deploy gate accepts non-interactive provision
- `k3s-hostinger` provider sources `shopping_cart.sh` for `_ensure_k3sup`; resolves host to IP for k3sup load
- `k3s-hostinger` remote sudo written via a single `_run_command` line (de-obfuscate the bare-sudo guard)

## [1.6.5] - 2026-06-13

### Added
- `k3s-az` Azure provider — VM provision, k3sup install, and shopping-cart deploy; wired into `bin/acg-up` and `bin/acg-down`
- Optional `provider` argument for `/acg-up`, `/acg-down`, and `/acg-resume` Slack commands
- Provider-aware `make refresh` / `make status` / `acg-refresh` / `acg-status` — active provider is recorded at provision time (state file primary, kube-context probe fallback, explicit env override) so Azure/GCP clusters no longer fall through to AWS defaults

### Fixed
- Slack relay accepts `az` as the canonical provider token (with `azure` alias) for `/acg-up` and `/acg-resume`
- SSH: non-interactive host keys in shopping-cart deploy + known_hosts prune during `acg-up` preflight
- shopping-cart cross-cluster deploy: poll for data-layer StatefulSet presence instead of one-shot check; re-login ArgoCD before cluster add; purge stale default cluster/user before kubeconfig flatten; resolve SSH alias to IP; copy k3s kubeconfig to user home for sudo-free re-export; wait for product-catalog-seed job deletion before re-apply; default SSH user to `ubuntu`
- `acg-up` Azure path: gate `az group list` behind `_az_ok` (no spurious device-code auth); require non-empty resource group in the fast-path so stale creds don't skip extraction; guard `KV_NAME` in `azure-vars.sh`; extract Azure creds in Step 1 via `acg-credential-test`
- `acg-up` OrbStack/Docker preflight: recover a stopped OrbStack VM via `orbctl start`; dismiss OrbStack update dialogs; kill stale Vault port-forward via `lsof` before rebind
- `azure.sh` no longer sources `azure-vars.sh` at top level — `az ad app create` no longer runs on every plugin load
- Webhook skips `ask` sub-jobs in `_find_job_by_thread_ts` so Codex no longer repeats prior answers

### Changed
- lib-acg subtree synced to v0.1.7 (PR #44) — Azure SP/CLI-first credential validation, extend/restart hardening
- lib-foundation subtree synced — extensible cluster-provider hook (PR #30)

## [1.6.4] - 2026-06-10

### Added
- Slack Events API text commands — `acg-status`, `acg-refresh`, `ask`, `claude`, `gemini`, `codex` now work from thread replies and top-level channel messages via Events API; slash commands continue to work as before
- Slack thread context for text commands — orphan threads create anchor jobs so replies stay threaded
- Prometheus observability stack: Pushgateway deployment metrics, Grafana dashboard with k3d tag, non-interactive auth bootstrap in webhook startup
- `make show-service-passwords` target — display all basic-auth credentials including Prometheus admin user
- ACG screenshot archival — restart failure screenshots now captured and archived to `~/.local/share/k3d-manager/screenshots/`

### Fixed
- `/claude`, `/gemini`, and `/codex` agent prompts now keep raw probe commands and verbose kubectl output out of the Slack `ANSWER:` while preserving concise diagnostic conclusions
- Pushgateway deployment metrics now retry briefly before skipping so transient Pushgateway readiness gaps do not drop the last deployment sample
- Remove remaining fork-based subprocess calls from webhook job execution — all subprocess calls now use `posix_spawn` for NEF safety
- Webhook logs command falls back to output file for acg-up jobs when logs directory is unavailable

### Changed
- lib-acg subtree synced to v0.1.4 — Azure SP/CLI-first credential validation, screenshot archival support, sandbox retry hardening

## [1.6.3] - 2026-06-07

### Added
- `/acg-resume` Slack command — checkpoint-based pipeline re-entry for interrupted ACG provisioning workflows
- `/ask` Slack command — multi-agent troubleshooting with Claude, Gemini, and Codex from job thread replies
- `make fix-*` agent fix targets — named, discoverable cluster recovery operations for agent fix mode
- Webhook Slack thread context injection — fetch thread history and inject into agent prompts for better context
- Gemini side-observation bug filing — structured OBSERVATIONS block in sandbox for automatic issue creation
- Webhook read-only bash sandbox for `/ask` agents — deny destructive kubectl/helm/rm commands
- Webhook prompt injection guard and structural system/user separation for `/ask` agents
- Webhook semaphore and timeout protection for ask jobs (5 max turns, 300s timeout)
- Webhook job context prepend injection from parent job output tail (reduce wasted turns)
- Keycloak group-ldap-mapper reconciliation during reprovisioning

### Fixed
- NEF atfork SIGSEGV: replace all post-NEF subprocess.run calls with `os.posix_spawn` for job execution, `/ask claude`, `/ask codex`
- Replace subprocess kubeconfig parse with file-based parser (no fork) to avoid NEF child crashes
- Move k8s API context initialization to webhook startup to avoid macOS NEF atfork SIGSEGV
- Use `shlex.quote()` not `shutil.quote()` in webhook job execution
- Add data-layer StatefulSet readiness check to post-provision smoke test
- Always run post-provision smoke test unconditionally (remove ArgoCD early-return gate); add reconciliation note when hub is down but services are up
- Demote data-layer sync timeout to warning when StatefulSets are already Ready (skip wait on ubuntu-k3s refresh)
- Skip data-layer sync wait when StatefulSets already ready on ubuntu-k3s
- Remove ArgoCD port-forward unload from EXIT trap in acg-up
- Fix Gemini NEF fork bug and Keycloak port 18080 conflict
- Keycloak port-forward now kills existing listener before starting (fixes port conflict on resume)
- ArgoCD controller reconnection wait before data-layer sync (ensure ArgoCD is ready on ubuntu-k3s)
- Suppress Gemini CLI startup warnings at source
- Strip Gemini CLI Warning banners from failure analysis output
- Webhook diagnosis fallback to output file for acg-resume jobs
- Webhook ask-agent sanitize (sanitize user question before job context prepend to fix ask-agent rejection)
- `/tmp` file leaks from install-sudoers, k3s-oci-storage, and session teardown (add EXIT traps)
- Remove invalid cwd kwarg from posix_spawn Gemini call
- Add 5-attempt retry loop with 15s sleeps for Keycloak admin token fetch during ACG provision
- Auto-reinstall missing system daemon plists (argocd-browser-https, keycloak-browser-http, frontend-browser-http) on acg-refresh
- Auto-install ACG npm dependencies when node_modules missing in acg-up/acg-refresh
- Patch CoreDNS NodeHosts ConfigMap with host.k3d.internal before restart in acg-refresh
- Refresh ArgoCD cluster secret with host.k3d.internal on each sandbox rotation
- Restore ubuntu-k3s kubeconfig on resume with targeted Slack advice
- Auto force-sync data-layer on ArgoCD sync timeout before failing
- Retry kubeconfig fetch on SSH delay in acg-up
- ACG credentials: click "Extend Session" button (not Cancel) on session-extension dialog
- Keycloak group-ldap-mapper reconciliation persists across reprovisioning
- Install sudoers script — use `--interactive-sudo` + NOPASSWD rules for safe self-update
- k3s-aws idempotency — skip `deploy_app_cluster` when nodes already Ready

### Changed
- Webhook output — visual diagnosis via Gemini CLI with Playwright failure screenshots
- Webhook failure analysis — enrich with live pod and ArgoCD app state + node state distinction
- Observability: prune ~40 noisy kube-prometheus-stack default alert rules; enable Grafana on ACG cluster
- Prometheus 2Gi memory limit + narrow federation scope
- Keycloak port-forward now bypasses Istio sidecar for reliability
- Health check curl timeout increased from 35s to 90s (cover full smoke test duration)
- Make `/ask` max-turns adjustable via `K3DM_ASK_MAX_TURNS` env var and `turns=N` inline token

## [1.6.2] - 2026-06-05

### Added
- `/acg-refresh` Slack slash command — routes through `workers/slack-relay` → `bin/k3dm-webhook` → `bin/acg-refresh` for on-demand credential and SSH tunnel refresh from Slack

### Fixed
- `bin/acg-refresh` now removes pre-auth sudo block for headless webhook execution (no TTY in Cloudflare Worker)
- `bin/acg-refresh` makes summary `kubectl get nodes` non-fatal (webhook has no `ubuntu-k3s` kubeconfig context)
- `bin/acg-up` adds 5-attempt retry loop with 15s sleeps for Keycloak admin token fetch to handle slow startup during provision

## [1.6.1] - 2026-06-05

### Fixed
- `bin/acg-refresh` now auto-reinstalls missing system daemon plists (`argocd-browser-https`, `keycloak-browser-http`, `frontend-browser-http`) from their wrapper scripts when detected missing on refresh — prevents dark ports 80/443/8880 after partial `acg-up` failures
- `bin/acg-refresh` regenerates Keycloak port-forward LaunchAgent plist when missing on refresh
- `bin/acg-refresh` waits for SSH tunnel port to be ready before proceeding after launchctl restart
- `bin/acg-refresh` skips sudo pre-auth prompt when credentials already cached, improving UX on repeated runs
- `bin/acg-up` installs Vault port-forward LaunchAgent (`com.k3d-manager.vault-port-forward`) during provisioning and keeps port 18200 alive across cluster restarts
- `bin/acg-up` adds `RunAtLoad` and generator script to all LaunchAgent plists for reliability
- `/acg-status` now displays caveat labels for stale ArgoCD display when ACG cluster unreachable
- Prometheus `web.config.file` additionalArg conflict with prometheus-operator v0.79.2 fixed (removed arg)

## [1.6.0] - 2026-06-04

### Added
- Webhook Slack threading — all job notifications grouped into a single thread with thread-aware replies
- Slack thread commands — `/kill`, `/diagnosis`, `/status`, `/logs` commands reply directly in job thread
- ArgoCD CVE scan CronJob (bi-weekly, Hub cluster) — direct kubectl invocation, no webhook dependency
- ArgoCD upgrade pipeline notifications via SendGrid + PagerDuty integration
- Cloudflare Worker deploy workflow — `bin/k3dm-worker-setup` and `make deploy-worker` for slash command relay deployment
- AI-powered failure analysis on webhook job failures — Gemini triage + visual diagnosis (Claude vision on Playwright screenshots)
- Post-provision health check — Claude Haiku AI triage of degraded apps after `acg-up`
- Webhook token auto-rotation every 6 hours via LaunchAgent — `bin/rotate-webhook-token` keeps token in sync with Cloudflare Worker
- Stall detection for long-running ACG jobs — AI analysis + automatic kill action with Slack notification
- Python 3.13 interpreter in webhook plist template — fixes SIGSEGV on macOS 26.5.1 Beta

### Fixed
- Slack slash command Request URLs now point to `https://k3dm-slack-relay.k3dm.workers.dev` (Cloudflare Worker relay with auth) instead of direct tunnel endpoint — fixes 401 errors and prevents auth bypass
- Webhook restart-orphan handling — notify Slack when a restart kills a running job
- Webhook e2e token verification on rotation — verify new token before committing to Keychain
- Webhook SSH tunnel check before remote kubectl in failure analysis — prevents hung diagnosis waits
- Webhook TimeoutExpired exception handling — catch separately to prevent prompt leak in Slack message
- k3s-aws idempotency — skip `deploy_app_cluster` when nodes already Ready
- Keycloak group-ldap-mapper reconciliation — LDAP group sync persists across reprovisioning
- Install sudoers script — use `--interactive-sudo` + `NOPASSWD` rules for safe self-update

### Changed
- Webhook output — visual diagnosis via Gemini CLI with Playwright failure screenshots
- Webhook failure analysis — enrich with live pod and ArgoCD app state + node state distinction (cluster vs app failure)

## [1.5.3] - 2026-06-01

### Added
- ACG Alertmanager: NodePort 30093, Vault-backed SMTP secret integration, email alert routing

### Changed
- Observability: prune ~40 noisy kube-prometheus-stack default alert rules not applicable to k3s (apiserver SLO burn-rates, alertmanager HA, config-reloaders); enable Grafana on ACG cluster (NodePort 30030)
- README: add Trivy Operator to architecture diagram
- Shopping Cart: increase MinIO rollout timeout 120s→300s for slow container registry pulls

### Fixed
- ACG credentials: click "Extend Session" button (not Cancel) on session-extension dialog, preserving the once-per-session session-extension opportunity

## [1.5.1] - 2026-05-31

### Added
- OCI object storage backup/restore: `oci_backup` and `oci_restore` commands for k3s-oci provider — auto-backup after deploy, Makefile `backup` and `restore` targets
- ACG credential automation: auto-launch Chrome CDP, handle session-expired redirects; open sign-in page for manual completion when CAPTCHA is required

### Fixed
- Fix Python one-liner quoting in `cloudflared-backup` and `alertmanager-secret` Makefile targets — replace double-quoted `-c` arg and positional `sys.argv` with single-quoted `-c` and env-var injection to prevent shell brace expansion
- BATS observability tests: fix `>>` stub in `test_deploy_observability` (append to log instead of overwrite)
- `bin/acg-up`: make System Keychain cert trust non-fatal (warn on permission error instead of aborting)
- ACG credential automation: handle session-expired login redirects, navigate to signin page on 404/off-site redirect
- ACG credential automation: click sign-in button and navigate to sign-in form; user completes CAPTCHA manually when required
- `k3s-oci-storage`: replace hex-encoded sudo with named `_OCI_SSH_SUDO` variable for clarity

### Changed
- `Makefile`: add `trivy-scan-report` alias for `vuln-scan` target

## [1.5.0] - 2026-05-31

### Added
- `CLUSTER_PROVIDER=k3s-oci`: new OCI Always Free provider — single-node ARM64 k3s cluster on Oracle Cloud (2OCPU/12GB); Cilium CNI; Cloudflare Tunnel ingress
- `CLUSTER_PROVIDER=k3s-oci` two-node cluster: server + agent (4OCPU/24GB total); automated agent wait loop in BATS coverage
- `scripts/plugins/observability.sh`: deploy Prometheus+Grafana+Trivy to Hub k3d via ArgoCD ApplicationSet; Alertmanager with email-to-SMS via Vault-backed config
- `scripts/etc/prometheus/rules/shopping-cart-apps.yaml`: PrometheusRule CRDs (ServiceDown, PodCrashLooping, HighErrorRate)
- `scripts/etc/prometheus/alertmanager.yaml.tmpl`: envsubst-rendered Alertmanager config template
- `scripts/etc/observability/istio.yaml`: Istio Gateway + VirtualServices for prometheus.3ai-talk.org and grafana.3ai-talk.org
- `Makefile`: `observability`, `observability-acg`, `observability-status`, `vuln-scan`, `show-service-passwords`, `alertmanager-secret`, `cloudflared-backup` targets
- `bin/acg-up`: check sandbox TTL before provisioning and extend if below threshold
- `bin/acg-up`: patch CoreDNS NodeHosts instead of injecting a duplicate hosts block into CoreDNS Corefile
- `bin/acg-up`: generate cloudflared config from template and add keycloak to the Cloudflare tunnel
- `docs/bugs/` entries for OIDC issuer mismatch in product-catalog and payment services
- `bin/acg-up`: add prometheus/grafana URLs to public URL summary after `make up`
- `feat/cloudflared`: persist tunnel config to repo + restore credentials from Keychain on Hub rebuild; auto-sync credentials Keychain→Vault

### Changed
- Pull lib-acg v0.3.0 subtree with `ACG_CLUSTER_TEMPLATE` env var support for CloudFormation template path
- `scripts/etc/observability/`: rename observability DNS from `shopping-cart.local` to `3ai-talk.org`
- `scripts/plugins/observability.sh`: replace Alertmanager heredoc + hardcoded PrometheusRule with template files under `scripts/etc/prometheus/`

### Fixed
- `scripts/plugins/observability.sh`: subshell guard on `_kubectl get application` check — `_err()` calls `exit 1` not `return 1`; wrapping in `( )` prevents script abort on missing app
- `scripts/plugins/observability.sh`: silence Python traceback when Vault alertmanager secret not yet configured
- `scripts/plugins/observability.sh`: raise ACG Prometheus memory limit 256Mi→512Mi (OOMKilled)
- `scripts/plugins/observability.sh`: raise trivy scan job memory limit to 512Mi (OOMKilled)
- `Makefile`: add missing observability + credentials targets to `make help` output
- `bin/acg-up`: replace broken 40-retry credential wait loop with delegation to `acg-credential-test`, which has proper ghost-state detection and STS validation with restart capability
- `scripts/lib/acg/bin/acg-credential-test`: fix stderr swallowing — Playwright INFO/WARN/ERROR messages now reach terminal instead of being silently redirected to tmpfile
- `scripts/lib/acg/playwright/acg_credentials.js`: add `page.evaluate` fallback in `_waitForCredentials` when React-managed inputs return empty from `inputValue()` after CDP reconnect
- `scripts/lib/acg/scripts/etc/acg-cluster.yaml`: restore CloudFormation template removed from lib-acg in v0.2.0 without updating reference — broke `make up` with `Invalid template path`
- `scripts/etc/agent/hardcoded-ip-allowlist`: add subtree copy of `acg-cluster.yaml` to bypass IP literal check for CloudFormation CIDR blocks
- ArgoCD OIDC issuer: update to `keycloak.3ai-talk.org` in Helm values template
- `bin/acg-refresh`: non-fatal launchd bootstrap + kill orphans before bootstrap
- `bin/acg-refresh`: manage all port-forward services (PID + launchd)

## [1.4.12] - 2026-05-29

### Fixed
- `scripts/plugins/services.sh`: add imagePullSecrets patch to all named ServiceAccounts during cluster bootstrap — resolves ghcr.io 401 errors when non-default SAs pull images

### Added
- `Makefile`: `sync-branch` and `sync-main` targets for pre-merge ArgoCD branch verification
- `make status`: new ArgoCD ApplicationSets section (ArgoCD v3.4.2 removed UI sidebar — CLI is now the primary status view)

### Changed
- `services/shopping-cart-payment/kustomization.yaml`: remove redundant `payment-db-credentials-eso` ExternalSecret to fix SharedResourceWarning; sole ownership assigned to cicd/product-catalog app in shopping-cart-infra

## [1.4.11] - 2026-05-29

### Fixed
- `scripts/plugins/shopping_cart.sh`: annotate all ExternalSecrets before waiting to prevent ESO controller saturation on fresh clusters
- `scripts/plugins/shopping_cart.sh`: poll for StatefulSet existence before `kubectl rollout status` to fix data-layer race on fresh clusters
- `scripts/plugins/shopping_cart.sh`: add explicit `|| return 1` on `kubectl wait` and `|| _warn` on `kubectl annotate` — silent continuation on timeout was a reliability bug
- `bin/acg-down`: replace `--interactive-sudo` with `--prefer-sudo` on all LaunchDaemon teardown calls — eliminates `Password:` prompt and PTY allocation error on macOS Tahoe
- `bin/acg-up`: add Keycloak group-ldap-mapper reconciliation step — LDAP group sync now persists across reprovisioning
- ArgoCD RBAC: correct `catalog-admin` policy to reference `shopping-cart/shopping-cart-product-catalog` (was `shopping-cart/product-catalog`)
- `bin/acg-down`: move sudo pre-warm to top of script — prompt before any output to improve UX
- `services/shopping-cart-payment/kustomization.yaml`: remove redundant `payment-db-credentials-eso` ExternalSecret — `postgres-payment-app` (shopping-cart-infra) already owns the secret; k3d-manager ESO caused `SecretSyncedError` due to ownership conflict
- `bin/acg-up`: replace broken 40-retry credential wait loop with delegation to `acg-credential-test`
- `scripts/lib/acg/bin/acg-credential-test`: fix stderr swallowing — Playwright messages silently redirected to tmpfile
- `scripts/lib/acg/playwright/acg_credentials.js`: add `page.evaluate` fallback in `_waitForCredentials` after CDP reconnect
- `scripts/lib/acg/scripts/etc/acg-cluster.yaml`: restore CloudFormation template removed from lib-acg in v0.2.0 — broke `make up` with `Invalid template path`
- `scripts/etc/agent/hardcoded-ip-allowlist`: add subtree copy of `acg-cluster.yaml` to bypass IP literal check
- ArgoCD OIDC issuer: update to `keycloak.3ai-talk.org` in Helm values template
- `scripts/etc/argocd/applicationsets/services-git.yaml`: assign shopping-cart apps to `shopping-cart` ArgoCD project
- `bin/acg-down`: remove stale `/tmp/argocd-*.sock`, `/tmp/k3d-config-tmp-*.yaml`, `/tmp/k3d-hostsfile-*` on teardown
- `scripts/plugins/shopping_cart.sh`: add `--wait=false` to seed job delete — ArgoCD hook finalizer blocked `kubectl delete` indefinitely
- `bin/acg-up`: resilient DB password reconciliation — re-aligns Vault KV and PostgreSQL auth on every run
- `bin/acg-up`: reconcile order-service postgres password after sandbox seed
- `bin/acg-up`: sync vault-backed data-layer ExternalSecrets and MinIO on every run
- `scripts/etc/argocd/applicationsets/services-git.yaml`: add `ignoreDifferences` for `order-service-secrets` and `product-catalog-seed-script` labels

### Changed
- Pull lib-acg v0.3.0 subtree with `ACG_CLUSTER_TEMPLATE` env var support for CloudFormation template path
- `services/shopping-cart-*/kustomization.yaml`: move imagePullSecrets from per-app patches to `default` ServiceAccount in `shopping-cart-apps`
- `bin/acg-up`: extract shopping-cart bootstrap logic into `scripts/plugins/shopping_cart.sh`

### Added
- `bin/acg-up`: check sandbox TTL before provisioning and extend if below threshold
- `bin/acg-up`: patch CoreDNS NodeHosts instead of injecting a duplicate hosts block into CoreDNS Corefile
- `bin/acg-up`: generate cloudflared config from template and add keycloak to the Cloudflare tunnel
- `docs/bugs/` entries for OIDC issuer mismatch in product-catalog and payment services

## [1.4.8] - 2026-05-19

### Fixed
- `scripts/plugins/vault.sh`: register cleanup traps immediately after mktemp to prevent temp file leaks on error paths
- `scripts/lib/acg/playwright/acg_extend.js`: disconnect CDP browser connection on exit to prevent WebSocket hang and node process leak
- `bin/acg-up`: set Keycloak frontendUrl to Cloudflare public domain after realm import (fixes redirect loops from non-public domain)
- `bin/acg-up`: replace trycloudflare quick tunnels with named Cloudflare tunnel for stable public URLs across cluster restarts
- `bin/acg-up`: correct realm JSON path from identity/config to identity/keycloak in import payload
- `bin/acg-refresh`: restart Cloudflare tunnel on refresh to clear stale tunnel routes

### Changed
- `bin/acg-refresh`: drop unused SCRIPT_DIR variable

### Added
- `bin/get-keycloak-password`: new script to query Keycloak SSO user passwords from Vault

## [1.4.5] - 2026-05-10

### Added
- ACG AWS sandbox provisioning (`acg_provision`, `acg_extend`, `acg_teardown`)
- LoadBalancer ingress for ArgoCD, Keycloak, Jenkins
- Plugin architecture with lazy loading

### Fixed
- Vault PKI bootstrap on cluster up

## [1.4.0] - 2026-05-01

### Added
- Initial release
### Fixed
- Restore operator SSH host aliases from a protected config fragment before hub data export and
  cluster bring-up, with timestamped config backups.

- Dispatch metrics now roll up Claude Code transcript usage incrementally, report API-equivalent costs and token coverage, and show approximate per-spec Claude attribution plus daily tokens in Grafana. Shipped Claude rates are intentionally null pending confirmation.
