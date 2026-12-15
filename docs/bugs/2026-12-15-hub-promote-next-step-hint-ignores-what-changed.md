# Bug: `make hub-promote` always says "next: make appsets-check, then make platform-ops", whatever changed

**Status:** OPEN — spec rev 1, 2026-12-15 (Claude)
**Priority:** P3 (misleading operator hint; running the named steps when nothing changed only re-applies identical config, but it teaches the operator to run cluster steps by rote and never names `appsets-reapply` when it IS needed)
**Introduced by:** pre-existing (the fixed line at `bin/k3dm-hub-promote:439`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-15 (Neon spec review, then intents)
**Prior art:** none found (`ls docs/bugs/*hub-promote*`, `make find-similar-docs Q="hub-promote next step hint appsets-check platform-ops"`) — new doc
**Approval:** operator, 2026-12-15: "then can we make that hint more prciese to avoid accidentially running the wrong command (more dynamic)" (a P3 fixed now on the operator's direct word, not left for triage)
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "I will approve E1 and E2 first but if review change dramically then prompt me again" (conditional: re-ask if the Neon review changes the spec dramatically)

## Symptom

2026-12-15 13:48Z, m5: `make hub-promote REF=6fbb5f5d…` moved `deploy/hub` from `cc6f1f7a` to `6fbb5f5d` and printed
`[hub-promote] next: make appsets-check, then make platform-ops`. The operator asked whether to run them. The promote changed
nothing under `scripts/etc/argocd/` (`git diff --stat cc6f1f7a 6fbb5f5d -- scripts/etc` → only `fast-gate/doc-tests.list`),
so neither step had anything to do. The reverse case is worse: when ApplicationSet manifests change, the needed
`make appsets-reapply` (`docs/howto/hub-promote.md:72`, "only when ApplicationSet manifests changed") is never named.

## Cause

`bin/k3dm-hub-promote:439` prints one fixed line after every successful promote. The repo already has a path→step table,
`scripts/etc/machine/deploy-paths.tsv` (read by `bin/k3dm-repo-sync:474-476`), and `bin/k3dm-repo-sync:487-499` already
compares the `deployed-platform-ops` marker with `deploy/hub` to find unapplied platform-ops changes. The promote hint
uses neither.

## Change

1. **`scripts/etc/machine/deploy-paths.tsv`:** add one row, `scripts/etc/argocd/applicationsets/<TAB>appsets-reapply`.
   (`bin/k3dm-repo-sync:476` keeps only `webhook-restart` rows, so the new row is inert there.)
2. **`bin/k3dm-hub-promote`:** replace line 439 with a call to a new function `print_next_steps "$old" "$new"`:
   - Base for platform-ops: the SHA in `$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops` when it is readable
     and is 40 or 64 hex (same file as `bin/k3dm-hub-deploy:214`); otherwise `$old`. Base for every other step: `$old`.
     When `$old` is all zeros (bootstrap), every step is named (the full sequence below).
   - `git diff --no-renames --name-only <base> "$new"` through `git_cmd`; map each path by prefix through
     `deploy-paths.tsv` (read from `$REPO_ROOT`; a missing or unreadable table is treated as a diff failure).
   - Print, in this order and only for steps that matched:
     - `appsets-reapply` → `[hub-promote] next: make appsets-reapply  (ApplicationSet manifests changed: <up to 3 paths>)`
     - `platform-ops` → `[hub-promote] next: make platform-ops  (platform-ops manifests changed since <base7>: <up to 3 paths>)`
     - `webhook-restart` → `[hub-promote] note: webhook code changed (<up to 3 paths>); repo-sync will report the restart as pending`
   - If `appsets-reapply` or `platform-ops` matched, then also `[hub-promote] then: make appsets-check  (read-only)`.
   - If nothing matched: `[hub-promote] next: nothing to apply on the cluster (no change under scripts/etc/argocd/applicationsets/ or scripts/etc/argocd/platform-ops/ since <base7>); optional read-only check: make appsets-check`.
   - If any `git diff` fails or the table cannot be read: print
     `[hub-promote] next: could not compare <base7>..<new7>; run the full sequence: make appsets-reapply, make appsets-check, make platform-ops`
     and still exit 0 (the promote itself already succeeded).
   - Paths are printed with `printf '%s'` only (no `echo -e`, no `eval`); more than 3 paths ends with `, … (+N more)`.
3. **`docs/howto/hub-promote.md`:** in "Promote (manual sequence)" (lines 89-105) replace the fixed two-command block with
   one sentence: the promote prints exactly the steps this promote needs, and falls back to the full sequence when it
   cannot compare. Note (as at line 62) that the hint comes from the pre-promote copy of `bin/k3dm-hub-promote`, so the
   new hint shows from the promote after the one that delivers it.

## Files

| File | Change |
|---|---|
| `bin/k3dm-hub-promote` | `print_next_steps`, replacing line 439 |
| `scripts/etc/machine/deploy-paths.tsv` | one new row |
| `scripts/tests/bin/hub_promote.bats` | tests H-1 to H-6 below; existing "M2: promote updates deploy/hub with lease and records an annotated tag" (line 499) must stay green unchanged |
| `docs/howto/hub-promote.md` | lines 89-105 as above |

Must stay green unchanged: `scripts/tests/bin/hub_promote.bats` (all), `scripts/tests/bin/repo_sync.bats`,
`scripts/tests/bin/repo_sync_promote_backlog.bats` (both copy `deploy-paths.tsv`, at :139 and :74), `scripts/tests/bin/hub_deploy.bats`.

## Contract readers

`scripts/etc/machine/deploy-paths.tsv` — readers: `bin/k3dm-repo-sync:474-476` (keeps only `webhook-restart` rows; the new
`appsets-reapply` row changes nothing there), `scripts/tests/bin/repo_sync.bats:139` and
`scripts/tests/bin/repo_sync_promote_backlog.bats:74` (copy the file into a fake hub root), new reader
`bin/k3dm-hub-promote` (`print_next_steps`). Writers: none outside the repo.
`$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops` — writers: `Makefile` `platform-ops` target (line 1535);
readers: `bin/k3dm-hub-deploy:214`, `bin/k3dm-repo-sync:488`, new reader `bin/k3dm-hub-promote` (read-only).

## Tests (all in `scripts/tests/bin/hub_promote.bats`; each first asserts `$HOME` is the suite's scratch HOME)

- **H-1** `hint: a promote that changes no cluster manifests says nothing to apply` — promote a docs-only commit; output has
  `next: nothing to apply on the cluster` and contains neither `make platform-ops` nor `make appsets-reapply`.
- **H-2** `hint: a platform-ops manifest change names make platform-ops and appsets-check` — the promoted commit adds
  `scripts/etc/argocd/platform-ops/x.yaml`; output has `next: make platform-ops`, the path, and `then: make appsets-check`;
  no `make appsets-reapply`.
- **H-3** `hint: an ApplicationSet change names make appsets-reapply` — commit adds `scripts/etc/argocd/applicationsets/x.yaml`;
  output has `next: make appsets-reapply` and the path; no `make platform-ops`.
- **H-4** `hint: an unapplied earlier platform-ops change is still named` — the marker holds a commit before an earlier
  platform-ops change that is already in `$old`; promoting a docs-only commit still prints `next: make platform-ops`
  naming the marker's short SHA. Positive control in the same test: with the marker set to `$old`, the same promote prints
  `nothing to apply`.
- **H-5** `hint: a failed comparison falls back to the full sequence` — the marker holds a well-formed SHA absent from the
  repo; output has `could not compare` and all three commands; status 0; `deploy/hub` moved.
- **H-6** `hint: more than three changed paths are summarised` — five platform-ops files; output names three and `(+2 more)`.

Red on pre-fix: H-1, H-3, H-5, H-6 (the fixed line never says `nothing to apply`, `appsets-reapply`, `could not compare` or
`+2 more`). H-2 and H-4 are green on pre-fix by design: the fixed line always names platform-ops; they are invariants that
pin "never drop a needed platform-ops step" (must_not N1).

Mutants (each caught by the named test): M-a always print the nothing-to-apply line (H-2); M-b compute the platform-ops
base from `$old` only, ignoring the marker (H-4); M-c on diff failure print nothing-to-apply (H-5); M-d drop the
`appsets-reapply` row from the table (H-3).

## What NOT to do

- Do not run any step automatically: the hint only prints. Do not change the promote's exit status, refs, tag or confirmation.
- Do not write the marker file or any state; read it only.
- Do not touch `bin/k3dm-hub-deploy` or `bin/k3dm-repo-sync`.
- Do not print "nothing to apply" when any comparison failed.

## Acceptance

```yaml
must:
  - id: S1
    text: After a successful promote, the hint names exactly the cluster steps whose manifests changed, using deploy-paths.tsv.
  - id: S2
    text: A promote that changes no ApplicationSet or platform-ops manifest says nothing to apply and offers appsets-check as optional and read-only.
  - id: S3
    text: When any comparison fails, the hint falls back to the full sequence and the promote still exits 0.
must_not:
  - id: N1
    text: The hint never omits make platform-ops when platform-ops manifests changed since the deployed-platform-ops marker (or since the old deploy/hub when no marker).
    pre_fix_red: false
    note: invariant; the pre-fix line always names platform-ops (H-2, H-4)
  - id: N2
    text: The hint never says nothing to apply when a comparison failed or an ApplicationSet manifest changed.
    pre_fix_red: true
evidence:
  - id: E1
    proves: [S1, S2, S3, N1, N2]
    kind: offline
    test: "bats scripts/tests/bin/hub_promote.bats (H-1..H-6) under bash 5 and bash 3.2 shim; repo_sync.bats, repo_sync_promote_backlog.bats, hub_deploy.bats unchanged and green"
    intent: "On my Mac, test promotes show the message after a promote names only the steps that promote really needs, says plainly when there is nothing to run, still names a platform-ops step left over from an earlier promote, and lists all steps when it cannot tell."
  - id: E2
    proves: [S1, S2]
    kind: live
    by: operator
    test: "the promote after the one that delivers this fix, on the m5: read the printed next-step lines against git diff --stat <old> <new> -- scripts/etc/argocd"
    intent: "At your next real promote after this one reaches the hub, the message tells you exactly which commands to run, or that there is nothing to run, and it matches what changed."
interface:
  - "bin/k3dm-hub-promote promote output lines starting [hub-promote] next:, then:, note:"
  - "scripts/etc/machine/deploy-paths.tsv row format unchanged (prefix TAB step)"
```
