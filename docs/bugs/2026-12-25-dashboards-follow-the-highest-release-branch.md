# Bug: dashboards show v1.52.0 as the current release while v1.51.2 is still open

**Status:** LIVE-VERIFIED 2026-12-26 — `c82f02bb` on `k3d-manager-v1.51.2`, 2026-12-25 (Luna; Claude: 167 tests, 14 of 14 deliberate faults found); DB-E2 passed after the hub deploy. Spec rev 2 after Neon's blind review (READY WITH FIXES, all six findings taken in, `docs/reviews/2026-12-25-current-release-rule-spec-neon.md`)
**Live evidence:** 2026-12-26 · run v1512-db-e2 · env hub · scenario DB-E2 · commit e5c290d2 · proves fix
**Evidence file:** [`docs/assets/2026-12-26-current-release-live-db-e2.txt`](../assets/2026-12-26-current-release-live-db-e2.txt)
**Fix commit:** `c82f02bb` (branch `k3d-manager-v1.51.2`)
**Priority:** P2 (Neon, 2026-12-25)
**Introduced by:** pre-existing; visible since 2026-12-24, when `k3d-manager-v1.52.0` was cut beside the open `k3d-manager-v1.51.2`
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Approval:** operator, 2026-12-25: "yes" to "Shall I add this dashboard fix to v1.51.2, and merge v1.51.2 into v1.52.0 as the interim step?"
**Intent approval words:** standing approval, four points: code, tests and documents in one branch; no live system before the operator's own deploy; no new choice about access, secrets, money or data loss; repairs this recorded bug
**Intent approved:** standing approval, 2026-12-25
**Release:** v1.51.2
**Branch:** `k3d-manager-v1.51.2`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch start`; **Verifier:** Claude.
**Risk:** low
**Prior art:** `docs/bugs/2026-11-10-hermes-checkout-lag-compares-newest-release-not-deploy-hub.md` and `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md` read: same rule "newest branch", other results; similarity search not available on the m4 (login keychain locked for this session)

## Symptom

Operator, 2026-12-25: "why dashboard show v1.52.0 instead of v1.51.2?" Hub Prometheus on that day: `k3dm_bug_current_release_info{release="v1.52.0"}`, and every `k3dm_bug_info` has `branch="k3d-manager-v1.52.0"`.

## Cause

Hermes on the hub reads the bug and plan documents from the release branch with the highest number on GitHub (`bin/k3dm-hermes:845`, `:954`). The rule was right while only one release was open. Now two are open, and the lower one is the one that is worked on.

## Effect

- "Auto (current)" shows v1.52.0.
- A bug document that exists only on `k3d-manager-v1.51.2` is on no dashboard, also not under "Manual". The daily reminder for open P0 and P1 bugs reads the same branch, so a new P1 there gets no reminder.
- Two more places use the same rule: `scripts/lib/waiting_queue.py:61` (CI state in the list of things that wait) and `scripts/lib/promote_mover.py:172` (a remote promote from an older branch is refused; `make hub-deploy` on the hub is not affected).

## Change

**The rule.** Input: all release branches and release tags of GitHub, from one call: `git ls-remote --heads --tags origin 'k3d-manager-v*' 'v*'`. Only whole names count: `refs/heads/k3d-manager-vX.Y.Z` and `refs/tags/vX.Y.Z`; `^{}` lines and all others are ignored. Numbers are compared as numbers.

1. A branch is **open** when there is no tag of its number **and** its number is higher than the highest release tag. The second half keeps an old branch that was never released out of it.
2. At least one open branch: the current release is the **lowest** open one.
3. No open branch (between a release and the next cut): the highest branch whose number is **not lower than the highest release tag**. None of that kind (the released branch is deleted and the next one is not cut): no answer.
4. No release tag at all in the answer: as today, the highest branch; it does not count as open.

On the real data of 2026-12-25 (4 branches, 122 tags, highest tag v1.51.1) the rule gives v1.51.2.

1. **`scripts/lib/release_branches.py`** (new, standard library only): `LS_REMOTE_ARGS` (the arguments after `ls-remote`) and `current_release_branch(text) -> tuple[str, str, bool] | None`: name, commit, and whether it is open (`False` for rules 3 and 4); `None` when there is no answer. A line whose first field is not 40 lowercase hex digits is ignored. No subprocess in it.
2. **`bin/k3dm-hermes`**: `_newest_release_branch` becomes `_current_release_branch(current, env, lookup_failed=None)`. Same call form and same behaviour when the lookup fails or `current` has another form: it gives `current` back. An open branch wins, also when its number is lower than `current`. When the answer is not open (rules 3 and 4), it never goes lower than `current`, as today. No answer (`None`) with a good exit code of git: it gives `current` back and does not add to `lookup_failed`, as today. The variable `newest_branch` in `_refresh_index` gets the name `release_branch`. `K3DM_INDEX_REF` still wins over all.
3. **`scripts/lib/waiting_queue.py`**: `release_head()` without a branch uses the same function; `None` raises the `LookupError` of today. With a branch: no change.
4. **`docs/guides/vector-store.md`** (at `K3DM_INDEX_REF`) and **`docs/guides/grafana-dashboards/k3dm-bugs.md`** (at "Auto (current)", line 207): two or three lines with the rule.

**Seen after the deploy:** the search index follows the same branch, so documents that exist only on `k3d-manager-v1.52.0` leave the search until v1.51.2 is released.

## Acceptance

```yaml
must:
  - with two open release branches, Hermes and the waiting list use the lower one
  - after the tag of that release is set, both use the next branch without any change of a setting
