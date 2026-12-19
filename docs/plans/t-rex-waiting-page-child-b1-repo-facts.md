# t-rex waiting page, child B1: facts per repo (version, CI, runs on, promote state)

**Status:** DRAFT rev 2 — 2026-12-18 (Claude); operator question answered; Neon review, then intents
**Parent:** `docs/plans/t-rex-waiting-page.md` (enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna via `bin/k3dm-codex-dispatch`
**Risk:** low (read-only; one new cache file)
**Proof of outside behaviour:** `docs/captures/2026-12-18-trex-child-b-sources/README.md`
**Prior art:** exact-slug scan of `docs/bugs` and `docs/issues` for trex: pane and refresh bugs only, none related; similarity search unavailable (Keychain locked in this shell)
**Intent approved:** pending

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

- `version`: the newest version branch on origin (`k3d-manager-vX.Y.Z` for scheme `branch`, `vX.Y.Z` for `tag`) that is
  newer than the newest release tag; else that tag; else null. `released`: the newest tag or null. Compare as numbers.
- `head`: the commit of that branch; when there is none, the head of the default branch.
- Version, commits and CI all come from the local clone's own `origin` (must be a `github.com` address with a valid
  `owner/name`), not from the third field of `projects.list`: hoverfocus is developed in a private repository and that field
  names the public one. The address is never put in the output. No clone or another host: `unknown`.
- `ci.state`: `passed`, `running`, `failed`, `none` (no checks) or `unknown`. Asked by full commit, never by branch name.
  `success`, `skipped` and `neutral` pass; any other finished result, also `cancelled`, is `failed`; the newest run counts for each name.
- `places`: from the new file `scripts/etc/project-places.list`, `name|place|kind`. Kind `hub-ref` reads
  `refs/heads/deploy/hub` on origin; kind `demo-host` reads the deploy record (see "Policy answer"). A repo without a
  line has `[]`. `ahead` is `git rev-list --count <commit>..<head>` in the local clone after a fetch; `commit` or `ahead`
  that cannot be read is null, never 0.
- `promote.state`: no place: `not_used`. Commit, head or `ahead` unknown: `unknown`. `ahead` 0: `nothing`. Otherwise
  `ready` only when all checks are `pass`, `unknown` when one is `unknown` and none fails, else `not_ready`.
- Checks, always these three: `ci` (passed on `head`; `none` is a fail, "no CI"); `dispatches` (none of the repo's
  dispatches has exited without being landed; review and verify roles do not count); `bugs` (no bug doc whose Status starts
  with `OPEN` and whose Priority is P0 or P1).
- A bug belongs to the repo whose name is in its file name (`tw-stock` and `trex` also count for `tw-stock-demo` and
  `t-rex`), else to k3d-manager. A doc without a readable Priority counts as a fail there: never silently ready.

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
   Repos are read in parallel. After 15 s it prints what it has; a fact not read by then is `unknown` or null. Each child
   process has its own limit of at most 12 s. `--offline`: cache only, starts no process.
3. Cache `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/trex/projects.json`, mode 0600, directory 0700, replaced
   atomically under `flock`. A good repo read is used for 300 s, a failed one for 60 s, a place (good or failed) for 600 s.
   Older values are never shown. Bugs and dispatches are local and read every time, never cached.
4. Clones are used by people and workers. If a needed commit is missing (`git cat-file -e`), fetch only that commit:
   `git fetch --quiet --no-tags --no-write-fetch-head --refmap= origin <commit>`. No branch, tag, remote-tracking ref,
   index or file changes. All git calls run with `GIT_TERMINAL_PROMPT=0` and `GIT_OPTIONAL_LOCKS=0`.
5. `bin/k3dm-trex-source`: run `bin/k3dm-trex-projects` in the existing pool with a 20 s limit, only when the file exists.
   File missing: `"projects":[]`. Command failed: `"projects":[]` and one item `source-error/projects`, as for the other
   sources. `--offline` is passed on.
6. Every string goes through `clean`. Commits must match `^[0-9a-f]{40}$`. Commands are argument lists, no shell; error
   output is never passed on.
7. `docs/howto/operator-waiting-queue.md`: section "Facts per repo".

## Acceptance

