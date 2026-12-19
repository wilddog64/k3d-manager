# t-rex waiting page, child B1: facts per repo (version, CI, runs on, promote state)

**Status:** DRAFT rev 1 — 2026-12-18 (Claude); one open question, then Neon review and intents
**Parent:** `docs/plans/t-rex-waiting-page.md` (enabling work; no release slot)
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`; base = that branch's head
**Worker:** Luna via `bin/k3dm-codex-dispatch`
**Risk:** low (read-only; one new cache file)
**Proof of outside behaviour:** `docs/captures/2026-12-18-trex-child-b-sources/README.md`
**Intent approved:** pending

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
  `refs/heads/deploy/hub` on origin; kind `demo-host` reads the deploy record (see the open question). A repo without a
  line has `[]`. `ahead` is `git rev-list --count <commit>..<head>` in the local clone after a fetch; `commit` or `ahead`
  that cannot be read is null, never 0.
- `promote.state`: no place: `not_used`. Commit, head or `ahead` unknown: `unknown`. `ahead` 0: `nothing`. Otherwise
  `ready` only when all checks are `pass`, `unknown` when one is `unknown` and none fails, else `not_ready`.
- Checks, always these three: `ci` (passed on `head`; `none` is a fail, "no CI"); `dispatches` (none of the repo's
  dispatches has exited without being landed; review and verify roles do not count); `bugs` (no bug doc whose Status starts
  with `OPEN` and whose Priority is P0 or P1).
- A bug belongs to the repo whose name is in its file name (`tw-stock` and `trex` also count for `tw-stock-demo` and
  `t-rex`), else to k3d-manager. A doc without a readable Priority counts as a fail there: never silently ready.

## Change

1. New `scripts/lib/trex_projects.py` (stdlib): one function per fact, each taking its command runner as an argument.
2. Cache `${XDG_STATE_HOME:-$HOME/.local/state}/k3d-manager/trex/projects.json`, mode 0600, directory 0700, written by
   replace under `flock`. A repo is read again after 300 s, a place after 600 s, so a 30 s refresh makes no extra calls.
   When a read fails, the fact is `unknown` or null; an old value is never shown as current.
3. `bin/k3dm-trex-source`: run it as one more job in the existing pool, 20 s limit. On failure the document has
   `"projects":[]` and one item `source-error/projects`. With `--offline`: cache only, no network.
4. Every string goes through `chat_questions.clean`. Commits must match `^[0-9a-f]{40}$`. Commands are argument lists, no
   shell; no error output is passed on.
5. `docs/howto/operator-waiting-queue.md`: section "Facts per repo".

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
  - id: B1-N2
    text: a commit with zero checks is reported as passed
  - id: B1-N4
    text: CI or version is read from a repository other than the clone's origin
  - id: B1-N3
    text: items or their ids change because of this child
evidence:
  - id: B1-E1
    mode: offline
    proves: [B1-M1, B1-M2, B1-N1, B1-N2, B1-N3, B1-N4]
    intent: With fake answers for every source, the tool says "ready" only when all three checks are known to be good.
  - id: B1-E2
    mode: live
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
9. `test_cache_limits_calls` — calls counted at 0 s, 299 s, 301 s and, for places, 601 s; failed read does not reuse the old value.
10. `test_cache_modes_and_damaged_file` — 0600 and 0700; a damaged cache is read again, no traceback.
11. `test_source_document_keeps_items` — in `test_trex_source.py`: same `items` with and without facts; a failing helper gives `[]` and one error item.
12. `test_offline_starts_no_process` — in `test_trex_source.py`.

## Files

`scripts/lib/trex_projects.py`, `scripts/etc/project-places.list`, `bin/k3dm-trex-source`,
`docs/howto/operator-waiting-queue.md`, `scripts/tests/bin/test_trex_projects.py`, `scripts/tests/bin/test_trex_source.py`.

## Contract readers

- `projects.list` (five fields, unchanged): read by `bin/k3dm-vectordb-metrics:1379`, `bin/k3dm-codex-dispatch:15,39`,
  `scripts/lib/waiting_queue.py:155`.
- `bin/k3dm-trex-source` output: read by t-rex through `~/.config/t-rex/sources.json` (30 s interval, 60 s limit).
- `deploy/hub`: read only. Written by `bin/k3dm-hub-promote`, unchanged.
- ConfigMap `demo-host-deploys`: read only. Written by tw-stock-demo `deploy/demo-host/deploy.sh:32`, unchanged.

## Open question (operator)

May m4 read the deploy record on the kgi-vm by itself, at most every 10 minutes while t-rex runs? It is one `kubectl get`
over ssh with the existing deployer identity, on the friend's machine. Recommended: yes. Otherwise tw-stock-demo shows "unknown".

## What NOT to Do

- Do NOT update `memory-bank/`, commit, push or create a PR; do NOT skip hooks.
- Do NOT read the Keychain, call ArgoCD, or write anything to a place.
- Do NOT modify files outside the Files list.
