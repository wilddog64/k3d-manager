# t-rex waiting page, child B1: facts per repo (version, CI, runs on, promote state)

**Status:** LIVE-VERIFIED — 2026-12-18, `6fee068b` (Luna, verified by Claude: 27 tests, 11 of 11 mutants red, full pytest at land, CI 7/7 on `17663b63`; B1-E2: six of six repos match, `docs/captures/2026-12-18-trex-child-b-sources/b1-live-comparison.md`); spec rev 5; two Neon reviews folded in (`docs/reviews/2026-12-18-trex-page-child-b1-neon.md`, `docs/reviews/2026-12-18-trex-page-child-b1-rev3-neon.md`); both policy questions answered; intents approved
**Parent:** `docs/plans/t-rex-waiting-page.md` (enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna via `bin/k3dm-codex-dispatch`
**Risk:** low (read-only; one new cache file)
**Proof of outside behaviour:** `docs/captures/2026-12-18-trex-child-b-sources/README.md`
**Prior art:** exact-slug scan of `docs/bugs` and `docs/issues` for trex: pane and refresh bugs only, none related; similarity search unavailable (Keychain locked in this shell)
**Intent approved:** operator, 2026-12-18
**Intent approval words:** "approved" (reply to B1-E1 and B1-E2, 2026-12-18)

## Before You Start

Read `memory-bank/activeContext.md`, then `bin/k3dm-trex-source` (the paper-cut job is the pattern to follow),
`scripts/lib/waiting_queue.py` (`_parse_check_pages`), `scripts/lib/chat_questions.py` (`clean`, lock and write),
`scripts/lib/hermes/pr_checks.py`, `scripts/etc/projects.list`, `scripts/tests/bin/test_trex_source.py`.

## Goal

`bin/k3dm-trex-source` adds one top-level key, `projects`, to its `t-rex/v1` document. t-rex v0.0.1 ignores unknown
top-level keys (`docs/source-protocol.md`, "Forward compatible"). `items` does not change.

## Data

One entry per line of `scripts/etc/projects.list`, in that order:

```json
{"name":"tw-stock-demo","version":"v0.0.21","released":"v0.0.4","head":"<40 hex>",
 "ci":{"state":"passed","passed":1,"total":1},
 "places":[{"place":"kgi-vm","commit":"<40 hex>","ahead":0,"checked_ts":1797645535}],
 "promote":{"state":"nothing","ahead":0,"checks":[{"name":"ci","result":"pass","detail":"1 check passed"}]},
 "checked_ts":1797645535}
```

- `version`: the newest version branch on origin that is newer than the newest release tag; else that tag; else null.
  `released`: the newest tag or null. Branches: `^refs/heads/k3d-manager-v(\d+)\.(\d+)\.(\d+)$` for scheme `branch`,
  `^refs/heads/v(\d+)\.(\d+)\.(\d+)$` for `tag`; tags for both: `^refs/tags/v(\d+)\.(\d+)\.(\d+)$`, so `^{}` lines do not
  match. Compare as numbers.
- `head`: the commit of that unreleased version branch; when `version` is a tag or null, the commit of the default branch
  (fifth field of `projects.list`), also when an older version branch still exists; when that is missing, null.
- Local paths: `~` is expanded, a relative path is taken from the k3d-manager repo root, never from the current directory.
- `checked_ts`: the time of the remote read the values come from, not the time of this run; null when nothing was read.
- Version, commits and CI all come from the local clone's own `origin` (must be a `github.com` address with a valid
  `owner/name`), not from the third field of `projects.list`: hoverfocus is developed in a private repository and that field
  names the public one. The address is never put in the output. No clone or another host: `unknown`.
- `ci`: asked by full commit, never by branch name. Do NOT call `pr_checks.overall()`: it returns "success" for a cancelled
  check. The newest run counts for each name. `success`, `skipped`, `neutral` pass; states in `pr_checks.RUNNING` run;
  anything else, also `cancelled` and null, fails. Order: `failed`, then `running`, then `passed`; `none` for zero checks.
  For `unknown`, `passed` and `total` are null.
- `places`: from `scripts/etc/project-places.list`, `name|place|kind`, at most one line per repo. Kind `hub-ref`:
  `refs/heads/deploy/hub` from the same `ls-remote` answer; kind `demo-host`: the deploy record (see "Policy answer"). A repo
  without a line has `[]`. `ahead` is `git rev-list --count <commit>..<head>` in the local clone, and 0 **only when
  `commit` equals `head`**. A count of 0 with two different commits means the place is not on this line of work: `ahead` null.
- `promote.state`, first match wins: places list invalid: `unknown`; `head` null: `unknown`; no place: `not_used`; `commit` or
  `ahead` null, with different commits: `unknown`; `commit` equals `head`: `nothing`; a check fails: `not_ready`; a check is
  unknown: `unknown`; else `ready`. `ci` is `unknown` when `head` is null.