```yaml
must:
  - id: B1-M1
    text: each repo in projects.list has exactly one entry with the keys above
  - id: B1-M2
    text: a second run within 300 s starts no git, gh or ssh process
must_not:
  - id: B1-N1
    text: any unreadable fact leads to promote state ready or nothing
    red_on_prefix: test 4 and 5 red on pre-fix (no module); mutant M-a (unknown counts as pass) red on 4; M-b (failed count gives 0) red on 5
  - id: B1-N2
    text: a commit with zero checks is reported as passed
    red_on_prefix: mutant M-c (zero checks is passed) red on 2
  - id: B1-N4
    text: CI or version is read from a repository other than the clone's origin
    red_on_prefix: mutant M-d (use the third field of projects.list) red on 3
  - id: B1-N5
    text: reading the facts changes a ref, the index or a file in any clone
    red_on_prefix: mutant M-f (plain git fetch origin) red on 13
  - id: B1-N3
    text: items or their ids change because of this child
    red_on_prefix: invariant guarded by test 11; mutant M-e (facts also added as items) red on 11
evidence:
  - id: B1-E1
    kind: offline
    command: by Claude - pytest on both files, make lint-python; pre-fix red; mutants M-a..M-f applied (count==1), each red on its named test
    proves: [B1-M1, B1-M2, B1-N1, B1-N2, B1-N3, B1-N4, B1-N5]
    intent: With fake answers for every source, the tool says "ready" only when all three checks are known to be good.
  - id: B1-E2
    kind: live
    command: by Claude on m4 - run bin/k3dm-trex-source and compare each repo with gh, git ls-remote and the deploy record
    proves: [B1-M1]
    intent: On m4 the list shows the real version, CI result and running commit of all six repos, matching what GitHub and the places themselves say.
```

## Tests (new `scripts/tests/bin/test_trex_projects.py`; scratch `HOME` and `XDG_STATE_HOME`, asserted first)

1. `test_version_is_newest_unreleased_branch` — v0.0.9 and v0.0.21: picks v0.0.21; branch older than the tag: the tag; neither: null.
2. `test_ci_states` — passed, running, failed, cancelled, zero checks, command error, two runs of one name.
3. `test_ci_asked_by_commit_at_clone_origin` — the recorded arguments hold the 40 hex commit and the clone's `owner/name`, where `projects.list` names another one; no branch name; the address is not in the output; another host gives `unknown`.
4. `test_promote_ready_needs_three_passes` — all pass: `ready` (the control); each check failing alone: `not_ready`; each unknown alone: `unknown`.
5. `test_unreadable_place_is_unknown` — no commit, a bad commit, a failed count: `unknown`, `ahead` null.
6. `test_nothing_and_not_used` — ahead 0; repo without a place.
7. `test_bug_belongs_to_repo` — a tw-stock P1, a k3d-manager P1, a P2, a closed P1, an open doc without Priority.
8. `test_finished_dispatch_blocks_only_its_repo` — a build exited, a review exited.
9. `test_cache_limits_calls` — calls counted at 0 s, 299 s, 301 s and, for places, 601 s; failed read does not reuse the old value; a failed place read is not tried again before 600 s; the ssh arguments equal the fixed command.
10. `test_cache_modes_and_damaged_file` — 0600 and 0700; a damaged cache is read again, no traceback.
11. `test_source_document_keeps_items` — in `test_trex_source.py`: same `items` with and without facts; a failing helper gives `[]` and one error item.
12. `test_offline_starts_no_process` — empty cache: everything unknown, no process; filled cache: its values.
13. `test_clone_is_not_changed` — real scratch repos, no network: origin has a newer commit; `ahead` is right, while
    `git for-each-ref`, `git status --porcelain`, the index bytes and the absence of `FETCH_HEAD` stay the same.
14. `test_slow_repo_does_not_hide_the_others` — one runner blocks past the limit (limit shortened by argument): that repo is unknown, the others are complete.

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
- Write all 14 tests, with these names.

## Definition of Done

- [ ] Changes 1-7, 14 tests, both files green, lint and audit clean; changes left in the working tree; every changed file
      listed. (Coordinator's commit message: `feat(trex): version, CI, place and promote state per repo`.)

## What NOT to Do

- Do NOT update `memory-bank/`, commit, push or create a PR; do NOT skip hooks.
- Do NOT read the Keychain, call ArgoCD, or write anything to a place.
- Do NOT modify files outside the Files list.

## Review history

- rev 1, rev 2 (Claude, 2026-12-18): rev 2 adds the operator's answer, a separate optional command, fetch rules and mutants.
