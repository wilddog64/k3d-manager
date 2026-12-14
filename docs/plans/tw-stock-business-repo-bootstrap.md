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
- **Slack plan:** free to start, since the friend is the only user (operator, 2026-12-07); 90-day history is fine because GitHub keeps the record; upgrading is his business's decision and bill.
- **Slack intake option (operator, 2026-12-07: "invite him to join slack channel and do thing there. but we have to have a proper slack channel dedicate for his realtime stock app").**
  **Decided (operator, 2026-12-07: "ideally seperate workspace is better as I don't want to mix between our project and his"):** a **dedicated Slack workspace owned by the business**, not a channel
  in the operator's k3d-manager workspace. The webhook fails closed (unknown users map to `reader`,
  `scripts/lib/webhook/auth.py:153`), but `reader` still sees hub state, and the channels carry alerts and job output.
  Flow: friend posts in `#bugs` or a Slack form → bot creates the GitHub issue and replies in thread → triage result in
  thread → **Approve fix** button honoured only for the operator's Slack user ID (adds `ai-fix`) → PR and deploy notices
  in thread. GitHub stays the source of truth. The bot talks only to the business repo, never to the hub; it runs on the
  friend's Ubuntu node in Socket Mode (outbound only, no public endpoint); its tokens live in Vault there. Slack text is
  untrusted like issue text. Free plan's 90-day history is acceptable because GitHub keeps the record.

## Phases and hosting (operator, 2026-12-07)

