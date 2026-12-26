# Blind review brief: the recovery drill runs by itself (v1.52.0)

**Status:** REVIEW BRIEF, 2026-12-26 (spec rev 3, second look; the design changed: a wrapper), reviewer: Neon medium (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.51.2`, read only
**Intent approved:** standing approval, 2026-12-26
**Intent approval words:** a review reads only; no live system; no choice about access, secrets, money or data; part of the plan moved with the operator's "yes"
**Role:** review: change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.52.0-scheduled-dr-drill.md` (under review); `bin/dr-drill`; `bin/dr-drill-publish`; `scripts/plugins/hub_data.sh`; `scripts/etc/dr/security-shim`; `scripts/etc/dr/credential-allowlist.tsv`; `scripts/etc/launchd/com.k3d-manager.hub-data-export.plist.tmpl`; `scripts/tests/bin/dr_drill.bats`; `scripts/tests/bin/dr_drill_publish.bats`; `docs/howto/hub-dr-drill.md`; `docs/bugs/2026-11-23-dr-drill-teardown-ignores-failed-cluster-delete.md`; `docs/bugs/2026-12-08-dr-drill-publish-cannot-retry-metrics-push-after-commit.md` | read only |

## Questions

1. Does the wrapper (D2 to D4) give a result for every end of the drill except exit 75? Is there an end where it writes a second or a false one, for example when the time limit hits after the report?
2. `timeout -k 120 3600`: does the EXIT trap of `bin/dr-drill` still run on TERM, with children such as `k3d` and `git`, and is the leftover then handled by the next run?
3. The lock (D5): owner, takeover, restart of the Mac, two at the same moment. Any case where two drills run, or none can ever run again?
4. D7: is `success: true` with exit 1 handled well by the wrapper and by publish?
5. Publish: same bytes, other bytes, failed send, refusal, `PUT`. Does `PUT` lose a series that a rule needs?
6. Is each test of the table able to be red as the table says? Is a `must_not` without a test? Is a file missing in `## Files`?
7. Contradictions between the header, the facts and the decisions?

Also check that the file:line citations are right.

## Output

Numbered findings: severity, file:line, problem, concrete fix. No praise. Last line exactly one of: `VERDICT: READY` or `VERDICT: NOT READY`.
