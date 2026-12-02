# Bug: hub-promote's tag push runs the fast gate and loses the SSH connection after deploy/hub already moved

**Status:** LANDED — `73abe74e` on `k3d-manager-v1.47.0` (2026-12-01, dispatch `v1470-bug-tag-push`, Luna, 1 correction); offline-verified by Claude (fast_gate + hub_promote bats bash 5 115/115, fast_gate bash 3.2; red on pre-fix; 18/19 mutants killed, sha-regex survivor expected by the spec); live TP-E5 at the next hub-deploy
**Priority:** P2 — the promote stops half-done: `appsets-check`/`platform-ops` skipped and no audit tag, so `hub-rollback` loses this promotion; workaround is a re-run plus a hand-made tag
**Introduced by:** unknown (the pre-push fast gate and the tag push both predate this; the 2026-11-25 `v1460-prepush` fix exempted only `cloud-requests`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-01 (the delivering promote runs the old hook: `K3DM_SKIP_FAST_GATE=1 make hub-deploy`; TP-E5 is the deploy after that)
**Branch:** `k3d-manager-v1.47.0`
**Triage:** carry → v1.47.0 — operator, grooming 2026-11-29
**Classified:** P2 — Argon (`gemini-4-argon-medium`, blind), 2026-11-25: deploy stops after moving `deploy/hub`; re-run completes it, tag can be pushed by hand.
**Approval:** operator 2026-12-01 — "go ahead to put that into wave 2"; local `make hub-deploy` check-run gate alignment rides this fix (operator decision recorded in `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md:20`)
**Intent approved:** operator, 2026-12-01
**Review:** Fable blind review rev 1, 2026-12-01: NEEDS FIXES (1 blocker, 4 should-fix, 5 nits), all applied in rev 2 — see Review dispositions. Rev 3 (2026-12-01): operator chose OQ3 (b), containment check for deploy/hub pushes — see Rev 3 changes
**Prior art:** `docs/bugs/2026-11-08-hub-promote-no-op-promote-tags-and-breaks-rollback.md` (exact-slug glob; read, different root cause: no-op promotes tagging, push output hidden); `make find-similar-docs` unavailable (vector store context missing)
**Filed:** 2026-11-25
**Detected by:** operator, 2026-11-25 ~21:05 PST, `make hub-deploy REF=5d6807880d98916de5810a681c8f2642e3790efb` on m5

## Observed

```
   cf653419e..5d6807880  5d6807880d98916de5810a681c8f2642e3790efb -> deploy/hub
fast-gate: 73 more tests name touched files — run make test
Connection to github.com closed by remote host.
```

Read-only `make hub-promote-status` afterwards (Claude, m4): `deploy/hub` = `5d680788`, newest tag still
`hub-promote/20261126T002621Z` (the previous promote). No tag for this promote.

## Cause (from the code)

- `bin/k3dm-hub-promote:183-193`: push `deploy/hub` (lease), then create and push the annotated tag; a failed tag push
  dies with "deploy/hub moved, but tag push failed".
- `.githooks/pre-push:9-36`: only `refs/heads/cloud-requests` skips the fast gate. Both pushes run it; the tag push has
  an all-zero remote SHA, so no base is collected and `scripts/ci/fast_gate.sh` runs with no base (line 36). The SSH
  connection to GitHub sits idle while the gate runs and is closed by the remote.
- `bin/k3dm-hub-deploy:152`: a non-zero promote stops the run, so `appsets-check` and `platform-ops` (line 204) never run.

## Workaround

Re-run `make hub-deploy REF=<same sha>`: promote prints "deploy/hub is already at …; nothing to promote" and exits 0
(`bin/k3dm-hub-promote:409-411`), then the remaining steps run. The missing tag stays missing (rollback history gap)
unless created by hand with the same message format.

Applied 2026-11-25 ~21:40 PST (operator, m5): the re-run printed `hub-deploy: deploy/hub 5d68078..5d68078; reapply
skipped; appsets-check ok; platform-ops ok; exporter rolled out; launchd skipped 0` and `[platform-ops] applied
deploy/hub 5d6807880d98916de5810a681c8f2642e3790efb`. The promote tag is still missing.

## Fix direction (for triage)

Skip the fast gate in pre-push for `refs/heads/deploy/hub` and `refs/tags/hub-promote/*` (the commit was already gated
when it reached the release branch, and hub-promote requires green CI on it), or push the branch and tag in one
`git push` so the hook runs once; make a failed tag push retryable without re-moving the ref.

## Recurrence — 2026-12-01

Operator, m5, ~03:53-04:04 PST: `make hub-deploy REF=eddb9488bfccdda6f44163b9d7e3ed858798465c` (tw-stock-demo v0.0.4 pin).
`deploy/hub` moved `6e49dd315..eddb9488b`; the pre-push hook then ran the gate on the tag push for 622 s
(`SLOWEST scripts/tests/bin/makefile_test_all.bats 250s`, `TOTAL 622s`), ended `error: failed to push some refs`, and
`[hub-promote] ERROR: deploy/hub moved, but tag push failed (hub-promote/20261201T115326Z)`; `hub-deploy: stopped at
promote` (wall time 10m58s). Read-only check right after (Claude via the operator's hub pane, 04:04 PST): origin
`deploy/hub` = `eddb9488`, tag `hub-promote/20261201T115326Z` absent on origin; `hub-tw-stock-demo` OutOfSync/Healthy on
the old revisions (`880c079…`, `eddb9488…`) with the old `tw-stock-demo-dashboard` ConfigMap still present, i.e. the
steps after promote (ApplicationSet apply) did not run. Workaround again: second `make hub-deploy` run.

## Fix spec — rev 4 (Claude, 2026-12-01)

Everything the worker needs is in this section. Base: `k3d-manager-v1.47.0` at the commit this doc lands in.
Risk: medium. It changes which pushes the local pre-push gate runs for (a deploy/hub push skips only for a commit already
on origin or recorded by a promote tag), and tightens the local promote check-run gate.

### Proofs (external behaviour)

1. **What git hands the pre-push hook, at the hub's and m4's git.** Homebrew git 2.56.1 (`git --version`, m4-air,
   2026-12-01). The installed `git help -m githooks` (pre-push): one stdin line per ref,
   `<local-ref> SP <local-object-name> SP <remote-ref> SP <remote-object-name> LF`; a new remote ref has an all-zero
   remote object name; a deletion has `(delete)` as local ref; "If the local commit was specified by something other than
   a name which could be expanded (such as HEAD~, or an object name) it will be supplied as it was originally given"; a
   non-zero exit aborts the push "without pushing anything". So the hook must decide by **remote ref**, never by local
   ref: `bin/k3dm-hub-promote:183` pushes `"$new:refs/heads/$BRANCH"`, whose local ref is the bare SHA.
   Scratch capture (m4-air, 2026-12-01, local bare remote, capture hook), one push of `<sha>:refs/heads/deploy/hub` plus
   `refs/tags/hub-promote/<stamp>`:
   ```
   <n2> <n2> refs/heads/deploy/hub <old>
   refs/tags/hub-promote/20261201T000001Z <tag-object> refs/tags/hub-promote/20261201T000001Z 0000000000000000000000000000000000000000
   ```
2. **The connection is held open while the hook runs.** In the same scratch run the stub `scripts/ci/fast_gate.sh`
   counted live `git-receive-pack` processes while it ran: `1` for the branch push and `1` for the tag push. git has
   already opened the transport and read the remote's ref advertisement (that is where `<remote-object-name>` comes
   from) before it runs the hook, and the remote end waits idle until the hook returns. Over SSH to GitHub that idle
   session is what was closed: 2026-11-25 "Connection to github.com closed by remote host" after the gate; 2026-12-01 the
   gate ran 622 s on the tag push, then `error: failed to push some refs`. GitHub's idle limit is not documented; this
   spec does not depend on its value, only on the hook not running a minutes-long gate for promote refs.
3. **GitHub check-run conclusions include `neutral` and `skipped`.** Real `neutral` runs exist on this repo (CodeQL;
   `gh api`, m4-air, 2026-12-01, recorded in `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md` Proof 2). The
   daemon's mover now returns `none` for a set with no `success` (`scripts/lib/promote_mover.py:191-194`, landed
   `371975de`); the local gate still calls such a set green.
