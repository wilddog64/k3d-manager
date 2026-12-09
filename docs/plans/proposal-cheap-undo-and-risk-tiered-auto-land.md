# Proposal — cheap undo first, then risk-tiered auto-land

**Status:** ACCEPTED — 2026-12-09 (operator: "Yes, and if possible can this be done via slack later?"); next: A1 child spec in tw-stock-demo
**Operator request (2026-12-09):** "Let's have a short proposal first. I also think cheap undo is important as now may have a real business in our way"
**Related:** `docs/howto/hub-promote.md` (existing `make hub-rollback`), `docs/ideas.md:229` (PR template "How to revert"),
`docs/plans/v1.49.0-lane-fill-introducing-change-reviewed.md` (L232, escape measurement),
`docs/plans/tw-stock-demo-v0.0.21-child-a-demo-host-infra.md` (demo host)

## Why now

- A possible paying customer means the demo host becomes customer-facing. A bad change there costs trust, not just time.
- There is one operator. Every safeguard that needs a human competes for the same attention, and approvals are already
  frequent enough to risk becoming reflexes.
- Large teams automate merges because mistakes are cheap to undo (staged rollout, fast rollback), not because review got
  better. Here the hub has a manual undo and the demo host has none, so review has to carry all the weight.

The order matters: **make mistakes cheap (Part A) before letting more changes land without you (Part B).**

## Part A — cheap undo

| # | Target | Today | Proposed | Done when |
|---|---|---|---|---|
| A1 | **Demo host** (customer-facing) | No undo. `deploy.sh` applies the overlay; no record of the last good state; no database backup | `deploy.sh` records the git ref of each successful deploy; `deploy.sh rollback` redeploys the previous good ref (images are digest-pinned, so a ref fully defines the workloads). Nightly `pg_dump` of the demo database kept 7 days on the VM, plus a restore drill. A k3s datastore snapshot before each bootstrap upgrade | A rehearsed rollback and a rehearsed restore, each timed, both under 10 minutes |
| A2 | **Hub** | `make hub-rollback` exists (promotion-stack tags), run by hand; not rehearsed; the operator must notice the failure first | Run the existing read-only smoke test right after each promote; on failure, Slack offers a one-tap rollback (still operator-approved). One rollback drill per release, time recorded | Drill time recorded for 2 releases; post-promote smoke runs automatically |
| A3 | **Every change** | Revert means figuring it out at the time | Each PR states how to revert it (idea row 229), checked at PR creation | Release PRs carry a revert line |

Not proposed: automatic rollback without you. A one-tap rollback that you confirm keeps you in charge of live systems
(security rule) while cutting the time from "something broke" to "back to working".

## Part B — risk-tiered auto-land (only after A1 and A2 are done)

| Tier | What | Gate | You |
|---|---|---|---|
| 0 | docs, memory-bank, test-only changes, P3 hygiene | CI green + land gate + breakage checks | nothing; listed in a daily digest |
| 1 | routine bug fixes, pinned dependency bumps not touching the hub, security, shared contracts or live systems | Tier 0 + blind Neon review + must_not red on pre-fix | skim the daily digest; any item can be reverted with its revert line |
| 2 | security, hub deploys, live/outward changes, shared contracts, anything customer-facing | as today | approve, as today |

- **Widen only on evidence.** Track, per tier, how many landed changes later caused a bug: L232's "Introducing change
  reviewed" plus the existing "Should have been caught by" field. Tier 1 starts only after Tier 0 runs two releases with no
  escape.
- **Fewer, weightier approvals.** The goal is that your approvals become rarer and each one matters (Tier 2 only).

## Measures

- Time to undo (demo host, hub), from the drills.
- Escapes per tier per release.
- Operator approvals per week (should fall).

## Suggested order and size

1. **A1 demo host undo:** one tw-stock-demo child spec, before your friend sees the demo. Small: deploy ref record, rollback
   verb, backup job, two drills.
2. **A2 hub post-promote smoke + one-tap rollback:** one k3d-manager spec, next minor release.
3. **A3 revert line:** fold into idea row 229.
4. **B Tier 0:** after A1 and A2; **Tier 1:** after two clean Tier 0 releases.

## Slack (operator, 2026-12-09: "can this be done via slack later?")

- **Hub rollback from Slack (A2): yes, fits what exists.** Promotes already use a Slack/Worker approval card with a TOTP
  code and a signed envelope (`docs/howto/hub-promote.md`, promote authority). A2's one-tap rollback reuses that path: the
  post-promote smoke failure posts a card with a **Roll back** action; you confirm with your TOTP code; the hub daemon runs
  the existing `hub-promote rollback`. No new trust path. Part of the A2 spec.
- **Demo host rollback from Slack (A1, later): possible, needs one security decision.** The Slack webhook runs on the hub,
  and today the hub cannot reach the demo host on purpose (`tag:kgi` is denied to `tag:k3dm-mac`, demo-host spec D6).
  Options for that later spec: (a) a narrow Tailscale grant from the hub to the demo host's API port plus a credential that
  can only run the rollback, or (b) a small agent on the demo host that polls for a signed rollback request (no inbound
  path). A1 ships first with the rollback run over SSH by you or Claude; Slack is a follow-up child after the demo.
  **Operator decision (2026-12-09): "Take (b)"** — a pull agent on the demo host; no inbound control path. Design notes
  for that later child spec: the agent polls over outbound HTTPS for a request signed by the same authority that signs
  promote approvals (the existing Worker, TOTP-confirmed card), so neither a hub→demo-host nor a demo-host→hub tailnet
  grant is needed; it verifies the signature, a nonce and an expiry before acting; it can run only `deploy.sh rollback`
  (and report status), nothing else; it runs as the deployer identity, not root; each request and result is logged on the
  host and posted back to Slack.
- **Daily digest (Part B):** posted to Slack, one message per day.

## Decisions (operator, 2026-12-09: "Yes")

1. Order: undo first, then auto-land — **agreed**.
2. A1 as the next tw-stock-demo child, ahead of the friend's first demo — **agreed**.
3. Hub: one-tap rollback that you confirm (not fully automatic) — **agreed**.

## Decisions originally asked

1. Agree with the order (undo first, then auto-land)?
2. A1 as the next tw-stock-demo child, ahead of the friend's first demo?
3. Is a confirmed one-tap rollback acceptable for the hub, or do you want fully automatic rollback for the hub only?
