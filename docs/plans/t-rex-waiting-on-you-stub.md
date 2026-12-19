# t-rex: "waiting on you" on the phone — stub

**Status:** DRAFT — direction approved by the operator 2026-12-14; planning starts 2026-12-17 after 14:00 PST
**Approval:** operator, 2026-12-14: "Yes", to: plan this version on Thursday and pause the panes
**Layout and order:** operator, 2026-12-18: "yes", to "Should I plan the t-rex page for iPhone first, with a wider iPad layout, and leave panes until January?"
**Target:** in daily use by 2026-12-31
**Repo:** t-rex (private), source side in k3d-manager

## What the operator gets

- One page on the phone, reachable only over Tailscale: working, waiting on you, done.
- A proof line on each card: checks approved, faults caught, CI state, landed or not.
- One alert per new item that needs the operator.
- Read-only. Approvals stay in chat.

## Schedule given to the operator

| Dates | Work |
|---|---|
| Dec 17-19 | plan, mock-up, checks agreed |
| Dec 20-24 | the list and the proof lines |
| Dec 25-28 | the phone page and the alerts |
| Dec 29-31 | daily use and fixes |

If it runs late the alerts are dropped first. Panes, approval buttons and Chinese come in January or later. If other work collides, paper-cut D waits.

## Known today (m4, 2026-12-14, read only)

- `~/.config/t-rex/sources.json` already names `bin/k3dm-trex-source`; the `t-rex` program itself is not on the path.
- `bin/k3dm-waiting` shows CI and two finished runs to land or close. **Gap to close first:** questions Claude asked in chat (for example the KGI login) are not on the list.

## Compared with

Orca and t3code (docs read 2026-12-14, neither run; the operator does not plan to use them). t-rex does not compete as a workbench; its part is "what needs me, and is it proven". Earlier positioning: `docs/plans/t-rex-v0.0.1-stub.md`. Card ideas: the agentic inbox row (2026-12-10) and the Infinitary row (2026-12-13) in `docs/ideas.md`.

## Keep it lightweight (operator, 2026-12-14)

- "I like ours better. Keep it lightweight": one small program inside the terminal the operator already has, few pinned libraries, no vendor cloud.
- "I'd prefer some lightweight mix functions instead depending on tmux": t-rex does not depend on tmux. It gets a small set of built-in functions. The set is not decided yet; the phone page still comes first, and the pane work already landed may serve as the base.

## To decide on Thursday

Who serves the page (t-rex or the hub), how a question asked in chat gets onto the list, which app sends the alert, which small built-in functions t-rex gets in the terminal (and which it does not), and the version number.