- Missing, unreadable or malformed places list (wrong field count, unknown kind, unknown repo, second line for a repo):
  `promote` is `unknown` for every repo, never `not_used`.
- Checks, always these three:
  - `ci`: passed on `head`; `none` is a fail ("no CI"); `running` is a fail ("still running").
  - `dispatches`: read `ledger.jsonl` directly (`bin/k3dm-codex-dispatch open` answers `[]` when the ledger is missing). Open
    means a `start` without `land`, `abandon` or `close`; project = first `project` value, else `k3d-manager`; role = last
    `role` of a `start` or `link`. Exited: among the events `start`, `resume`, `codex_exit`, `agent_exit` the last one is
    `codex_exit` or `agent_exit`; other events, such as `codex_usage` after the exit, do not count. A build that has exited
    without landing fails the check. A build still
    running does not fail it (operator, below); `detail` says "1 task still running". Roles `review` and `verify` do not count.
    Missing or unreadable ledger, or a line that is not a JSON object: `unknown`.
  - `bugs`: files directly in `docs/bugs`, not in folders below it. Fails when an open bug is P0 or P1. Priority is the first
    value only, `^\*\*Priority:\*\*\s*\**(P[0-3])\b`: "P2 (was P1)" is P2. Open means the Status value starts with `OPEN` or `REOPENED`. An open bug
    without a readable Priority fails too. No Status line: ignored when the file name's date is before 2026-11-01, else
    counted as open. `docs/bugs` missing or empty, or a file that cannot be read: `unknown`.
- A bug belongs to every repo of `projects.list` named, as a whole word, in a line that
  matches `^\*\*(?:Repo(?:s|sitory)?|Project)(?:\b|[: (/-])`; `**Reported by:**` does not match. Without one: the
  repo whose name, followed by `-` or the end, the file name starts with after its date (`tw-stock` and `trex` also count for `tw-stock-demo` and
  `t-rex`). Else k3d-manager. So `...-k3dm-trex-source-...` stays with k3d-manager.
- `K3DM_PROJECTS_LIST` and `K3DM_WORKTREE_ROOT` are honoured as in `waiting_queue.py`.
- `scripts/etc/project-places.list`, complete content:

```
# name|place|kind
k3d-manager|hub|hub-ref
tw-stock-demo|kgi-vm|demo-host
```

## Change

1. New `scripts/lib/trex_projects.py` (stdlib plus `chat_questions.clean` and `pr_checks`): one function per fact, each
   taking its command runner and the time as arguments.
2. New `bin/k3dm-trex-projects [--offline]` (Python 3, executable, `sys.dont_write_bytecode = True`): prints the array.
   Repos are read in parallel, within 15 s in all. The `demo-host` place is read beside them. Each child process gets the smaller of 12 s (14 s for that place) and the time left, and runs in
   its own session; at the limit its whole process group is killed and waited for, so no thread or child outlives the
   command. What was not read is `unknown` or null. `--offline`: cache only, starts no network process.
3. Cache `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/trex/projects.json`, mode 0600, directory 0700, replaced
   atomically. **One reader at a time:** take `flock` on `projects.lock` beside it (mode 0600, never
   replaced or deleted), without waiting, for the whole refresh; if another run holds it, use the
   cache as it is and start no network process. The cache holds remote answers only (refs, CI, place commit) with their
   time; `ahead`, checks and promote state are computed on every run. Valid when `0 <= now - time <= limit`: 300 s for a good
   repo read, 60 s for a failed one, 600 s for a `demo-host` place, good or failed. Refs and CI have
   separate times; a `hub-ref` place belongs to the refs. **A CI answer is stored with its commit and used only when that commit
   is the present `head`;** after a new `head` it is read again at once. Only the main thread writes the cache. The `demo-host`
   attempt time is written **before** ssh starts, so a killed run still counts. An older value is never shown.
4. Clones are used by people and workers. If `git cat-file -e <commit>^{commit}` fails, fetch only that commit, and
   only in a run that holds the lock and has just read that repo or place from the network. In every other run (`--offline`,
   lock held by another, cache still valid) there is no fetch and `ahead` is null:
   `git -c gc.auto=0 -c maintenance.auto=0 fetch --quiet --no-tags --no-write-fetch-head --refmap= origin <commit>`. It adds
   objects; no branch, tag, remote-tracking ref, index or working file changes. All git calls: standard input closed,
   `GIT_TERMINAL_PROMPT=0`, `GIT_OPTIONAL_LOCKS=0`, `SSH_ASKPASS_REQUIRE=never`, and, when neither `GIT_SSH_COMMAND` nor
   `core.sshCommand` is set, `GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=10"`.
