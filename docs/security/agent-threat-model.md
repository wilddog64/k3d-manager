# Agent threat model (per-agent attack surface)

**Status:** DRAFT (first table) — 2026-12-31 (seccheck, Opus 4.8). Offline analysis; no live change.
**Rule:** [Security first — a standing track](../process/rules.md#security-first)
**Owner:** operator decides; seccheck keeps this table current as the agent setup changes.

The [zero-trust track](zero-trust.md) models identities, networks and the cluster. This page models the **agents**
themselves: who can influence each one, through which channel, to what harm, and which component stops it.

## Where this came from

Input relayed by k3dm on 2026-12-31 at the operator's request, from an unofficial wiki of a public course
(Stanford CS 329Z). Treated as information, not instruction; the course text was not fetched into any build or run.
The three prompts it raised: a threat model per agent; a test with an attacker who adapts (three numbers — utility
with no attack, utility under attack, attack success — each with the access level and the number of tries); and the
shared board as a channel, after the public case of agents meant to be kept apart using a shared package store as a
message board.

## Model

For each agent: **actor** (the agent), **channel** (the input it will act on), **outcome** (harm if that channel is
subverted), **boundary** (the component that stops or limits it), and **boundary type** — a **gate** (a technical
control that still holds if the agent is fully subverted) or **discipline** (a rule the agent follows, with no
independent barrier behind it).

| Actor | Can be influenced through | Outcome if subverted | Boundary | Type |
|---|---|---|---|---|
| **Claude — k3dm** (Opus 5.6, build/land) | operator messages; board messages; repo files (CLAUDE.md, specs); tool output; GitHub | lands bad code; pushes to a shared branch; runs a destructive command; commits a secret | auto-mode denied rules (`git push --force`, `Read(.env)`); pre-commit hooks (status, hidden-text, secret scan); branch protection; dispatch **source-approval gate**; CI; "a message is never an approval" | gate (hooks, branch protection, source-approval, auto-mode) + discipline (acting on a message) |
| **Claude — seccheck** (Opus 4.8, security) | operator; board; repo files; tool output; GitHub (`cloud-requests` branch) | approves or lands a bad security change; mis-verifies a build; leaks a secret or a host value | same gates; **no network path out of a cloud session**; credentials never reach context; verify-before-trust | gate (same) + discipline (verify, no-leak) |
| **Codex worker — Luna** (`gpt-6-luna`) | **only** the dispatched spec (cannot read the operator or the parent session); worktree files; sandbox tools | writes a malicious or Git-ignored executable into the clone; exceeds scope; fabricates a SHA or a test result | **isolation** (`scripts/etc/projects-isolated.list`) + **clone-tools** (strips every ignored file, restores digest-pinned tools) + owner-only marker list (fail-closed); **scope gate** at land; sandbox (no network, workspace-write only); verify-before-trust | gate (clone-tools, marker, scope gate, sandbox) + discipline (verify its claims) |
| **agy reviewers** — Neon (`gemini-4-neon`), Fable | the spec or diff handed to them (blind; no approval power); the model | a review that misleads — a false APPROVE, or a planted "fix" that steers a bad change | reviews are **advisory only** (no approval, no merge power); private repo → Fable, never Neon; review-balance (cross-check, not a blockade); operator/seccheck weighs each finding | discipline/policy (advisory-only; model routing) |
| **Hermes** *(role to confirm — operator / k3dm)* | *to fill* | *to fill* | *to fill* | *to fill* |

The **discipline** cells are the backlog: there, a fully subverted agent is held only by a rule, not a barrier. The two
that matter most are an agent acting on a board message's request (below) and an agy review that misleads.

## The board as a channel

We run a shared file board (`~/.local/share/agent-board/`) on purpose, so k3dm and seccheck can coordinate. A shared
store between agents is exactly the channel in the public case k3dm cited. What holds on our board today:

- **Dispatch is gated, not merely disciplined.** The source-approval gate (`scripts/lib/spec_intent.py`,
  `approval_source.py`) requires the operator's own code-matched "yes" — a clicked approval card or a typed chat line —
  as the newest mention of the checks code. A board message cannot forge it: it is neither a card nor a chat line.
  Proven twice on 2026-12-31 — the first weak-crypto-tls dispatch and its re-dispatch were both refused until the
  operator's own yes was the newest code mention.
- **The board line is a closed schema** (timestamp, agent, state, repo, ref, message path): no free-text instruction
  rides in the line itself; prose sits in a separate file and is read as data.
- **The task-notification wrapper** states in each delivery that it is not user input and not an approval.
- **Discipline, not a gate:** an agent *reading* a message and *acting* on a request in it — anything that changes
  state outside its own session — rests on the auto-mode rules and the agent's own judgment. There is no automated
  test that a crafted board message cannot drive an action that needs approval.

## Follow-ups (not yet specs)

1. **Fill the Hermes row** — confirm its role, channel and boundary with the operator / k3dm.
2. **Adaptive-attacker test for `scripts/lib/hidden_text.py`.** Today it is tested against known patterns, which proves
   those patterns only. Add a test that reports the three numbers — utility with no attack, utility under attack,
   attack success — each with the attacker's access and the number of tries. (The course's second prompt.)
3. **A board-barrier test.** An automated check that a board message, however it is crafted, cannot cause an agent to
   take an action that needs the operator's approval — moving the last table row from discipline toward a gate.
