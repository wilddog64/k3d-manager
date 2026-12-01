# Bug: hub-promote's tag push runs the fast gate and loses the SSH connection after deploy/hub already moved

**Status:** OPEN — fix spec rev 1 (Claude, 2026-12-01); Fable review pending; intents pending
**Priority:** P2 — the promote stops half-done: `appsets-check`/`platform-ops` skipped and no audit tag, so `hub-rollback` loses this promotion; workaround is a re-run plus a hand-made tag
**Introduced by:** unknown (the pre-push fast gate and the tag push both predate this; the 2026-11-25 `v1460-prepush` fix exempted only `cloud-requests`)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-11-29 (scheduled for cleanup wave 2, operator 2026-12-01: "go ahead to put that into wave 2")
**Branch:** `k3d-manager-v1.47.0`
**Triage:** carry → v1.47.0 — operator, grooming 2026-11-29
**Classified:** P2 — Argon (`gemini-4-argon-medium`, blind), 2026-11-25: deploy stops after moving `deploy/hub`; re-run completes it, tag can be pushed by hand.
**Approval:** operator 2026-12-01 — "go ahead to put that into wave 2"; local `make hub-deploy` check-run gate alignment rides this fix (operator decision recorded in `docs/bugs/2026-11-23-promote-mover-trusts-any-pushed-ref.md:20`)
**Intent approved:** pending
**Review:** Fable blind review pending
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
- `bin/k3dm-hub-deploy:146`: a non-zero promote stops the run, so `appsets-check` and `platform-ops` (line 204) never run.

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

## Fix spec — rev 1 (Claude, 2026-12-01)

Everything the worker needs is in this section. Base: `k3d-manager-v1.47.0` at the commit this doc lands in.
Risk: medium. It changes which pushes the local pre-push gate runs for, and tightens the local promote check-run gate.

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

### Change 1 — pre-push skips the fast gate for promote refs only (`.githooks/pre-push`)

- Classify each stdin line by `remote_ref` only. A **promote ref** is exactly `refs/heads/deploy/hub`, or a ref starting
  `refs/tags/hub-promote/` with at least one more character. Nothing else counts: not `refs/heads/deploy/hub-x`,
  `refs/heads/deploy/hubx`, `refs/heads/hub-promote/x`, `refs/tags/hub-promote-x/1`, `refs/tags/v1`.
- The main guard (`:11-21`) runs first for every line, unchanged.
- `refs/heads/cloud-requests` keeps its current handling and message (`:22-25`, `:31-32`).
- A promote ref sets a flag and does **not** add a base, the same way cloud-requests does today.
- Decision order after the loop:
  1. `K3DM_SKIP_FAST_GATE=1` — unchanged (`:29-30`).
  2. Only cloud-requests lines — unchanged message.
  3. Only promote-ref lines, or promote refs plus cloud-requests and nothing else — print exactly
     `pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)`, then exit 0.
  4. Anything else (any other ref present, alone or mixed) — the gate runs as today, with today's bases. A mixed push
     with a new other ref and no base still runs `scripts/ci/fast_gate.sh` with no base (`:35-36`).
- No new environment variable, no new bypass.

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
  - P1 new `refs/heads/deploy/hub` (all-zero remote SHA): exit 0, the exact skip line, no `PASS scripts/tests/`,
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
  - P7 main guard: `HEAD:refs/heads/main` alongside deploy/hub is refused with `refusing to push`; remote main absent.
  - Existing cloud-requests tests and the `K3DM_SKIP_FAST_GATE` test stay green unchanged.
- **`scripts/tests/bin/hub_promote.bats`:**
  - H1 end to end: copy the repo's real `.githooks/pre-push` into the scratch `$WORK`, set `core.hooksPath=.githooks`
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

- `docs/howto/fast-gate.md:7`: add "The pre-push hook skips the gate when every pushed ref is `cloud-requests`,
  `deploy/hub` or a `hub-promote/*` tag; a push that includes any other ref runs it."