- **Phase 0, prototypes until a deal is signed** ("I am working with my friend to build a few prototypes until we sign a
  deal"). Prototypes live in the operator's private repos, all rights reserved by the operator, on existing
  infrastructure; the friend's broker credentials stay in the m2 VM, never on the hub. The business org, repo, Slack
  workspace, triage bot and cluster are created **at the deal**, not at the KGI test (the test is a prototype milestone).
  Before the deal: a short written understanding (ownership, confidentiality, no-deal outcome); check the operator's
  employment agreement for outside-work terms. The deal itself needs a liability limit (no responsibility for trading
  losses, feed errors or broker outages; real orders staged and human-approved).
- **Own copy of the stack on his node** ("the k3s cluster and every infra components we have might have a dup on his node
  rather ours for the security concern"): k3s, Vault, ESO, ArgoCD, monitoring (Istio only if needed), built by k3d-manager
  with `CLUSTER_PROVIDER=k3s`; own Vault and CA, own ArgoCD watching only his repo, alerts to his Slack, not on our
  tailnet. Nothing shared with the hub; versions pinned alike, upgrades by PR to his repo.
- **We manage only during development** ("we only manage his cluster during development phase"): he holds the root of
  trust from day one (Vault unseal/root, GitHub org, Slack, Anthropic Console billing); our access is personal,
  time-limited and revocable; everything is defined in his repo; runbooks written as we go; handover is one offboarding
  checklist (remove Tailscale share, collaborator, Slack membership; rotate Vault root and any token we saw).
- **Product test for k3d-manager** ("this is the way to test if k3d-manager can acutally manage and deploy commercial
  product"). Pass/fail checks: (1) clean install from zero on his Ubuntu node with one documented command, timed;
  (2) re-run is a no-op; (3) upgrade through a PR with no downtime; (4) Vault and app database restore drill on a fresh
  node; (5) wipe and rebuild from his repo within a target time; (6) zero-trust steps 2 and 4 hold; (7) someone other
  than the operator restores by following the runbook. Each failure becomes a k3d-manager bug or plan.


## Commercial model (operator, 2026-12-07; research Claude, 2026-12-07)

- Operator told the friend: first couple of demos free; once he likes it, "we start real" — monthly or yearly license
  fee. Operator also compares: one-time payment to own everything (he maintains), or buyout plus our maintenance.
- **FSC (Taiwan Financial Supervisory Commission) regulatory flag, decide before the model:** securities investment
  advice for pay is a licensed business. The FSC regulatory-clinic FAQ says whether a quant or trading product needs the
  license depends on the business model; ongoing service (subscription) is judged differently from a one-time system
  sale; automated-tool advice is limited to licensed advisory firms (2024 amendment). Quotes and charts for the friend's
  own trading: low risk. Buy/sell signals sold by subscription: highest. Ask the FSC regulatory clinic (監理門診) or a
  Taiwan lawyer with a one-paragraph description first.
- **Taiwan rates (2026 vendor articles, rough):** senior engineer NT$250k-400k per person-month; NT$800-2,500/hour;
  yearly maintenance 10-25% of build (15-20% typical); retail quote software NT$300-1,988/month, yearly about 10x monthly.
- **Models:** A buyout, he maintains (he owns code; lowest FSC risk); B buyout plus our maintenance at 15-20%/year
  (Claude's recommendation: most common in Taiwan, simplest legally, steady income, matches the handover design);
  C license monthly/yearly (operator owns code, his repo holds only his deployment; highest FSC risk if signals).
- Illustrative: 3 person-months at NT$300k = about NT$900k build; maintenance NT$135k-180k/year; friend discount stated
  explicitly. Free demos get a written limit (e.g. two demos by end of January); demo code stays the operator's.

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

### Security architecture: built against automated (AI-agent) attackers (operator, 2026-12-09)

Operator 2026-12-09: the honeytoken defense "should also be considered one of design architect for building stock
realtime for my friend if contract is signed". Threat model: an autonomous attacker (planner + knowledge graph +
parallel shell workers, see `docs/plans/security-honeytoken-credentials.md` Why) chains entry host → API → database →
credentials at machine speed. A trading app holding a client's broker login is a high-value end node, so these are
day-one design requirements, not later hardening:

1. **Break the credential graph:** broker credentials only in the m2 VM (decided above), injected at runtime from Vault
   via ESO, never in the database, env files, images or the repo; the quote-reading identity and the order-placing
   identity are separate, and the order identity is the one that never leaves the VM.
2. **Orders cannot be placed by reaching the app:** staged, human-approved orders only (operator, 2026-12-04), with
   out-of-band confirmation and a rate cap, so an attacker inside the app still cannot trade.
3. **No edges by default:** NetworkPolicy default deny per namespace from the first deploy (zero-trust step 4); the UI
   tier reaches only the API, the API only the database; egress allowlist to the broker and quote endpoints only.
4. **Small entry surface:** the friend's UI on private ingress (Tailscale) rather than public (zero-trust step 3);
   pinned, scanned images and patched dependencies (the existing CVE pipeline).
5. **Tripwires from day one:** reuse the k3d-manager honeytoken design (decoy Vault token, decoy kubeconfig) and add
   app-specific decoys: a decoy broker credential in a decoy config path and a decoy database user; any use pages the
   owner at P0 and revokes the app's live sessions.
6. **Detect and contain at machine speed:** audit logs for Vault, the API and the database; a stated time-to-detect
   and an automated first containment step (session revoke, order path frozen) that a human can undo.
7. **Our own agents:** the AI triage has no tools and the fix agent no secrets (above); neither ever sees the VM.

## Open questions

- License wording and code ownership (friend + lawyer).
- Notification channel the friend and operator both use.
- Whether the workflow view is one shared page (k3d-manager dispatches + the friend's issues) or two.

## Customer approval in Slack (operator, 2026-12-13; build after the deal is signed)

Operator: "mainly is to build a workflow for this project so that he can review any stock related intent and approve it after we sign the deal". The separate workspace exists (free plan, the friend is invited).

**Flow:** a plan is written and reviewed → its intents are posted in his Slack in Traditional Chinese, in plain words, with a picture when it changes a screen → he presses 同意, 想修改 (and says what) or 先不要 → the answer is written into
the plan with his words, name and time → only then is it built. After the build he gets the result with a picture to accept.

**Who approves what (decided, operator, 2026-12-13):** "I only need to have view only for stock relate intent and approval. I review and approve anything relate to infra and secureity"

| Topic | Customer | Operator |
|---|---|---|
| Stock: what the app shows, calculates or alerts | approves | view only |
| Infrastructure and security: how it is built, deploys, the host, access, where the login is kept | not asked | approves |
| A plan with both | approves the stock intents | approves the infrastructure and security intents; built only when both are given |

Reason (operator, same day): "I don't want to make a wrong decison for stock plan (I am not an expert on that)". The same holds for Claude: a stock choice in a plan is listed as a question for the customer, never settled by a
technical default.

Each intent in a plan is marked `stock` or `infra/security`; when in doubt it is `infra/security`, so nothing security-related passes as a stock question. This replaces the 2026-12-07 rule that only the operator's button counts, for stock
intents only. Orders stay out of scope; who approves them is decided if they ever come in.

**Rules to carry into the spec:** the button counts only from his Slack user ID; the approval is tied to the exact text (hash), so a changed plan asks again; silence is never approval; a plan is sent only after its reviews are
done; the operator sees every stock intent and answer but is not asked; no secret, account detail or live price feed goes into Slack; its own bot and tokens, not Hermes; the record lives in the repo, because the free plan hides messages after about 90 days.

**Until the deal:** the operator relays by hand, and the reviewed intents of the live candle plans are the first trial of the Chinese wording.

## Renewing the KGI password or certificate (operator idea, 2026-12-13; not decided, only if the deal is signed)

Operator: "as the cert password change yearly we should have an interface to handle this, assuming we we ill design a web interface to manage this but I am not sure as we haven't sign the deal yet".

- **Today:** quotes need only the login (no certificate was used in the 2026-12-13 runs). A new password is typed with `bootstrap.sh kgi-login`; an expired one stops the collector after one refusal.
- **Later, a web page (proposal):** the friend enters the new value, so it never passes through the operator, Claude or Slack; write-only, never shows a stored value; own sign-in; stored in the friend's Vault; one test login with a plain result;
  a reminder about 30 days before the expiry date. The collector reads files, so it does not change.
- **Answered by the friend (2026-12-14):** "憑證", only the certificate is renewed yearly. **Open, for the friend:** when is the next expiry? **Open, for the operator:** who may open the page, and from where.
- **Treated as a service account with a manual update (operator, 2026-12-13):** "we can great kgi crendental as a service account except this one need a manual update intead auto rotation". Same shape as group 3 ("issued by someone else") of
  `docs/plans/v1.50.0-security-public-exposure-d-credential-rotation.md`: one registry row with owner (the friend), where it lives, how it is updated, how a login is tested, who reads it, last change and expiry; a reminder and a dashboard line, never an
  automatic change. The row lives in the business repo and on the friend's host, not in our hub: it is the customer's account.
- **One page for both (operator, 2026-12-13):** "or there can be an interface to allow enter this info". The page also takes the registry facts: new value and expiry date in one form. A certificate's expiry is read from the file itself; a password's
  date is typed. The page shows only dates and the last test result.
