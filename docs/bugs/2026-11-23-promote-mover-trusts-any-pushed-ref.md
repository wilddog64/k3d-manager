# Bug: promote mover: any pushed branch or tag can block promotes; all-skipped checks count as green

**Status:** LANDED — `371975de` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-promote-mover`, Luna + 1 correction resume for 4 test gaps); offline-verified by Claude (191 passed, must_not red on pre-fix: 17 tests, 14/14 named mutants killed); E3 live pending
**Priority:** P3
**Classified:** P2 by gemini-4-argon-medium, 2026-11-25 — Any collaborator with push access can DoS promotions via high-version branches or spoofed witness tags, and all-skipped check runs are treated as green
**Triage:** carry → v1.47.0 — triage 2026-11-25, operator ("go with your recommendation"); was: next-minor → v1.47.0 candidate at the next /release-groom (operator, 2026-11-25); Argon blind classification, Claude verified
**Branch:** `k3d-manager-v1.47.0`
**Introduced by:** v1.45.0 plan 2d (deploy-ref mover)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-01 (operator: promote, then `bin/k3dm-verified-stage` + `bin/k3dm-promote-authority` reinstall; then Claude checks the daemon mirror read-only, E3)
**Prior art:** exact-slug glob: none; `make find-similar-docs` not run (vector store unavailable: cluster context missing); grep of docs/bugs for the key terms found no match
**Detected by:** v1.45.0 red-team gate, 2026-11-22, on `7dfb7238` — see [docs/issues/2026-11-23-v1.45.0-red-team.md](../issues/2026-11-23-v1.45.0-red-team.md)
**Severity:** denial of service on promotion and audit gaps; no unapproved move of `deploy/hub` found.
**Findings:** Astra 4, Astra 6, Fable 4, Fable 5, Fable 6. Claude: 4 and 6 confirmed, 5 plausible, P3.
**Approval:** operator, 2026-12-01: "go with your suggestion" (wave 1 of the 16 carried v1.47.0 bugs; Fable + Neon spec review)
**Intent approved:** operator, 2026-12-01
**Intent approval words:** "Approve, Fable only (Recommended)" (answer to: approve wave 1 intents and dispatch all three to Luna with Fable's blind review only, Neon skipped because this session's Keychain is locked)
**Review:** Fable blind (NEEDS FIXES, folded in rev 2); Neon skipped by operator 2026-12-01 (Keychain locked in Claude's session; review later)
**Operator decisions:** 2026-12-01 — foreign tags: "Ignore foreign tags (Recommended)" (change 4 reverses part 2d's fail-closed rule); stuck R8/witness_conflict records: "Engine fix in wave 2 (Recommended)" (final-state transition rides wave 2's approval-store dispatch on `hub_approval.py`; manual cleanup documented meanwhile); local `make hub-deploy` gate alignment rides wave 2's tag-push fix; neutral/skipped-only branches wait for one success (accepted as specified)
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


## Fix spec — rev 2 (Claude, 2026-12-01)

### What the code does now (re-read 2026-12-01, `promote_mover.py` unchanged since `0c27b830`, v1.45.0)

| Finding | Current lines | What happens |
|---|---|---|
| R5 all heads fetched | `:122-125` (`_fetch`), `:127-131` (`prime`), `:142-159` (`_branches`), `:299-301` | `+refs/heads/*` lands every pushed branch in the root daemon's mirror. A pushed `k3d-manager-v999.0.0` is "newest", so every real promote is refused `not_newest_branch`. The message ("`<branch>` is not the newest release branch") does not say which branch won. |
| R6 no-success set is green | `:170-180` (`_check`) | `neutral` and `skipped` count as success, so a set with no `success` at all is `green`. An approval is still required. |
| R7 any witness counts | `:182-213` (`_witnesses`, `_block_witness`), used at `:292`, `:322`, `:405-407` | Any annotated `hub-promote/*` tag whose message has `approval: <id>` spends the id (`already_spent`, one tag) or blocks it (`witness_conflict`, two or more, `:206-207`). The tagger is parsed (`:201,204`) but never checked, and checking it would not help (Proof 3). |
| R8 unconfirmed push, recover mode | `:319` (pending marker, already written before the push since v1.45.0), `:333-345`, `:403-408`, `promote()` `:431-440` | Recovery has no branch for "push authorized, branch now at `sha`, no move marker": `witness()` returns `None`. `finish_unmoved` (`hub_approval.py:438-445`) then clears `push_at` and `attempt` (`:442`), and the fresh attempt refuses `deploy_moved` (`:297-298`), approval `kept`; `note_refusal` records it. The attempt's record is gone, and the approval can be used again until it expires (it could later move `deploy/hub` back to `sha`). |
| R8 unconfirmed push, fresh mode | `:358-365`, `promote()` `:451-462` | When the branch push times out or its porcelain cannot be parsed, and `ls-remote` then shows `deploy/hub` at `sha`, the mover refuses `deploy_moved` with `kept` (`:364-365`). `promote()` calls `note_refusal` (`:459`), which clears `push_at` and `attempt` (`hub_approval.py:424`). The outcome is the same as in recover mode. |
| Crash on bytes | `:92-94` (`_run`: `text=True`, no `errors=`) | A pushed `hub-promote/*` tag whose message is not UTF-8 raises `UnicodeDecodeError` from `cat-file tag` (`:196`). That is neither `Refused` nor `Unknown`, so the daemon gets an uncaught exception instead of a refusal. |

The remote promote has never moved `deploy/hub` live. None of the 51 `hub-promote/*` tags on origin has an `approval:` line; all were
written by the local `make hub-deploy` path, with the operator as tagger (read-only, m4-air, 2026-12-01). Changing witness semantics
therefore needs no migration.

### Proofs (external behaviour)

1. **Refspecs, the hub's git binary path** (m4-air, `/Library/Developer/CommandLineTools/usr/bin/git` 2.50.1 (Apple Git-155), the same
   path as `GIT` at `:10`; scratch bare repos):
   - 11:57Z: `+refs/heads/k3d-manager-v*:refs/k3dm/remote/heads/k3d-manager-v*` fetches only matching branches, and a mid-name `*` is
     accepted. With `--prune`, a ref under `refs/k3dm/remote/heads/` written by the old `+refs/heads/*` refspec (`feature/x`)
     **survives** the narrowed fetch, because prune only touches refs that match a destination pattern. A matching ref deleted on origin
     (`k3d-manager-v999.0.0`) is pruned. So the fix must delete stale refs itself.
   - 12:06Z: an **exact** refspec whose source is absent fails the whole fetch:
     `+refs/heads/deploy/hub:refs/k3dm/remote/heads/deploy/hub` against an origin without `deploy/hub` prints
     `fatal: couldn't find remote ref refs/heads/deploy/hub`, rc 128 (Fable saw the same for `refs/heads/main`). The glob form
     `+refs/heads/deploy/hub*:refs/k3dm/remote/heads/deploy/hub*` (and `main*`) succeeds with rc 0 when the ref is absent. When it is
     present, the glob matches the exact name (`*` matches the empty string), and it also matches `deploy/hub-ruleset-probe` and `mainline`.
     The daemon's own `probe_deploy_key` pushes `refs/heads/deploy/hub-ruleset-probe` (`k3dm-promote-daemon.py:514`), so the cleanup
     has to remove those extra names.
   - 12:06Z: raw `git ls-remote <url> refs/heads/deploy/hub` matches by suffix. With no `deploy/hub` on origin, it returned
     `refs/heads/x/refs/heads/deploy/hub`. `_ls_remote` (`:133-140`) and `_parse_one` (`:369-374`) keep exact names only.
   - The hub's CommandLineTools git version is not captured; E3 (live) proves the fetch there.
2. **GitHub check-run conclusions** (gh api, m4-air, 2026-12-01). Real `neutral` runs exist on this repo: `CodeQL` and
   `GitGuardian Security Checks` on PR heads `62cf8104`, `5a53e35b`, `011ba046`, `132a8a50` and `6c4601c2`, always next to `success`
   runs. The release-branch heads checked (`eddb9488`, `3b7e8410`, `97167dfc`, `ed9c4cad`, `84e2a427`, `cd5103ac`) carry only `success`
   and `cancelled`. No `skipped` run turned up in the last 40 closed PR heads. `ci.yml:44,102,160` skip `lint`, `test` and
   `test-python` for fork PRs, which is where one would come from. The fix does not depend on the full list of values: green needs at
   least one `success`.
3. **The tagger is free text** (m4-air, 2026-12-01). The existing fixture `attempt_object` (`test_promote_mover.py:94-102`) builds a
   tag with `tagger k3dm-promote <k3dm-promote@localhost>` through plain `git mktag`, and the proof helper `foreign_tag` does the same
   from an unrelated mirror. `_witnesses` accepts both. A tagger check is not authentication, so "own" means an object this mirror
   pushed and recorded locally.

## Change (`scripts/lib/promote_mover.py` only)

1. **Fetch only what the mover reads (R5).** `_fetch` and `prime` share one refspec list, used by both:
   `+refs/heads/k3d-manager-v*:refs/k3dm/remote/heads/k3d-manager-v*`, `+refs/heads/deploy/hub*:refs/k3dm/remote/heads/deploy/hub*`,
   `+refs/heads/main*:refs/k3dm/remote/heads/main*`, and the existing `+refs/tags/hub-promote/*:refs/k3dm/witness/*`. Keep
   `--prune` and `--no-tags`. Globs are used because an exact refspec with an absent source fails the fetch (Proof 1). An origin
   without `main` or `deploy/hub` (the fixture origin has no `main`, `test_promote_mover.py:41-64`) must still fetch.

   After each fetch, run one `for-each-ref refs/k3dm/remote/heads` and `update-ref -d` every ref whose name after the prefix is not
   exactly `deploy/hub`, not exactly `main`, and does not start with `k3d-manager-v`. The allow-list uses the `k3d-manager-v` prefix,
   not the `BRANCH` regex, so non-candidate release-like names stay (for example the test fixture branch
   `k3d-manager-v0.0.0-mutant-fixture-merge`). `_branches` still filters candidates with `BRANCH`. The cleanup never deletes
   `deploy/hub` or `main`: the daemon reads `refs/k3dm/remote/heads/deploy/hub` and its `~1`/`~2` (contract readers).

   With `deploy/hub` absent on origin, `prime()` and the move's fetch succeed, and `:295-296` still refuses `deploy_moved` with the
   manual-bootstrap message (the `ls-remote` at `:294` decides, not the mirror).
2. **Say which branch is newest (R5).** The `not_newest_branch` message at `:301` becomes
   `"{branch} is not the newest release branch; newest is {newest}"`. The code and the `kept` approval do not change. This does not
   stop a pushed high-version branch from blocking promotes; only the operator ruleset (follow-up below) does. It does show the operator
   which branch to delete.
3. **A set with no success is not green (R6).** In `_check`, keep the pending and failed tests, then return `"none"` when no run has
   conclusion `success` (all runs `neutral` or `skipped`). `"green"` requires every run completed, none failed, and at least one
   `success`. `_green_walk` already treats `"none"` as not green and keeps walking.
4. **Only the daemon's own witnesses count (R7).** Read the own set once per `_witnesses` call: one
   `for-each-ref --format=%(objectname) refs/k3dm/moved`. A witness ref counts only if its object id is in that set, compared by object
   id, never by stamp or ref name. **Filter before counting:** foreign tags are dropped before the `len(matched) > 1` test (`:206`), so
   two foreign tags do not give `witness_conflict`, and one own plus one foreign gives `already_spent`. This applies wherever
   `_witnesses` runs: `_block_witness` (fresh mode `:292` and the recheck `:322`) and `witness()`'s "not marked, otherwise" branch
   (`:405-407`). `drop_pending` (`:410-413`) deletes only `refs/k3dm/pending/<stamp>` and **keeps** `refs/k3dm/moved/<stamp>`, so the
   record of own pushes outlives `commit_moved` (one ref per promote). The rule "remote tag equals `attempt.object` without a marker"
   (`:403-404`, `witness_conflict`) is unchanged.
5. **An authorized push that may have landed closes the approval (R8, both modes).** The refusal for both modes is
   `Refused("deploy_moved", "deploy/hub is at {sha7} after this approval's authorized push attempt, but the push was not confirmed; no
   witness tag written; the approval is closed", "final")`. Nothing is credited: no tag, no `commit_moved`.
   - **Recover mode:** in `witness()`, after the `:403-404` check and before the `:405` witness search: when not `marked` and the remote
     tag at `attempt.tag` is not `attempt.object`, read `self._ls_remote(["refs/heads/deploy/hub"], deadline)` (exact names only;
     Proof 1). If it is `sha`, raise the refusal above. A failed lookup raises `Unknown("lookup_failed")` (as `_ls_remote` already
     does) and is never treated as "not at `sha`". If the branch is anywhere else, carry on as today (witness search, then `None`, then
     `finish_unmoved` and a fresh move).
   - **Fresh mode:** the `actual == sha` branch at `:364-365` raises the same refusal with approval `"final"`.
   - **`promote()`:** a `Refused` from `move()` whose `approval` is already `"final"` is re-raised unchanged: no `note_refusal`, no
     rewrite. This goes before the `already_spent`/`witness_conflict` test at `:454`. The recover path (`:434-435`) already raises
     `final`, and `finish_unmoved` is not reached.
   - In both modes the engine record keeps `push_at` and `attempt`, so a retry of the same id gives the same refusal, and the approval
     cannot later move `deploy/hub` back to `sha`.
   - The old note `attempt.old != sha` is dropped: `:297-298` already refuses a move when `old == sha`, so it always holds.
   - **What this does not close:** `deploy/hub` stays moved with no witness tag. That audit gap is accepted, not closed. Also, see open
     question 2: the engine never expires a record with `push_at` set.
   - `deploy_moved` is an existing code (`hub_approval.MOVERS`, `:16`), so no reader changes.
6. **Never crash on bytes.** `_run` and `_init` pass `errors="replace"` together with `text=True`. `CurlApi.get` already maps decode
   errors to `(0, None)` (`ValueError` at `:39`); leave it.

### Residual risk (stays until the operator's tag ruleset exists)

Change 4 narrows the foreign-tag denial of service but does not close it. Someone who can push tags can still pre-create
`hub-promote/<future stamps>`, which makes every promote at that second refuse `tag_exists` (`:313-314`). Winning the race between the
branch push and the tag push gives `witness_conflict` after the move (`:353-354`). Both cost a refused or unwitnessed promote, never an
unapproved move. The ruleset on `refs/tags/hub-promote/*` (follow-up) closes them.

### Operator follow-up (not dispatched; outward-facing, operator only)

- **Branch ruleset.** A GitHub ruleset on `refs/heads/k3d-manager-v*` that restricts creation and deletion to the operator. This closes
  the R5 lockout, which code cannot tell apart from a real new release branch.
- **Tag ruleset.** A GitHub ruleset on `refs/tags/hub-promote/*` that restricts creation to the operator and the daemon's deploy key.
  It closes the residual risk above and part 2d's R2d-1 / O3 (`docs/plans/v1.45.0-remote-promote-2d-mover.md:49-52`).
- **Reinstall the root copy.** After land and promote, re-stage and reinstall: first `bin/k3dm-verified-stage` (lists
  `promote_mover.py` at `:116`), then `bin/k3dm-promote-authority` (installs it at `:14,177,188,195`). The daemon runs the root-owned
  copy, so the merged change is inert on the hub until then.

## Files

- `scripts/lib/promote_mover.py`: changes 1-6.
- `scripts/tests/bin/test_promote_mover.py`: new tests for M1-M7 and N1-N7. The existing tests below change, each named here so the
  land check sees it as in scope:
  - `test_e1_m1_fetches_disable_implicit_tags` (`:1239-1252`) is the home for M1's argv assertion: exactly the three head globs plus
    the witness refspec, `--prune` and `--no-tags`.
  - `test_e3_m3_n7_check_run_classification` (`:252-266`): the single-`neutral` and single-`skipped` rows become `"none"`. Add a
    `success`+`neutral`+`skipped` row expecting `"green"`.
  - `test_e4_m4_one_foreign_witness_blocks_even_when_deploy_is_old` (`:184-191`): reversed. A foreign witness (no moved marker) no
    longer blocks, and `move` returns `moved`. Rename it.
  - `test_e4_m4_two_annotated_witnesses_are_conflict` (`:194-201`): build both tags as own witnesses (write `refs/k3dm/moved/<stamp>`
    for each), so it still proves `witness_conflict`. The foreign pair and the own-plus-foreign case are new tests (N4).
  - `test_e9_m11_authentic_but_different_object_is_already_spent` (`:548-559`): a foreign tag with a different object now leads to
    `moved` (fresh retry with a new stamp). Keep an own-different-object variant (moved marker present) that still gives
    `already_spent` / `final`.
  - `test_e9_m10_fresh_refusal_is_noted_but_final_witness_is_not` (`:739-762`) and
    `test_e9_m10_fresh_already_spent_does_not_call_note_refusal` (`:1202-1218`): their "foreign" tags must become own witnesses (moved
    marker written) to keep testing `final` and no `note_refusal`.
  - `test_e9_m10_m17_recover_marker_and_exact_tag_commits_then_drops_refs` (`:498-510`): the pending ref is dropped and the moved
    marker is **kept**.
  - `test_e9_m16_recovery_race_finishes_unmoved_then_freshly_refuses_deploy_at_sha` (`:562-576`): becomes the recover-mode R8 case:
    `deploy_moved`, approval `final`, `push_at` and `attempt` kept, state `approved`, no tag, no moved marker. Rename it.
  - `test_e7_m9_n8_unconfirmed_branch_push_shapes_never_write_tag_or_marker` (`:968-1000`): the shapes that end with `deploy/hub` at
    `sha` now expect approval `final` (change 5, fresh mode). The `expected` codes are unchanged, and the "no tag, no marker"
    assertions stay.
  - `test_e5_m5_squash_pr_merge_not_ancestor_does_not_authorize` (`:1221-1236`): its fixture branch `mutant-fixture-merge` would no
    longer be fetched, so the test would pass for the wrong reason (merge object missing, not ancestry). Push it as
    `k3d-manager-v0.0.0-mutant-fixture-merge` (matches the fetch glob and the cleanup prefix, fails `BRANCH`, so it is never a
    candidate). Assert the object exists in the mirror before `_contains`.
  - **Unchanged on purpose, as controls:** `test_e9_m11_recover_exact_remote_tag_without_marker_is_final_witness_conflict`
    (`:534-545`) for `:403-404`, and `test_e4_m4_n2_witness_tag_blocks_second_attempt` (`:176-181`) for an own witness.
- No other file. `scripts/tests/bin/test_promote_daemon.py` must stay green unchanged. At baseline, it and the mover file pass
  together (181 passed, m4-air, 2026-12-01). It seeds `refs/k3dm/remote/heads/deploy/hub` directly at `:693` and `:1221`, so the
  enrol and probe paths keep their mirror ref.

## Contract readers

From `git grep -n "promote_mover"`, `git grep -n "refs/k3dm/"`, `git grep -n "neutral\|skipped"` and `git grep -n "hub-promote/"`,
outside docs and memory-bank (2026-12-01):

- `scripts/lib/promote_mover.py:122-131,142-159,170-180,182-213,288-366,376-413,416-463` (**writer**): mirror refs, check
  classification, witness rules, refusal messages and `promote()`'s handling of `final`. Changes as above.
- `scripts/libexec/k3dm-promote-daemon.py:447-449` (`enrol`: `rev-parse --verify refs/k3dm/remote/heads/deploy/hub^{commit}` after
  the first fetch) and `:512-513` (`probe_deploy_key`: `deploy/hub`, `~1`, `~2`): **readers of the mirror's `deploy/hub` ref and its
  history**. They need the ref to exist after a fetch whenever origin has it. The glob refspec keeps it, and the cleanup never deletes
  it (M7). Unchanged code.
- `scripts/libexec/k3dm-promote-daemon.py:514`: names `refs/heads/deploy/hub-ruleset-probe`, which the probe pushes to origin. The new glob fetches it
  and the cleanup removes it from the mirror (M1). Unchanged code.
- `scripts/libexec/k3dm-promote-daemon.py:28,89-90,140-143,319`: imports the module, builds `Mover(...)`, calls `promote(...)`. The
  interface (constructor, `promote`, result dict, `Refused` / `Unknown` codes) does not change. Unchanged code.
- `bin/k3dm-hub-promote:361-371` (client side): parses `data.outcome/old/new/tag` and `REFUSED <approval> <message>`. Same shape; only
  the message text and, for the R8 cases, `final` instead of `kept` are new, and both values are already accepted (`:370`). Unchanged.
- `bin/k3dm-promote-authority:14,177,188,195` and `bin/k3dm-verified-stage:116`: install and stage the file whole. Unchanged.
  Reinstall is an operator step (above).
- `scripts/lib/hub_approval.py:16` (`MOVERS`), `:315-320` (`expire` skips records with `push_at` set), `:330` (open-record cap),
  `:418-425` (`note_refusal`) and `:438-445` (`finish_unmoved`): the R8 refusals reuse `deploy_moved` and never call `note_refusal`
  or `finish_unmoved`. Unchanged; consequence in open question 2.
- `bin/k3dm-hub-promote:116-124` (`classify_check_runs`, the local `make hub-deploy` gate) has the **same** neutral/skipped-as-success
  rule. **Not changed here:** that file belongs to wave 2's `docs/bugs/2026-11-25-hub-promote-tag-push-drops-connection-after-ref-moved.md`
  (one dispatch per file). Open question 3.
- `bin/k3dm-hub-promote:15,192` (**writer** of local `hub-promote/*` tags): no `approval:` line, operator tagger. These never name an
  id, so change 4 does not affect them.
- `scripts/tests/bin/test_promote_daemon.py:693,1221`: seed the mirror's `deploy/hub` ref directly. Unchanged.

## What NOT to do

- Do not touch `bin/k3dm-hub-promote`, `scripts/lib/hub_approval.py`, `scripts/libexec/k3dm-promote-daemon.py`, the installers, or
  any plist or ruleset.
- Do not add a refusal code, and do not set a `Refused` approval to `final` anywhere except change 5.
- Do not credit a move without both the moved marker and the exact remote tag object (2d rule, unchanged).
- Do not use exact head refspecs (Proof 1). Do not use raw `ls-remote` output for `deploy/hub`; use `_ls_remote`.
- The cleanup must never delete `deploy/hub`, `main` or a `k3d-manager-v*` ref. Never delete `refs/k3dm/moved/*`.
- Do not check the tagger name as authentication.
- Tests must not call GitHub, push to a real remote or use the network: all git runs against the fixture's `tmp_path` repos, and the
  API is the scripted fake.
- Do not weaken or delete an existing test to get green; the tests listed under Files change exactly as stated.

## Acceptance

```yaml
must:
  - id: M1
    text: "after prime() or a move's fetch, the mirror holds refs/k3dm/remote/heads/deploy/hub, refs/k3dm/remote/heads/main (when origin has them) and every origin k3d-manager-v* branch, and no deploy/hub-ruleset-probe, mainline or other name; the fetch argv (asserted in test_e1_m1_fetches_disable_implicit_tags) has exactly the three head globs plus the witness refspec, with --prune and --no-tags"
  - id: M2
    text: "_check returns 'green' for completed runs that include at least one success alongside neutral and skipped; every existing pending/failed/none/lookup case keeps its result (positive control for N3)"
  - id: M3
    text: "an own witness (tag object id equal to a refs/k3dm/moved/* value in this mirror) naming the id still refuses a fresh move with already_spent (test_e4_m4_n2 unchanged), and two own witnesses still give witness_conflict (positive control for N4)"
  - id: M4
    text: "the existing honest paths stay green: fresh move writes the moved marker then pushes the exact tag (test_e1_m1_n5), recover with marker + exact tag commits (test_e9_m10_m17, pending ref dropped), marker without tag pushes the tag only, recover exact remote tag without marker stays witness_conflict final (test_e9_m11, unchanged), and the full test_promote_mover.py + test_promote_daemon.py pass"
  - id: M5
    text: "an origin with no main and an origin with no deploy/hub: prime() succeeds, and move() on the second still refuses deploy_moved with the manual-bootstrap message (:295-296), not Unknown lookup_failed (pre-fix green, regression control; rev 1's exact refspecs failed it, Proof 1)"
  - id: M6
    text: "recover mode with an authorized attempt and deploy/hub still at attempt.old: witness() returns None, finish_unmoved runs, and the fresh move ends 'moved' (positive control for N5; pre-fix green)"
  - id: M7
    text: "the post-fetch cleanup keeps refs/k3dm/remote/heads/deploy/hub and refs/k3dm/remote/heads/main whenever origin has them, so the daemon's enrol and probe readers (k3dm-promote-daemon.py:447-449, :512-513) still find deploy/hub and its history (regression guard, green on pre-fix: there is no cleanup; named mutant: cleanup drops the exact-name allow entries)"
must_not:
  - id: N1
    text: "a pushed non-release branch (feature/x) is present under refs/k3dm/remote/heads after prime(), including in a mirror that already held it from the old refspec (pre-fix red, proven 2026-12-01: refs contain refs/k3dm/remote/heads/feature/x)"
  - id: N2
    text: "the not_newest_branch refusal for k3d-manager-v1.45.0, with k3d-manager-v999.0.0 on origin, omits the newer branch's name (pre-fix red, proven: message is 'k3d-manager-v1.45.0 is not the newest release branch')"
  - id: N3
    text: "_check returns 'green' for an all-skipped, all-neutral, or skipped+neutral set with no success (pre-fix red, proven: 'green' for all three)"
  - id: N4
    text: "a hub-promote tag naming the id but built outside this mirror (no refs/k3dm/moved value equals its object id) spends or blocks it: (a) one foreign tag refuses a fresh move already_spent; (b) one refuses a recovering move already_spent final; (c) two foreign tags refuse witness_conflict; (d) one own plus one foreign gives anything but already_spent (pre-fix red, proven: (a)(b) already_spent, (c) witness_conflict 'multiple witness tags name this approval', (d) witness_conflict)"
  - id: N5
    text: "an authorized push whose result is unconfirmed, with deploy/hub on origin at sha, ends with approval 'kept', an engine record whose push_at or attempt is cleared, a tag, a commit_moved, or a note_refusal call; in recover mode (no moved marker, no tag) and in fresh mode (branch push returns rc 0 with unparsable porcelain while the branch moved) (pre-fix red, proven: recover approval 'kept' push_at None; fresh approval 'kept')"
  - id: N5b
    text: "in recover mode, a failed ls-remote of refs/heads/deploy/hub in the R8 check is treated as 'not at sha' (finish_unmoved runs, push_at cleared) instead of raising Unknown lookup_failed with the record kept (pre-fix red, proven: push_at None after the call)"
  - id: N6
    text: "a hub-promote tag whose message holds non-UTF-8 bytes makes move() raise anything other than hub_approval.Refused/Unknown or a normal result (pre-fix red, proven: UnicodeDecodeError)"
  - id: N6b
    text: "Mover(git=<stub script that prints bytes \\xff\\xfe>)._run(['cat-file','tag','x'], check=False) raises (pre-fix red, proven: UnicodeDecodeError); closes the mutant that filters by moved oid before cat-file and drops errors='replace'"
  - id: N7
    text: "after a successful promote() (commit_moved done), refs/k3dm/moved/<stamp> is gone from the mirror (pre-fix red, proven: moved marker deleted, show-ref rc 128); the same test asserts refs/k3dm/pending/<stamp> is gone (unchanged behaviour)"
evidence:
  - id: E1
    proves: [M1, M2, M3, M4, M5, M6, M7, N1, N2, N3, N4, N5, N5b, N6, N6b, N7]
    kind: offline
    intent: "The mover's own tests, run against throwaway local git repos and a fake GitHub, show that: only release branches, main and deploy/hub are fetched, and fetching still works when main or deploy/hub is missing; a refusal names the branch that blocks it; a commit whose checks were all skipped does not count as passed; tags someone else pushed cannot use up or block a promote approval; a push that may have landed closes its approval instead of leaving it reusable, even when the follow-up lookup fails; odd bytes from git cannot crash the daemon; and every existing promote path still works."
  - id: E2
    proves: [M7, N1, N2, N3, N4, N5, N5b, N6, N6b, N7]
    kind: offline
    intent: "Claude, outside the worker sandbox, runs each new must_not test against the pre-fix promote_mover.py and sees it fail (M7 is a must kept here as a regression guard: green on pre-fix, red under its named mutant). Claude then breaks each guard on the fixed file and sees the matching test fail. Named mutants: restore '+refs/heads/*'; drop the cleanup step; drop the deploy/hub and main allow entries; drop newest from the message; drop the at-least-one-success rule; count all witnesses; filter foreign tags after the len>1 test; skip the R8 check; refuse in recover without checking ls-remote == sha; treat a failed ls-remote as not-at-sha; note_refusal on a final refusal; drop errors='replace'; delete the moved marker in drop_pending."
  - id: E3
    proves: [M1, M4]
    kind: live
    intent: "After the operator re-stages and reinstalls the promote daemon on the hub, the next approved remote promote either moves deploy/hub with its witness tag or gives a clear refusal, and the daemon's mirror holds only release branches, main and deploy/hub. Claude checks the mirror's ref list and the tag read-only."
interface:
  - "python3 -m pytest -q scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py"
  - "Mover(repo_url, repo_slug, api, ssh_command, workdir, clock, monotonic=, git=) and promote(engine, mover, id, sha, deadline): signatures and result dict unchanged; refusal codes unchanged; not_newest_branch message per Change 2; R8 refusal deploy_moved with approval final per Change 5"
```

### Pre-fix red record (Claude, m4-air, 2026-12-01, current `promote_mover.py`)

Scratch test files imported the real fixtures from `test_promote_mover.py` and ran against the unchanged module (`python3 -m pytest`):

- **Rev 1 set: 10 failed, 2 passed.** The passes are the controls (M2 mixed set gives `green`; M3 own witness gives `already_spent`).
  Failures: N1 (`feature/x` in the mirror); N2 (message without `v999`); N3 ×3 (`green`); N4 (a) fresh and (b) recover
  (`already_spent`); N5 recover (approval `kept`, `push_at` None); N6 (`UnicodeDecodeError` from `cat-file tag`); N7 (moved marker
  gone, rc 128).
- **Rev 2 additions: 5 failed, 3 passed.** Passes: M5 (no `deploy/hub` → bootstrap `deploy_moved`), M6 (recover with branch at old →
  `moved`), M7 (regression guard, green on pre-fix: no cleanup exists). Failures: N4 (c) (`witness_conflict` "multiple witness tags name this approval"); N4 (d)
  (`witness_conflict`, not `already_spent`); N5 fresh (approval `kept`); N5b (`push_at` None); N6b (`UnicodeDecodeError` at byte 0).
- **Baseline before any change:** `test_promote_mover.py` + `test_promote_daemon.py`, 181 passed.

## Worker environment and definition of done

- Repo k3d-manager, branch `k3d-manager-v1.47.0`. No network needed. Git is the system git (tests resolve it with `shutil.which`).
- Run `python3 -m pytest -q scripts/tests/bin/test_promote_mover.py scripts/tests/bin/test_promote_daemon.py` and `make lint-python`.
  Report the command, exit code and every failing line.
- For each must_not: break the guard, show the test red, restore, show green. List any that stayed green.
- Commit on the task branch only. List every choice this spec did not decide.

### Open questions for the operator

1. **Fail-closed reversal.** Change 4 reverses part 2d's deliberate fail-closed rule, under which a foreign witness blocked an id for
   good (residual R2d-1, "a denial of service, never a move"). With the engine as the authority and own witnesses still blocking,
   ignoring foreign tags allows no unapproved move. Confirm you want that trade (`docs/plans/v1.45.0-remote-promote-2d-mover.md:133-140`).
2. **R8 records never leave the engine.** After an R8 refusal (and today, after the recover-mode `witness_conflict` in
   `test_e9_m11_recover_exact_remote_tag_without_marker_is_final_witness_conflict`, `:534-545`), the record stays `approved` with
   `push_at` set. `expire()` skips such records (`hub_approval.py:315-320`), so it never expires. A new request for that `sha` is
   refused `rate_limited` for good, and the record counts toward the cap of 5 open records (`:330`); five such crashes block every
   request. Pick one:
   - (a) A follow-up `hub_approval.py` dispatch adds an engine transition to a FINAL state (for example `refused` with the reason
     kept) for mover-final refusals. It would be its own spec (wave 2 already touches `hub_approval.py` for the approval-store bug,
     same file, so it could ride there).
   - (b) Accept manual cleanup: a root operator edits or archives the record in the state directory. Write this down in
     `docs/howto/hub-promote.md`.

   R8 is crash-only and the remote promote has never moved live, so the exposure is small either way.
3. **Local gate mismatch.** The local `make hub-deploy` gate (`bin/k3dm-hub-promote:116-124`) keeps treating a no-success set as
   green. Align it in wave 2's hub-promote dispatch (same file), or leave it?
4. **New release branches.** A new release branch whose first push has only `neutral` or `skipped` checks cannot be promoted until a
   `success` run exists. Today's release heads all carry `success`, so this should not bite.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

Fable blind review of rev 1: NEEDS FIXES, no unapproved-move path found. Every finding was re-checked against the code before taking it.

| # | Finding | Disposition |
|---|---|---|
| 1 | BLOCKER: exact refspecs fail when the source ref is absent; the fixture origin has no `main`; a missing `deploy/hub` breaks `prime()` and turns the `:296` bootstrap refusal into `Unknown` | **Taken.** Reproduced (Proof 1, 12:06Z: rc 128, `couldn't find remote ref refs/heads/deploy/hub`). Mechanism: globs `deploy/hub*` / `main*` plus a cleanup that deletes non-exact names; one fetch, no extra network round trip. New must M5 (origin without `main` / without `deploy/hub`: `prime()` succeeds and `:296` still fires). |
| 2 | Change 5 keeps `push_at`; `expire()` skips such records (`hub_approval.py:316`), so the record stays `approved` forever while the wire says `final`; it refuses that `sha` and counts toward the cap (`:330`) | **Taken as an open question** (2: engine FINAL transition in a `hub_approval.py` dispatch, or documented manual cleanup). It also states that `deploy/hub` stays moved with no witness tag, an audit gap that is accepted, not closed. The same shape already exists for recover `witness_conflict` (`:534-545`); noted. |
| 3 | Fresh-mode same case (`:364-365`) still returns `kept`, and `promote()` notes it (`:459`), clearing `push_at`/`attempt` | **Taken.** Change 5 covers both modes; `promote()` re-raises a `final` refusal from `move()` without noting it; N5 covers the fresh path (pre-fix red: approval `kept`). |
| 4 | False claim that nothing outside the module reads `refs/k3dm/*`: the daemon reads `refs/k3dm/remote/heads/deploy/hub` at `:447-449` and `:512-513` (with `~1`/`~2`) | **Taken.** Listed under Contract readers (plus the probe push at `:514`, which the glob now fetches). New must M7 (regression guard; first written as must_not N8, moved to must at the coordinator's direction because it is green on pre-fix code): the cleanup never deletes `deploy/hub` or `main`. |
| 5 | Surviving mutants (N6 filter-before-cat-file; N4 filter-after-count; N5 over-eager and fail-open; N1 cleanup; E2 proves) | **Taken.** N6b (stub git printing `\xff`); N4 (c) foreign pair does not block and (d) own plus foreign gives `already_spent`, both as must_not; M6 positive control (recover with branch at old → fresh move); N5b failed `ls-remote` → `Unknown`; E2 mutants add "drop the cleanup step" and the others; E2 proves now include N2 and N6. Pre-fix reds recorded. |
| 6 | Files: name the unchanged control `:534`, the M1 argv home `:1239`, the touched `:968`, and `test_promote_daemon.py:693,1221` | **Taken.** All four named in Files; `:968`'s change is stated (final for the at-sha shapes). |
| 7 | The foreign-tag DoS is narrowed, not closed (pre-created future stamps → `tag_exists` `:313`; race → `witness_conflict` `:354`) | **Taken.** New "Residual risk" section: it stays until the tag ruleset exists. |
| 8 | Nits: use `self._ls_remote`; `attempt.old != sha` always true; R8 placement after `:403-404` and before `:405`; "own" = one `for-each-ref` compared by object id; cleanup by `k3d-manager-v` prefix, not `BRANCH` | **Taken, all.** The raw `ls-remote` suffix match was reproduced (Proof 1); `attempt.old != sha` dropped with the reason given. |
| 9 | Nit: wrong actor in the R8 "now" row: `finish_unmoved` (`hub_approval.py:442`) clears `push_at`/`attempt` before `note_refusal` | **Taken.** The row now names `finish_unmoved` (`:438-445`, clearing at `:442`); fresh mode has its own row naming `note_refusal` (`:424`). |
