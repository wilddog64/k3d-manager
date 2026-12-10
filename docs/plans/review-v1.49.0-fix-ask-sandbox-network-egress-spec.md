# Blind review brief — v1.49.0 /ask sandbox network egress + code-reading shells (spec rev 5, round 5)

**Status:** REVIEW BRIEF round 5 — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper and its OS sandbox profile)
**Repo / branch:** k3d-manager `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-08
**Intent approval words:** "Can you start those three: 1, 2, and 3" (spec work); "Rewrite deny-by-default now" (design); this review precedes the spec's own intent approval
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
| `docs/bugs/2026-12-08-ask-filing-git-fails-gitconfig-symlink-denied-by-sandbox.md` | the P2 that rev 4 partly closes (git reads) |
| `scripts/etc/launchd/com.k3d-manager.webhook.plist.tmpl`, `scripts/lib/webhook/agent.py` (`_agent_env`, the claude child's env at `:1024-1037`) | the `PATH` and environment the wrapper now reads |
| `/System/Library/Sandbox/Profiles/system.sb` | what `(import "system.sb")` grants under `(deny default)` |
| `scripts/tests/bin/ask_bash_scope.bats`, `scripts/tests/bin/fix_targets.bats`, `scripts/tests/bin/ask_kubeconfig.bats` | existing tests in the gate |

## Questions (round 5)

Rounds 1-4 returned NEEDS FIXES (9, 8, 8 and 7 findings). Rev 4 rewrote the profile deny-by-default; rev 5 applies
round 4: exec denies for `launchctl`, `open`, `pbcopy`, `pbpaste`, `defaults`, `security`, `shortcuts`;
`file-map-executable` denied on writable paths; the kube cache folder locked; explicit `(deny process-info*)`
(probed: `(deny default)` does not cover it); `trustd` denied; `_ask_exec` guards; wider interpreter names; test
fixes. The spec's "Neon round 4 dispositions" section maps each finding. Code blocks are verbatim from a proven
implementation (gates 85/85 + 11/11 in both shells, 46 mutants killed, one equivalent mutant explained).

1. Check each round-4 finding against its disposition at the current head. Name any not closed, not evidenced, or
   not listed as a residual.
2. **Containment, not text:** assume an attacker runs any shell command inside the rev 5 profile. What can it still do
   that matters (network, persistence, running or loading code it wrote, secrets, other processes, daemons reachable
   through `system.sb`)? Is anything in the residuals list worse than the spec says?
3. Does any rev 5 addition break a read-only diagnostic an /ask agent needs on the hub?
4. Tests: deterministic? Every `must_not` red on pre-fix code or a named mutant; each mutant real; the equivalent
   mutant's reasoning sound?
5. Is the residuals list honest and complete enough for the operator to approve the intents knowingly?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
