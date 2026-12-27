# `make platform-ops` and `appsets-reapply` can read another fetch's commit from `FETCH_HEAD`

**Status:** LANDED — `9c28e8d1`, `docs/plans/v1.51.2-batch-8a-hub-deploy.md`, checked offline by Claude 2026-12-26; live check after the next hub deploy; was: OPEN — captured 2026-12-19 from Neon's review of the rollback fix; not seen live; fix not specced
**Priority:** P2 (proposed) — a hub update could apply platform config from a commit that was not promoted; `hub-deploy` notices only afterwards
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Race on shared `FETCH_HEAD` could apply an unpromoted commit; passing explicit SHA works around it."
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** unknown
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-26
**Prior art:** `2026-12-19-hub-rollback-fails-when-fetch-head-is-replaced.md` — same cause, other commands; similarity search unavailable in this session

## Problem

`Makefile:1527-1528` (`platform-ops`) fetches `deploy/hub` and then resolves `FETCH_HEAD`. A fetch by another process in the same checkout between the two
commands replaces it. repo-sync fetches the release branch there too (`bin/k3dm-repo-sync:326-327`), so the commit read can be unpromoted.

- Without `PLATFORM_OPS_SHA`, which is how the everyday `make hub-deploy` calls it (`bin/k3dm-hub-deploy:210-`), that commit is applied. The pin check
  (`:214-217`) then stops the run, after the apply.
- With `PLATFORM_OPS_SHA` or `APPSETS_SHA` (`Makefile:571-573`) the comparison stops before anything is applied.

Read in the code only; not reproduced. The 2026-12-19 update was right: its log says `applied deploy/hub d7b9f498…`, the promoted commit.

## Fix direction

Fetch `deploy/hub` into a private ref and resolve that; let `hub-deploy` always pass the promoted SHA. Test with the injected race of
`hub_deploy_pinned_targets.bats:32`, also without a SHA.
