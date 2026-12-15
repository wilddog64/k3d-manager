# Bug: `make hub-promote` always says "next: make appsets-check, then make platform-ops", whatever changed

**Status:** VERIFIED — fix landed 46a7a972 (2026-12-15), offline-verified by Claude: 219/219 bash 5, 11 hint tests on bash 3.2, 11/11 red on pre-fix, mutants M-a..M-h 8/8 (one correction round: H-4 now promotes the earlier platform-ops change first). Spec rev 3 history: Neon rev 1 NOT READY, rev 2 READY WITH FIXES (`docs/assets/2026-12-15-hub-promote-hint-rev2-neon-review.md`).
**Priority:** P3 (misleading operator hint; running the named steps when nothing changed only re-applies identical config, but it teaches the operator to run cluster steps by rote and never names `appsets-reapply` when it IS needed)
**Introduced by:** pre-existing (the fixed line at `bin/k3dm-hub-promote:439`)
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-15 (E2: the hint at the next real promote after this reaches the hub; the hint runs from the pre-promote copy, so it shows from the promote after the one that delivers it)
**Fix commit:** 46a7a97256d47bb5d477ded2cf1a82224ad8ae72
**Prior art:** none found (`ls docs/bugs/*hub-promote*`, `make find-similar-docs Q="hub-promote next step hint appsets-check platform-ops"`) — new doc
**Approval:** operator, 2026-12-15: "then can we make that hint more prciese to avoid accidentially running the wrong command (more dynamic)" (a P3 fixed now on the operator's direct word, not left for triage)
**Intent approved:** operator, 2026-12-15
**Intent approval words:** "I will approve E1 and E2 first but if review change dramically then prompt me again" (conditional: re-ask if the Neon review changes the spec dramatically); rev 2 re-confirmation 2026-12-15: "approved"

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

1. **`scripts/etc/machine/deploy-paths.tsv`:** add these rows (prefix TAB step). `bin/k3dm-repo-sync:476` keeps only
   `webhook-restart` rows, so every new row is inert there; no new row uses `webhook-restart`.

   | prefix | step | why (file:line) |
   |---|---|---|
   | `scripts/etc/argocd/applicationsets/` | `appsets-reapply` | `docs/howto/hub-promote.md:72` |
   | `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl` | `platform-ops` | applied by `make platform-ops` via `scripts/plugins/argocd.sh:2042,2166` → `scripts/plugins/ldap.sh:917` |
   | `scripts/etc/prometheus/rules/public-endpoint-probes.yaml` | `prometheus-rules` | excluded from sync at `scripts/etc/argocd/applicationsets/prometheus-rules-hub.yaml:35`; `Makefile:1539` |
   | `scripts/etc/prometheus/alertmanager.yaml.tmpl` | `alertmanager-config` | not synced; `Makefile:1548`, `scripts/plugins/observability.sh:127-149` |
   | `scripts/etc/observability/` | `observability` | applied by `make observability`: `istio.yaml` at `scripts/plugins/observability.sh:82-86`, `promtail.yaml` at `:51` → `:815-818`; no ApplicationSet syncs the folder (grep, 2026-12-15); `Makefile:1516` (rev 3, Neon B1) |
   | `bin/k3dm-cloud-bridge` | `agent-restart` | watched by `bin/k3dm-hub-deploy:312` |
   | `scripts/lib/hermes/` | `agent-restart` | watched by `bin/k3dm-hub-deploy:312` |
   | `scripts/etc/launchd/` | `launchd-reinstall` | reinstalled by `bin/k3dm-hub-deploy:225-258` |

2. **`bin/k3dm-hub-promote`:** replace line 439 with `print_next_steps "$old" "$new"`. The function is bash 3.2 compatible
   (no `declare -A`, no `mapfile`, no `[[ -v ]]`; empty arrays guarded under `set -u`) and never makes the promote exit
   non-zero: every `git_cmd diff` runs as `if ! out="$(git_cmd diff …)"; then <fallback>; fi`; every file read (`deploy-paths.tsv`,
   `deployed-platform-ops`) is guarded (`[[ -f … && -r … ]]`, or `if ! … < file`), counters never use a bare `(( n++ ))` from 0, no
   statement ends in a bare `[[ … ]] && …`, and the function ends with `return 0` (rev 3, Neon S3: under `set -euo pipefail` any of
   these would exit the promote non-zero after `deploy/hub` already moved).
   - **Bootstrap first.** When `$old` is all zeros, print exactly
     `[hub-promote] next: bootstrap promote; run the full sequence: make appsets-reapply, make appsets-check, make platform-ops`
     and return. No marker read, no `git diff`.
   - **Table.** Read `$REPO_ROOT/scripts/etc/machine/deploy-paths.tsv`; skip `#` and blank lines; a valid row is
     `<prefix><TAB><step>` with `step` matching `^[a-z][a-z0-9-]*$`. The table is unusable (→ fallback) when it is missing,
     unreadable, or has no valid `appsets-reapply` row or no valid `platform-ops` row.
   - **platform-ops base (the marker).** File `$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops` (same file as
     `bin/k3dm-hub-deploy:214`, `bin/k3dm-repo-sync:488`):
     - absent → platform-ops is **unknown**: print
       `[hub-promote] next: make platform-ops  (no deployed-platform-ops marker on this machine; cannot tell what the hub applied)`
       (fail closed, as `bin/k3dm-repo-sync:489-490` reports `deploy_unknown`); the other steps are still compared from `$old`.
     - present but unreadable, or not 40/64 hex after trimming one trailing newline → fallback (a comparison failure, never `$old`).
     - valid → `git diff --no-renames --name-only <marker> "$new"` for the `platform-ops` rows only.
   - **Every other step** compares `git diff --no-renames --name-only "$old" "$new"`.
   - **Compute first, then print** (rev 3, Neon S1): table validation, marker validation and every `git_cmd diff` run to
     completion before any `next:`/`then:`/`note:` line is printed, so a fallback is never preceded by partial output.
   - Print, in this order and only for steps that matched (`<paths>` = up to 3 paths, then `, … (+N more)`):
     - `appsets-reapply` → `[hub-promote] next: make appsets-reapply  (ApplicationSet manifests changed: <paths>)`
     - `platform-ops` → `[hub-promote] next: make platform-ops  (platform-ops manifests changed since <marker7>: <paths>)`
     - `prometheus-rules` → `[hub-promote] next: make prometheus-rules  (not synced by ArgoCD: <paths>)`
     - `alertmanager-config` → `[hub-promote] next: make alertmanager-config  (not synced by ArgoCD: <paths>)`
     - `observability` → `[hub-promote] next: make observability  (not synced by ArgoCD: <paths>)`
     - `webhook-restart`, `agent-restart` → `[hub-promote] note: hub agent code changed (<paths>); make hub-deploy restarts the agents, a manual promote does not: run make restart-webhook`
       (one line for both steps: their paths are merged under the same 3-path cap; rev 3, Neon N1)
     - `launchd-reinstall` → `[hub-promote] note: LaunchAgent templates changed (<paths>); make hub-deploy reinstalls them, a manual promote does not`
   - If any `next:` line above was printed: also `[hub-promote] then: make appsets-check  (read-only)`.
   - If no `next:` line was printed (no cluster step matched; `note:` lines may still be printed):
     `[hub-promote] next: nothing to apply on the cluster (no cluster path in deploy-paths.tsv changed: applicationsets since <old7>, platform-ops since <marker7>); optional read-only check: make appsets-check`
     (when marker equals `$old`, `since <old7>` once).
   - **Fallback** (table unusable, bad marker, or any `git diff` fails): print only
     `[hub-promote] next: could not compare <base7>..<new7>; run the full sequence: make appsets-reapply, make appsets-check, make platform-ops`
     where `<base7>` is the base whose diff failed: `<old7>` for a table failure or a failed `$old` diff; the literal word
     `marker` when the marker is unreadable or malformed (rev 3, Neon S2: never print its raw bytes); the marker's first 7
     characters only when it is valid 40/64 hex and its diff failed. Then exit 0 (the promote itself already succeeded).
   - Paths and SHAs are printed with `printf '%s'` only (no `echo -e`, no `eval`).
3. **`docs/howto/hub-promote.md`:** in "Promote (manual sequence)" (lines 89-106) replace the fixed two-command block with
   one sentence: the promote prints exactly the steps this promote needs (cluster steps as `next:`, hub-host steps as
   `note:`), falls back to the full sequence when it cannot compare, and names `make platform-ops` when the machine has no
   deployed-platform-ops marker. Note (as at line 62) that the hint comes from the pre-promote copy of
   `bin/k3dm-hub-promote`, so the new hint shows from the promote after the one that delivers it.

## Files

| File | Change |
|---|---|
| `bin/k3dm-hub-promote` | `print_next_steps`, replacing line 439 |
| `scripts/etc/machine/deploy-paths.tsv` | eight new rows (table above) |
| `scripts/tests/bin/hub_promote.bats` | `setup()` (lines 32-37) adds `mkdir -p "$WORK/scripts/etc/machine"` and `cp "$REPO/scripts/etc/machine/deploy-paths.tsv" "$WORK/scripts/etc/machine/"` (the existing `git add Makefile scripts bin .fixture-root`, line 159, commits it); tests H-1 to H-11 below; existing "M2: promote updates deploy/hub with lease and records an annotated tag" (line 499) and "M2 bootstrap creates deploy/hub only after the normal confirmation" (line 440) must stay green unchanged |
| `docs/howto/hub-promote.md` | lines 89-106 as above |

Must stay green unchanged: `scripts/tests/bin/hub_promote.bats` (all), `scripts/tests/bin/repo_sync.bats`,
`scripts/tests/bin/repo_sync_promote_backlog.bats` (both copy `deploy-paths.tsv`, at :139 and :74, and assert nothing about
its rows), `scripts/tests/bin/hub_deploy.bats`.

## Contract readers

`scripts/etc/machine/deploy-paths.tsv` — readers: `bin/k3dm-repo-sync:474-476` (keeps only `webhook-restart` rows; no new
row uses that step, so nothing changes there), `scripts/tests/bin/repo_sync.bats:139` and
`scripts/tests/bin/repo_sync_promote_backlog.bats:74` (copy the file into a fake hub root), new reader
`bin/k3dm-hub-promote` (`print_next_steps`), and the `hub_promote.bats` fixture (copy). Writers: none outside the repo.
`$HOME/.local/share/k3d-manager/repo-sync/deployed-platform-ops` — writers: `Makefile` `platform-ops` target (line 1535);
readers: `bin/k3dm-hub-deploy:214`, `bin/k3dm-repo-sync:488`, new reader `bin/k3dm-hub-promote` (read-only).

## Tests (all in `scripts/tests/bin/hub_promote.bats`, names start `hint:`; each first asserts `$HOME` is the suite's scratch HOME)

- **H-1** `hint: a promote that changes no cluster manifests says nothing to apply` — marker = `$old`; promote a docs-only
  commit; output has `next: nothing to apply on the cluster` and none of `make platform-ops`, `make appsets-reapply`.
- **H-2** `hint: a platform-ops manifest change names make platform-ops and appsets-check` — marker = `$old`; the commit adds
  `scripts/etc/argocd/platform-ops/x.yaml`; output has `next: make platform-ops`, the path and `then: make appsets-check`;
  no `make appsets-reapply`, no `nothing to apply`.
- **H-3** `hint: an ApplicationSet change names make appsets-reapply` — marker = `$old`; commit adds
  `scripts/etc/argocd/applicationsets/x.yaml`; output has `next: make appsets-reapply`, the path and
  `then: make appsets-check`; no `make platform-ops`.
- **H-4** `hint: an unapplied earlier platform-ops change is still named` — the marker holds a commit before an earlier
  platform-ops change already in `$old`; promoting a docs-only commit prints `next: make platform-ops` with the marker's
  short SHA. Positive control in the same test: set the marker to the new `deploy/hub`, then promote a **second** docs-only
  commit (a re-promote of the same SHA stops at `bin/k3dm-hub-promote:413-416`); it prints `nothing to apply`.
- **H-5** `hint: a failed comparison falls back to the full sequence` — the marker holds a well-formed SHA absent from the
  repo; output has `could not compare` and all three commands, no `nothing to apply`; status 0; `deploy/hub` moved.
- **H-6** `hint: more than three changed paths are summarised` — marker = `$old`; five platform-ops files; output names three and `(+2 more)`.
- **H-7** `hint: an unusable deploy-paths table falls back` — three cases in one test: table removed; table with only a
  comment line; table without an `appsets-reapply` row. Each: `could not compare`, the full sequence, no `nothing to apply`, status 0.
- **H-8** `hint: a bad or missing marker never compares from old` — (a) marker `not-a-sha` → `could not compare`; (b) marker
  mode 000 (skip when running as root) → `could not compare`; (c) no marker file, docs-only promote →
  `next: make platform-ops  (no deployed-platform-ops marker` and no `nothing to apply`.
- **H-9** `hint: bootstrap names the full sequence` — no `deploy/hub` on origin (as the line 440 test); output has
  `next: bootstrap promote; run the full sequence`.
- **H-10** `hint: manual-only cluster steps are named` — one commit changes `scripts/etc/prometheus/alertmanager.yaml.tmpl`,
  `scripts/etc/prometheus/rules/public-endpoint-probes.yaml`, `scripts/etc/observability/istio.yaml` and
  `scripts/etc/ldap/ldap-password-rotator.yaml.tmpl` (marker = `$old`); output has `next: make alertmanager-config`,
  `next: make prometheus-rules`, `next: make observability`, `next: make platform-ops` and `then: make appsets-check`.
- **H-11** `hint: hub-host changes are notes, not cluster steps` — marker = `$old`; commit changes `bin/k3dm-cloud-bridge` and
  `scripts/etc/launchd/com.k3d-manager.cleanup.plist.tmpl`; output has `note: hub agent code changed`,
  `note: LaunchAgent templates changed` and `next: nothing to apply on the cluster`.

Red on pre-fix: all eleven. The fixed line prints `next: make appsets-check, then make platform-ops`, which never contains
`nothing to apply`, `next: make platform-ops` followed by a path or `then:`, `appsets-reapply`, `could not compare`,
`+2 more`, `no deployed-platform-ops marker`, `bootstrap promote`, `alertmanager-config` or `note:`. (Rev 1 wrongly called
H-2 and H-4 green on pre-fix; Neon S5.)

Mutants (each caught by the named test): M-a always print the nothing-to-apply line (H-2); M-b compute the platform-ops base
from `$old` only, ignoring the marker (H-4); M-c on diff failure print nothing-to-apply (H-5); M-d drop the
`appsets-reapply` row from the table (H-3, H-7); M-e treat an absent marker as `$old` (H-8c); M-f treat a malformed marker
as `$old` (H-8a); M-g drop the `alertmanager-config` row (H-10); M-h print `note:` lines as `next:` steps (H-11).

## What NOT to do

- Do not run any step automatically: the hint only prints. Do not change the promote's exit status, refs, tag or confirmation.
- Do not write the marker file or any state; read it only.
- Do not touch `bin/k3dm-hub-deploy` or `bin/k3dm-repo-sync`; do not add a `webhook-restart` row.
- Do not print "nothing to apply" when any comparison failed, the marker is absent or bad, or any cluster step matched.

## Acceptance

```yaml
must:
  - id: S1
    text: After a successful promote, the hint names exactly the cluster steps whose files changed (per deploy-paths.tsv) as next lines, and hub-host changes as note lines.
  - id: S2
    text: A promote that matches no cluster step says nothing to apply and offers appsets-check as optional and read-only.
  - id: S3
    text: When any comparison fails (unusable table, bad marker, failed diff), or at bootstrap, the hint names the full sequence and the promote still exits 0.
must_not:
  - id: N1
    text: The hint never omits make platform-ops when platform-ops files changed since the deployed-platform-ops marker, or when there is no marker.
    pre_fix_red: true
    note: pre-fix prints the bare words "then make platform-ops" but never "next: make platform-ops" with its reason (H-2, H-4, H-8c)
  - id: N2
    text: The hint never says nothing to apply when a comparison failed, the marker is absent or bad, or any cluster step matched.
    pre_fix_red: true
evidence:
  - id: E1
    proves: [S1, S2, S3, N1, N2]
    kind: offline
    test: "bats scripts/tests/bin/hub_promote.bats under bash 5 (whole file) and under the bash 3.2 shim with --filter '^hint:' (H-1..H-11; the rest of the file needs bash 4); repo_sync.bats, repo_sync_promote_backlog.bats, hub_deploy.bats unchanged and green"
    intent: "On my Mac, test promotes show the message after a promote names only the commands that promote really needs (including the alert, probe and observability steps ArgoCD does not sync), notes agent and LaunchAgent changes separately, says plainly when there is nothing to run, still names platform-ops when it cannot tell what the hub applied, and lists all steps when it cannot compare."
  - id: E2
    proves: [S1, S2]
    kind: live
    by: operator
    test: "the promote after the one that delivers this fix, on the m5: read the printed next/note lines against git diff --stat <old> <new> -- scripts/etc bin scripts/lib/hermes"
    intent: "At your next real promote after this one reaches the hub, the message tells you exactly which commands to run, or that there is nothing to run, and it matches what changed."
interface:
  - "bin/k3dm-hub-promote promote output lines starting [hub-promote] next:, then:, note:"
  - "scripts/etc/machine/deploy-paths.tsv row format unchanged (prefix TAB step); new step names appsets-reapply, prometheus-rules, alertmanager-config, observability, agent-restart, launchd-reinstall"
```
