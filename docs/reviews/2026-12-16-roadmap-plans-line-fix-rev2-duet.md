# Duet review — roadmap Plans line fix rev 2 (2026-12-16)

Prompt pasted by the operator into Claude Duet (m2); reply relayed as "From Duet:". Duet prototyped the token and header
rules in Python on the real data. Verdict **ready after fixes**, 1 blocker. To fold into rev 3 with Neon's rev 2 review.

| # | Sev | Finding | Claude's check |
|---|---|---|---|
| B1 | blocker | F6 wrong: the 6 `Candidate theme` sections are `v2.x` (lines 1260-1650), not ≤ v1.50.0; rule 1 leaves `v2.x` undefined — either not sections, or 2.0.0 colliding with `Candidate major — v2.0.0` | **confirmed**: `grep -n '^### Candidate theme'` → 1260, 1331, 1550, 1592, 1618, 1650, all `v2.x`; Claude's census regex missed `vN.x` |
| S1 | should | comma split breaks an `(unwritten)` title containing a comma | agreed |
| S2 | should | future `v1.51.1-*.md` patch files always orphan | agreed |
| S3 | should | legacy part line names no parent; child of a backlog plan undefined | agreed |
| S4 | should | `v2.2` files need label `v2.2.0` for `_release_order` | agreed |
| S5 | should | closed versions use the file-name rule, so the backlog Gemini spec jumps into v1.52.0 once tagged (6 plans) | agreed |
| S6 | should | pre-commit does not watch docs/bugs; deleting a bug doc breaks a Fixes exemption unseen | agreed |
| S7 | should | rule 4 hits closed files too; census covered only v1.51+ | agreed |
| nits | | strip #anchors; Operator decisions quote old line format; staged Fixes bug-doc lookup index vs disk | agreed |
