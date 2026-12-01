# tw-stock-demo PR #5 (v0.0.4) — Fable blind PR review findings

**Date:** 2026-11-30 (review finished ~19:40 PST)
**PR:** https://github.com/wilddog64/tw-stock-demo/pull/5 (v0.0.4 → main, head `fb09c12`)
**Reviewer:** Fable (blind; Gemini quota out, operator: "use Fable alone")
**Verdict:** CHANGES NEEDED — 1 blocker, 4 should-fix, 4 nits
**Claude verification (blocker):** REPRODUCED 2026-11-30 ~19:45 PST, m4, `grafana/grafana:12.4.15` container, file provider
(updateIntervalSeconds 5), dashboards `origin/main` (no uid) → `origin/v0.0.4` (uid `tw-stock-demo`):
- same-path swap on a running Grafana: search returns 2 dashboards with one internal id; GET by either uid → **500**;
- restart with a fresh DB after the broken swap: 1 dashboard, GET 200, later file edit applies (the hub only recovers this
  way if its Grafana DB is not persisted; which Grafana serves the dashboard on the hub was not confirmed — m5 unreachable
  by name from this session);
- option A, old file removed then new name added: 1 dashboard, 200, edit applies;
- option A, new name added **before** the old file is removed (worst order): 2 briefly (both GET 200), 1 after removal,
  edit applies.
Hub wiring: ConfigMap `tw-stock-demo-dashboard` (key `tw-stock-demo.json`, `disableNameSuffixHash`) from `kustomization.yaml`;
ApplicationSet `automated: {prune: true}`, so renaming the ConfigMap prunes the old one.
**Merge:** blocked until the blocker is resolved

## Blocker

1. **Adding `uid` to the already-provisioned file duplicates the dashboard on Grafana 12.4.15.** File provisioning
   reuses the old internal id for the same path (`pkg/services/provisioning/dashboards/file_reader.go:288,348-350`);
   `saveProvisionedDashboardThroughK8s` updates by name (= uid), gets NotFound, creates a second object. Reviewer's
   repro (two throwaway containers): search shows two dashboards with one internal id; legacy GET by either uid → 500
   "found more than one provisioned dashboard"; later file edits and deletes fail ("found: 2. desired: 1"). Rollback
   likely does not recover. Fresh container with the old file removed and the new file under a different path gave
   one dashboard and working edits.
   **Options (operator decision):** A — rename the ConfigMap key/name so the old file is removed and the new one is a
   new path (update ConfigMap assertions in `tests/test_assets.py`); B — operator step: delete the ConfigMap, confirm
   the dashboard is gone, then apply; C — drop `uid` from this release.
   Not verified by reviewer: whether the kiwigrid sidecar deletes the old file on a key rename; whether the hub
   Grafana DB is persistent.

## Should-fix

2. Last price tile auto-decimals round to ~3 significant digits (98.85 → 98.9): add `decimals: 2` to panel 4.
3. `tests/test_assets.py` passes on wrong dashboards: the "no volume" check is a substring main also matches; a copy
   with volume re-added, `colorStrategy: close-close`, `textMode: name`, `graphMode: area`, panel 5 decimals 0 and
   annotation disabled still passed. Assert `"volume" not in sql`, colorStrategy, colors.flat, the panel 4–6 options,
   panel 5 colorMode/decimals, annotation `enable is True`.
4. MA20/MA60 windows verified nowhere (`19`/`59 PRECEDING` → `2`/`3` passes all tests): assert the window sizes, or
   ≥61 rows in the SQL test with ma20/ma60 checked after the window slides.
5. `docs/operations.md`: the new 3-day row misstates behaviour (a running poller keeps exporting while closed; blank
   needs a restart during the closure plus no sample within 3 days); the existing "outside trading hours" cause is no
   longer true. (The inaccuracy came from spec 4c's fact list — spec defect.)

## Nits

6. `[3d:1m]` subquery: a tile can show the old pod's value for up to a minute after a rollout (`[3d:15s]` fixes it).
7. `tests/test_promql.py`: `--run` exits 0 when nothing matches, and the negative control accepts any non-zero exit —
   assert group names / `SUCCESS` and the mutant's `got: … 1E+02`.
8. `tests/test_sql.py` housekeeping: third copy of the temp-cluster setup, inline `__import__`, fixture lows above
   closes.
9. Paren-balance check has no own control; K-line and Volume have different y-axis widths (set equal `axisWidth`,
   `unit: short` on Volume).

## Next

Claude reproduces the blocker in a throwaway Grafana 12.4.15 container, then writes child spec 4d (blocker per the
operator's option, should-fix 2–5, nits 6–7) for Luna; re-review before merge.

## Re-review of the fix commit (2026-11-30 ~20:20 PST)

Fix: spec 4d, tw-stock-demo@c4ce9b06 (Luna, verified by Claude: 15/15 mutants, new tests red on pre-fix).
Fable blind re-review of `fb09c12..c4ce9b0`: **APPROVE**: no blocker, no should-fix. It replayed v0.0.3 (`880c079`) →
c4ce9b0 on grafana 12.4.15 in both orders (never a 500; one dashboard after the old file goes), checked the kustomize
build (only `tw-stock-demo-dashboard-v2` / `tw-stock-demo-v2.json`), and caught 7 of its own mutants. Nits, not holding
the merge: (1) in the add-first order Grafana briefly blocks provider writes ("restricted database access"); an edit to
*another* dashboard in that window is dropped until a later change. If anything looks stale after hub-deploy, restart the
Grafana pod (E3 fallback). (2) `test_assets.py:104` should also check `binaryData` for the old key. (3) Move `import re`
to module scope. Nits 2–3 go to a later patch.

## Second-eye whole-PR review (operator request, 2026-11-30 ~21:00 PST)

Fresh Fable instance, blind to the earlier reviews, `main..c4ce9b0`: **APPROVE**, no blocker. Ran `make test` (27 passed /
3 SQL skips), `make test-sql` (3 passed), kustomize diff (only change vs v0.0.3: the ConfigMap rename), Grafana 12.4.15 +
Postgres 17 queries through `/api/ds/query` (right frame types), the v0.0.3 → v0.0.4 file swap (converges to one dashboard).
Should-fix, after merge (Claude confirmed by reading the code): duplicate-title window blocks the whole provider if the old
ConfigMap is not pruned → `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-unpruned-old-dashboard-blocks-sidecar-provider.md`;
query tests skip silently without tools → `docs/tw-stock-demo/bugs/2026-11-30-tw-stock-demo-query-tests-skip-silently-without-tools.md`.
Nits: structure tests pin JSON to itself; `$__timeFilter` hand-substituted (real macro confirmed); flat days gray candle vs
red volume/0%; promtool lacks >3d-empty and tie cases; K-line/Volume read full history (needed for MA warm-up); CHANGELOG
still "unreleased" (date it at merge). Before rollout: pin bump + promote needed; `/d/tw-stock-demo` replaces the generated
uid, so old bookmarks break; after sync check old ConfigMap gone, one "Taiwan Stock Demo" in search, no duplicate-title log
lines; eyeball candle colours, Low marker, three tiles.

