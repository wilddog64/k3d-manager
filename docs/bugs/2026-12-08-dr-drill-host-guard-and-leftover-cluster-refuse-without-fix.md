# dr-drill refuses on a drifted hostname and on a leftover cluster, and gives no way forward

**Status:** LANDED — 1c5e15e4 on k3d-manager-v1.49.0 (Luna dispatch v149-drdrill-host-guard; Claude verified: 48/48 bash 5 clean env, 8 new tests red on pre-fix, 8/8 mutants killed, shellcheck clean; offline_tested mark 2026-12-09). E2 live owed on m2 after the next promote
**Priority:** P2 — the monthly DR drill cannot start on the M2; workarounds exist (`DR_DRILL_ALLOW_HOST=1`, a manual `k3d cluster delete dr-drill`)
**Introduced by:** edfc9a5c (v1.43.0, host guard and leftover refusal)
**Should have been caught by:** spec (the guard keyed on `hostname`, which macOS rewrites from DHCP)
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-09 (E2 "no" path still owed: N1/N2 live)
**Live evidence (partial, operator screenshot, m2-air, 2026-12-09 ~12:15Z):** checkout contains 1c5e15e4 (`merge-base --is-ancestor` → ok); `hostname` = m2-air.local; `make dr-drill` passed the host guard, printed `leftover cluster dr-drill exists (kept kubeconfig: yes)`, asked `delete it and continue? [y/N]`; operator answered **y** → `deleting leftover cluster dr-drill` (M3 yes path live). The E2 "answer no keeps cluster and kubeconfig" step (N1, N2) was not run; proven offline only so far. Drill then completed (Claude read-only on m2, 12:26Z): result `~/.k3dm/dr-drill/20261209T122130Z.json` success true, V0-V7 and V9 true (no V8 key), RTO 536 s, RPO 2389 s; dr-drill cluster and kept kubeconfig gone as expected after yes; only `e2e-runner` cluster remains.
**Prior art:** docs/bugs/2026-10-10-dr-drill-keep-deletes-kubeconfig.md (exact-slug pass) — read, different root cause (KEEP branch of teardown, fixed 97ef9098); this doc covers the refused-preflight path, which still deletes a kept kubeconfig. Similarity pass not run (embeddings credential rc 36, Keychain locked after the operator's update).
**Approval:** operator, 2026-12-08: "spec to have this fixed now"
**Intent approved:** operator, 2026-12-09
**Intent approval words:** operator, 2026-12-09: "approved" (after E1 and E2, rev 2 wording, were shown in full)

## What happened

On 2026-12-08 `make dr-drill` on the M2 refused twice before Phase 1:

1. `[dr-drill] drill must run on m2-air.local`, on the M2 itself. `hostname` printed `Mac` on all three Macs
   (m2, m4, m5): `HostName` was unset, so macOS took the name from DHCP. `scutil --get LocalHostName` still
   printed the right short name (real capture on m4-air, macOS 26.5.2: `m4-air` on stdout, rc 0;
   `scutil --get HostName` printed `HostName: not set` on stderr, rc 1). The refusal did not say what name it saw
   or how to fix it.
2. `[dr-drill] leftover drill cluster exists`, after an earlier `DR_DRILL_KEEP=1` run. The only way forward was a
   manual `k3d cluster delete dr-drill`. Worse, the refusal goes through `_dr_drill_teardown`, which deletes
   `~/.k3dm/dr-drill/kubeconfig`, the kubeconfig of the cluster KEEP had kept for inspection.

The hostname drift itself (lock owners and metric labels in other tools) is a separate capture; the operator
resets `HostName` on each Mac by hand.

## Before You Start

- `git pull` on `k3d-manager-v1.49.0`; read this doc, `bin/dr-drill` and `scripts/tests/bin/dr_drill.bats` in full.
- Run the suite once before editing: `bats scripts/tests/bin/dr_drill.bats` (bash 5). bash 3.2 cannot run the drill at
  all (`declare -A`, pre-existing); run it under bash 5 only.

## Change

### 1. Host guard: accept `LocalHostName` and say how to fix it (`bin/dr-drill`, the `DR_DRILL_ALLOW_HOST` block)

Replace the one-line `hostname` test with:

```bash
if [[ "${DR_DRILL_ALLOW_HOST:-0}" != 1 ]]; then
  _dr_drill_host="$(hostname 2>/dev/null || true)"
  _dr_drill_local="$(scutil --get LocalHostName 2>/dev/null || true)"
  if [[ "$_dr_drill_host" != m2-air.local && "$_dr_drill_local" != m2-air ]]; then
    echo '[dr-drill] drill must run on m2-air.local' >&2
    printf '[dr-drill] this host: hostname=%s LocalHostName=%s\n' "${_dr_drill_host:-unset}" "${_dr_drill_local:-unset}" >&2
    echo '[dr-drill] on the M2, fix the name with: sudo scutil --set HostName m2-air.local && sudo scutil --set LocalHostName m2-air' >&2
    exit 2
  fi
fi
```

### 2. Leftover cluster: ask, delete only `dr-drill`, never delete a kept kubeconfig (`bin/dr-drill`)

a. In `_dr_drill_teardown`, delete the not-started branch (`else` / `rm -f -- "$DR_DRILL_KUBECONFIG"`, today
   `bin/dr-drill:102-103`). Before `_dr_drill_started=1` (`bin/dr-drill:265`) this run never writes the kubeconfig, so
   that `rm` only ever removes one a `DR_DRILL_KEEP=1` run left behind, on every early refusal (no TTY, e2e lock,
   leftover cluster, disk). The started branch is unchanged.

b. Add these two functions above `_dr_drill_preflight`, exactly:

```bash
_dr_drill_cluster_listed() {
  k3d cluster list 2>/dev/null | awk -v n="$DR_DRILL_CLUSTER" '$1 == n {found=1} END {exit !found}'
}

_dr_drill_offer_replace() {
  local kept=no answer=""
  [[ "$DR_DRILL_CLUSTER" == dr-drill ]] || _dr_drill_refuse '[dr-drill] leftover drill cluster exists'
  [[ -e "$DR_DRILL_KUBECONFIG" ]] && kept=yes
  if [[ "${DR_DRILL_REPLACE:-0}" != 1 ]]; then
    printf '[dr-drill] leftover cluster dr-drill exists (kept kubeconfig: %s)\n' "$kept" >&2
    printf '[dr-drill] delete it and continue? [y/N] ' >&2
    IFS= read -r answer || answer=""
    case "$answer" in
      y|Y|yes|YES) ;;
      *) _dr_drill_refuse '[dr-drill] leftover drill cluster exists; delete with: k3d cluster delete dr-drill' ;;
    esac
  fi
  printf '[dr-drill] deleting leftover cluster dr-drill\n' >&2
  k3d cluster delete dr-drill >/dev/null 2>&1 || true
  _dr_drill_cluster_listed && _dr_drill_refuse '[dr-drill] leftover drill cluster could not be deleted'
  rm -f -- "$DR_DRILL_KUBECONFIG"
}
```

c. In `_dr_drill_preflight`, replace the three-line `k3d cluster list | awk … _dr_drill_refuse` block with
   `if _dr_drill_cluster_listed; then _dr_drill_offer_replace; fi`.

Why it is written this way (`set -euo pipefail`): `read … || answer=""` turns closed stdin into a refusal (rc 2), not
an rc 1 abort; `k3d cluster delete … || true` then re-listing judges the delete by the cluster list, not by `k3d`'s
exit code, so a non-zero delete that did remove the cluster continues and one that did not refuses before `hub-up`. If
Docker is down, `k3d cluster list` prints nothing, the cluster reads as absent, and the next check (Docker free disk)
refuses; that is the behaviour today.

Verified by Claude on the probe (rev 2, bash 5, 2026-12-09): suite 48/48; on 242cc32f 8 of the 9 new tests red (7, the
other-name test, is the invariant); shellcheck clean; mutants all killed: drop-fallback (test 1), accept-any-name (2, 3
and the existing `name and host guards refuse before k3d`), drop-fix-print (2), default-yes (5 and the existing
`clean preflight passes and a leftover cluster refuses`), drop-name-guard (7), drop-post-delete-check (8),
restore-else-rm (5, 8, 9), ignore-replace (6).

### 3. Docs

- `docs/howto/hub-dr-drill.md:139` (preflight list): a leftover `dr-drill` cluster now prompts `[y/N]`;
  `DR_DRILL_REPLACE=1 make dr-drill` deletes it without asking; on no, the cluster and its kubeconfig stay.
  Add the host line: the guard accepts `hostname` `m2-air.local` or `LocalHostName` `m2-air`.
- `docs/architecture/hub-dr-drill.md:159` (refusal table): same two facts, plus a row for
  `leftover drill cluster could not be deleted`.
- `docs/architecture/hub-dr-drill.md:77` (sequence diagram): `refuse if on the M4, leftover cluster, …` becomes
  `refuse if on the M4, <10 GB, or export >26 h old; ask before deleting a leftover dr-drill cluster`.

## Contract readers

- `DR_DRILL_REPLACE` (new env var): reader `bin/dr-drill` only (grep, 2026-12-08). Writer: the operator's shell;
  `Makefile:257` (`dr-drill: @bin/dr-drill`) passes the environment through unchanged.
- Refusal text `leftover drill cluster exists`: readers `scripts/tests/bin/dr_drill.bats`,
  `docs/architecture/hub-dr-drill.md:159`; no other test or tool matches on it.
- `bin/dr-drill-publish` reads the drill result, not preflight output; unchanged.
- `DR_DRILL_CLUSTER` (meaning unchanged): readers `bin/dr-drill:6,8,9,119,168,266`, `scripts/plugins/hub_data.sh:623,653,674`,
  `scripts/tests/plugins/hub_data.bats`. New: `_dr_drill_offer_replace` refuses unless it is exactly `dr-drill`.
- `DR_DRILL_KUBECONFIG` / `~/.k3dm/dr-drill/kubeconfig` (path unchanged): readers `bin/dr-drill:24,25,75,97,100,103,172,266`,
  `docs/howto/hub-dr-drill.md:141,146,147,267`, `scripts/tests/bin/dr_drill.bats:315-357`. What changes: it is no longer
  deleted by a refusal before the drill starts; it is deleted after a confirmed leftover delete, and by the started,
  non-KEEP teardown as today.
- Host and leftover refusal text in docs: `docs/howto/hub-dr-drill.md:139`, `docs/architecture/hub-dr-drill.md:77,159`.

## Files

| File | Change |
|---|---|
| `bin/dr-drill` | Change 1 and 2 |
| `scripts/tests/bin/dr_drill.bats` | harness changes and the 9 new tests below |
| `docs/howto/hub-dr-drill.md` | Change 3 |
| `docs/architecture/hub-dr-drill.md` | Change 3 |

Harness changes in `scripts/tests/bin/dr_drill.bats` (they touch every test in the file):

- `setup()` (`:5`) also unsets `DR_DRILL_REPLACE DR_TEST_LOCALHOST DR_TEST_DELETE_FAIL DR_TEST_STDIN`, so an ambient
  `DR_DRILL_REPLACE=1` cannot change the existing `clean preflight passes and a leftover cluster refuses`.
- A `scutil` stub next to the `hostname` stub, with this capture comment and body. It defaults to *no*
  LocalHostName (rc 1), so the existing `name and host guards refuse before k3d` (`DR_TEST_HOST=not-m2`) stays red-path
  and unchanged:

```bash
  # scutil stub from m4-air, macOS 26.5.2, 2026-12-08: `scutil --get LocalHostName` printed m4-air on stdout (rc 0);
  # `scutil --get HostName` printed "HostName: not set" on stderr, nothing on stdout (rc 1), as HostName was unset.
  cat > "$STUB_BIN/scutil" <<'STUB'
#!/usr/bin/env bash
if [[ "$1 $2" == '--get LocalHostName' && -n "${DR_TEST_LOCALHOST:-}" ]]; then printf '%s\n' "$DR_TEST_LOCALHOST"; exit 0; fi
printf '%s: not set\n' "${2:-name}" >&2; exit 1
STUB
```

- The `k3d` stub: `cluster delete` touches `$TEST_ROOT/k3d-deleted` unless `DR_TEST_DELETE_FAIL=1`; `cluster list`
  prints `DR_TEST_CLUSTER_LIST` only while that file is absent.
- `run_drill() { rm -f "$TEST_ROOT/k3d-deleted"; run "$PWD/bin/dr-drill" <"${DR_TEST_STDIN:-/dev/null}" || true; }`:
  stdin is `/dev/null` unless a test sets `DR_TEST_STDIN`, so no test blocks on a terminal.

New tests (by name):

1. `dr drill: hostname drift passes when LocalHostName is m2-air`
2. `dr drill: host guard refuses when neither name matches and prints the fix`
3. `dr drill: host guard refuses when scutil has no LocalHostName`
4. `dr drill: leftover cluster is deleted after yes and the drill runs`
5. `dr drill: leftover cluster and its kubeconfig are kept on no, empty or closed input`
6. `dr drill: DR_DRILL_REPLACE=1 deletes the leftover cluster without asking`
7. `dr drill: a leftover cluster with another name is never deleted`
8. `dr drill: a leftover cluster that survives delete refuses before hub-up` (and the kept kubeconfig is still there)
9. `dr drill: a refusal before the drill starts never deletes a kept kubeconfig` (e2e lock refusal with a kept kubeconfig)

## Rules

- `set -euo pipefail` stays; quote every expansion; LF endings; `shellcheck bin/dr-drill` clean.
- The `scutil` stub keeps its capture comment (host, macOS version, date).
- Tests stay offline: no real `k3d`, `scutil`, `hostname` or kubeconfig; `HOME` is the bats tmpdir.

## What NOT to Do

- Do NOT delete any cluster other than `dr-drill`, and never before the operator says yes (or `DR_DRILL_REPLACE=1`).
- Do NOT default the prompt to yes or treat closed stdin as yes.
- Do NOT touch `DR_DRILL_ALLOW_HOST`, `DR_DRILL_KEEP` or the e2e lock and disk checks.
- Do NOT change `memory-bank/`, create a PR, or skip hooks.

## Definition of Done

- [ ] `bats scripts/tests/bin/dr_drill.bats` green under bash 5; the 9 new tests present by name.
- [ ] `shellcheck bin/dr-drill` clean; `git diff --check` clean.
- [ ] Leave the change uncommitted; Claude verifies (red on pre-fix, mutants) and commits as
      `fix(dr-drill): host guard accepts LocalHostName and leftover cluster prompts instead of refusing`.

## Acceptance

```yaml
must:
  - id: M1
    text: On the M2 with hostname drifted (hostname is not m2-air.local) but LocalHostName m2-air, the drill passes the host guard and starts Phase 1.
  - id: M2
    text: On any other host the drill refuses before any k3d call, prints the hostname and LocalHostName it saw (or "unset"), and prints the scutil commands that fix the name.
  - id: M3
    text: With a leftover dr-drill cluster, the drill asks [y/N]; on yes it deletes dr-drill before hub-up and runs.
  - id: M4
    text: DR_DRILL_REPLACE=1 deletes the leftover dr-drill cluster without asking and the drill runs.
must_not:
  - id: N1
    text: A leftover cluster is deleted on no, an empty answer or closed stdin.   # invariant on 242cc32f (old code refuses and never deletes); mutant default-yes
  - id: N2
    text: Any refusal before the drill starts (leftover cluster, e2e lock, no TTY, disk, failed delete) deletes a kept kubeconfig.   # red on 242cc32f (tests 5, 8, 9); mutant restore-else-rm
  - id: N3
    text: A cluster with any name other than dr-drill is deleted, even with DR_DRILL_REPLACE=1 and a yes.   # invariant (old code never deletes); mutant drop-name-guard
  - id: N4
    text: hub-up runs while a leftover cluster that failed to delete is still listed.   # red on 242cc32f (no delete path); mutant drop-post-delete-check
  - id: N5
    text: A host whose hostname and LocalHostName are both wrong passes the host guard.   # invariant on 242cc32f; mutant accept-any-name
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    intent: "Shows that the DR drill starts on the M2 even when macOS has renamed it to 'Mac', still refuses on any other Mac and tells you the exact command to fix the name, and that a cluster left from an earlier run is only deleted after you answer yes (or set DR_DRILL_REPLACE=1), never any other cluster, and that no refusal before the drill starts (you said no, the e2e lock is held, the delete failed) ever deletes a kubeconfig you kept."
  - id: E2
    kind: live
    proves: [M3, N1, N2]
    intent: "On the M2, after the fix is promoted: `make dr-drill` passes the host guard, and when a dr-drill cluster kept by DR_DRILL_KEEP=1 is present it asks before deleting it, and answering no leaves both the cluster and its kubeconfig. Run by the operator; Claude reads the drill output. (The drifted-name case is proven offline only: the operator reset HostName on the M2 on 2026-12-08.)"
interface:
  - bin/dr-drill (_dr_drill_cluster_listed, _dr_drill_offer_replace, DR_DRILL_REPLACE)
```