- `docs/howto/hub-promote.md:122-124` (the `BREAK_GLASS` paragraph): after "Green checks" add "(every run completed,
  none failed, at least one succeeded)".

### Files

| File | Change |
|---|---|
| `.githooks/pre-push` | Change 1 |
| `bin/k3dm-hub-promote` | `:116-134`, `:313-320` (Change 2) |
| `scripts/tests/lib/fast_gate.bats` | P1-P7 (Change 3) |
| `scripts/tests/bin/hub_promote.bats` | gh stub modes, H1, C1, C2 (Change 3) |
| `docs/howto/fast-gate.md` | `:7` (Change 4) |
| `docs/howto/hub-promote.md` | `:122-124` (Change 4) |

### Contract readers

Contracts: which pushes the pre-push hook gates, and the meaning of a green local check-run gate. From
`git grep -n "pre-push\|K3DM_SKIP_FAST_GATE\|is-green\|classify_check_runs\|deploy/hub" -- bin scripts .githooks Makefile`,
2026-12-01:

- **writer:** `.githooks/pre-push:9-37` — edited.
- **writers through the hook:** `bin/k3dm-hub-promote:183` (deploy/hub, lease) and `:193` (tag), reached by
  `make hub-promote`, `make hub-deploy` (`bin/k3dm-hub-deploy:152`, no `--approval`) and `make hub-rollback`
  (`Makefile:549-550`). Unchanged; they stop running the gate.
- **not through the hook:** `scripts/lib/promote_mover.py:92` runs every git call with `core.hooksPath=/dev/null`
  (pushes `:354,365,410`), so the `--approval` path (`bin/k3dm-hub-deploy:140`) never ran the gate. Unchanged.
- **separate bypass:** `bin/k3dm-codex-dispatch:1574` reads `K3DM_SKIP_FAST_GATE` for land. Unchanged.
- **writer:** `bin/k3dm-hub-promote:116-124` — edited. **Readers:** `check_runs` `:126-134` and `is-green` `:313-320`
  (edited); `bin/k3dm-repo-sync:166-172` (exit 0 green, 3 next candidate, else unknown; unchanged, now also skips
  no-success commits).
- **tests:** `scripts/tests/lib/fast_gate.bats:179-320` (pre-push suites), `scripts/tests/bin/hub_promote.bats:196-208,
  429-437,531+` — extended, existing cases unchanged.
- **docs:** `docs/howto/fast-gate.md:3,7`, `docs/howto/hub-promote.md:122-124`, `docs/howto/makefile.md:231` (still true).

### What NOT to do

- Do not add an environment variable or flag that skips the gate; do not change `K3DM_SKIP_FAST_GATE`.
- Do not decide by `local_ref`; do not use a prefix like `refs/heads/deploy/` or a glob that matches `deploy/hub-x`.
- Do not skip the gate for a mixed push; do not change the main guard or the cloud-requests handling.
- Do not change `record_move`, the lease, the tag message, `--approval`, `SKIP_CHECK_RUNS`, `scripts/lib/promote_mover.py`
  or `bin/k3dm-hub-deploy`. A one-push branch-plus-tag change and a retry for a missing tag are out of scope (open
  question 1).
- Do not touch the hub, GitHub refs or any remote; tests use scratch bare remotes only. Do not commit; Claude lands.

## Acceptance

