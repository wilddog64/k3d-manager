### Blind spec review — roadmap Plans line fix (rev 2)

Reviewed `docs/bugs/2026-12-16-roadmap-plans-line-fix.md` (`## Fix spec (rev 2)`) read-only against the repository on `m4-air.local`.

---

#### 1. Rules

1. **[blocker] `F6` is factually wrong on `Candidate theme — v2.x`, and Rules 1–3 leave `vX.x` undefined (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:61,68,71-77`; `docs/roadmap.md:1260,1331,1550,1592,1618,1650`).**
   - `F6` claims `Candidate theme — … (6, all ≤ v1.50.0)`. In `docs/roadmap.md`, all six `### Candidate theme — v2.x: …` headings are `v2.x`, not `≤ v1.50.0`.
   - Rule 1 defines `vX.Y`, `vX.Y.x`, and `vX.Y.Z`, not `vX.x`. Rule 2 matches every `### ` heading with a version token before `:` (excluding `Post-`). If `v2.x` matches as a version token, Rule 1 has no normalization and Rule 3 fails all six theme sections; if it does not match, `F6` and Test 2 (`each F6 form`) contradict the implementation.
   - **Fix:** Correct `F6`, explicitly state in Rule 2 that `vX.x` theme headings (or `Candidate theme —`) are excluded, and update Test 2 to assert `Candidate theme — v2.x` is excluded alongside `Post-`.

2. **[blocker] Rule 5 only checks open-version files, letting a closed-version or unversioned file on an open Plans line pass drifted (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:74-85`; `docs/roadmap.md:984`).**
   - Rule 5 scopes membership to "an open-version file" (`> newest tag`, currently `v1.50.0`).
   - If `v1.50.0-node-tunnel-fault-drill.md` (closed prefix `v1.50.0`) or an unversioned file (`remote-promote-3b-relay-totp-signed-approval.md`) is linked on `**Plans v1.53.0 (4 of 5):**`, Rule 5 skips it, Rule 6 only checks file existence, and `_plan_metrics` ("closed versions keep today's file-name rule") counts it under `v1.50.0` instead of `v1.53.0`. That misses one of the exact bugs in `## What happened` (`:19`).
   - **Fix:** Check every file linked on an open release's Plans line regardless of its filename prefix: it must match Rule 4 and its normalized prefix must equal that Plans line's release, else fail `"stale prefix: git mv"`. Also reject a file linked on more than one Plans line (currently Rule 3 only says "entries are unique" per line and Rule 5 says "first match wins").

3. **[should-fix] Rule 3 does not specify whether Plans lines for `v2.2` / `v2.7.x` use normalized `v2.2.0` / `v2.7.0` (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:68,74-77`; `docs/roadmap.md:1307,1500`).**
   - Rule 1 normalizes `v2.2` → `2.2.0` and `v2.7.x` → `2.7.0`, while Rule 3 requires `**Plans vX.Y.Z (N of 5):**`. State explicitly that the Plans line uses the normalized 3-part `vX.Y.Z` form (e.g. `**Plans v2.2.0 (3 of 5):**`, `**Plans v2.7.0 (0 of 5):** none`), and reject duplicate sections for the same open version or a Plans line whose version is not named by its enclosing section.

4. **[should-fix] Pure module signature in Change 1 omits existing `docs/bugs/` and non-open `docs/plans/` paths needed by Rules 5(d) and 6 (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:83-86,91-92`).**
   - Change 1 specifies pure functions over `(roadmap text, {path: header text}, tag list)`.
   - Rule 5(d) checks that each `docs/bugs/<file>.md` in `**Fixes:**` exists (in the index in staged mode, at `ref` in `_plan_metrics`, on disk otherwise), and Rule 6 checks every `](plans/<file>)` link in `docs/roadmap.md` (including closed/unversioned plans, 180 links total). Specify an explicit `existing_paths` (or `plan_paths` + `bug_paths`) input so neither the module nor `_plan_metrics` reaches out to disk when running in staged or `ref` mode.

5. **[nit] Rule 5(c) struck-through stripping (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:82-83`; `docs/roadmap.md:1772`).**
   - Line 1772 wraps trailing text inside the tildes: `~~[\`v1.51.0-web-console-b-captures\`](plans/v1.51.0-web-console-b-captures.md) part B~~`. Note that the parser should strip `~~[^~\n]*~~` spans before extracting links rather than matching `~~[...](...)~~` literally.

---

#### 2. Metric (`bin/k3dm-vectordb-metrics` and dashboard)

1. **[blocker] `bin/k3dm-vectordb-metrics:393,448` will crash or drop children on 2-part versions (`v2.2-*.md`) once Rule 4 is shared (`bin/k3dm-vectordb-metrics:30,393,408,448`).**
   - At `:393`, `release = "v" + ".".join(match.groups()[:3])` raises `TypeError` if `match.group(3)` is `None` (from `^v(\d+)\.(\d+)(?:\.(\d+))?-...`).
   - At `:448`, `candidate = re.fullmatch(r"(v\d+\.\d+\.\d+-[a-z0-9][a-z0-9-]*)\.md", Path(token).name)` still requires 3 parts, so any child of a `v2.2-*` plan would fail to link to its parent. `:408` title prefix stripping also assumes 3 parts.
   - **Fix:** Normalize via `roadmap_plans` in all three places.

2. **[should-fix] `k3dm_plan_roadmap_unavailable` lacks the `{repo=...}` label and `0`/absent semantics (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:69-70,99,190`; `bin/k3dm-vectordb-metrics:669-670`).**
   - Every other series in `_plan_metrics` carries `repo="{repo}"`. Rule 1 writes bare `k3dm_plan_roadmap_unavailable 1`.
   - Also clarify the distinction between "no roadmap file (existing unit tests — omit or unchanged)" vs "roadmap present but no tags / unreadable at `ref` (emit `k3dm_plan_roadmap_unavailable{repo="..."} 1`)" vs healthy (`0` or omitted).

3. **[nit] Dashboard readers verified (`scripts/etc/argocd/platform-ops/grafana-dashboard-bugs.yaml:64-66,1913-2193,3018`).**
   - `$release` regex `/^\S+ (?<value>\S+)$/` extracts `backlog` and `unplaced` cleanly from `9999.9999.9998 backlog` / `9999.9999.9999 unplaced` without colliding with `9999.9999.9999 unassigned`.
   - Auto mode joins `k3dm_bug_current_release_info`, so `backlog`/`unplaced` will not pollute the current release's tiles; Manual mode can select them. History for tagged releases (`≤ v1.50.0`) stays unchanged once the Rule 5 closed-version-on-open-Plans-line gap above is closed.

---

#### 3. Pre-commit and staged mode

1. **[blocker] `git ls-files -- docs/plans/*.md` matches `docs/plans/archive/**` (`scripts/tests/bin/test_release_milestones_drift.py:32`; `.githooks/pre-commit:82`).**
   - In git pathspecs, `*` matches `/`. Running `git ls-files -- 'docs/plans/*.md'` returns ~150+ archived files under `docs/plans/archive/` (verified on this repo), whereas working-tree mode uses `(ROOT / "docs/plans").glob(...)` (top-level only) and `_plan_texts` filters `"/" not in p[len("docs/plans/"):]` (`bin/k3dm-vectordb-metrics:237`).
   - **Fix:** Specify top-level filtering (e.g. `:(glob)docs/plans/*.md` as `.githooks/pre-commit:135` already does, or filtering out paths with `/` after `docs/plans/`) in Rule 7 / Change 2, and read staged headers via `git cat-file --batch` (or only for top-level open-version files) instead of per-file `git show` over archives.

2. **[should-fix] `_fixture_repo` in `test_release_milestones_drift.py:48-90` must copy `scripts/lib/roadmap_plans.py`.**
   - Currently `_fixture_repo` only copies `test_release_milestones_drift.py`, `.githooks/pre-commit`, `check-hidden-text.py`, `hidden_text.py`, and `Makefile`. Mention this in Change 2 so test 14 doesn't fail on `ModuleNotFoundError` inside the isolated fixture repo.

3. **[nit] `git mv` trigger in `.githooks/pre-commit:82` works as-is.**
   - `--diff-filter=ACMRD` catches renames (`R`), additions, edits, and deletions on `docs/roadmap.md`, `docs/release-milestones.json`, and `docs/plans/*.md`. Note that deleting a `docs/bugs/*.md` file referenced by `**Fixes:**` without touching `docs/plans/` will not trigger the hook (caught by `make test-pytest` / CI).

---

#### 4. Prep list (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:104-112`)

1. **[blocker] Prep omits three open release headings with 0 files that will fail `test_real_roadmap_passes` (`docs/roadmap.md:1406,1500,1683`).**
   - Prep says "Plans lines for every open version (F7)". `F7` only lists versions that currently have plan files — it omits `v2.6.0` (L1406), `v2.7.x` (L1500), and `v3.0.0` (L1683). Each is an open release section under Rule 2 and needs `**Plans vX.Y.Z (0 of 5):** none`.

2. **[blocker] Prep omits placing the two `v2.0.0-*.md` plan files that are not mentioned in `docs/roadmap.md` (`docs/plans/v2.0.0-ai-usage-observability-and-finops.md`, `docs/plans/v2.0.0-ambient-only-retire-sidecar.md`).**
   - Neither file appears anywhere in `docs/roadmap.md`. Building `v2.0.0`'s Plans line "from the roadmap prose" will leave both as `"orphan plan file"` failures in `test_real_roadmap_passes`. Prep must explicitly list them on `**Plans v2.0.0 (2 of 5):**` (or move them to the backlog).

3. **[nit] Backlog position 4 (`docs/roadmap.md:1772`) is already struck through; only position 2 (`docs/roadmap.md:1770`) still needs striking/removing.**

---

#### 5. Tests, Files, Contract readers, Acceptance

1. **[blocker] `scripts/tests/lib/test_roadmap_plans.py` is NOT collected by `make test-pytest` or CI (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:130,137`; `Makefile:1822`; `.github/workflows/ci.yml:238`).**
   - `Makefile:1822` runs `scripts/tests/tripwire.sh "$@" scripts/tests/hermes scripts/tests/bin/test_*.py` — it does not collect `scripts/tests/lib/`.
   - Placing tests 1–13 in `scripts/tests/lib/test_roadmap_plans.py` without editing `Makefile` (which Change 2 says is unchanged) means `make test-pytest` and CI will never run them.
   - **Fix:** Move the new test file to `scripts/tests/bin/test_roadmap_plans.py` (or add `scripts/tests/lib/test_*.py` to `Makefile:1822` and add `Makefile` to `## Files`).

2. **[should-fix] Missing tests for `k3dm_plan_roadmap_unavailable`, closed-version preservation in `_plan_metrics`, and pre-fix red proof for `PL-N3` (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:137-158,172`).**
   - Tests 16–17 never assert `k3dm_plan_roadmap_unavailable` when tags are missing (even though it is in Rule 1 and `Acceptance.interface`), nor that a closed-version plan keeps its filename release when a roadmap is present.
   - For `PL-N3`, tests 2–4 only import the new `roadmap_plans.py` (red pre-fix only via `ImportError`). Adding a >5-plans or two-version-heading check to `test_release_milestones_drift.py` makes `PL-N3` behaviorally red on today's pre-fix hook/check as well.

3. **[nit] Contract readers (`docs/bugs/2026-12-16-roadmap-plans-line-fix.md:114-122`).**
   - Add `scripts/tests/plugins/grafana_dashboard_bugs.bats:285,488,554` and `scripts/tests/bin/test_vectordb_bug_metrics.py:1040-1046` (`test_release_order_inverts_version_parts_and_sorts_newest_first`) for completeness.

---

**Files changed:** none (read-only blind review).

**Verdict:** ready after fixes

