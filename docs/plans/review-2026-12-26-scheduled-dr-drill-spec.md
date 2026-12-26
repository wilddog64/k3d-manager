# Blind review brief: the recovery drill runs by itself (v1.52.0)

**Status:** REVIEW BRIEF, 2026-12-26 (spec rev 2), reviewer: Neon medium (blind)
**Repo / branch:** k3d-manager `k3d-manager-v1.51.2`, read only
**Intent approved:** standing approval, 2026-12-26
**Intent approval words:** a review reads only; no live system; no choice about access, secrets, money or data; part of the plan moved with the operator's "yes"
**Role:** review: change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.52.0-scheduled-dr-drill.md` (under review); `bin/dr-drill`; `bin/dr-drill-publish`; `scripts/plugins/hub_data.sh`; `scripts/etc/dr/security-shim`; `scripts/etc/dr/credential-allowlist.tsv`; `scripts/etc/launchd/com.k3d-manager.hub-data-export.plist.tmpl`; `scripts/tests/bin/dr_drill.bats`; `scripts/tests/bin/dr_drill_publish.bats`; `docs/howto/hub-dr-drill.md`; `docs/bugs/2026-11-23-dr-drill-teardown-ignores-failed-cluster-delete.md`; `docs/bugs/2026-12-08-dr-drill-publish-cannot-retry-metrics-push-after-commit.md` | read only |

## Questions

1. Can the unattended drill still wait for a person anywhere: a prompt, a Keychain window in a later read, ssh, git, Docker? Is a limit on the first Keychain read enough?
2. A refusal must leave a result (D4). Which refusals happen before the trap, the guard or the result folder exist, and would leave nothing? List each path by file:line.
3. Can teardown, the replacement of a leftover or the lock ever delete a cluster other than `dr-drill`, or let two drills run? What happens to the lock after a kill or a restart of the Mac?
4. Does the second delete change the exit code of a drill that passed? Is that what D9 wants, and what does the publish step then see?
5. Publish: is every case covered (same file again, a different file with the same time, metrics fail after the commit, a refusal with empty checks, an older result when the drill of this Sunday did not run)?
6. Acceptance: is each `must_not` red on today's code or tied to a named mutant? Does `## Files` list every test and document that must change?
7. Does any sentence in the plan contradict another after revision 2 (the old Decisions against the new facts)?

Also check that the file:line citations are right.

## Output

Numbered findings: severity, file:line, problem, concrete fix. No praise. Last line exactly one of: `VERDICT: READY` or `VERDICT: NOT READY`.