5. `bin/k3dm-trex-source`: run `bin/k3dm-trex-projects` in the existing pool with a 20 s limit, only when the file exists.
   File missing: `"projects":[]`. Command failed: `"projects":[]` and one item `source-error/projects`, as for the other
   sources. `--offline` is passed on. `max_workers` counts every command that runs.
6. Every string goes through `clean`. Commits must match `^[0-9a-f]{40}$`. Commands are argument lists, no shell; error
   output is never passed on.
7. `docs/howto/operator-waiting-queue.md`: section "Facts per repo".

## Acceptance

```yaml
must:
  - id: B1-M1
    text: each repo in projects.list has exactly one entry with the keys above
  - id: B1-M2
    text: a second run within 300 s of a good read starts no network process, and the kgi-vm is contacted at most once in 600 s, also after a failure, a kill or two runs at once
must_not:
  - id: B1-N1
    text: any unreadable fact leads to promote state ready or nothing
    red_on_prefix: test 4 and 5 red on pre-fix (no module); mutant M-a (unknown counts as pass) red on 4; M-b (failed count gives 0) red on 5; M-g (count 0 is enough for nothing) red on 5; M-h (missing ledger passes) red on 8
  - id: B1-N2
    text: a commit with zero checks is reported as passed, or a commit is shown with the CI result of another commit
    red_on_prefix: mutants M-c (zero checks is passed) and M-i (use pr_checks.overall) red on 2; mutant M-k (CI cache without its commit) red on 9
  - id: B1-N4
    text: CI or version is read from a repository other than the clone's origin
    red_on_prefix: mutant M-d (use the third field of projects.list) red on 3
  - id: B1-N5
    text: reading the facts changes a ref, the index or a working file in any clone
    red_on_prefix: mutant M-f (plain git fetch origin) red on 13; for B1-M2, mutant M-j (write the place time after ssh) red on 15
  - id: B1-N3
    text: items or their ids change because of this child
    red_on_prefix: invariant guarded by test 11; mutant M-e (facts also added as items) red on 11
evidence:
  - id: B1-E1
    kind: offline
    command: by Claude - pytest on both files, make lint-python; pre-fix red; mutants M-a..M-k applied (count==1), each red on its named test
    proves: [B1-M1, B1-M2, B1-N1, B1-N2, B1-N3, B1-N4, B1-N5]
    intent: With fake answers for every source, the tool says "ready" only when all three checks are known to be good.
  - id: B1-E2
    kind: live
    command: by Claude on m4 - run bin/k3dm-trex-source and compare each repo with gh, git ls-remote and the deploy record
    proves: [B1-M1]
    intent: On m4 the list shows the real version and CI result of all six repos, and what runs on the hub and the kgi-vm, matching what GitHub and the kgi-vm themselves say.
```

## Tests (new `scripts/tests/bin/test_trex_projects.py`; scratch `HOME` and `XDG_STATE_HOME`, asserted first)

1. `test_version_is_newest_unreleased_branch` — v0.0.9 and v0.0.21: picks v0.0.21; branch older than the tag: the tag;
   neither: null; `^{}` lines ignored; default branch missing: head null, `ci` and `promote` unknown, also
   without a place; an old version branch beside a newer tag: head is the default branch.
2. `test_ci_states` — passed, running, failed, failed plus running (failed), cancelled alone (failed), zero checks, command
   error (counts null), two runs of one name.
3. `test_ci_asked_by_commit_at_clone_origin` — the recorded arguments hold the 40 hex commit and the clone's `owner/name`,
   where `projects.list` names another one; no branch name; the address is not in the output; another host gives `unknown`.
4. `test_promote_ready_needs_three_passes` — all pass: `ready` (the control); each check failing alone: `not_ready`; each unknown alone: `unknown`.
5. `test_unreadable_place_is_unknown` — no commit, a bad commit, a failed count, and a place ahead of head (count 0, commits differ): `unknown`, `ahead` null.
6. `test_nothing_and_not_used` — commit equals head; repo without a place; places list missing, unknown kind, two lines for one repo: `unknown`.
7. `test_bug_belongs_to_repo` — header names a repo; file name starts with tw-stock; `k3dm-trex` stays with k3d-manager; a
   P2 "(was P1)"; a landed P1; a `**Reported by:**` line naming t-rex; REOPENED P1; open without Priority; closed without Priority; no Status, old and new; empty directory.
8. `test_finished_dispatch_blocks_only_its_repo` — a build exited, a build exited with `codex_usage` after it, a build resumed after its exit (running), a
   build running, a review exited, a closed task; ledger missing; a damaged line; the line `null`.
