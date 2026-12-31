# A review order cannot start without the operator, although reviews need no approval

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; the operator can approve each order by hand)
**Introduced by:** `cd45d709`
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** triage — since 2026-12-30
**Prior art:** none (exact name; `docs/bugs/*review*`, `*standing*`)

`k3dm-codex-dispatch start --role review` with an order `docs/plans/review-*.md` is refused by `scripts/lib/spec_intent.py:385-393`: standing approval wants the four points of a small **change** and a spec in `docs/bugs/` or an approved plan. A review changes nothing, and the operator said on 2026-12-15 that review runs are not to be asked. The same form of order passed on 2026-12-29.

Direction: a rule of its own for `--role review` with an order that names no file to change; the worker of a review must then not be able to write in the worktree, or a changed file must fail the run. This file is in the fixed gate core, so the change needs the operator's yes.