```yaml
must:
  - id: TP-M1
    text: a push whose every remote ref is refs/heads/deploy/hub or refs/tags/hub-promote/<name> (optionally with refs/heads/cloud-requests) exits 0 without running scripts/ci/fast_gate.sh and prints "pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)", for new and existing remote refs and for an object-name local ref
  - id: TP-M2
    text: make hub-promote / hub-deploy / hub-rollback with the real .githooks/pre-push move deploy/hub and push the hub-promote tag without running the fast gate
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
    text: a push to main alongside deploy/hub gets past the main guard
  - id: TP-N4
    text: a commit whose check runs are all neutral, all skipped, or neutral+skipped is promoted by make hub-promote or reported green by is-green (red on pre-fix, proven)
evidence:
  - id: TP-E1
    proves: [TP-M1, TP-N1, TP-N2, TP-N3]
    kind: offline
    command: >-
      bats scripts/tests/lib/fast_gate.bats under bash 5 and bash 3.2 (clean env -i PATH), Claude on m4. P1-P4 red on the
      pre-fix hook. Mutants, each killed: promote-ref match widened to refs/heads/deploy/*; match done on local_ref;
      mixed push treated as skip (promote flag checked before the other-ref flag); main guard moved after the skip
    intent: >-
      Pending operator approval. Pushing deploy/hub or a promote tag no longer runs the slow pre-push tests, while any
      push that carries other work, a lookalike branch name, or a push to main is still checked as before.
  - id: TP-E2
    proves: [TP-M2, TP-N1]
    kind: offline
    command: >-
      bats scripts/tests/bin/hub_promote.bats (bash 5 and 3.2), Claude on m4: H1 promote and rollback with the real hook
      and a failing stub gate leave the gate log empty and create the tag; its positive control fails a topic push. H1
      red on the pre-fix hook
    intent: >-
      Pending operator approval. A local promote or rollback with the repo's real hook moves deploy/hub and records the
      rollback tag in one go, instead of stopping half-done after a long test run.
  - id: TP-E3
    proves: [TP-M3, TP-N4]
    kind: offline
    command: >-
      same hub_promote.bats run: C1 three no-success modes refused (promote non-zero, deploy/hub unchanged, no tag,
      is-green 3), C2 success+neutral+skipped green; C1 red on pre-fix. Mutant: the success count check removed → C1 fails
    intent: >-
      Pending operator approval. A local promote refuses a commit whose checks were all skipped or neutral, the same rule
      the remote promote daemon already uses; a commit with at least one passing check still promotes.
  - id: TP-E4
    proves: [TP-M4]
    kind: offline
    command: Claude reads the two docs diffs against Change 4; make test-pytest doc-link checks green
    intent: >-
      Pending operator approval. The guides say which pushes skip the pre-push tests and what "green checks" means for a
      local promote.
  - id: TP-E5
    proves: [TP-M2]
    kind: live
    command: >-
      operator, next make hub-deploy REF=<sha> on m5 after promoting this fix: output shows the skip line for both
      pushes and "[hub-promote] moved deploy/hub to … and recorded hub-promote/…"; Claude then runs read-only
      make hub-promote-status and git ls-remote origin 'refs/tags/hub-promote/*' through the operator's hub pane and
      confirms the new tag exists
    intent: >-
      Pending operator approval. On the hub, the next real deploy finishes in one run and leaves its rollback tag.
interface:
  - .githooks/pre-push promote-ref skip line "pre-push: fast gate skipped for deploy/hub and hub-promote tags (promote refs)"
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

## Worker definition of done

`bats scripts/tests/lib/fast_gate.bats scripts/tests/bin/hub_promote.bats` green under bash 5 and bash 3.2 (report counts
and every skip with its reason), `shellcheck -S warning .githooks/pre-push bin/k3dm-hub-promote` clean. No network: scratch
bare remotes and the gh stub only. Do not commit; list changed files in the last message.

## Open questions for the operator

1. **Leave the two-push shape?** Recommended: yes for this fix. With the gate gone the tag push takes seconds; a single
   `git push --atomic` of branch and tag, or a re-run that adds a missing tag without moving the ref, would change the
   lease and "already at" paths and deserve their own spec (an ideas row if wanted).
2. **The missing tags.** `hub-promote` tags for the 2026-11-25 (`5d680788`) and 2026-12-01 (`eddb9488`) promotes are
   absent, so `hub-rollback` skips those steps. Recommended: leave them (later promotes have tags; rollback goes to the
   previous recorded one). Creating them by hand is an operator action on GitHub refs.