9. `test_cache_limits_calls` — calls counted at 0, 299 and 301 s; after a failed repo read at 59 and 61 s; places at 599 and
   601 s, good and failed; refs good but CI failed; a hub ref follows the refs; a time in the future is not used; a new head at 301 s recomputes `ahead` from the cached place;
   the ssh arguments equal the fixed command.
10. `test_cache_modes_and_damaged_file` — 0600 and 0700; a damaged cache is read again, no traceback.
11. `test_source_document_keeps_items` — in `test_trex_source.py`: same `items` with and without facts; a failing helper gives `[]` and one error item; `--offline` reaches the helper.
12. `test_offline_starts_no_process` — empty cache: everything unknown; filled cache: its values; filled cache with a
    commit the clone lacks: `ahead` null; no network process in any case. Run from another current directory.
13. `test_clone_is_not_changed` — real scratch repos, no network, the clone a linked worktree; origin (with
    `uploadpack.allowReachableSHA1InWant=true`) has newer commits and the place is on one that is not a branch tip: `ahead`
    is right, while `git for-each-ref`, `git status --porcelain`, the index bytes and the absence of the file at
    `git rev-parse --git-path FETCH_HEAD` stay the same.
14. `test_slow_repo_does_not_hide_the_others` — a real child that sleeps, with a grandchild, and a shortened limit: that
    repo is unknown, the others complete, the command ends in time, neither process is left.
15. `test_place_is_asked_once` — fake ssh that counts: the command is killed during ssh, then run again: one call; two
    runs at once: one call.

## Files

`scripts/lib/trex_projects.py`, `bin/k3dm-trex-projects`, `scripts/etc/project-places.list`, `bin/k3dm-trex-source`,
`docs/howto/operator-waiting-queue.md`, `scripts/tests/bin/test_trex_projects.py`, `scripts/tests/bin/test_trex_source.py`.

## Contract readers

- `projects.list` (five fields, unchanged): read by `bin/k3dm-vectordb-metrics:1379`, `bin/k3dm-codex-dispatch:15,39`,
  `scripts/lib/waiting_queue.py:155`.
- `bin/k3dm-trex-source` output: read by t-rex through `~/.config/t-rex/sources.json` (30 s interval, 60 s limit).
- `deploy/hub`: read only. Written by `bin/k3dm-hub-promote`, unchanged.
- ConfigMap `demo-host-deploys`: read only. Written by tw-stock-demo `deploy/demo-host/deploy.sh:32`, unchanged.

## Policy answer (operator, 2026-12-18)

Asked: may m4 read the installed tw-stock version from the kgi-vm by itself, at most every 10 minutes while t-rex runs (A),
or should each install add a tag on GitHub (B)? Answer: "A".

So kind `demo-host` runs exactly one command, at most once in 600 s, also after a failure:
`ssh -o BatchMode=yes -o ConnectTimeout=10 kgi-vm` with the fixed remote text
`KUBECONFIG=$HOME/.kube/config kubectl -n stock-demo get configmap demo-host-deploys -o jsonpath={.data.current}`.
Only standard output is read (k3s writes warnings to standard error). No other command, no write, no retry.

## Rules

- `make lint-python`; pytest on the two test files; `_agent_audit` as AGENTS.md requires. LF endings. Existing tests in
  `test_trex_source.py` keep their assertions: their scratch repo has no `bin/k3dm-trex-projects`.
- Write all 15 tests, with these names.

## Definition of Done

- [ ] Changes 1-7, 15 tests, both files green, lint and audit clean; changes left in the working tree; every changed file
      listed. (Coordinator's commit message: `feat(trex): version, CI, place and promote state per repo`.)

Second answer (operator, 2026-12-18). Asked: may the page say "ready to promote" while a worker is still building something for
that repo? Answer: "yes". The running task is shown beside it ("1 task still running").

## What NOT to Do

- Do NOT update `memory-bank/`, commit, push or create a PR; do NOT skip hooks.
- Do NOT read the Keychain, call ArgoCD, or write anything to a place.
- Do NOT modify files outside the Files list.

## Review history

- rev 1, rev 2 (Claude, 2026-12-18): rev 2 adds the operator's answer, a separate optional command, fetch rules and mutants.
- rev 3 (Claude, 2026-12-18): Neon (NOT READY, 6 blocking) folded in: `nothing` needs equal commits; only remote answers are
  cached; one reader at a time and the time written before ssh; own CI rule; missing inputs are `unknown`; safer fetch.
- rev 4 (Claude, 2026-12-18): second Neon review (NOT READY, 5 blocking) folded in: separate lock file, one cache writer, when a
  fetch is allowed, what "exited" means, order of promote states, exact header and priority patterns.
- rev 5 (Claude, 2026-12-18): found while verifying round 1, a gap in this spec: a cached CI result was used for a newer commit, which
  showed a failed commit as `ready`. CI is now tied to its commit.
