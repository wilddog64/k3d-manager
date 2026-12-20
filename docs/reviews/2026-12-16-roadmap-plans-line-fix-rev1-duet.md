# Duet review — roadmap Plans line fix rev 1 (2026-12-16)

Self-contained prompt pasted by the operator into Claude Duet (on m2); reply relayed as "From Duet:". Duet ran the
spec's regexes in Python on the given headings and names. Verdict **not ready**, 2 blockers. Folded into rev 2 after
Claude's checks.

| # | Sev | Finding | Claude's check | Folded |
|---|---|---|---|---|
| B1 | blocker | heading regex misses v2.2, v2.7.x, plural "Candidate milestones", "Candidate major"; v2.2-*.md matches no regex; v2.0.0 files orphaned | confirmed by census (heading forms, 3 `v2.2-` files) | one heading rule, version normalisation, per-version Plans line |
| B2 | blocker | no tags (shallow checkout) → everything untagged | CI pytest jobs use `fetch-depth: 0` (ci.yml:55,170,207), so not live today; guard still cheap | should-fix: fail loudly with no tags + test |
| S1 | should | children not linked → counted by prefix | agreed (Neon too) | child inherits parent's release; prefix rule on children |
| S2 | should | backlog files counted under their prefix | agreed | release="backlog" |
| S3 | should | duplicate link on one line; file on Plans line and in backlog | agreed | unique entries; both → fail |
| S4 | should | slug regex mismatch check vs metric; unversioned on Plans line | agreed | one shared file-name rule |
| S5 | should | git mv breaks prose history links | agreed | every `](plans/…)` link must resolve |
| S6 | should | section end, link pattern, Fixes: placement | agreed | defined |
| nits | | PL-E2 counts; "of 5" for patches | agreed | exact counts; patches need no Plans line |
