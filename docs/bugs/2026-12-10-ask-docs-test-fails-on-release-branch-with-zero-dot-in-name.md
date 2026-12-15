# `test_ask_docs.py`: date-mode test fails on any branch whose name contains `0.` (blocks every push to k3d-manager-v1.50.0)

**Status:** LANDED — 2026-12-10 on k3d-manager-v1.50.0 (fix spec `docs/plans/fix-ask-docs-test-link-ref-pin.md`, Claude-implemented by operator choice); found when the first push to `k3d-manager-v1.50.0` was refused by the pre-push hook
**Priority:** P1 (proposed; Neon classifies) — test-only, but it refuses every push and land on the v1.50.0 branch
**Introduced by:** b5500db2 (v1.40.0, branch-aware source links); latent until a branch name contained `0.`
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Prior art:** `make find-similar-docs` — none above threshold; exact-slug ls — no match

## What happens

`scripts/tests/bin/test_ask_docs.py::test_recent_kind_sources_mode_prints_date_for_date_selected_docs` asserts
`"0." not in reply` (scores such as `0.83` must not be printed in date mode). The reply's source links are built by
`scripts/lib/webhook/ask_docs.py:72-100` from the checked-out branch (`git rev-parse --abbrev-ref HEAD`), so on
`k3d-manager-v1.50.0` every link contains `.../blob/k3d-manager-v1.50.0/...` and the assertion fails. On v1.49.0 the
name has no `0.` and the test passes.

Red command (on branch k3d-manager-v1.50.0, m4, 2026-12-10):
`python3 -m pytest -q scripts/tests/bin/test_ask_docs.py` -> 1 failed, 44 passed.

## Fix direction

Test-only: pin the link ref in that test (`monkeypatch.setenv("K3DM_ASK_DOCS_LINK_REF", "main")`, the override
`_link_ref` already honours), or assert on the reply with links stripped. Production code is correct. Any test asserting
on `0.`/version-like text in a reply with links has the same exposure; grep the file when fixing.
