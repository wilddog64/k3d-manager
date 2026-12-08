# Blind review brief — v1.49.0 /ask sandbox network egress + code-reading shells (spec rev 1)

**Status:** REVIEW BRIEF — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper and its OS sandbox profile)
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
| `bin/k3dm-ask-bash` | the wrapper Part W changes |
| `bin/k3dm-ask-kubeconfig` | writes the kubeconfig whose `server:` line W3 reads |
| `scripts/tests/bin/ask_bash_scope.bats`, `scripts/tests/bin/fix_targets.bats`, `scripts/tests/bin/ask_kubeconfig.bats` | existing tests in the gate |

## Questions

1. Security first: does `(deny network-outbound)` plus `(allow network-outbound (remote ip "localhost:<port>"))`
   leave any outbound path open on macOS (IPv6 `::1`, `0.0.0.0`, unix sockets, mach services that proxy network, a
   process the sandbox does not cover)? Can text in the kubeconfig's `server:` line put anything but digits into
   the profile? Is SBPL rule order right (deny, then specific allow)?
2. After W1, which code-reading routes remain (e.g. `exec`, `xargs`, `env`, `awk`, `find -exec`, `git -c
   core.pager=…`, an executable file the agent can create, `make` with a crafted Makefile, `kubectl` plugins)? Note
   which are already refused elsewhere in the wrapper and which the OS layer contains anyway.
3. Over-blocking: will `_ask_shell_word`, `_ask_dot_source`, the kubectl `-s` check or the engine list refuse common
   read-only diagnostics (`kubectl logs`, `helm`, `git log`, `make fix-*`, `jq`)?
4. Bash 3.2: the `[[ =~ ]]` patterns in variables, `10#` arithmetic, `read` with `|| [[ -n … ]]`, `tr '\n\r'`.
5. Are G1-G7 specified tightly enough to write without guessing, are the positive controls sound, does every
   `must_not` go red on pre-fix code or a named mutant, and is each named mutant real? Anything missing from Files or
   Contract readers? Are the live E2/E3 checks safe (read-only, no outside host contacted)?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