must_not:
  - the rule chooses a branch below the highest release tag, also when the released branch is deleted
  - a failed lookup changes the branch that Hermes uses
  - K3DM_INDEX_REF loses against the rule
  - the remote promote accepts another branch than today
evidence:
  - id: DB-E1
    kind: offline
    proves: all of must and must_not
    intent: With v1.51.2 and v1.52.0 open, the dashboards and the waiting list follow v1.51.2; when v1.51.2 has its tag, they follow v1.52.0 by themselves.
  - id: DB-E2
    kind: live
    proves: the first must, on the hub, read by Claude after the operator's deploy
    intent: The Bug Tracking dashboard shows v1.51.2 in Auto, and the wrangler bug of 2026-12-25 is in its list.
interface:
  - release_branches.current_release_branch(text)
```

## Tests (each by this name)

`scripts/tests/bin/test_release_branches.py`, new; the text has the real form of `git ls-remote` (m4, 2026-12-25), with `^{}` lines:
`test_the_lowest_open_branch_wins`, `test_the_next_branch_follows_after_the_tag`, `test_an_old_branch_without_a_tag_is_not_chosen` (v1.50.1 without a tag, highest tag v1.51.1), `test_no_open_branch_gives_the_highest`, `test_a_deleted_release_branch_does_not_bring_an_old_one_back` (tags to v1.51.1, only `k3d-manager-v1.50.1` and `k3d-manager-v1.51.0` left: `None`), `test_no_tags_gives_the_highest` (and not open), `test_numbers_are_compared_as_numbers` (1.9.0, 1.10.0, 1.48.0), `test_other_names_are_ignored` (`k3d-manager-v1.51.2-fix`, `v0.0.2` as a branch, `v1.52.0-rc1`, `v1.52.0^{}` alone), `test_a_line_without_a_full_commit_is_ignored`, `test_nothing_gives_none`.
`test_hermes_checkout_lag.py`: `test_the_open_branch_wins_over_a_higher_current` `test_lookup_failure_keeps_current_with_two_open` and `test_no_answer_keeps_current_and_is_no_failure` (real repositories in `tmp_path` with tags).
`test_waiting_queue.py`: `test_release_head_takes_the_open_branch`.
`test_promote_mover.py`: `test_the_promote_mover_still_wants_the_highest_branch`, **always new**: tag `v1.51.1`, branches `k3d-manager-v1.51.2` and `k3d-manager-v1.52.0`; v1.51.2 is refused with `not_newest_branch`, `_branches()` gives v1.52.0. The tests there today have no release tag, so they would not see a change to the new rule. It is an invariant: green also on the old code.

**Existing tests that change:** `test_hermes_checkout_lag.py:177-179`, `:186`, `:210`, `:437` (the new name of the function; the expected values stay, because those repositories have no tags); `test_waiting_queue.py:65` (the arguments); `_make_cli_sandbox` there (`:329`) copies single files and must also copy `scripts/lib/release_branches.py`.

**Mutants (Claude):** highest in place of lowest; no comparison with the highest tag; text comparison; the peeled line counted as a tag of its own name; `current` wins over an open branch; a lookup failure gives another branch; rule 3 without its lower limit; `promote_mover.py` with the new rule.

## Files

| File | Change |
|---|---|
| `scripts/lib/release_branches.py` | new |
| `bin/k3dm-hermes` | 2 |
| `scripts/lib/waiting_queue.py` | 3 |
| `docs/guides/vector-store.md`, `docs/guides/grafana-dashboards/k3dm-bugs.md` | 4 |
| `scripts/tests/bin/test_release_branches.py` | new |
| `scripts/tests/bin/test_hermes_checkout_lag.py`, `scripts/tests/bin/test_waiting_queue.py` | as named above |
| `scripts/tests/bin/test_promote_mover.py` | one new test |

## Contract readers

- **`state["index_ref"]`** (writer: `bin/k3dm-hermes`): Hermes hands it as `K3DM_INDEX_REF` to `bin/k3dm-vectordb-status`, `bin/k3dm-vectordb-metrics:1416`, `:1417`, `scripts/bug-tally.py:198`. It also uses the ref itself: `scripts/index-docs.py --ref` (`:1012`), the retrieval probe (`:1047`), and through `state["index_fetched"]["ref"]` (`:968`) the reminder for urgent bugs (`:1267`). They take the name as it is; no change. `scripts/lib/webhook/bug_count.py:119` reads `K3DM_INDEX_REF` from the environment of the webhook, not from Hermes; no change.
- **`k3dm_bug_current_release_info`** (writer: `bin/k3dm-vectordb-metrics:1184`, from the same ref): `scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml`. No change.
- **"Highest branch" elsewhere:** `scripts/lib/promote_mover.py:172` (stays, a security rule with its own decision), `bin/k3dm-hub-promote:316` (newest by date, only when the checkout is on no release branch; stays), `scripts/lib/trex_projects.py:122` (the branch shown for a project; stays), `bin/k3dm-hub-sync:134` (stays).

## What NOT to do

- No new setting and no environment variable. No change of a dashboard or of `promote_mover.py`.
