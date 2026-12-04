# Blind spec review brief — v1.48.0 plan 6 child specs A1, A2, B, C (Slack agent dispatch)

**Status:** review brief, 2026-12-04
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.48.0`, read only
**Parent:** `v148-p6-children`
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "yes, go for that and send intents back to after they complete review" (2026-12-04, answering "OK to run the Neon and Fable reviews of plan 6 child specs")
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

Four child specs of one parent plan. Read each in full from this worktree, and the parent for the contracts they
inherit. Check every claim about existing code against this worktree.

| Spec | Role |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md` | parent (READY rev 4, intents approved); context only, not under review |
| `docs/plans/v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md` | child A1 — record store, `dispatch-runner` role, Worker `s` ids, card blocks |
| `docs/plans/v1.47.0-slack-agent-dispatch-a2-hub-webhook.md` | child A2 — parser, webhook claim, release resolution, drain, claim and note routes |
| `docs/plans/v1.47.0-slack-agent-dispatch-b-m4-runner.md` | child B — M4 runner |
| `docs/plans/v1.47.0-slack-agent-dispatch-c-docs.md` | child C — docs |
| `docs/plans/v1.47.0-slack-agent-dispatch-a-hub.md` | the original child A, split into A1/A2 on 2026-12-04; history only |

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-a1-hub-records-policy.md`, `docs/plans/v1.47.0-slack-agent-dispatch-a2-hub-webhook.md`, `docs/plans/v1.47.0-slack-agent-dispatch-b-m4-runner.md`, `docs/plans/v1.47.0-slack-agent-dispatch-c-docs.md` | read only (under review) |
| `bin/k3dm-webhook`, `scripts/lib/webhook/policy.py`, `scripts/lib/webhook/auth.py`, `scripts/lib/webhook/render.py`, `scripts/lib/webhook/config.py`, `workers/slack-relay/index.js`, `scripts/lib/hermes/approvals.py`, `bin/k3dm-codex-dispatch` | read only (claims to check) |
| every other file named in the four child specs' Files and Contract readers sections | read only (new files do not exist yet) |

## Questions

1. Are the claims about existing code, data and contracts accurate (file:line)? Name any line reference that is wrong.
2. Split: is the A1/A2 boundary right? Does A1 really need nothing from P2 (the Slack text format) or from
   `bin/k3dm-webhook`? Does anything A2, B or C relies on fall between the children or appear in two of them?
3. Is each child the smallest slice that meets the parent's intents and fits one worker session? What would you cut or add?
4. Acceptance: does each must_not have a test that can go red on pre-fix code (not only an import failure); does each
   evidence item prove what it claims and carry an operator-facing intent; any contract reader or writer missing?
5. Security: secrets and tokens, least privilege of the `dispatch-runner` role, replay and double approval, shell or
   argv injection from Slack text, outward messages.

## Output

One section per child (A1, A2, B, C), each with a verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then
numbered findings with severity (blocker / should / nit), file:line, the problem, and a concrete fix. Then a short
cross-child section for gaps or overlaps. No praise, no restating the specs.
