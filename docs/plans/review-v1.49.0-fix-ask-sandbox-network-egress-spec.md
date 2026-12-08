# Blind review brief — v1.49.0 /ask sandbox network egress + code-reading shells (spec rev 4, round 4)

**Status:** REVIEW BRIEF round 4 — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper and its OS sandbox profile)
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

## Questions (round 4)

Rounds 1-3 returned NEEDS FIXES (9, 8 and 8 findings). After round 3 the operator chose to **rewrite the profile
deny-by-default**: rev 4 starts from `(deny default)` + `(import "system.sb")` and allows only named operations
(exec allowlist by folder, reads as before, narrow writes, the API port, own-process signals), runs the command with
a fixed environment (`env -i` + a named list, `GIT_CONFIG_GLOBAL=/dev/null`), and keeps the rev 3 text filter
(W1-W3) unchanged. Round 3's preference finding is answered with a probe (spec Proven fact 9). Code blocks are
verbatim from a proven implementation (gates 85/85 + 11/11 in both shells, 40 mutants killed).

1. Check each round-3 finding is closed, answered with evidence, or explicitly accepted as a residual, at the current
   head. Name any that are none of these.
2. **Containment, not text:** assume an attacker runs any shell command inside the rev 4 profile. What can it still do
   that matters: reach the network (directly or through a system daemon `system.sb` allows), write a file something
   else later executes or reads, run code the exec rules should stop, read a secret, signal or inspect another
   process, or persist? Cite SBPL behaviour and the `system.sb` rules. Is anything in the residuals list worse than the
   spec says?
3. Are the exec rules sound: the folder allowlist, `_ask_exec` from `PATH`, and the final deny of the kube cache and
   the two `/private/tmp` file patterns? Can a sandboxed command get a program it wrote executed another way?
4. Does deny-by-default break a read-only diagnostic an /ask agent needs on the hub (kubectl over TLS, helm, git, jq,
   sort, heredocs, `make fix-list` in fix mode)? Is anything needed missing from the allows?
5. Tests: deterministic? Is every `must_not` red on pre-fix code or a named mutant, and is each mutant real? Anything
   missing from Files or Contract readers?
6. Is the residuals list honest and complete enough for the operator to approve the intents knowingly?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
