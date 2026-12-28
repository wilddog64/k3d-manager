# Neon's review of part D of the review service (code)

**Date:** 2026-12-27 · **Reviewer:** Gemini 4.0 Neon, medium, blind, read only · **Run:** `fable-review-d-code-neon`
**Reviewed:** `8427acb2` (worktree of `fable-review-d-service-luna`) · **Verdict:** READY WITH FIXES

| # | Grade | Finding | Answer |
|---|---|---|---|
| 1 | MAJOR | A folder or a pipe named `*.child` that a crash leaves in `running/` stops the service for ever, and `status` says nothing | Repaired: only a regular file with an order number is a note. Test red before, for a folder, a pipe and a link |
| 2 | MINOR | A second file of a done order is put away as `complete` after a crash | Repaired: `refused`. Test red before |
| 3 | MINOR | `logs/` is not made with mode 700; no `plutil -lint` in D18 | Repaired: 700 when the install makes it. A folder that is there already keeps its mode: other services use it |
| 4 | MINOR | No test for a foreign thing in `copies/`, an unreadable `state.json`, and `tempfile.tempdir` after a refusal | Three tests added; the code was right, planted faults turn them red |
| 5 | MINOR | The note of a child stays between the check and the review | Repaired |
| 6 | MINOR | `status` shows a link with an order number as `waits` and as "no order" | Repaired. Test red before |
