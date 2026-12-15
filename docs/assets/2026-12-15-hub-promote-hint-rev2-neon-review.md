# Neon review of the hub-promote hint fix, rev 2 (2026-12-15)

Blind review by `gemini-4-neon-medium` via `bin/k3dm-codex-dispatch start --role review` (slug `review-hub-promote-hint-rev2-neon`), saved verbatim except that links were made repo-relative. Folded into rev 3 of [the spec](../bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md).

**Verdict:** **READY WITH FIXES**

The rev 2 design is sound and addresses the failure modes, bash 3.2 compatibility, and `deploy-paths.tsv` inertness cleanly, with **2 Blocking**, **3 Should**, and **3 Nit** findings to fold before dispatch.

---

### Blocking

1. **`scripts/etc/observability/promtail.yaml` is missing from `deploy-paths.tsv`** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (line 40), [observability.sh](../../scripts/plugins/observability.sh) (line 51), [observability.sh](../../scripts/plugins/observability.sh) (lines 812-820))
   - `make observability` (`deploy_observability`) applies both `scripts/etc/observability/istio.yaml` (`observability.sh:82-86`) and `scripts/etc/observability/promtail.yaml` (`observability.sh:51` → `_deploy_promtail_acg "${_hub_context}"` at `observability.sh:815-818`) to `k3d-k3d-cluster`, and no ApplicationSet under `scripts/etc/argocd/applicationsets/` syncs `scripts/etc/observability/`. Mapping only `scripts/etc/observability/istio.yaml` causes a promote that changes `promtail.yaml` to print `nothing to apply on the cluster`.
   - **Fix:** Replace `scripts/etc/observability/istio.yaml` with `scripts/etc/observability/` (which currently contains only `istio.yaml` and `promtail.yaml`) in the spec's `deploy-paths.tsv` table (line 40).

2. **Tests H-3 and H-6 omit `marker = $old`, causing both to fail against the rev 2 absent-marker rule** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (lines 56-58), [H-3](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (lines 114-116), [H-6](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (line 123), [hub_promote.bats](../../scripts/tests/bin/hub_promote.bats) (lines 18-21))
   - `hub_promote.bats` `setup()` creates a fresh `$HOME` with no `deployed-platform-ops` marker. Under rev 2 lines 56–58, an absent marker prints `next: make platform-ops  (no deployed-platform-ops marker ...)` and skips the `platform-ops` diff.
   - Without `marker = $old`, **H-3** fails its `no make platform-ops` assertion, and **H-6** never diffs the five platform-ops files so it never prints `(+2 more)`.
   - **Fix:** Add `marker = $old;` to both **H-3** (line 114) and **H-6** (line 123), matching H-1, H-2, H-10, and H-11.

---

### Should

1. **Compute all diffs before printing any `next:`/`note:` line** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (lines 62-77))
   - Line 74 requires fallback to "print only" the `could not compare` line. If a worker prints `appsets-reapply` before running the `platform-ops` diff against a bad/missing marker commit, partial output will precede the fallback line.
   - **Fix:** State explicitly in Change #2 that table validation, marker validation, and all `git_cmd diff` calls run to completion before emitting any `next:`/`then:`/`note:` output.

2. **Use literal `marker` as `<base7>` for malformed markers as well as unreadable ones** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (line 59), [lines 75-77](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (lines 75-77))
   - Line 76 says `<base7>` is "the marker's first 7 characters, or `marker` when it is unreadable". If the marker file is readable but corrupt (empty, whitespace, newlines, or `not-a-sha` in H-8a), taking its first 7 characters can emit empty or multi-line text in the fallback line.
   - **Fix:** Specify `<base7>` = `marker` whenever the marker is unreadable **or** malformed, and `${marker:0:7}` only when the marker is a valid 40/64-hex SHA whose `git diff` failed.

