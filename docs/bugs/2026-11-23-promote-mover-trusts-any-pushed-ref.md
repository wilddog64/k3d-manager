# Bug: promote mover: any pushed branch or tag can block promotes; all-skipped checks count as green

**Status:** OPEN — fix spec written 2026-12-01 (rev 1, below); blind review (Fable + Neon) and intents pending
**Priority:** P3
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — Any collaborator with push access can DoS promotions via high-version branches or spoofed witness tags, and all-skipped check runs are treated as green
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation"); was: next-minor → v1.47.0 candidate at the next /release-groom (operator, 2026-11-25); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** v1.45.0 plan 2d (deploy-ref mover)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-25
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (vector store unavailable: cluster context missing); grep of docs/bugs for the key terms found no match
**Detected by:** v1.45.0 red-team gate, 2026-11-22, on `7dfb7238` — see [docs/issues/2026-11-23-v1.45.0-red-team.md](../issues/2026-11-23-v1.45.0-red-team.md)
**Severity:** denial of service on promotion and audit gaps; no unapproved move of `deploy/hub` found.
**Findings:** Astra 4, Astra 6, Fable 4, Fable 5, Fable 6. Claude: 4 and 6 confirmed, 5 plausible, P3.
**Approval:** operator, 2026-12-01: "go with your suggestion" (wave 1 of the 16 carried v1.47.0 bugs; Fable + Neon spec review)
**Intent approved:** pending
**Worker:** Luna
**Component:** `scripts/lib/promote_mover.py` (root promote daemon's mover; installed as a root-owned copy by `bin/k3dm-promote-authority`)

## What is wrong (`scripts/lib/promote_mover.py`)

- `:122-155` fetches `+refs/heads/*` into the root daemon's mirror; `:13,301`: a pushed `k3d-manager-v999.0.0` becomes "newest",
  so every legitimate promote refuses `not_newest_branch`.
- `:178` treats `neutral` and `skipped` as success: an all-skipped check set is "green" (an approval is still required).
- `:182-208`: any annotated `hub-promote/*` tag with `approval: <id>` counts as a witness; the tagger is not checked, so a pushed tag
  burns the approval (`already_spent`) or causes `witness_conflict`.
- `:335` push then `:345` marker: a crash between them leaves `deploy/hub` moved with no witness tag and the approval unspent.

## Fix direction

Ruleset on `k3d-manager-v*` and `hub-promote/*`; narrow the refspec; all-skipped = `none`; match the daemon's own tag object or
authority tagger; pending marker before the push; `errors="replace"` in `subprocess.run`.

## Fix spec — rev 1 (Claude, 2026-12-01)

### What the code does now (re-read 2026-12-01, `promote_mover.py` unchanged since `0c27b830`, v1.45.0)

| Finding | Current lines | What happens |
|---|---|---|
| R5 all heads fetched | `:122-125` (`_fetch`), `:127-131` (`prime`), `:142-159` (`_branches`), `:299-301` | `+refs/heads/*` lands every pushed branch in the root daemon's mirror. A pushed `k3d-manager-v999.0.0` is "newest", so every real promote is refused `not_newest_branch` with the message "`<branch>` is not the newest release branch", which does not say which branch won. |
| R6 no-success set is green | `:170-180` (`_check`) | `neutral` and `skipped` count as success, so a set with no `success` at all is `green`. An approval is still required. |
| R7 any witness counts | `:182-213` (`_witnesses`, `_block_witness`), used at `:292`, `:322`, `:405-407` | Any annotated `hub-promote/*` tag whose message has `approval: <id>` spends the id (`already_spent`) or blocks it (`witness_conflict`). The tagger is parsed (`:201,204`) but never checked, and checking it would not help (see Proof 3). |
| R8 unconfirmed push | `:319` (pending marker, already written before the push since v1.45.0), `:333-345`, `:403-408`, `promote()` `:431-440` | The pending marker exists, but recovery ignores the case "push authorized, branch now at `sha`, no move marker". `witness()` returns `None`, `finish_unmoved` runs, and the fresh attempt refuses `deploy_moved` with approval `kept`. `note_refusal` (`hub_approval.py:418-425`) then clears `push_at` and `attempt`, which erases the record of the attempt and leaves the approval reusable until it expires (it could later move `deploy/hub` back to `sha`). |
| Crash on bytes | `:92-94` (`_run`: `text=True`, no `errors=`) | A pushed `hub-promote/*` tag whose message is not UTF-8 raises `UnicodeDecodeError` from `cat-file tag` (`:196`). That exception is neither `Refused` nor `Unknown`, so the daemon gets an uncaught exception instead of a refusal. |

The remote promote has never moved `deploy/hub` live: none of the 51 `hub-promote/*` tags on origin has an `approval:` line, and all of
them were written by the local `make hub-deploy` path, tagger = operator (read-only, m4-air, 2026-12-01). Changing witness semantics
therefore needs no migration.

### Proofs (external behaviour)

1. **Glob refspec and prune scope** (m4-air, 2026-12-01T11:57Z, `/Library/Developer/CommandLineTools/usr/bin/git` 2.50.1 (Apple Git-155),
   the same binary path as `GIT` at `:10`). Scratch bare repos. `+refs/heads/k3d-manager-v*:refs/k3dm/remote/heads/k3d-manager-v*`
   fetches only matching branches; a mid-name `*` is accepted. With `--prune`, a ref under `refs/k3dm/remote/heads/` written by the old
   `+refs/heads/*` refspec (`feature/x`) **survives** the narrowed fetch, because prune only touches refs matching a destination
   pattern. A matching ref deleted on origin (`k3d-manager-v999.0.0`) is pruned. So the fix must delete stale non-allowed refs itself.
   The hub's CommandLineTools git version is not captured; E3 (live) proves the narrowed fetch works there.
2. **GitHub check-run conclusions** (gh api, m4-air, 2026-12-01). Real `neutral` runs exist on this repo: `CodeQL` and
   `GitGuardian Security Checks` on PR heads `62cf8104`, `5a53e35b`, `011ba046`, `132a8a50`, `6c4601c2`, always next to `success`
   runs. Release-branch heads checked (`eddb9488`, `3b7e8410`, `97167dfc`, `ed9c4cad`, `84e2a427`, `cd5103ac`) carry only
   `success` and `cancelled`. No `skipped` run was found in the last 40 closed PR heads; `ci.yml:44,102,160` skip `lint`, `test` and
   `test-python` for fork PRs, which is where it would come from. The fix does not depend on the full value list: green requires at
   least one `success`.
3. **The tagger is free text** (m4-air, 2026-12-01). The existing fixture `attempt_object` (`test_promote_mover.py:94-102`) builds a
   tag with `tagger k3dm-promote <k3dm-promote@localhost>` through plain `git mktag` from a second mirror, and `_witnesses` accepts it.
   The proof run's `foreign_tag` helper did the same from an unrelated mirror. A tagger check is not authentication, so "own" means an
   object this mirror pushed, recorded locally.

### Change (`scripts/lib/promote_mover.py` only)

1. **Fetch only what the mover reads (R5).** `_fetch` and `prime` use one shared refspec list:
   `+refs/heads/k3d-manager-v*:refs/k3dm/remote/heads/k3d-manager-v*`, `+refs/heads/deploy/hub:refs/k3dm/remote/heads/deploy/hub`,
   `+refs/heads/main:refs/k3dm/remote/heads/main`, and the existing `+refs/tags/hub-promote/*:refs/k3dm/witness/*`. Keep `--prune`
   and `--no-tags`. After each fetch, delete (`update-ref -d`) every ref under `refs/k3dm/remote/heads/` that is not `deploy/hub`,
   `main` or a `k3d-manager-v*` name (Proof 1: prune leaves them). `deploy/hub` and `main` stay so `_contains` keeps the objects it
   needs today (`deploy/hub`'s tip; squash commits reached from `main`).
2. **Say which branch is newest (R5).** The `not_newest_branch` message at `:301` becomes
   `"{branch} is not the newest release branch; newest is {newest}"`. The code and the `kept` approval are unchanged. This does not stop a
   pushed high-version branch from blocking promotes. Only the operator ruleset (follow-up below) does that, but the operator can now see
   which branch to delete.
3. **A set with no success is not green (R6).** In `_check`, after the pending and failed tests, return `"none"` when no run has
   conclusion `success` (all `neutral`/`skipped`). Return `"green"` only when every run is completed, none failed, and at least one is
   `success`. `_green_walk` already treats `"none"` as not green and keeps walking.
4. **Only the daemon's own witnesses count (R7).** A witness tag counts (spends or conflicts an id) only when its object id equals the
   value of some ref under `refs/k3dm/moved/` in this mirror. That ref is written at `:345` only after a confirmed branch push. Other
   tags naming the id are ignored. This applies in `_witnesses` for `_block_witness` (fresh mode and the recheck) and in `witness()`'s
   "not marked, otherwise" branch (`:405-407`). `drop_pending` (`:410-413`) deletes only `refs/k3dm/pending/<stamp>` and **keeps**
   `refs/k3dm/moved/<stamp>`, so the record of own pushes outlives `commit_moved` (one ref per promote). The `remote == obj` without
   a marker rule (`:403-404`, `witness_conflict`) is unchanged.
5. **An authorized push that may have landed closes the approval (R8).** In `witness()`, when not `marked`, the remote tag at
   `attempt.tag` is not `attempt.object`, and `git ls-remote <repo_url> refs/heads/deploy/hub` returns `sha` while `attempt.old != sha`:
   raise `Refused("deploy_moved", "deploy/hub is at {sha7} after this approval's authorized push attempt, but the push was not
   confirmed; no witness tag written; the approval is closed", "kept")`. `promote()` (`:434-435`) turns every recover-mode refusal
   into `final`. Nothing is credited: no tag, no `commit_moved`. The engine record keeps `push_at` and `attempt`, so each retry gives the
   same refusal and the approval cannot later move `deploy/hub` back to `sha`. A failed `ls-remote` is `Unknown("lookup_failed")`.
   This is the existing code `deploy_moved` (`hub_approval.MOVERS`, `:16`), so no reader changes.
6. **Never crash on bytes.** `_run` and `_init` pass `errors="replace"` with `text=True`. `CurlApi.get` already maps decode errors to
   `(0, None)` (`ValueError` at `:39`); leave it.

### Operator follow-up (not dispatched; outward-facing, operator only)

- GitHub ruleset on `refs/heads/k3d-manager-v*`: restrict creation (and deletion) to the operator. This closes the R5 lockout, which
  code cannot tell apart from a real new release branch.
- GitHub ruleset on `refs/tags/hub-promote/*`: restrict creation to the operator and the daemon's deploy key. Part 2d's residual
  R2d-1 / O3 (`docs/plans/v1.45.0-remote-promote-2d-mover.md:49-52`) already waits on this. After change 4, a forged tag no longer
  burns an approval; the ruleset keeps the audit trail clean.
- After land and promote, re-stage and reinstall the root copy: `bin/k3dm-verified-stage` (lists `promote_mover.py` at `:116`), then
  `bin/k3dm-promote-authority` (installs it, `:14,177,188,195`). The daemon runs the root-owned copy, so a merged change is inert on
  the hub until then.

### Files

- `scripts/lib/promote_mover.py` — changes 1-6.
- `scripts/tests/bin/test_promote_mover.py` — new tests for N1-N7 and M1-M4. These existing tests encode the old behaviour and change
  with it (each named so the land check sees them as in scope):
  - `test_e3_m3_n7_check_run_classification` (`:252-266`): the single `neutral` and single `skipped` rows become `"none"`; add a
    `success`+`neutral`+`skipped` row expecting `"green"`.
  - `test_e4_m4_one_foreign_witness_blocks_even_when_deploy_is_old` (`:184-191`): reversed; a foreign witness (no moved marker) no
    longer blocks, and `move` returns `moved`. Rename accordingly.
  - `test_e4_m4_two_annotated_witnesses_are_conflict` (`:194-201`): build both tags as own witnesses (write `refs/k3dm/moved/<stamp>`
    for each) so it still proves `witness_conflict`; add the foreign pair as a no-block case.
  - `test_e9_m11_authentic_but_different_object_is_already_spent` (`:548-559`): a foreign different object now leads to `moved` (fresh
    retry with a new stamp). Keep an own-different-object variant (moved marker present) that still gives `already_spent` / `final`.
  - `test_e9_m10_fresh_refusal_is_noted_but_final_witness_is_not` (`:739-762`) and `test_e9_m10_fresh_already_spent_does_not_call_note_refusal`
    (`:1202-1218`): their "foreign" tags must be own witnesses (moved marker written) to keep testing `final` / no `note_refusal`.
  - `test_e9_m10_m17_recover_marker_and_exact_tag_commits_then_drops_refs` (`:498-510`): pending ref dropped, moved marker **kept**.
  - `test_e9_m16_recovery_race_finishes_unmoved_then_freshly_refuses_deploy_at_sha` (`:562-576`): becomes the R8 case; `deploy_moved`,
    approval `final`, `push_at` and `attempt` kept, state `approved`, no tag, no moved marker. Rename.
  - `test_e5_m5_squash_pr_merge_not_ancestor_does_not_authorize` (`:1221-1236`): its fixture branch `mutant-fixture-merge` would no
    longer be fetched, so the test would pass for the wrong reason (merge object missing, not ancestry). Push it as
    `k3d-manager-v0.0.0-mutant-fixture-merge` (matches the fetch glob, fails `BRANCH`, so it is never a candidate) and assert the
    object exists in the mirror before `_contains`.
- No other file. `scripts/tests/bin/test_promote_daemon.py` (daemon, 181 passed together with the mover file at baseline, m4-air
  2026-12-01) must stay green unchanged.

### Contract readers

`git grep -n "promote_mover"`, `git grep -n "refs/k3dm/"`, `git grep -n "neutral\|skipped"` and `git grep -n "hub-promote/"` outside
docs and memory-bank (2026-12-01):

- `scripts/lib/promote_mover.py:122-131,142-159,170-180,182-213,288-366,376-413` — **writer** of the mirror refs, check classification,
  witness rules and refusal messages. Changes as above.
- `scripts/libexec/k3dm-promote-daemon.py:28,89-90,140-143,319` — imports the module, builds `Mover(...)`, calls `promote(...)`. Its
  interface (constructor, `promote`, result dict, `Refused` / `Unknown` codes) does not change. Unchanged code.
- `bin/k3dm-hub-promote:361-371` — client side: parses `data.outcome/old/new/tag` and `REFUSED <approval> <message>`. Same shape (new
  message text only). Unchanged.
- `bin/k3dm-promote-authority:14,177,188,195`, `bin/k3dm-verified-stage:116` — install and stage the file as a whole. Unchanged;
  reinstall is an operator step (above).
- `scripts/lib/hub_approval.py:16` (`MOVERS`), `:418-425` (`note_refusal`) — the R8 refusal reuses `deploy_moved` and goes through
  the recover path, which never calls `note_refusal`. Unchanged.
- `bin/k3dm-hub-promote:116-124` (`classify_check_runs`, the local `make hub-deploy` gate) has the **same** neutral/skipped-as-success
  rule. **Not changed here:** that file belongs to wave 2's `docs/bugs/2026-11-25-hub-promote-tag-push-drops-connection-after-ref-moved.md`
  (one dispatch per file). After this lands the two gates differ for a set with no success. Recorded as an open question.
- `bin/k3dm-hub-promote:15,192` — **writer** of local `hub-promote/*` tags (no `approval:` line, operator tagger). These never name an
  id, so change 4 does not affect them.
- `refs/k3dm/*`: no reader outside `promote_mover.py` and its test file.

### What NOT to do

- Do not touch `bin/k3dm-hub-promote`, `scripts/lib/hub_approval.py`, `scripts/libexec/k3dm-promote-daemon.py`, the installers, or any
  plist or ruleset.
- Do not add a new refusal code or change a `Refused` approval value outside change 5; do not credit a move without the moved marker
  and the exact remote tag object (2d rule, unchanged).
- Do not check the tagger name as authentication; do not delete `refs/k3dm/moved/*` anywhere.
- Do not call GitHub, push to a real remote, or use the network in tests: all git runs against the fixture's `tmp_path` repos, and
  the API is the scripted fake.
- Do not weaken or delete an existing test to get green; the tests listed under Files change exactly as stated.

## Acceptance

```yaml
must:
  - id: M1
    text: "after prime() or a move's fetch, the mirror holds refs/k3dm/remote/heads/deploy/hub, refs/k3dm/remote/heads/main (when origin has main) and every origin k3d-manager-v* branch; the fetch argv has exactly the three head refspecs plus the witness refspec, with --prune and --no-tags"
  - id: M2
    text: "_check returns 'green' for completed runs that include at least one success alongside neutral and skipped; every existing pending/failed/none/lookup case keeps its result (positive control for N3)"
  - id: M3
    text: "an own witness (tag object equal to a refs/k3dm/moved/* value in this mirror) naming the id still refuses a fresh move with already_spent (test_e4_m4_n2 unchanged), and two own witnesses still give witness_conflict (positive control for N4)"
  - id: M4
    text: "the existing honest paths stay green: fresh move writes the moved marker then pushes the exact tag (test_e1_m1_n5), recover with marker + exact tag commits (test_e9_m10_m17), marker without tag pushes the tag only, and the full test_promote_mover.py + test_promote_daemon.py pass"
must_not:
  - id: N1
    text: "a pushed non-release branch (feature/x) is present under refs/k3dm/remote/heads after prime(), including in a mirror that already held it from the old refspec (pre-fix red, proven 2026-12-01: refs list contains refs/k3dm/remote/heads/feature/x)"
  - id: N2
    text: "the not_newest_branch refusal for k3d-manager-v1.45.0, with k3d-manager-v999.0.0 on origin, omits the newer branch's name (pre-fix red, proven: message is 'k3d-manager-v1.45.0 is not the newest release branch')"
  - id: N3
    text: "_check returns 'green' for an all-skipped, all-neutral, or skipped+neutral set with no success (pre-fix red, proven: 'green' for all three)"
  - id: N4
    text: "a hub-promote tag naming the id but built outside this mirror (no refs/k3dm/moved value equals it) refuses a fresh move (already_spent) or a recovering one (already_spent final) (pre-fix red, proven: both raise already_spent)"
  - id: N5
    text: "recover mode with an authorized attempt, deploy/hub on origin at sha, no moved marker and no tag returns approval 'kept', or clears the engine record's push_at/attempt, or writes a tag or calls commit_moved (pre-fix red, proven: approval 'kept', push_at None)"
  - id: N6
    text: "a hub-promote tag whose message holds non-UTF-8 bytes makes move() raise anything other than hub_approval.Refused/Unknown or a normal result (pre-fix red, proven: UnicodeDecodeError)"
  - id: N7
    text: "after a successful promote() (commit_moved done), refs/k3dm/moved/<stamp> is gone from the mirror (pre-fix red, proven: moved marker deleted, show-ref rc 128); the same test asserts refs/k3dm/pending/<stamp> is gone (unchanged behaviour)"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5, N6, N7]
    kind: offline
    intent: "The mover's own tests, against throwaway local git repos and a fake GitHub, show that only release branches, main and deploy/hub are fetched, a refusal names the branch that blocks it, a commit whose checks were all skipped is not treated as passed, a tag someone else pushed cannot use up a promote approval, a push that may have landed closes its approval instead of leaving it reusable, odd bytes in a tag cannot crash the daemon, and every existing promote path still works."
  - id: E2
    proves: [N1, N3, N4, N5, N7]
    kind: offline
    intent: "Claude, outside the worker sandbox, runs each new must_not test against the pre-fix promote_mover.py and sees it fail, then breaks each guard on the fixed file (named mutants: restore '+refs/heads/*'; drop the at-least-one-success rule; count all witnesses; skip the R8 branch; delete the moved marker in drop_pending) and sees the matching test fail."
  - id: E3
    proves: [M1, M4]
    kind: live
    intent: "After the operator re-stages and reinstalls the promote daemon on the hub, the next approved remote promote either moves deploy/hub with its witness tag or gives a clear refusal, and the daemon's mirror holds only release branches, main and deploy/hub; Claude checks the mirror's ref list and the tag read-only."
interface:
  - "python3 -m pytest -q scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py"
  - "Mover(repo_url, repo_slug, api, ssh_command, workdir, clock, monotonic=, git=) and promote(engine, mover, id, sha, deadline): signatures and result dict unchanged; refusal codes unchanged; message of not_newest_branch and of the new recover-mode deploy_moved as in Change 2 and 5"
```

### Pre-fix red record (Claude, m4-air, 2026-12-01, current `promote_mover.py`)

A scratch test file imported the real fixtures from `test_promote_mover.py` and ran against the unchanged module
(`python3 -m pytest`, 3.5 s): **10 failed, 2 passed.** The 2 passes are the positive controls (M2 mixed set → `green`; M3 own witness →
`already_spent`). Failures: N1 (`feature/x` in the mirror), N2 (message without `v999`), N3 ×3 (`green`), N4 fresh and N4 recover
(`already_spent`), N5 (approval `kept`), N6 (`UnicodeDecodeError` from `cat-file tag`), N7 (moved marker gone, rc 128). Baseline
before any change: `test_promote_mover.py` + `test_promote_daemon.py` 181 passed.

### Worker environment and definition of done

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network needed; git is the system git (tests resolve it with `shutil.which`).
- Run `python3 -m pytest -q scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py` and `make lint-python`;
  report the command, exit code and every failing line.
- For each must_not: break the guard, show the test red, restore, show green; list any that stayed green.
- Commit on the task branch only; list every choice this spec did not decide.

### Open questions for the operator

1. Change 4 reverses part 2d's deliberate fail-closed rule: a foreign witness used to block an id for good (residual R2d-1, "a denial of
   service, never a move"). With the engine as the authority and own witnesses still blocking, ignoring foreign tags costs no unapproved
   move. Confirm you want that trade (`docs/plans/v1.45.0-remote-promote-2d-mover.md:133-140`).
2. The local `make hub-deploy` gate (`bin/k3dm-hub-promote:116-124`) keeps treating a no-success set as green. Align it in wave 2's
   hub-promote dispatch (same file), or leave it?
3. A new release branch whose first push has only `neutral` or `skipped` checks cannot be promoted until a `success` run exists. Today's
   release heads all carry `success`, so this should not bite.
