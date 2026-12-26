# Review: which release branch is the current one (blind)

**Status:** review brief, 2026-12-25
**Intent approved:** standing approval, 2026-12-25
**Type:** review only. Change no file.

Read `docs/bugs/2026-12-25-dashboards-follow-the-highest-release-branch.md` against `bin/k3dm-hermes` (`_index_ref`, `_newest_release_branch`, `_refresh_index`), `scripts/lib/waiting_queue.py`, `scripts/lib/promote_mover.py`, `bin/k3dm-vectordb-metrics`, `scripts/lib/trex_projects.py`, `bin/k3dm-hub-sync`, and the test files that it names.

Answer with at most eight findings, most severe first, each with the place in the spec, a concrete case with file and line in the code, and the smallest change of the spec. Look for:

1. A state of branches and tags, also during a release (merge, tag, cut, delete of the old branch), in which the rule gives a wrong or changing answer.
2. A step that cannot work as written with the code of today, or a line that is cited wrongly.
3. A reader of the chosen branch that is missing, or one that breaks when the branch goes to a lower number.
4. A must_not without a test that would notice its loss, or an existing test that will break and is not named.
5. A choice that the spec leaves open and the worker would have to guess.

Also give one line: the priority of the bug (P0 to P3, meaning in `CLAUDE.md`), from the bug text alone.

No style remarks, no new features. The last line of the answer is exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

| File | Change |
|---|---|
| `docs/plans/review-2026-12-25-current-release-rule-spec.md` | none, review only |
