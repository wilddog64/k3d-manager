# Fix: pin the source-link ref in the ask-docs date-mode test (branch names containing `0.`)

**Status:** LANDED — implemented by Claude, not dispatched (operator 2026-12-10: "go ahead for 2"; dispatch needed a pushed branch that this bug blocked); E1 offline evidence docs/assets/2026-12-10-v150-ask-docs-link-pin-verify.txt; rev 1, intent approved
**Bug:** `docs/bugs/2026-12-10-ask-docs-test-fails-on-release-branch-with-zero-dot-in-name.md` (P1 proposed)
**Approval:** operator 2026-12-10: "yes" to "write a short spec for the test_ask_docs.py link-pin fix and dispatch it to Luna on v1.50.0"
**Intent approval words:** "E1 approved" (operator, 2026-12-10, replying to the E1 intent as sent)
**Intent approved:** operator, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`; base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one test function; no production code)

## Before You Start

Read `memory-bank/activeContext.md`, then `scripts/tests/bin/test_ask_docs.py` (the test at about line 490 and the
existing link-ref tests near lines 270-310) and `scripts/lib/webhook/ask_docs.py:72-100` (`_link_ref`, `_doc_link`).
Do not change `scripts/lib/webhook/ask_docs.py`.

## Goal

`test_recent_kind_sources_mode_prints_date_for_date_selected_docs` asserts `"0." not in reply` so that relevance scores
(such as `0.83`) never appear in date mode. Source links contain the checked-out branch name, so on
`k3d-manager-v1.50.0` the reply contains `v1.50.0/` and the test fails although no score is printed. Pin the link ref
in that one test so its result no longer depends on the branch name.

## Change

In `scripts/tests/bin/test_ask_docs.py`, change the signature and add one line as the first statement:

```python
def test_recent_kind_sources_mode_prints_date_for_date_selected_docs(tmp_path, monkeypatch):
    monkeypatch.setenv("K3DM_ASK_DOCS_LINK_REF", "main")
```

Everything else in the function, including `assert "0." not in reply`, stays exactly as it is.

## Files

- `scripts/tests/bin/test_ask_docs.py` — the one test function above only.

## Contract readers

None: `K3DM_ASK_DOCS_LINK_REF` is an existing override read only by `scripts/lib/webhook/ask_docs.py:73`; this change
sets it inside one test through `monkeypatch`, which restores it afterwards.

## Rules

- LF line endings; no other edits; no new dependencies.
- `python3 -m pytest -q scripts/tests/bin/test_ask_docs.py` must pass with the repo on `k3d-manager-v1.50.0`.

## What NOT to Do

- Do NOT update `memory-bank/`; do NOT create a PR; do NOT run git add, commit or push; do NOT skip hooks.
- Do NOT remove, weaken or reword the `"0." not in reply` assertion or any other assertion.
- Do NOT modify any file other than the one listed, and do NOT touch `scripts/lib/webhook/ask_docs.py`.

## Definition of Done

- [ ] The two-line change above, nothing else.
- [ ] `python3 -m pytest -q scripts/tests/bin/test_ask_docs.py` passes (45 tests).
- [ ] Changes left in the working tree; list the changed file. (Coordinator's commit message:
      `test(ask-docs): pin the link ref in the date-mode sources test`.)

## Acceptance

```yaml
must:
  - id: M1
    text: test_recent_kind_sources_mode_prints_date_for_date_selected_docs passes when the checked-out branch name contains "0." (k3d-manager-v1.50.0)
must_not:
  - id: N1
    text: the test passes even when date mode prints a relevance score, i.e. the "no score" check is weakened or removed
    red_on_prefix: N1 is an invariant guarded by mutant M-a (in a scratch copy, make date-mode source lines include the score, e.g. prefix "0.91  " to each date-mode line in ask_docs.py) -> the test must go red after the fix as before; M1 is red on pre-fix code on k3d-manager-v1.50.0 (1 failed, 44 passed)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: by Claude - python3 -m pytest -q scripts/tests/bin/test_ask_docs.py on m4 on k3d-manager-v1.50.0 (pass), same test on pre-fix (red), mutant M-a applied (count==1) and red, diff is the two lines
    intent: "A laptop test shows the docs-question test no longer fails just because the release branch name contains \"0.\", and still fails if a reply ever shows a relevance score; pushes and landings on the v1.50.0 branch work again."
interface:
  - test file only; no production behaviour change
```

No live evidence: test-only change.

## Review history

- rev 1 (Claude, 2026-12-10). Low risk, one test function: Claude review only (blind review not needed at low risk
  per docs/process/rules.md; Neon alone on low is optional).
