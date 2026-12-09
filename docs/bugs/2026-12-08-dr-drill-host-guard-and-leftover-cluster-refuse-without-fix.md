# dr-drill refuses on a drifted hostname and on a leftover cluster, and gives no way forward

**Status:** OPEN — spec rev 1; fix proven in a probe worktree (base 242cc32f: bash 5 47/47, 7 of 8 new tests red on pre-fix, 8/8 mutants killed); Neon review and intents owed
**Priority:** P2 — the monthly DR drill cannot start on the M2; workarounds exist (`DR_DRILL_ALLOW_HOST=1`, a manual `k3d cluster delete dr-drill`)
**Introduced by:** edfc9a5c (v1.43.0, host guard and leftover refusal)
**Should have been caught by:** spec (the guard keyed on `hostname`, which macOS rewrites from DHCP)
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-08 (intents)
**Prior art:** docs/bugs/2026-10-10-dr-drill-keep-deletes-kubeconfig.md (exact-slug pass) — read, different root cause (KEEP branch of teardown, fixed 97ef9098); this doc covers the refused-preflight path, which still deletes a kept kubeconfig. Similarity pass not run (embeddings credential rc 36, Keychain locked after the operator's update).
**Approval:** operator, 2026-12-08: "spec to have this fixed now"
**Intent approved:** pending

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

### 2. Leftover cluster: ask, delete only `dr-drill`, keep everything on no (`bin/dr-drill`)

- Add `_dr_drill_keep_kubeconfig=0` with the other state variables. In `_dr_drill_teardown`, the non-started branch
  becomes `[[ "$_dr_drill_keep_kubeconfig" == 1 ]] || rm -f -- "$DR_DRILL_KUBECONFIG"`.
- Move the `k3d cluster list | awk` test into `_dr_drill_cluster_listed` (same awk, same `$DR_DRILL_CLUSTER`).
- Add `_dr_drill_offer_replace`, called from `_dr_drill_preflight` where the old refusal was:
  1. set `_dr_drill_keep_kubeconfig=1` first, so every refusal below keeps the kubeconfig;
  2. refuse (old message) unless `DR_DRILL_CLUSTER` is exactly `dr-drill`; never delete another name;
  3. unless `DR_DRILL_REPLACE=1`: print `leftover cluster dr-drill exists (kept kubeconfig: yes|no)` and
     `delete it and continue? [y/N] ` to stderr, read one line from stdin; only `y`, `Y`, `yes`, `YES` continue;
     anything else, an empty line or closed stdin refuses with
     `leftover drill cluster exists; delete with: k3d cluster delete dr-drill`;
  4. `k3d cluster delete dr-drill`; if `_dr_drill_cluster_listed` still finds it, refuse with
     `leftover drill cluster could not be deleted` (before `hub-up`);
  5. only then `rm -f` the kubeconfig and set `_dr_drill_keep_kubeconfig=0`.

The proven implementation is in the probe worktree (`v149-drdrill-probe`); Claude inlines it on request.

Mutants run by Claude on the probe (2026-12-08, bash 5, all killed): drop-fallback (test 1), accept-any-name (2, 3 and
the existing `name and host guards refuse before k3d`), drop-fix-print (2), default-yes (5 and the existing
`clean preflight passes and a leftover cluster refuses`), drop-name-guard (7), drop-post-delete-check (8),
drop-keep-flag (5), ignore-replace (6).

### 3. Docs

- `docs/howto/hub-dr-drill.md:139` (preflight list): a leftover `dr-drill` cluster now prompts `[y/N]`;
  `DR_DRILL_REPLACE=1 make dr-drill` deletes it without asking; on no, the cluster and its kubeconfig stay.
  Add the host line: the guard accepts `hostname` `m2-air.local` or `LocalHostName` `m2-air`.
- `docs/architecture/hub-dr-drill.md:159` (refusal table): same two facts, plus a row for
  `leftover drill cluster could not be deleted`.

## Contract readers

- `DR_DRILL_REPLACE` (new env var): reader `bin/dr-drill` only (grep, 2026-12-08). Writer: the operator's shell;
  `Makefile:257` (`dr-drill: @bin/dr-drill`) passes the environment through unchanged.
- Refusal text `leftover drill cluster exists`: readers `scripts/tests/bin/dr_drill.bats`,
  `docs/architecture/hub-dr-drill.md:159`; no other test or tool matches on it.
- `bin/dr-drill-publish` reads the drill result, not preflight output; unchanged.

## Files

| File | Change |
|---|---|
| `bin/dr-drill` | Change 1 and 2 |
| `scripts/tests/bin/dr_drill.bats` | `scutil` stub (from the m4 capture), `k3d` stub honours delete, `run_drill` feeds `DR_TEST_STDIN`, the 8 new tests below |
| `docs/howto/hub-dr-drill.md` | Change 3 |
| `docs/architecture/hub-dr-drill.md` | Change 3 |

New tests (by name):

1. `dr drill: hostname drift passes when LocalHostName is m2-air`
2. `dr drill: host guard refuses when neither name matches and prints the fix`
3. `dr drill: host guard refuses when scutil has no LocalHostName`
4. `dr drill: leftover cluster is deleted after yes and the drill runs`
5. `dr drill: leftover cluster and its kubeconfig are kept on no, empty or closed input`
6. `dr drill: DR_DRILL_REPLACE=1 deletes the leftover cluster without asking`
7. `dr drill: a leftover cluster with another name is never deleted`
8. `dr drill: a leftover cluster that survives delete refuses before hub-up`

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

- [ ] `bats scripts/tests/bin/dr_drill.bats` green under bash 5; the 8 new tests present by name.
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
    text: A refused leftover-cluster preflight deletes the kept cluster's kubeconfig.   # red on 242cc32f; mutant drop-keep-flag
  - id: N3
    text: A cluster with any name other than dr-drill is deleted, even with DR_DRILL_REPLACE=1 and a yes.   # invariant (old code never deletes); mutant drop-name-guard
  - id: N4
    text: hub-up runs while a leftover cluster that failed to delete is still listed.   # red on 242cc32f (no delete path); mutant drop-post-delete-check
  - id: N5
    text: A host whose hostname and LocalHostName are both wrong passes the host guard.   # mutant accept-any-name
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, M4, N1, N2, N3, N4, N5]
    intent: "Shows that the DR drill starts on the M2 even when macOS has renamed it to 'Mac', still refuses on any other Mac and tells you the exact command to fix the name, and that a cluster left from an earlier run is only deleted after you answer yes (or set DR_DRILL_REPLACE=1), never any other cluster and never its kubeconfig when you say no."
  - id: E2
    kind: live
    proves: [M1, M3]
    intent: "On the M2, after the fix is promoted: `make dr-drill` starts with the hostname still drifted, and when a kept dr-drill cluster is present it asks before deleting it. Run by the operator; Claude reads the drill output."
interface:
  - bin/dr-drill (_dr_drill_cluster_listed, _dr_drill_offer_replace, DR_DRILL_REPLACE)
```
