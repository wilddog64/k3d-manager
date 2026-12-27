# Blind review brief: the recovery drill runs by itself (v1.52.0)

**Status:** REVIEW BRIEF, 2026-12-26 (spec rev 4, last look), reviewer: Neon medium (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.51.2`, read only
**Intent approved:** standing approval, 2026-12-26
**Intent approval words:** a review reads only; no live system; no choice about access, secrets, money or data; part of the plan moved with the operator's "yes"
**Role:** review: change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.52.0-scheduled-dr-drill.md` (under review); `bin/dr-drill`; `bin/dr-drill-publish`; `scripts/plugins/hub_data.sh`; `scripts/etc/dr/security-shim`; `scripts/etc/dr/credential-allowlist.tsv`; `scripts/etc/launchd/com.k3d-manager.hub-data-export.plist.tmpl`; `scripts/tests/bin/dr_drill.bats`; `scripts/tests/bin/dr_drill_publish.bats`; `docs/howto/hub-dr-drill.md`; `docs/bugs/2026-11-23-dr-drill-teardown-ignores-failed-cluster-delete.md`; `docs/bugs/2026-12-08-dr-drill-publish-cannot-retry-metrics-push-after-commit.md` | read only |

## Questions

1. The kernel lock (D5): any case left where two drills run, where none can run again, or where a refused start cleans up something of the running drill?
2. The result (D4): any end of a scheduled drill, except 75, without exactly one valid result?
3. The traps (D7): is the exit code right for a passed drill, a failed drill, a stop by the time limit, and a teardown that fails?
4. Are the tests able to be red as the table says, and are the three invariants named rightly?
5. Is a file that must change missing in `## Files`?

Report only what makes the build wrong or impossible as blocking.

Also check that the file:line citations are right.

## Output

Numbered findings: severity, file:line, problem, concrete fix. No praise. Last line exactly one of: `VERDICT: READY` or `VERDICT: NOT READY`.
