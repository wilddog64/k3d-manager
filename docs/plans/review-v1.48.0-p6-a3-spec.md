# Blind spec review brief — v1.48.0 plan 6 child A3 (Slack dispatch parser, claim, card)

**Status:** review brief, 2026-12-04
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Parent:** `v148-p6-children`
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "2. ok" (2026-12-04, answering "Do you want a quick Neon pass on A3 alone before it's dispatched?")
**Reviewer role:** blind, read-only; do not read other reviewers' output or `docs/reviews/`; change no files

## What to review

`docs/plans/v1.47.0-slack-agent-dispatch-a3-hub-parser-claim.md` (rev 1, new on 2026-12-04). It depends on A1 and A2,
which are context only: read them for the interfaces A3 calls (records, allowlist, `blocks`, `release.py`), not to
review them. Check every claim about existing code against this worktree.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-a3-hub-parser-claim.md` | read only (under review) |
| `docs/plans/v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md`, `docs/plans/v1.47.0-slack-agent-dispatch-a2-hub-webhook.md`, `docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md` | read only (context) |
| `bin/k3dm-webhook`, `workers/slack-relay/index.js`, `bin/k3dm-codex-dispatch` | read only (claims to check) |

## Questions

1. Are the `bin/k3dm-webhook` line references accurate (`:115`, `:793-805`, `:2687-2800`, `:2730-2744`, `:2753`)?
2. Does the claim run early enough that no claimed line, from any user or channel, can reach the ask path? Is there an
   ordering hole between signature check, dedupe, the unallowlisted return and command routing?
3. Does A3 use only interfaces A1 and A2 actually define? Name any function or field it assumes that they lack.
4. Acceptance: is each must_not red on pre-fix code or proven by a named mutant; does each evidence item carry an
   operator-facing intent?
5. Security: refusal text, outward-message volume, the 3 s Slack deadline, injection from the typed path.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings with severity (blocker / should
/ nit), file:line, the problem, and a concrete fix. No praise, no restating the spec.
