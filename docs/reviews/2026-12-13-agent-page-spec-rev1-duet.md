# Review of `docs/plans/v1.51.0-agent-page-stays-current.md` rev 1, by Claude Duet

Received 2026-12-13 from the operator's Duet (not blind: the prompt named the spec only; same vendor as the author). Verdicts by Claude, checked against
`k3d-manager-v1.50.0`. "Confirmed" means checked; "accepted" means sound by reading, not tested.

| # | Finding | Verdict | For rev 2 |
|---|---|---|---|
| 1 | A squash merge means the approved page commit is never inside the tag | **confirmed, blocking**: `7aac195d` is not in `v1.49.0`, but the page contents are identical | approve and compare file contents (hash of both pages), not a commit |
| 2 | `publish` does not read the approval; which branch "last commit" means is unstated | accepted | falls away with 1; the approval is recorded by hash |
| 3 | No section "PR creation gate" | confirmed: the heading is "PR merge gate" | correct the name |
| 4 | Dispatch does not default to Luna | confirmed today | state `--model gpt-6-luna` |
| 5 | The page names four reviewers, including Copilot; the source table has no vendors | confirmed | add vendors and Copilot to the table |
| 6 | The process document still names Sol and Argon, also in lines 14-15 and 59-62 | confirmed | correct the whole document |
| 7 | Five `gh-pages` commits, not four; keep `.nojekyll` | confirmed | correct |
| 8 | `test-pytest` also runs on the hub through the webhook, where `node` may be missing | confirmed that it can run there; `node` on the hub unchecked | read the page data without `node`, or keep the check out of `test-pytest` |
| 9 | A stale sentence elsewhere passes; changing setting and value together passes | accepted | forbidden old sentences per fact; the second is a limit to state |
| 10 | The page itself describes open gaps, which the spec forbids | **confirmed** on the live page | operator decision |
| 11 | The check reads the branch, not what the hub runs | accepted | state as a limit, or compare with `deploy/hub` at publish |
| 12 | `COSIGN_VERIFY` value is on the next line; two schedules in the file | confirmed | multi-line patterns, anchored to the job name |
| 13 | "contains": raw source or rendered text? | accepted | define it |
| 14 | Where the stamp is, and two heading formats in `CHANGELOG.md` | confirmed | define both |
| 15 | "Same structure" misses the tabs and the two lists outside the data block | confirmed | include them |
| 16 | Patch releases merge to `main` too | accepted | publish for every release |
| 17 | No rollback; no URL or timeout setting; Pages caching may exceed five minutes | accepted; today both pages were live within about a minute | add rollback and settings |
| 18 | Contract readers without file and line | accepted | add |
| 19 | The existing docs-drift checks and hook are not mentioned | confirmed (`.githooks/pre-commit:61-71`) | reuse or say why not |
| 20 | v1.51.0 is full and nothing moved out | outdated: moved 2026-12-13, not yet pushed when Duet read it | none |
| 21 | E1 would fail every fact on the old page | accepted | run the old page against only the signature fact |
| 22 | E2 lets the tool check itself | accepted | a separate fetch |
| 23 | Test 15 is not tied to N1; the CI job is unnamed | accepted | fix |
| 24 | No test for a missing source or page file | accepted | add |
| 25 | A full tree copy per test is slow | accepted, size not checked | copy only the files needed |
