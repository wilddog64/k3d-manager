# CodeQL findings on PR #174 (v1.51.0): five false positives

**Date:** 2026-12-20
**Status:** Closed, no code change
**Dismissed on GitHub:** 2026-12-20, as "false positive" with a reason each, by Claude after the operator's "yes"
**Checked by:** Claude, by reading each line

| Alert | Place | Finding | Why it is not a defect |
|---|---|---|---|
| 47 | `bin/k3dm-agent-page:172` | regular expression misses `<SCRIPT>` | It removes the scripts of our own two pages before counting sections. It is not a filter for untrusted HTML, and nothing is served from its result. |
| 46 | `scripts/tests/bin/test_agent_page.py:155` | path from a request | Test server on the Mac itself; the name must be one of the two fixed page names (`in PAGES`) before it is used. |
| 48, 49, 50 | `scripts/tests/bin/test_wcb_capture_c8probe.py:566`, `:621`, `:628` | host name compared as a part of a text | Assertions on recorded command lines of made-up hosts. No address is accepted or refused by them. |

The same kind as `2026-11-15-codeql-pr161-test-mock-url-substring-false-positive.md`.

GitGuardian skipped this pull request because it is too large, so its neutral check says nothing about secrets.
