# Blind review brief — v1.49.0 /ask sandbox network egress + code-reading shells (spec rev 2, round 2)

**Status:** REVIEW BRIEF round 2 — 2026-12-08 · reviewer: Neon high (blind; the change edits a security wrapper and its OS sandbox profile)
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
| `bin/k3dm-ask-bash` | the wrapper Part W changes |
| `bin/k3dm-ask-kubeconfig` | writes the kubeconfig whose `server:` line W3 reads |
| `scripts/tests/bin/ask_bash_scope.bats`, `scripts/tests/bin/fix_targets.bats`, `scripts/tests/bin/ask_kubeconfig.bats` | existing tests in the gate |

## Questions (round 2)

Round 1 returned NEEDS FIXES with 9 findings. Rev 2 claims to address each: `/ask codex` moved out of scope to its own
P1 (`docs/bugs/2026-12-08-ask-codex-sandbox-profile-allows-unix-sockets-and-egress.md`); the profile gains the codex
deny line (`lsopen`, `job-creation`, `appleevent-send` …), `(deny network-bind network-inbound)` and `remote tcp`
instead of `remote ip`; shells, sourcing, engines, `open` and `launchctl` are matched in command position only, with
newline, `!`, `then`/`do`/`else`/`elif`/`time`, `VAR=value` and `<`/`<<<`; the kubectl check is bounded to its
segment and catches `-s<value>`, quoted flags and continuations; T3's sockets move to `/tmp`, listeners bind port 0;
G4's positive control, G6 port 0, W3 `break`, the `:156` citation and E3's address are fixed. The code blocks are now
copied verbatim from a proven scratch implementation.

1. Check each round-1 fix actually closes its finding, at the current head. Name any that do not.
2. Security first, fresh eyes: with the rev 2 profile, what can a sandboxed command still reach outside the sandbox
   (mach services, XPC, IPv6 `::1`, `0.0.0.0`, other daemons with unix sockets outside `$HOME`, a process the sandbox
   does not cover)? Can the command-position regex be bypassed by a form not in G1 (e.g. `{ bash; }`, `$(bash …)`,
   backticks, `exec`-like builtins, `coproc`, a function definition, `command -p`, an alias)? Note which are already
   refused elsewhere in the wrapper (cite file:line) and which the OS layer contains anyway.
3. Over-blocking: common read-only diagnostics refused by the new checks (`kubectl logs -c`, `helm`, `git log -S`,
   `make fix-*`, `jq`, `grep -rn source`, `sort -s`, `ls -s`)?
4. Bash 3.2: the composed `[[ =~ ${a}${b} ]]`, the quoting in `_ask_kube_override`, `10#` arithmetic, `read` with
   `|| [[ -n … ]]`.
5. Tests: are G1-G7 deterministic (timing in T3's setup wait loop and `listen.sh` `sleep 0.5`), is every `must_not` red
   on pre-fix code or on its named mutant, and is each mutant real? Anything missing from Files or Contract readers?
   Are E2/E3 safe (read-only, no outside host)?

Also check generally: file:line citations are accurate at the current head.

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, problem,
concrete fix. No praise. Do not edit any file.
