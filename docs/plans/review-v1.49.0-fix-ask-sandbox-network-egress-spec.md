# Blind review brief — v1.49.0 /ask sandbox network egress + code-reading shells (spec rev 3, round 3)

**Status:** REVIEW BRIEF round 3 — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper and its OS sandbox profile)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "Can you start those three: 1, 2, and 3" (spec work; this review precedes the spec's own intent approval)
**Role:** review — change no files, make no network request to any outside host; your last message is the review.

## What to review

The spec `docs/plans/v1.49.0-fix-ask-sandbox-network-egress.md` against the current code.

## Files

| File | Why |
|---|---|
| `docs/plans/v1.49.0-fix-ask-sandbox-network-egress.md` | the spec under review |
| `docs/bugs/2026-12-08-ask-bash-denylist-bypassed-by-shell-reading-code-network-egress-open.md`, `docs/bugs/2026-12-08-ask-sandbox-reaches-docker-daemon-via-unix-socket.md` | the two P1 bugs |
| `docs/bugs/2026-12-08-ask-codex-sandbox-profile-allows-unix-sockets-and-egress.md`, `scripts/lib/webhook/agent.py` (`_codex_sandbox_profile`) | the codex hole moved out of scope |
| `docs/bugs/2026-12-08-ask-sandbox-allows-writes-outside-home-homebrew-bin.md`, `docs/bugs/2026-12-08-ask-sandbox-reads-and-writes-the-clipboard.md` | the two P1 bugs added in rev 3 |
| `bin/k3dm-ask-bash` | the wrapper Part W changes |
| `bin/k3dm-ask-kubeconfig` | writes the kubeconfig whose `server:` line W3 reads |
| `scripts/tests/bin/ask_bash_scope.bats`, `scripts/tests/bin/fix_targets.bats`, `scripts/tests/bin/ask_kubeconfig.bats` | existing tests in the gate |

## Questions (round 3)

Rounds 1 and 2 returned NEEDS FIXES (9 and 8 findings). Rev 3 changes the design: **the OS profile is the boundary**
and the text filter is a first filter, not claimed complete (spec section "Design: which layer is the boundary",
with an explicit residuals list). Rev 3 adds `(deny file-write*)` with narrow allows, a clipboard Mach deny,
and two new P1 bugs (`docs/bugs/2026-12-08-ask-sandbox-allows-writes-outside-home-homebrew-bin.md`,
`docs/bugs/2026-12-08-ask-sandbox-reads-and-writes-the-clipboard.md`). Code blocks are verbatim from a proven
implementation (gates 81/81 + 11/11 in both shells, 28 mutants killed).

1. Check each round-2 finding is closed or explicitly accepted as a residual, at the current head. Name any that are
   neither.
2. **Containment, not text:** assume an attacker runs any shell command inside the rev 3 profile (the text filter
   bypassed). What can it still do that matters: reach the network, write a file something else later executes, read
   a secret, talk to a daemon outside the sandbox (Mach/XPC services other than the pasteboard), or persist? Probe
   reasoning per class, cite SBPL behaviour. Is anything in the residuals list worse than the spec says?
3. Does the write deny break any read-only diagnostic an /ask agent needs (kubectl, helm, git, jq, sort, heredocs)?
   Is `(literal "/private/tmp")` plus `(regex #"^/private/tmp/sh-thd")` as narrow as the spec claims?
4. Tests: deterministic? Is every `must_not` red on pre-fix code or a named mutant, and is each mutant real (note: a
   mutant that makes a check always true is not real)? Anything missing from Files or Contract readers?
5. Is the residuals list honest and complete enough for the operator to approve the intents knowingly?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
