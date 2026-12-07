# Plan stub: business repo bootstrap for the real-time stock app (private, proprietary, AI triage)

**Status:** STUB — not started; starts when the KGI QuoteCom login test passes (operator, 2026-12-07: "we need to create one once the test pass")
**Project:** OOB (friend's business; not a k3d-manager release item)
**Approval:** pending — design notes only; full spec (Acceptance, intents, contract readers) written when the trigger fires
**Security:** standing security track applies (`docs/security/zero-trust.md`): least privilege, no stored credentials, untrusted input contained

## Trigger

KGI QuoteCom login works from the m2 VM (`kgi-tsec-test`) with the friend's account: today it returns code 78 and we are
waiting on KGI for the account SID/token (email sent 2026-12-07). Serving host after that: the friend's 256 GB Ubuntu node.

## Decisions so far (operator, 2026-12-07)

- **Private repository**, for business use, with a **proper license**: a proprietary "All rights reserved" notice.
  Who owns the code (friend's business, operator, both) is a legal decision for the friend and a lawyer, settled before
  the first commit.
- **Bug reporter is the friend only.** Issues are tracked in the private repo; no public intake.
- **The friend files on GitHub Issues directly**, with the operator's help (operator, 2026-12-07: "I can help [him] to navigate around github issues"). An in-app "Report a problem" button (GitHub App, `issues: write` only, attaches version and recent errors) is a later convenience, not v1.
- **Fully automated across time zones**; the operator approves fixes and merges, nothing else.
- **Slack intake option (operator, 2026-12-07: "invite him to join slack channel and do thing there. but we have to have a proper slack channel dedicate for his realtime stock app").**
  **Decided (operator, 2026-12-07: "ideally seperate workspace is better as I don't want to mix between our project and his"):** a **dedicated Slack workspace owned by the business**, not a channel
  in the operator's k3d-manager workspace. The webhook fails closed (unknown users map to `reader`,
  `scripts/lib/webhook/auth.py:153`), but `reader` still sees hub state, and the channels carry alerts and job output.
  Flow: friend posts in `#bugs` or a Slack form → bot creates the GitHub issue and replies in thread → triage result in
  thread → **Approve fix** button honoured only for the operator's Slack user ID (adds `ai-fix`) → PR and deploy notices
  in thread. GitHub stays the source of truth. The bot talks only to the business repo, never to the hub; it runs on the
  friend's Ubuntu node in Socket Mode (outbound only, no public endpoint); its tokens live in Vault there. Slack text is
  untrusted like issue text. Free plan's 90-day history is acceptable because GitHub keeps the record.

## Design (Claude, 2026-12-07; refine at spec time)

| Stage | Trigger | Action | Decides |
|---|---|---|---|
| Report | Friend opens a GitHub issue from an issue template (bug / question) in the GitHub web or mobile app; the operator shows him around (operator, 2026-12-07) | Template asks for app version, time, what he saw | friend |
| Triage | `issues: opened/edited` | Claude Opus 5.5 call with **no tools** and a structured output limited to a closed set (type, priority P0-P3, component, missing info); Action applies labels | AI |
| Explain | same run | Bot comments its reasoning and asks for missing details | AI |
| Override | owner relabels or comments `/retriage` | Owner's label always wins | owner |
| Alert | P0/P1 | Push to the owner (Slack or email) | automatic |
| Fix | owner adds `ai-fix` | `claude-code-action` works the issue and opens a PR; no secrets, PR only | owner starts |
| Merge | PR green and reviewed | Human merges; the AI never merges | owner |
| Status | any change | Read-only workflow view (shares the k3d-manager idea row 2026-11-30 "Live public view of the agent workflow") | — |

- **Budget:** about $100 of Claude API prepaid credits, auto-reload off, in a dedicated Console workspace (hard stop),
  plus a monthly counter in the Action. Estimate at Opus 5.5 ($4 / $20 per MTok): triage about $0.02-0.06 per issue
  (system prompt cached), fixes about $1-5 each; fixes run only on the owner's label.
- **Credentials:** Workload Identity Federation (GitHub Actions OIDC to Anthropic), so no long-lived API key exists.
  Prove at spec time that the federation rule accepts GitHub's OIDC issuer (prove-external-behaviour rule).
- **Untrusted input:** issue text is data, never instructions; the triage call has no tools and a closed label set, so
  injection can at worst mislabel. The fix agent runs only after the owner's label.
- **Least privilege:** workflow `permissions: issues: write, contents: read` (fix job: `pull-requests: write`,
  `contents: write` on a branch only); every Action pinned to a commit SHA; branch protection on `main`.

## Open questions

- License wording and code ownership (friend + lawyer).
- Notification channel the friend and operator both use.
- Whether the workflow view is one shared page (k3d-manager dispatches + the friend's issues) or two.