3. **Guard file reads and return status inside `print_next_steps` under `set -euo pipefail`** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (lines 45-47), [k3dm-hub-promote](../../bin/k3dm-hub-promote) (line 2))
   - Line 47 notes guarding `git_cmd diff`, but under `set -euo pipefail`, an unguarded `< "$marker_file"` / `< "$table"` on a mode-000 file (H-8b), `(( n++ ))` from 0, or a trailing `[[ ... ]] && printf ...` would abort `k3dm-hub-promote` non-zero after `record_move` succeeded.
   - **Fix:** Note at line 47 that file reads (`deploy-paths.tsv`, `deployed-platform-ops`) must also be guarded (`[[ -f ... && -r ... ]]` / `if ! ...`) and `print_next_steps` must end with `return 0`.

---

### Nit

1. **Deduplicate combined `webhook-restart` + `agent-restart` note line** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (line 68))
   - Clarify that if a promote touches both a `webhook-restart` path and an `agent-restart` path, their paths are merged into a single `[hub-promote] note: hub agent code changed (<paths>)...` line (with the same 3-path + `(+N more)` cap).

2. **Wording in `nothing to apply` when `note:` lines are printed** ([2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md](../../docs/bugs/2026-12-15-hub-promote-next-step-hint-ignores-what-changed.md) (line 72))
   - In H-11, `bin/k3dm-cloud-bridge` and `scripts/etc/launchd/...` are in `deploy-paths.tsv`, so printing `(no path in deploy-paths.tsv changed: ...)` right after those `note:` lines reads slightly self-contradictory. Consider `(no cluster path in deploy-paths.tsv changed: ...)`.

3. **Root LaunchDaemon templates** ([com.k3d-manager.promote-authority.plist.tmpl](../../scripts/etc/launchd-daemons/com.k3d-manager.promote-authority.plist.tmpl), [not-installed.list](../../scripts/etc/machine/not-installed.list) (lines 48-49))
   - `scripts/etc/launchd-daemons/` is intentionally operator-run via sudo (`make promote-authority-install`), not managed by `hub-deploy` or cluster steps; leaving it out of `deploy-paths.tsv` is fine, just noting for completeness.

---

### Review Checklist Summary (Q1–Q9)

- **Q1 & Q7 (`deploy-paths.tsv` coverage & accuracy):** All 8 proposed rows match real targets/watchers (`Makefile:761-778,1516,1539,1548`, `argocd.sh:2042,2166`, `ldap.sh:917`, `observability.sh:82-86,127-149`, `prometheus-rules-hub.yaml:35`, `k3dm-hub-deploy:225-258,312`). Only `scripts/etc/observability/promtail.yaml` (`observability.sh:51,815-818`) is missed (Blocking #1).
- **Q2 (platform-ops base):** Two-arg `git diff --no-renames --name-only <marker> "$new"` handles rollback (marker newer than `$old`) and non-linear history by comparing trees directly, fails closed on missing commit objects, and fails closed on another machine (absent marker → prints `next: make platform-ops`).
- **Q3 (failure modes):** Bootstrap short-circuits first; missing/unusable table, bad/unreadable marker, and any `git diff` error all fail closed to fallback (with Should #1–#3 ensuring no partial output or non-zero exit).
- **Q4 (`deploy-paths.tsv` inertness):** Confirmed inert. [k3dm-repo-sync](../../bin/k3dm-repo-sync) (lines 474-476) filters strictly on `step == "webhook-restart"`, and [repo_sync.bats](../../scripts/tests/bin/repo_sync.bats) (line 139) / [repo_sync_promote_backlog.bats](../../scripts/tests/bin/repo_sync_promote_backlog.bats) (line 74) only copy the file.
- **Q5 & Q8 (H-1..H-11, mutants M-a..M-h, pre-fix red):** All 11 tests are red on pre-fix and all 8 mutants M-a..M-h are caught, once H-3 and H-6 set `marker = $old` (Blocking #2).
- **Q6 (What NOT to do / Acceptance):** Clear and consistent.
- **Q9 (bash 3.2 & exit status):** Verified `/bin/bash -n bin/k3dm-hub-promote` passes under macOS bash 3.2.57; `mapfile` at `bin/k3dm-hub-promote:424` is not executed on fast-forward/bootstrap promotes, and `hub_promote.bats` `setup()`/`_run_promoter_tty` use no bash 4+ features. `print_next_steps` is cleanly implementable in bash 3.2 and will exit 0 with Should #3 applied.

---

**Changed files:** none (read-only review).

