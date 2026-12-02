# tw-stock-demo `make lint` passes without pyflakes and hides two unused imports

**Status:** VERIFIED — tw-stock-demo v0.0.6 (merge 1e06eaa8, landed 760f1813; offline verified by Claude, ladder mark offline_tested; test-only change, no live evidence by design)
**Priority:** P3 (proposed; Argon classifies)
**Introduced by:** tw-stock-demo `1b0082b` (unused `import pytest`); `stockdemo/export.py:1` pre-existing
**Should have been caught by:** offline test
**Introducing change reviewed:** yes (Fable)
**Triage:** patch → tw-stock-demo v0.0.6, dispatch B (test gates) — operator, 2026-12-01 ("As proposed")
**Branch:** tw-stock-demo `v0.0.6`
**Prior art:** none above threshold (ls of docs/tw-stock-demo/bugs/) — none

## What happened

Fable blind review of PR #6 (`docs/issues/2026-12-01-tw-stock-demo-pr6-fable-review.md`, finding 1), m4, 2026-12-01:
`make lint` exits 0 on m4 because pyflakes is not installed and the Makefile falls back to `py_compile`. With pyflakes
3.2.0 in pinned `python:3.13-slim` it exits 1: `tests/test_export.py:5:1: 'pytest' imported but unused` and
`stockdemo/export.py:1:1: 'os' imported but unused`. Operator merged PR #6 with this captured for v0.0.6.

## Fix options (for triage)

Delete both imports; make `make lint` fail (or say so loudly) when pyflakes is missing, or install it where the gate runs.
