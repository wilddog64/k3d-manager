# agent-page preview fails when CHANGELOG.md starts with "## [Unreleased]"

**Status:** LANDED — fixed by Claude in the commit that changed this line (operator chose "B: Claude fixes now" on a card, 2026-12-21 16:08); 49 of 49 agent-page tests pass, 3 red on the old code (the CI test and two new ones); live: CI green on the pushed head, then `make agent-page-preview` at release
**Priority:** P1 (proposed; Neon classifies): CI on the release branch is red, so no hub promote, and `make agent-page-preview` (PR merge gate) fails
**Introduced by:** 18217807 (dispatch-project-spec-luna; its spec, Change 9, added `## [Unreleased]` at the top of CHANGELOG.md)
**Should have been caught by:** offline test (the land test set named only the dispatch suites; `test_agent_page.py` reads the real CHANGELOG.md)
**Introducing change reviewed:** yes (Neon reviewed the spec, not the CHANGELOG reader)
**Waiting on:** CI — since 2026-12-21
**Prior art:** exact slug: none; identifiers `first heading has no version`, `k3dm-agent-page` + `CHANGELOG`: none; similarity: not run (m4, hub route skipped for time)

## What happened

CI on `k3d-manager-v1.52.0` at b3980d03 (2026-12-21 16:03 PST): `test-python` failed, 7 other checks green.

```
FAILED scripts/tests/bin/test_agent_page.py::test_preview_prints_the_hash_and_refuses_pages_that_differ_from_head
  CompletedProcess(args=['bin/k3dm-agent-page', 'preview'], returncode=1, stderr='preview: CHANGELOG.md: first heading has no version')
```

Same result on m4, same day (`python3 -m pytest scripts/tests/bin/test_agent_page.py -k preview_prints_the_hash`).

`bin/k3dm-agent-page:48-54` takes the first line starting with `## ` as the version heading and refuses it when it has
no `X.Y.Z`. Since 18217807 the first heading is `## [Unreleased]` (our convention: `create-pr` requires an
`[Unreleased]` section, `~/.claude/skills/create-pr/SKILL.md:24`). The reader is right only just after a release.

The test copies the repo's real `CHANGELOG.md` into its scratch repo (`scripts/tests/bin/test_agent_page.py` `scratch`),
so a docs change broke a test of another tool.

## Fix (2026-12-21)

`version_from_changelog` skips a bare `## [Unreleased]` heading; `## [Unreleased] — vX.Y.Z` still gives its version; any other
heading without a version is still refused; a CHANGELOG with only `[Unreleased]` says `no version heading below [Unreleased]`
(the release check's existing "no version" contract). Option 2 below was not done.

## Fix options (for triage)

1. `bin/k3dm-agent-page`: take the first `## ` heading that carries a version, skipping `[Unreleased]`; a test with an
   `[Unreleased]` heading first, red on the current code.
2. Also: the test builds its own CHANGELOG.md fixture instead of copying the real one.