4. **A local ref is passed verbatim and may contain spaces.** Same git, m4-air, 2026-12-01T19:06Z: in a scratch repo with
   the current hook (bash 3.2 `/bin/bash`), a stub gate and a local bare remote, a commit with message
   `a b refs/heads/deploy/hub c` pushed as `'HEAD^{/a b refs/heads/deploy/hub c}:refs/heads/main'` gives the stdin line
   `HEAD^{/a b refs/heads/deploy/hub c} <sha> refs/heads/main 000…0`. The current left-to-right `read -r local_ref _
   remote_ref remote_sha` (`.githooks/pre-push:9`) yields `remote_ref=refs/heads/deploy/hub`: the main guard did not
   fire and the gate ran with base `c} <sha> refs/heads/main 000…0` (refused only because the stub gate exits 1).
   The last two fields (remote ref, remote object name) cannot contain spaces, so they must be taken from the right.
5. **Containment, from local refs only (rev 3).** Same git, m4-air, 2026-12-01 (scratchpad `tp-rev3/run.sh`, not
   committed; local bare remote):
   - `git for-each-ref --count=1 --contains <sha> --format='%(refname)' refs/remotes/origin/` prints a ref for a commit
     on a fetched origin branch and nothing for a local-only commit.
   - `git for-each-ref --points-at <sha> 'refs/tags/hub-promote/*'` matches an **annotated** promote tag whose target is
     `<sha>` (record_move creates annotated tags, `bin/k3dm-hub-promote:192`).
   - **Staleness:** remote-tracking refs change only on fetch. A branch deleted on the remote stays in `refs/remotes/origin/`
     until `git fetch --prune` (scratch: contained before prune, not after); a branch pushed by someone else is absent
     until fetched. `bin/k3dm-hub-promote` runs `git fetch "$REMOTE" --prune` before promote (`:406`) and rollback
     (`:245`), so its own pushes are checked against fresh refs; `resolve_on_origin` (`:80-90`) already refuses a promote
     target not reachable from an origin branch (`branch -r --contains`, `:88`).
   - Cost on m4's k3d-manager clone (79 remote-tracking refs): `real 0.14` s.
   - **Rollback targets on GitHub today** (m4-air, 2026-12-01; `git ls-remote --heads origin` = 12 live branches; every
     `hub-promote/*` tag fetched read-only and its `old:`/`new:` SHAs checked with `git branch -r --contains`, filtered to
     live branch names): every tag SHA from `hub-promote/20261117T121641Z` onward is contained in a live branch
     (`k3d-manager-v1.45.0`, `-v1.45.1`, `-v1.46.0`, `-v1.47.0` or `deploy/hub`), including the next rollback target
     `15660f42` (old of `20261128T011506Z`, on `k3d-manager-v1.46.0`) and the two untagged olds `a06ad924`
     (`-v1.45.1`) and `5d680788` (`-v1.46.0`). Every tag SHA before 2026-11-17 is contained in **no** live branch (their
     release branches were deleted and not merged by ancestry into `main`), but each is the target of a `hub-promote/*`
     tag (peeled), except `34584e03` (old of `20261110T115516Z`, about 40 rollbacks deep), which is neither.
     So containment alone covers every realistic rollback; the promote-tag clause covers deep rollbacks once the
     release branch is deleted; the rest fall back to the gate (today's behaviour).
   - **The hub checkout (rev 4).** Read-only capture on m5-air.local, 2026-12-01, git 2.56.1, in the operator's hub pane
     (k3d-manager checkout): `git config --get-all remote.origin.fetch` → `+refs/heads/*:refs/remotes/origin/*` (all
     branches, not `--single-branch`); `git for-each-ref --count=1 --contains 15660f42 refs/remotes/origin/` →
     `refs/remotes/origin/k3d-manager-v1.46.0`; `git tag --points-at 15660f42` → `hub-promote/20261127T235235Z`; 57 local
     `hub-promote/*` tags; 13 remote-tracking branches. So the next rollback target is known on the hub by both clauses.
   - **Clause semantics.** The tag clause uses `--points-at` (exact target), not `--contains`; a `--contains` variant would
     also accept ancestors of promoted commits, which is harmless but wider, so the tests do not distinguish it (see
     dispositions). The hook hardcodes `refs/remotes/origin/` although git passes the remote name as `$1`: hub-promote
     always pushes to `origin` (`bin/k3dm-hub-promote:13`, `readonly REMOTE=origin`), and a push to another remote then
     finds nothing known and runs the gate.

### Change 1 — pre-push skips the fast gate for promote refs only, and deploy/hub only for a known commit (`.githooks/pre-push`)

- **Parse from the right (blocker fix, rev 2).** Replace the left-to-right `read` at `:9` with a whole-line read and
  right-anchored expansions, bash 3.2-safe:
  ```bash
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -n "$line" ]] || continue
    remote_sha=${line##* }; rest=${line% *}
    remote_ref=${rest##* }; rest=${rest% *}
    local_ref=${rest% *}
  ```
  This loop is shared, so **the main guard's parsing changes too** (its condition and messages do not). The
  `|| [[ -n "$line" ]]` keeps a final line without LF, which would otherwise be dropped and read as "no other ref".
  Rev 3 also needs the local object name: after `local_ref=${rest% *}` take `local_sha=${rest##* }` (the field before the
  remote ref; an object name has no spaces).
- Classify each stdin line by `remote_ref` (rev 3 adds a check on that line's `local_sha` for deploy/hub). A **promote
  ref** is:
  - a ref starting `refs/tags/hub-promote/` with at least one more character (no content check: the gate never inspected
    tag content, and the tag push follows the branch push whose commit was checked); or
  - exactly `refs/heads/deploy/hub`, **not** a deletion, whose `local_sha` is **known** (rev 3, operator OQ3 (b)):
    `git for-each-ref --count=1 --contains "$local_sha" --format='%(refname)' refs/remotes/origin/` prints a ref, **or**
    `git for-each-ref --count=1 --points-at "$local_sha" --format='%(refname)' 'refs/tags/hub-promote/*'` prints a ref.
    Local refs only: the hook does **no** fetch and no network call. Before calling git, require
    `[[ "$local_sha" =~ ^[0-9a-f]{40,64}$ ]]` and not all zeros (all zeros = deletion); otherwise the line is not known.
    Both git calls end in `2>/dev/null || true`: the hook runs under `set -euo pipefail` (`.githooks/pre-push:2`), and
    `known=$(git for-each-ref --contains zzzz …)` exits 129 (`error: malformed object name`) and kills the hook, which
    refuses the push instead of running the gate (proven, Pre-fix red record). Any git error therefore counts as not
    known.
  - A `refs/heads/deploy/hub` line that is not known, or is a deletion, is an **other ref**: the gate runs exactly as
    today (base = the old deploy/hub, or no base for a new ref). It is never refused for this reason — refusing would
    block a break-glass hand push that today only costs a gate run; falling back keeps today's behaviour, so nothing is
    weakened. Nothing else counts: not `refs/heads/deploy/hub-x`,
  `refs/heads/deploy/hubx`, `refs/heads/hub-promote/x`, `refs/tags/hub-promote-x/1`, `refs/tags/v1`.
- The main guard (`:11-21`) runs first for every line; its logic and messages are unchanged, only the parsed fields
  now come from the right.
- **Deletions** are recognised by an all-zero `local_sha`. `:refs/tags/hub-promote/<x>` is a promote ref and skips. `:refs/heads/deploy/hub` (rev 3) is an other
  ref and the gate runs: there is no commit to check, and deleting the ref the hub follows is extraordinary, so it keeps
  today's behaviour. A `(delete)` of any other ref sets the other-ref flag and the gate runs.
- `refs/heads/cloud-requests` keeps its current handling and message (`:22-25`, `:31-32`).
- A promote ref sets a flag and does **not** add a base, the same way cloud-requests does today.
- Decision order after the loop:
  1. `K3DM_SKIP_FAST_GATE=1` — unchanged (`:29-30`).
  2. Only cloud-requests lines — unchanged message.
  3. `saw_promote && !saw_other` (at least one promote ref, no other ref; cloud-requests lines allowed; empty stdin
     falls through to 4) — print exactly
     `pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)`, then exit 0.
  4. Anything else (any other ref present, alone or mixed) — the gate runs as today, with today's bases. A mixed push
     with a new other ref and no base still runs `scripts/ci/fast_gate.sh` with no base (`:35-36`).
- No new environment variable, no new bypass.
- **Residual risk (rev 3, after operator OQ3 (b)).** A hand push `git push origin <commit>:refs/heads/deploy/hub` of a
  commit that is **not** on a fetched origin branch and not a promote-tag target (a local, unpushed or unreviewed
  commit) still runs the gate, as today. What remains:
  - A hand push of a commit that **is** on origin (any branch, including an unmerged topic branch or a force-pushed
    commit already on origin) skips the gate. The gate never inspected the pushed commit, only the working tree
    (`scripts/ci/fast_gate.sh:124-139`); the real controls are `bin/k3dm-hub-promote` (green CI, containment, typed
    confirmation) and the server-side ruleset, not yet active (`docs/howto/promote-authority.md:29-37`).
  - **Stale remote-tracking refs are permissive one way:** a branch deleted on GitHub stays in `refs/remotes/origin/`
    until `fetch --prune`, so its commits still count as known (they were on origin once). A branch not yet fetched makes
    its commits unknown, which only costs a gate run. hub-promote prunes before every push (Proof 5).
  - The check reads local refs, which the operator can create (`git update-ref`, `git tag`); it guards against
    accidents (pushing a local-only commit), not against a deliberate operator.
  - Rollback: the hub checkout tracks all branches and holds 57 promote tags (Proof 5), so the next rollback targets are
    known. A rollback to a target that is neither on a fetched branch nor tagged (for example `34584e03`) falls back to
    the gate (slow, as today), never to a wrong skip; the operator can then run `K3DM_SKIP_FAST_GATE=1 make hub-rollback`.

### Change 2 — the local promote gate needs at least one successful check run (`bin/k3dm-hub-promote`)

- `classify_check_runs` (`:116-124`): keep the lookup, `count`, `pending` and `failed` steps and their return codes
  (2 lookup failure, 3 no runs, 1 pending or failed). After them, count runs whose `conclusion == "success"`; if zero,
  return **4**. Return 0 only when pending and failed are 0 and at least one run succeeded.
- `check_runs` (`:126-134`): add `4) die "no GitHub check run succeeded for $sha (only neutral or skipped)"`. Existing
  messages unchanged.
- `is-green` (`:313-320`): `1|3|4) exit 3`. Exit 2 stays lookup failure. `bin/k3dm-repo-sync:166-172` reads exit 3 as
  "not green, try the next candidate", so a no-success commit is skipped there too, matching the daemon.
- `SKIP_CHECK_RUNS=1` and the `--approval` path are unchanged.

### Change 3 — tests

- **`scripts/tests/lib/fast_gate.bats`** (reuse `_setup_pre_push_cloud_requests_fixture`, `:203-219`: broken `one.bats`
  makes the real gate fail; every test asserts the fixture origin is the scratch bare remote first, as the fixture does):
  - **Known commit setup (rev 3):** for every test that expects a deploy/hub skip, first push the commit with hooks off
    to a scratch origin branch (`git -c core.hooksPath=/dev/null push -q origin HEAD:refs/heads/rel`, which also writes
    `refs/remotes/origin/rel`) and assert `git for-each-ref --contains HEAD refs/remotes/origin/` lists it.
  - P1 new `refs/heads/deploy/hub` (all-zero remote SHA), known commit: exit 0, the exact skip line, no `PASS scripts/tests/`,
    `FAIL scripts/tests/` or `TOTAL`, remote ref equals HEAD. Positive control in the same test: the same commit to
    `refs/heads/topic` fails with `FAIL scripts/tests/lib/one.bats`.
  - P2 existing `refs/heads/deploy/hub` (non-zero remote SHA, pushed as `<sha>:refs/heads/deploy/hub` by object name,
    as `bin/k3dm-hub-promote:183` does): skipped, ref moved.
  - P3 annotated tag `refs/tags/hub-promote/20261201T000000Z`: skipped, tag on the remote.
  - P4 one push of `<sha>:refs/heads/deploy/hub` plus the tag plus cloud-requests: skipped.
  - P5 mixed: deploy/hub plus `HEAD:refs/heads/topic`, and hub-promote tag plus `refs/tags/v1`: gate runs and fails,
    no skip line, neither remote ref moved.
  - P6 near-miss names (each alone): `refs/heads/deploy/hub-x`, `refs/heads/deploy/hubx`, `refs/heads/hub-promote/x`,
    `refs/tags/hub-promote-x/1`: gate runs and fails.
  - P6 also (rev 2): a local promote-named ref pushed elsewhere — local branch `deploy/hub` pushed as
    `deploy/hub:refs/heads/topic`, and `refs/tags/hub-promote/x:refs/heads/topic` — runs the gate and fails.
  - P7 main guard: `HEAD:refs/heads/main` alongside deploy/hub is refused with `refusing to push`; remote main absent.
  - P8 spaced local ref (rev 2, Proof 4): commit message `a b refs/heads/deploy/hub c`;
    `'HEAD^{/a b refs/heads/deploy/hub c}:refs/heads/topic'` runs the gate and fails (no skip line, topic absent); the same
    expression to `refs/heads/main` is refused with `refusing to push` (remote main absent).
  - P9 deletions (rev 3): with deploy/hub and a hub-promote tag present on the scratch remote, `:refs/tags/hub-promote/<x>`
    is skipped (skip line, tag deleted); `:refs/heads/deploy/hub` runs the gate and fails (ref kept); `:refs/heads/topic`
    pushed together with a known `<sha>:refs/heads/deploy/hub` runs the gate and fails (neither ref changed).
  - P10 not known (rev 3): HEAD is a local-only commit (the fixture's `broken-one`, not on any origin branch, no tag).
    Rev 4: also create `git update-ref refs/remotes/fork/x HEAD` and `git update-ref refs/remotes/origin-x/x HEAD`, assert
    both refs exist, and assert the gate still runs (kills "containment against any remote").
    `HEAD:refs/heads/deploy/hub` as a new ref and as an existing ref (remote deploy/hub created first with hooks off at
    the fixture base) both run the gate and fail; no skip line; remote deploy/hub unchanged; the gate's failure output
    (`FAIL scripts/tests/lib/one.bats`) is shown, i.e. it fell back to the gate and was not refused by a new message.
  - P11 promote-tag target (rev 3): HEAD not on any origin branch, local annotated tag `hub-promote/20261201T000000Z` at
    HEAD (not pushed). `HEAD:refs/heads/deploy/hub` is skipped. Control in the same test, **run first** (rev 4): a
    lightweight or annotated tag `v1` (not `hub-promote/`) at a different local-only commit that is **not an ancestor** of
    the commit the skip half pushes does not make that commit known (gate runs). After each push assert the remote
    deploy/hub moved (or not) so the hook is known to have seen a deploy/hub line.
  - P12 tracking freshness (rev 3, isolated in rev 4): (a) write the commit to the remote branch `other` directly with
    `git --git-dir=<bare> fetch <fixture> HEAD:refs/heads/other` (no tracking ref in the fixture): deploy/hub push runs
    the gate and `refs/remotes/origin/other` is still absent afterwards (the hook did not fetch); after
    `git fetch origin` it skips. (b) uses a **different commit** from (a) and runs the prune half first: the commit is on
    fetched `refs/remotes/origin/gone`, `gone` is deleted on the bare remote, `git fetch --prune origin`, then the
    deploy/hub push runs the gate. Then, with a fresh commit on a fresh `gone2` (fetched, then deleted on the remote, no
    prune), the push skips (documented permissive case). A successful deploy/hub push updates
    `refs/remotes/origin/deploy/hub`, which would make the commit known regardless, so the two halves never reuse a commit,
    and each asserts the remote deploy/hub differed from the commit before the push (the hook saw a real deploy/hub line,
    not empty stdin).
  - P13 crafted stdin (rev 4): run the hook directly (`printf '%s\n' "<line>" | "$hook" origin <url>`) with
    `refs/heads/x zzzz refs/heads/deploy/hub 0000…` and with a well-formed but absent 40-hex sha: in both, the stub
    gate ran, no skip line, and the hook did not exit 129.
  - Existing cloud-requests tests and the `K3DM_SKIP_FAST_GATE` test stay green unchanged.
- **Hook path overridable (rev 2):** both suites take the hook from `${TEST_PRE_PUSH:-$REPO/.githooks/pre-push}` (mirroring
  `TEST_HUB_PROMOTE` at `scripts/tests/bin/hub_promote.bats:36`), so the verifier can run P1-P13 and H1 against the pre-fix
  hook and mutants without editing the tests. Where `fast_gate.bats` already copies the real hook, route that copy
  through the variable.
- **`scripts/tests/bin/hub_promote.bats`:**
  - H1 end to end (rev 3: the promote target and the rollback target must be on a scratch origin branch, as
    `resolve_on_origin` already requires for promote; assert both with `git for-each-ref --contains` before the run):
    copy the hook (`${TEST_PRE_PUSH:-…}`) into the scratch `$WORK`, set `core.hooksPath=.githooks`
    there, and add a stub `$WORK/scripts/ci/fast_gate.sh` that appends a line to a log under `$BATS_TEST_TMPDIR` and
    exits 1. Assert the hook path resolves inside `$WORK` first. Then `_run_promoter_tty promote success promote "$A_SHA" 1`
    (or the suite's equivalent) exits 0, `deploy/hub` is `$A_SHA`, a `hub-promote/*` tag exists on origin, and the gate
    log is empty. Same for rollback. Positive control in the same test: a plain `git -C "$WORK" push origin HEAD:refs/heads/topic`
    writes the gate log and fails.
  - Extend the gh stub (`:97-123`) with modes `neutral-only`, `skipped-only`, `neutral-skipped` and
    `success-neutral-skipped` (one JSON run per line, the existing shape). Keep the capture comment and add one naming
    Proof 3.
  - C1: for each of the three no-success modes, `promote` exits non-zero with `no GitHub check run succeeded`,
    `deploy/hub` unchanged, no `hub-promote/*` tag; `is-green` exits 3.
  - C2 (positive control): `success-neutral-skipped` promotes and `is-green` exits 0.
  - Existing M4 (`:196-208`), N2 page31 (`:429-437`) and E1 (`:531+`, two hook calls per promote) stay green unchanged.

### Change 4 — docs

- `docs/howto/fast-gate.md:7`: add "The pre-push hook skips the gate when every pushed ref is `cloud-requests`, a
  `hub-promote/*` tag, or `deploy/hub` set to a commit already on a fetched origin branch (or the target of a local
  `hub-promote/*` tag); a push that includes any other ref, deletes `deploy/hub`, or sets it to any other commit runs it.
  The check reads local refs only; run `git fetch --prune` first for an accurate result. A rollback to an old commit
  that is on no fetched branch and has no local `hub-promote/*` tag runs the gate; if that is too slow, run it as
  `K3DM_SKIP_FAST_GATE=1 make hub-rollback`."
- `docs/howto/hub-promote.md:122-124` (the `BREAK_GLASS` paragraph): after "Green checks" add "(every run completed,
  none failed, at least one succeeded)".

## Files

| File | Change |
|---|---|
| `.githooks/pre-push` | Change 1 |
| `bin/k3dm-hub-promote` | `:116-134`, `:313-320` (Change 2) |
| `scripts/tests/lib/fast_gate.bats` | P1-P13, `TEST_PRE_PUSH` override (Change 3) |
| `scripts/tests/bin/hub_promote.bats` | gh stub modes, H1, C1, C2, `TEST_PRE_PUSH` override (Change 3) |
| `docs/howto/fast-gate.md` | `:7` (Change 4) |
| `docs/howto/hub-promote.md` | `:122-124` (Change 4) |

## Contract readers

Contracts: which pushes the pre-push hook gates, and the meaning of a green local check-run gate. From
`git grep -n "pre-push\|K3DM_SKIP_FAST_GATE\|is-green\|classify_check_runs\|deploy/hub" -- bin scripts .githooks Makefile`,
2026-12-01:

- **writer:** `.githooks/pre-push:9-37` — edited.
- **writers through the hook:** `bin/k3dm-hub-promote:183` (deploy/hub, lease) and `:193` (tag), reached by
  `make hub-promote`, `make promote` (`Makefile:557-560`, calls `hub-promote`), `make hub-deploy`
  (`bin/k3dm-hub-deploy:152`, no `--approval`) and `make hub-rollback` (`Makefile:549-550`). Unchanged; promote always
  stops running the gate, rollback when its target is known (Proof 5). `git_push` (`bin/k3dm-hub-promote:20`) does not unset `K3DM_SKIP_FAST_GATE`.
- **any hand push** of a `hub-promote/*` tag, or of `deploy/hub` to a known commit: also stops running the gate
  (residual risk, rev 3). A hand push of `deploy/hub` to an unknown commit, or a deletion, runs it as today.
- **new readers in the hook (rev 3):** `refs/remotes/origin/*` — writers: `git fetch` (`bin/k3dm-hub-promote:245,406`
  with `--prune`, `:344` approval path, and any operator fetch) and `git push` to origin (updates the tracking ref);
  `refs/tags/hub-promote/*` (local) — writers: `record_move` `git tag -a` (`bin/k3dm-hub-promote:192`) and fetch tag
  following. Both unchanged.
- **not a reader:** `scripts/hooks/pre-push` is a legacy main-guard copy, not installed (`core.hooksPath=.githooks`).
- **not through the hook:** `scripts/lib/promote_mover.py:92` runs every git call with `core.hooksPath=/dev/null`
  (pushes `:354,365,410`), so the `--approval` path (`bin/k3dm-hub-deploy:140`) never ran the gate. Unchanged.
- **separate bypass:** `bin/k3dm-codex-dispatch:1574` reads `K3DM_SKIP_FAST_GATE` for land. Unchanged.
- **writer:** `bin/k3dm-hub-promote:116-124` — edited. **Readers:** `check_runs` `:126-134` and `is-green` `:313-320`
  (edited); `bin/k3dm-repo-sync:166-172` (exit 0 green, 3 next candidate, else unknown; unchanged, now also skips
  no-success commits). `scripts/tests/bin/repo_sync_promote_backlog.bats:43-51` runs the real `is-green` with a gh stub
  emitting only success or in_progress, so it stays green unchanged.
- **tests:** `scripts/tests/lib/fast_gate.bats:179-328` (pre-push suites) and `:447-449` (linked-worktree test, copies
  the real hook), `scripts/tests/bin/hub_promote.bats:196-208,395-403,429-437,519-528,531+,603-618` (check-run modes and
  pre-push) — extended, existing cases unchanged.
- **docs:** `docs/howto/fast-gate.md:3,7`, `docs/howto/hub-promote.md:122-124`, `docs/howto/makefile.md:231` and
  `docs/howto/hub-sync.md:27-28` (is-green exit codes; still true).

## What NOT to do

- Do not add an environment variable or flag that skips the gate; do not change `K3DM_SKIP_FAST_GATE`.
- Do not fetch, call `ls-remote` or touch the network from the hook (rev 3); read local refs only.
- Do not refuse an unknown deploy/hub push; fall back to the gate. Do not let a git error in the known check exit the hook
  (`set -e`): validate the sha first and end both calls in `2>/dev/null || true`. Do not count local branches (`refs/heads/`), other
  remotes, or tags outside `refs/tags/hub-promote/` as known; do not skip a deploy/hub deletion.
- Do not parse stdin fields from the left (`read -r local_ref _ remote_ref remote_sha`): a local ref can contain spaces
  (Proof 4). Take remote object name and remote ref from the right.
- Do not decide by `local_ref`, alone or OR-ed with `remote_ref`; do not use a prefix like `refs/heads/deploy/` or a glob that matches `deploy/hub-x`.
- Do not skip the gate for a mixed push; do not change the main guard's condition or messages (only its field parsing)
  or the cloud-requests handling.
- Do not change `record_move`, the lease, the tag message, `--approval`, `SKIP_CHECK_RUNS`, `scripts/lib/promote_mover.py`
  or `bin/k3dm-hub-deploy`. A one-push branch-plus-tag change and a retry for a missing tag are out of scope (open
  question 1).
- Do not touch the hub, GitHub refs or any remote; tests use scratch bare remotes only. Do not commit; Claude lands.

## Acceptance

```yaml
must:
  - id: TP-M1
    text: a push whose every remote ref is refs/tags/hub-promote/<name> or refs/heads/deploy/hub set to a known commit (contained in a refs/remotes/origin/* ref, or the target of a local refs/tags/hub-promote/* tag), optionally with refs/heads/cloud-requests, exits 0 without running scripts/ci/fast_gate.sh and prints "pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)", for new and existing remote refs and for an object-name local ref
  - id: TP-M2
    text: make hub-promote / hub-deploy (always) and make hub-rollback (when its target is known) with the real .githooks/pre-push move deploy/hub and push the hub-promote tag without running the fast gate
  - id: TP-M3
    text: the local check-run gate (promote and is-green) passes only when every run completed, none failed and at least one succeeded; success+neutral+skipped stays green; pending, failed, empty and lookup-failure results keep their current exit codes and messages
  - id: TP-M4
    text: docs/howto/fast-gate.md and docs/howto/hub-promote.md describe the skipped refs and the at-least-one-success rule
must_not:
  - id: TP-N1
    text: a deploy/hub or hub-promote tag push runs the fast gate (red on pre-fix, proven in the Pre-fix red record)
  - id: TP-N2
    text: a push mixing a promote ref with any other ref, or a near-miss name (deploy/hub-x, deploy/hubx, heads/hub-promote/x, tags/hub-promote-x/1), skips the gate
  - id: TP-N3
    text: a push to main alongside deploy/hub, or a push whose local ref contains spaces and the text refs/heads/deploy/hub (to main or to another branch), gets past the main guard or skips the gate (red on pre-fix for the main case, proven in Proof 4)
  - id: TP-N4
    text: a commit whose check runs are all neutral, all skipped, or neutral+skipped is promoted by make hub-promote or reported green by is-green (red on pre-fix, proven)
  - id: TP-N5
    text: a deploy/hub push of a commit that is not in any refs/remotes/origin/* ref and not the target of a local refs/tags/hub-promote/* tag, a malformed or absent local object name, or a deletion of deploy/hub, skips the gate or is refused (including the hook exiting on a git error) instead of running it (mutant guard — pre-fix always runs the gate; killed by the containment mutants)
evidence:
  - id: TP-E1
    proves: [TP-M1, TP-N1, TP-N2, TP-N3, TP-N5]
    kind: offline
    command: >-
      bats scripts/tests/lib/fast_gate.bats under bash 5 and bash 3.2 (clean env -i PATH), Claude on m4. P1-P13 run. P1-P4 red on the
      pre-fix hook (TEST_PRE_PUSH pointing at the 438d0c4b hook); P8 main case red on pre-fix. Mutants, each killed:
      promote-ref match widened to refs/heads/deploy/*; match done on local_ref; match on local_ref OR remote_ref;
      fields parsed from the left; mixed push treated as skip (promote flag checked before the other-ref flag); main
      guard moved after the skip; deletion of a non-promote ref not counted as other. Rev 3 mutants (P10-P12): the
      containment check removed (any deploy/hub skips); containment against refs/remotes/ (any remote) or refs/heads/
      instead of refs/remotes/origin/; the tag clause matching refs/tags/* instead of refs/tags/hub-promote/*; a
      deploy/hub deletion classed as promote; an unknown deploy/hub refused (exit 1 with a new message) instead of
      running the gate; the hook running git fetch before the check (P12a must then still see the unfetched case — the
      test asserts no fetch happened by checking refs/remotes/origin/other is still absent after the push). Rev 4:
      the `2>/dev/null || true` guard removed (P13 fails: hook exits 129); the sha regex removed (P13 still green
      only with the guard — named so the verifier checks both). Not distinguished, by design: the tag clause using
      --contains instead of --points-at (wider but harmless, Proof 5)
    intent: >-
      Pushing or deleting a promote tag, or pushing deploy/hub to a commit that is on a
      GitHub branch this machine has fetched (even if since deleted there) or recorded by an earlier promote, no longer
      runs the slow pre-push tests. Pushing deploy/hub to a commit that exists only on this machine, deleting
      deploy/hub, a push that also carries any other branch or tag, a lookalike or disguised name, and a push to main
      are still checked as before.
  - id: TP-E2
    proves: [TP-M2, TP-N1]
    kind: offline
    command: >-
      bats scripts/tests/bin/hub_promote.bats (bash 5 and 3.2), Claude on m4: H1 promote and rollback (targets on a
      scratch origin branch) with the real hook
      and a failing stub gate leave the gate log empty and create the tag; its positive control fails a topic push. H1
      red on the pre-fix hook (the H1 rollback target is on a scratch origin branch, so it is known)
    intent: >-
      A local promote or rollback with the repo's real hook moves deploy/hub and records the
      rollback tag in one go, instead of stopping half-done after a long test run.
  - id: TP-E3
    proves: [TP-M3, TP-N4]
    kind: offline
    command: >-
      same hub_promote.bats run: C1 three no-success modes refused (promote non-zero, deploy/hub unchanged, no tag,
      is-green 3), C2 success+neutral+skipped green; C1 red on pre-fix. Mutants: the success count check removed → C1
      fails; is-green mapping `1|3)` without 4 (falls to `*) exit 2`, lookup failed) → C1 fails
    intent: >-
      A local promote refuses a commit whose checks were all skipped or neutral, the same rule
      the remote promote daemon already uses; a commit with at least one passing check still promotes.
  - id: TP-E4
    proves: [TP-M4]
    kind: offline
    command: Claude reads the two docs diffs against Change 4; make test-pytest doc-link checks green
    intent: >-
      The guides say which pushes skip the pre-push tests and what "green checks" means for a
      local promote.
  - id: TP-E5
    proves: [TP-M2]
    kind: live
    command: >-
      operator, next make hub-deploy REF=<sha> on m5 after the promote that delivers this fix (see Operator note):
      output shows the skip line for both
      pushes and "[hub-promote] moved deploy/hub to … and recorded hub-promote/…"; Claude then runs read-only
      make hub-promote-status and git ls-remote origin 'refs/tags/hub-promote/*' through the operator's hub pane and
      confirms the new tag exists
    intent: >-
      On the hub, the next real deploy finishes in one run and leaves its rollback tag.
interface:
  - .githooks/pre-push promote-ref skip line "pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)"
  - .githooks/pre-push known-commit rule for refs/heads/deploy/hub (refs/remotes/origin/* containment or local refs/tags/hub-promote/* target; local refs only; unknown or deletion → gate)
  - bin/k3dm-hub-promote classify_check_runs return 4 = no successful run; check_runs message "no GitHub check run succeeded for <sha> (only neutral or skipped)"; is-green exit 3 for it
```

## Pre-fix red record (Claude, m4-air, 2026-12-01)

- **TP-N1** — scratch repo with the current `.githooks/pre-push` (copied from `438d0c4b`), a stub
  `scripts/ci/fast_gate.sh` that logs and exits 1, local bare remote (script:
  scratchpad `tagpush-proof.sh`, not committed). `<new>:refs/heads/deploy/hub` push: refused, remote ref unmoved, gate
  log `FASTGATE_RAN base=<old>`. Tag push `refs/tags/hub-promote/20261201T000000Z` after deploy/hub moved: refused,
  0 tags on the remote, gate log `FASTGATE_RAN base=<none>` (no base → the full gate, the 622 s case). Both red.
- **TP-N4** — the current `classify_check_runs` expressions on `{"status":"completed","conclusion":"neutral"}` plus
  `{"status":"completed","conclusion":"skipped"}`: `count` 2, `pending` 0, `failed` 0 → returns 0 (green). Red.
- **TP-N3 (spaced local ref, Proof 4)** — m4-air, 2026-12-01T19:06Z, git 2.56.1, `/bin/bash` 3.2, hook from `438d0c4b`,
  local bare remote (scratchpad `tp-blocker/run.sh`, not committed): `'HEAD^{/a b refs/heads/deploy/hub c}:refs/heads/main'`
  was not refused by the main guard; gate log `FASTGATE_RAN base=c} 3a6b9b80… refs/heads/main 0000…`; the push failed
  only because the stub gate exits 1. Right-anchored parse of the same line gives `remote_ref=refs/heads/main`. Red.
- **TP-N5 / rev 3 (mutant guard, not red on pre-fix)** — m4-air, 2026-12-01, git 2.56.1, macOS 26.5.2, hook as of
  `f2a5f7a3` (unchanged since), local bare remote (scratchpad `tp-rev3/run.sh`, not committed): the current hook runs the gate for a
  deploy/hub push of a commit on a fetched origin branch and of a local-only commit alike (`FASTGATE_RAN base=<none>`,
  rc 1 both). So TP-N5 holds on pre-fix by construction; it is proved by the rev 3 mutants. The same run proved the
  `for-each-ref --contains` / `--points-at` behaviour and the stale-tracking cases in Proof 5.

- **Rev 4, git error under `set -e`** — m4-air, 2026-12-01, git 2.56.1, `/bin/bash` 3.2.57 (scratchpad `tp-rev4`, not
  committed): `set -euo pipefail; known=$(git for-each-ref --count=1 --contains zzzz refs/remotes/origin/)` printed
  `error: malformed object name zzzz` and exited **129** before the next line; with `2>/dev/null || true` it continued
  with `known=[]`. This is a property of the new code (P13 + guard-removed mutant), not a pre-fix red.

## Operator note — the promote that delivers this fix

The hub checkout follows `deploy/hub`, so the promote that delivers this fix still runs the **old** hook and would lose
its tag again. Run that one promote as `K3DM_SKIP_FAST_GATE=1 make hub-deploy REF=<sha>` (the existing operator-only
bypass, `docs/howto/fast-gate.md:7`; `git_push` at `bin/k3dm-hub-promote:20` does not unset it). Otherwise expect the
re-run workaround once. TP-E5 is the deploy after that.

## Worker definition of done

`bats scripts/tests/lib/fast_gate.bats scripts/tests/bin/hub_promote.bats` green under bash 5 and bash 3.2 (report counts
and every skip with its reason), `shellcheck -S warning .githooks/pre-push bin/k3dm-hub-promote` clean. No network: scratch
bare remotes and the gh stub only. Do not commit; list changed files in the last message.

## Operator decisions (2026-12-01, "Go with your recommendations")

1. Keep the separate branch and tag pushes for this fix.
2. Leave the two missing `hub-promote` tags (2026-11-25, 2026-12-01).
3. **(b)** — operator 2026-12-01 ("(b)", confirmed "Both" when asked which open question): the hook skips a deploy/hub
   push only for a known commit (Change 1, rev 3).

## Open questions for the operator (all answered above)

1. **Leave the two-push shape?** Recommended: yes for this fix. With the gate gone the tag push takes seconds; a single
   `git push --atomic` of branch and tag, or a re-run that adds a missing tag without moving the ref, would change the
   lease and "already at" paths and deserve their own spec (an ideas row if wanted).
2. **The missing tags.** `hub-promote` tags for the 2026-11-25 (`5d680788`) and 2026-12-01 (`eddb9488`) promotes are
   absent, so `hub-rollback` skips those steps. Recommended: leave them (later promotes have tags; rollback goes to the
   previous recorded one). Creating them by hand is an operator action on GitHub refs.
3. **Hand pushes to `deploy/hub` (new, rev 2).** After this fix a manual `git push origin <commit>:refs/heads/deploy/hub`
   runs no local check (today it runs the fast gate). Options: **(a) accept** — recommended: the real controls are in
   `bin/k3dm-hub-promote` (green CI, containment, typed confirmation) and the server-side ruleset; the gate never
   inspected the pushed commit, only the working tree. **(b)** have the hook require each pushed `deploy/hub` SHA to be
   contained in an `origin/*` remote-tracking branch (as `resolve_on_origin` does at `bin/k3dm-hub-promote:88-89`);
   rollback targets would need checking, and it adds logic to the hook.

## Review dispositions (Fable, rev 1 → rev 2, 2026-12-01)

1. Blocker, stdin parsed from the left lets a spaced local ref be classified as a promote ref: **reproduced** (Proof 4,
   TP-N3 red record); Change 1 now parses from the right in the shared loop (main guard parsing changes, stated); P8,
   mutant "fields parsed from the left", What NOT to do line added.
2. Hand push to deploy/hub loses the local gate: **residual-risk line and open question 3** added; TP-E1 intent corrected.
3. Deletions unspecified: **specified** (classified by remote ref) and tested (P9).
4. local-OR-remote mutant survived: **P6 extended** with local promote-named refs pushed elsewhere; mutant named in TP-E1.
5. Delivering promote hits the bug once more: **Operator note** added (`K3DM_SKIP_FAST_GATE=1`, verified not unset by
   `git_push`).
6. Contract readers: **added** `Makefile:557-560`, `fast_gate.bats:447-449`, `hub_promote.bats` check-run/pre-push ranges,
   `repo_sync_promote_backlog.bats:43-51`, `docs/howto/hub-sync.md:27-28`, legacy `scripts/hooks/pre-push` (not a reader);
   range fixed to `:179-328`.
7. Stale cite: **fixed** `bin/k3dm-hub-deploy:146` → `:152`.
8. Decision 3 as a condition: **written** as `saw_promote && !saw_other`; `|| [[ -n "$line" ]]` added.
9. Overridable hook path: **`TEST_PRE_PUSH`** added to both suites.
10. is-green mapping mutant: **named** in TP-E3.

## Rev 3 changes (Claude, 2026-12-01, operator OQ3 (b))

- Change 1: deploy/hub skips only for a known commit (origin remote-tracking containment or local promote-tag target),
  local refs only, unknown falls back to the gate; deploy/hub deletion now runs the gate; `local_sha` parsed from the right.
- Proof 5 (containment semantics, staleness, cost, rollback targets on GitHub today); TP-N5; P10-P12; P1/P2/H1 use known
  commits; rev 3 mutants in TP-E1; TP-E1 intent rewritten; residual risk, contract readers, What NOT to do, fast-gate.md
  text updated. Needs a Fable re-review before intents.

## Review dispositions (Fable re-review, rev 3 → rev 4, 2026-12-01)

1. P12(b) passed for the wrong reason (a successful push updates `refs/remotes/origin/deploy/hub`; a repeat push sends
   empty stdin): **isolated** — different commits per half, prune half first, each asserts the hook saw a deploy/hub
   line; P11 control runs first on a non-ancestor commit.
2. "Any remote" mutant not killed: **P10** now adds `refs/remotes/fork/x` and `refs/remotes/origin-x/x`.
3. A git error under `set -e` refuses the push: **sha regex + all-zero deletion check + `2>/dev/null || true`**, new
   P13 crafted-stdin test, guard-removed mutant; proven in the Pre-fix red record.
4. Rollback on the hub unproven (refspec): **resolved by a read-only hub capture** (Proof 5: all-branch refspec, the
   next target known by both clauses, 57 tags). TP-M2 and contract readers still qualified to "promote always; rollback
   when the target is known"; docs give the `K3DM_SKIP_FAST_GATE=1 make hub-rollback` fallback.
5. P1-P9 → **P1-P13**. 6. OQ3 cite → **`:88-89`**. 7. TP-E1 wording → **"on a GitHub branch this machine has fetched
   (even if since deleted there)"**, deleting a promote tag skips. 8. **TP-N4 before TP-N5**. 9. **P12(a)** writes the
   remote branch with `git --git-dir=<bare> fetch`. 10. **origin hardcode** noted (Proof 5). 11. **`--contains` vs
   `--points-at`** noted as not distinguished, by design.
