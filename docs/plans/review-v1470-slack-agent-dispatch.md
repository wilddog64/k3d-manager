# Blind review brief — v1.47.0 plan 2: agents in Slack threads, first slice

**Status:** review brief, 2026-11-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.47.0`, read only
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "please write plan 2 spec, and have Fable/Neon review it. after that have me review intents"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md` (rev 1). Then the code it builds on, at the file:line it cites:
`workers/slack-relay/index.js`, `bin/k3dm-webhook` (Events API handling, command sets, thread state, `_notify_job`),
`scripts/lib/webhook/{auth,policy,render,make_targets,config}.py`, `scripts/lib/hermes/{approvals,slack}.py`,
`bin/k3dm-codex-dispatch` (`start`, prompt, `open --count`), `bin/k3dm-cloud-bridge` (approval drain pattern),
`docs/plans/v1.60.0-admin-remote-codex-dispatch-isolated-test-execution.md` (identity rules),
`docs/plans/v1.46.0-cloud-request-submitter-authentication.md`, `docs/guides/hermes.md`, `docs/roadmap.md` (theme
"agents working together in Slack threads").

## Files

| File | Change |
|---|---|
| `docs/plans/v1.47.0-slack-agent-dispatch-first-slice.md` | read only (start here) |
| `docs/plans/v1.60.0-admin-remote-codex-dispatch-isolated-test-execution.md` | read only |
| `bin/k3dm-webhook`, `workers/slack-relay/index.js`, `bin/k3dm-codex-dispatch` | read only |

## Questions

1. **Security:** can anyone but the operator start a dispatch (spoofed/replayed event, slash-command body field,
   another workspace member, a bot, a thread reply by someone else)? Is the approval card binding (path, agent, model,
   SHA re-check) enough? Any token exposure (runner on the M4, notes endpoint, run directory)? Is the new
   `dispatch-runner` capability role scoped tightly?
2. **Design:** is hub-queue + M4-pull the right shape (vs. Worker KV, vs. running on the hub)? Is running `start` in the
   operator's main checkout (refuse when dirty / not at origin) acceptable, or does it need a dedicated clone, given
   `land` must later find the task branch? Is the grammar collision with today's `codex`/`gemini` ask path handled?
3. **External behaviour:** what must be proved live before dispatch (Events API thread replies, Worker id-regex
   change and deploy, Hermes drain from the M4 for a new prefix, chat.postMessage into a thread)? Is anything assumed
   about Slack or Cloudflare that is not already proven in this repo?
4. **Acceptance:** is every `must_not` red on pre-fix as stated (S-N1's wording in particular)? Do the tests prove the
   claims? Missing contract reader (metrics coordinator field, Hermes approvals format checks, secrets lists)?
5. **Scope and split:** right size for one release plan? Are children A/B/C disjoint by file? Anything to cut from the
   first slice?

## Output

A verdict (APPROVE / NEEDS FIXES / REJECT), then numbered findings, each with severity (blocker / should / nit),
file:line, the problem, and a concrete fix. No praise, no restating the spec.
