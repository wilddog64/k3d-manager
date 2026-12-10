# Security track — /ask wrapper: allow the one Vault seal-status API path after `kubectl … --raw`

**Status:** LANDED — 495308fd (auto: land 2026-12-10; verify pending); rev 3.1, 2026-12-10 (Claude); Fable, Neon, Neon r2 and Neon r3 folded in; design changed to an exact whole-command match; E1 rewording reconfirmed; branch k3d-manager-v1.50.0 (operator, 2026-12-10)
**Bug:** `docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md` (P2)
**Related (captured, not fixed here):** `docs/bugs/2026-12-10-ask-bash-scope-check-bypassed-by-backslash-brace-and-split-dot-paths.md` (P2)
**Approval:** operator 2026-12-10: "go ahead to file P2, and have Fable/Neon reviewed then send me intents"
**Intent approval words:** "E1, and E2 approved" (operator, 2026-12-10, replying to the E1/E2 intents as sent for rev 2); E1 rewording for rev 3 reconfirmed: "approve E1 rewording" (operator, 2026-12-10)
**Intent approved:** operator, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0` (operator, 2026-12-10: "go for v1.50.0"); base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (security track; changes the /ask wrapper's path-scope check, which guards file access for every /ask agent)

## Before You Start

- Read `memory-bank/activeContext.md`, then this spec in full; `git pull` the target branch.
- Read `bin/k3dm-ask-bash` in full (458 lines) and `scripts/tests/bin/ask_bash_scope.bats` (setup `:3-47`,
  `setup_kubectl_stub` `:297-304`, A1 `:458-469`), the nested-sandbox skip in `scripts/tests/bin/ask_kubeconfig.bats:171`,
  and `scripts/lib/webhook/agent.py:51-60`.

## Goal

The /ask agent prompt (`scripts/lib/webhook/agent.py:56`, `_CLUSTER_FACTS`) tells every agent to read Vault's seal state
with

```
kubectl --context k3d-k3d-cluster get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
```

and the read-only kubeconfig allows it, but the wrapper refuses it: its scope loop (`bin/k3dm-ask-bash:289-311`) treats
every word starting with `/` as a file path. Allow that command only when it is the whole command, byte for byte (with or without
`--context k3d-k3d-cluster`), and tell agents to run it on its own.

## Facts (Claude, m4, 2026-12-10)

1. **Red today.** `bin/k3dm-ask-bash` at `9b101504` (same file as the promoted `0975e6ca`; last change `5ba0937b`), scratch
   HOME, stub ask kubeconfig, stub `kubectl`, `K3DM_ASK_OS_SANDBOX=0`: `kubectl --context k3d-k3d-cluster get --raw
   <seal-status>` and `kubectl get --raw <seal-status>` → `❌ Out of scope: '/api/v1/…/sys/seal-status'`. Control:
   `kubectl get --raw /etc/passwd` → `❌ Out of scope: '/etc/passwd'`.
2. **Live symptom.** Hub job `f9794578` (deployed `0975e6ca`) logged `out-of-scope` for
   `kubectl --context k3d-k3d-cluster get --raw <seal-status>; echo; kubectl … get pod vault-0 …` (bug doc).
3. **The kubeconfig permits it.** readonly-kubeconfig E2, 2026-12-10 12:06Z on m5, ask kubeconfig used directly:
   seal-status JSON (`docs/assets/2026-12-10-v149-release-readiness-hub-smoke-and-readonly-e2.txt`).
4. **How commands arrive.** The last 40 hub job logs (m5, 2026-12-10, prefixes only) show `-c <command>` and the Claude
   Code prelude `-c -l …`, which `bin/k3dm-ask-bash:56-68` unwraps to `set -- -c "<inner>"`. So after `:68` the wrapper
   sees `$1 = -c` and `$2` = the agent's command exactly as bash will run it (`exec … /bin/bash "$@"`, `:456`/`:458`).
5. **Layers.** The comment at `:181-183` calls the text checks "a first filter … not the boundary". For API calls the
   boundary is RBAC: the Role `ask-vault-seal-status` (`scripts/etc/ask-readonly/rbac.yaml:173-187`) grants `get` on
   `services/proxy` for `vault`/`vault:8200`; `kubectl get --raw` sends GET and /ask holds no Vault token, so only Vault's
   unauthenticated read endpoints can answer. For files the boundary is the Darwin OS sandbox. Pre-existing ways past
   the text filter (backslash, brace, split dots, quoted flags) are in the related bug and are not changed here.
6. **Why an exact whole-command match.** Rev 1 matched split words and rev 2 matched a regex over the command text; three
   blind reviews found glue, chaining, terminator and command-position bypasses in each (Review history). Comparing
   the entire command string to two fixed strings has no parser to fool: if it is equal, bash runs exactly that and
   nothing else; if not, the existing checks run unchanged and refuse the path as today. The cost: a chained form
   (`… seal-status; echo; …`, as in job `f9794578`) is still refused, so Change 2 tells agents to run it alone.
7. **Prototype proven.** Change 1 on a copy of the wrapper, `/bin/bash` 3.2.57 and Homebrew bash 5, 56 cases: both exact
   forms and the `-c -l` form pass the scope check; every rev 1, rev 2 and Neon r2 bypass case is refused (glued, quoted,
   `=`, suffix, query, `..`, trailing slash or space, `\r`, newline, chained with `;`, `||`, `&&` or `|`, `echo
   kubectl --raw …`, `cat kubectl --raw …`, a path before the command, an extra positional argument); `shellcheck -S
   warning` clean; with the OS sandbox on the exact form runs. Base: the exact forms are refused.

## Change

### 1. `bin/k3dm-ask-bash`

After the `_DIAG_PATHS=( … )` array (`:228-235`), add:

```bash
_ASK_RAW_API_PATHS=(
  /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
)
```

Replace the single line at `:289`

```bash
_scope_text="$(printf '%s' "$CMD" | tr '\n\r' '  ' | sed "s/[;|&()<>\"'=]/ /g")"
```

with

```bash
_ask_raw_cmd=""
if [[ $# -eq 2 && "$1" == "-c" ]]; then
  _ask_raw_cmd="$2"
fi
_scope_src="$CMD"
for _raw_path in "${_ASK_RAW_API_PATHS[@]}"; do
  if [[ "$_ask_raw_cmd" == "kubectl get --raw $_raw_path" || "$_ask_raw_cmd" == "kubectl --context k3d-k3d-cluster get --raw $_raw_path" ]]; then
    _scope_src="-c"
  fi
done
_scope_text="$(printf '%s' "$_scope_src" | tr '\n\r' '  ' | sed "s/[;|&()<>\"'=]/ /g")"
```

- The right-hand sides are quoted, so `==` is a literal string comparison, never a glob.
- Only the token scope loop (`:290-311`) is skipped for an exact match; every earlier check has already run on `$CMD`, and
  everything after the loop (kubeconfig checks, `allowed` record, OS sandbox) runs as before.
- The token list for an exact match is `-c` alone, so the loop's array is never empty (bash 3.2 `set -u`).
- Only the two-argument form `-c <command>` qualifies. Claude Code's `-c -l <prelude>` form reaches it through the
  existing unwrap at `:56-68`; a raw `-c -l <command>` gets no exemption (a login shell would also reorder PATH).

### 2. `scripts/lib/webhook/agent.py`

In `_CLUSTER_FACTS`, after the line holding the seal-status command (`:56`), add one line:

```python
    "    Run that command exactly as written and on its own: no other command, pipe or ; on the same line.\n"
```

Line `:56` itself does not change.

### 3. `scripts/tests/bin/ask_bash_scope.bats` — new tests, appended at the end

All use `setup_kubectl_stub` (`:297-304`) and `ask_bash` (OS sandbox off) unless the test says otherwise. `SEAL` means
the exact path. A refusal asserts `[ "$status" -ne 0 ]`, `[[ "$output" == *"Out of scope"* ]] || false` and
`[[ "$output" != *KUBECTL_STUB* ]] || false`. An allow asserts `[ "$status" -eq 0 ]` and the exact stub output.

1. `R1: the exact seal-status commands run and are recorded as allowed` — with `K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"`
   (as A1): `kubectl --context k3d-k3d-cluster get --raw SEAL`, `kubectl get --raw SEAL`, and the Claude Code prelude
   form `ask_bash -c -l "$(cc_prelude "kubectl --context k3d-k3d-cluster get --raw SEAL")"` (helper `:588-593`) each
   exit 0, print exactly `KUBECTL_STUB` plus the arguments, and append one `allowed` line (3 lines, all `allowed`).
   Then the after-loop checks still run for an exact match: with `K3DM_ASK_KUBECONFIG="$TEST_HOME/missing-kubeconfig"`
   (absent; assert `[ ! -e ]` first, as C4 `:449-450`), `kubectl get --raw SEAL` exits non-zero, prints
   `read-only kubeconfig is missing`, records `unavailable`, and the stub does not run.
2. `R2: the prompt's seal-status command is the one the wrapper allows` — with
   `agent_py="$BATS_TEST_DIRNAME/../../../scripts/lib/webhook/agent.py"`, `grep -c 'sys/seal-status' "$agent_py"` is exactly 1; extract that line's command with bash parameter expansion (strip through
   the first `"`, then the trailing `\n"`; no `sed` `\n`); assert non-empty and equal to
   `kubectl --context k3d-k3d-cluster get --raw SEAL`; run it; assert `[ "$output" = "KUBECTL_STUB ${cmd#kubectl }" ]`.
   Also assert the prompt contains `Run that command exactly as written and on its own`.
3. `R3: any change to the exact command is refused` — `kubectl get --raw=SEAL`; `kubectl get --raw "SEAL"`;
   `kubectl get --raw SEALx`; `kubectl get --raw SEAL/`; `kubectl get --raw "SEAL"x`; `kubectl get --raw SEAL""x`;
   `kubectl get --raw SEAL"?a"`; `kubectl get --raw SEAL=/tmp/x`; `kubectl get --raw SEAL/../../../../../etc/passwd`;
   ` kubectl get --raw SEAL` (leading space); `kubectl get --raw SEAL ` (trailing space); `kubectl  get --raw SEAL`
   (double space); `kubectl get --raw SEAL` followed by `$'\r'x`; and followed by `$'\n'x`.
4. `R4: the exact command chained or wrapped is refused` — `kubectl get --raw SEAL; echo`;
   `kubectl get --raw SEAL || kubectl get --raw SEAL`; `kubectl get --raw SEALx || kubectl get --raw SEAL`;
   `kubectl get --raw SEAL | grep sealed`; `cat /etc/hosts; kubectl get --raw SEAL`; `echo kubectl --raw SEAL`;
   `cat kubectl --raw SEAL`; `echo --raw SEAL`; `cat SEAL`; `kubectl get -f /etc/passwd --raw SEAL`.
5. `R5: other --raw paths are refused as before` — `kubectl get --raw /etc/passwd`;
   `kubectl get --raw /api/v1/namespaces/secrets/secrets`;
   `kubectl get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health`; `kubectl get --raw /readyz`.
6. `R6: argument shapes other than -c <command> get no exemption` — `ask_bash -c "kubectl get --raw SEAL" extra`
   is refused; `ask_bash -c "cat $TEST_OUTSIDE/canary" "kubectl get --raw SEAL"` is refused and the output has no
   `HARMLESS_CANARY` (bash would run the first string; the exact command in a later argument must not exempt it);
   `ask_bash -c -l "kubectl get --raw SEAL"` (raw, not a prelude) is refused.
7. `R7: with the OS sandbox on, the exact command runs` — Darwin only, skip if `/usr/bin/sandbox-exec` is missing, skip on
   the nested-sandbox signature as `ask_kubeconfig.bats:171`; `K3DM_ASK_OS_SANDBOX=1`:
   `kubectl --context k3d-k3d-cluster get --raw SEAL` exits 0 with stub output. A smoke test (the profile never sees
   arguments).
8. `R8: every allowed raw path is a plain literal` — parse `_ASK_RAW_API_PATHS` entries statically (awk, never source or
   eval) from `"$BATS_TEST_DIRNAME/../../../bin/k3dm-ask-bash"`; assert
   at least one entry and that each matches `^/[A-Za-z0-9/:_-]+$`.

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | `_ASK_RAW_API_PATHS`; the block that replaces `:289` |
| `scripts/lib/webhook/agent.py` | one prompt line after `:56` |
| `scripts/tests/bin/ask_bash_scope.bats` | tests R1-R8 appended; nothing existing edited |

No other file. Existing suites that must stay green unchanged: `ask_bash_scope.bats` (all),
`scripts/tests/bin/ask_kubeconfig.bats`, `scripts/tests/bin/ask_bash_network.bats`, `scripts/tests/bin/fix_targets.bats`,
`scripts/tests/lib/webhook.bats --filter "k3dm-ask-bash"`, and every `scripts/tests/bin/test_webhook_ask*.py` (the prompt
text checks; `test_webhook_ask_context.py:197` looks for substrings that stay present). None mentions `--raw` today; if
one does after a rebase, stop and report.

## Contract readers

The contract is the seal-status command string. Grep `sys/seal-status` over `bin scripts Makefile` (2026-12-10):

| Where | Role | Change |
|---|---|---|
| `scripts/lib/webhook/agent.py:56` | writer: tells /ask agents to run the command | one line added after it; R2 pins the command to the wrapper |
| `scripts/etc/ask-readonly/rbac.yaml:173-201` | Role + RoleBinding `ask-vault-seal-status` | none |
| `scripts/lib/webhook/vault_status.py:27,38` | `/k3dm vault status` probes, run by the webhook directly, not through the wrapper | none |
| `scripts/tests/bin/test_webhook_ask_context.py:197` | checks the prompt text | none |
| `scripts/tests/bin/test_vault_status.py:59,67` | checks the vault_status probes | none |
| `scripts/tests/bin/test_ask_readonly_rbac.py:56` | checks the RoleBinding | none |

Consumers of `bin/k3dm-ask-bash`: `scripts/lib/webhook/agent.py:788` (sets it as the agents' shell) and
`bin/k3dm-webhook:3465-3470` (creates the `.ask-sandbox/bash` link); neither changes.

## Rules

- bash 3.2 compatible; quoted right-hand sides on `==`; no `${var/pat/rep}`.
- shellcheck v0.9.0 clean (`-S warning`); bats under bash 5 and `/bin/bash` 3.2 with `env -i`; non-final `[[ ]]` in bats
  end with `|| false`; `make lint-python` for the agent.py line.
- LF only; minimal patch; no comments added in the shell block; no refactor of the token loop or earlier checks.

## What NOT to Do

- Do NOT allow a prefix, a pattern, a second path, or any form other than the two exact strings.
- Do NOT change line `agent.py:56`, the Role, the OS sandbox profile, `_DIAG_PATHS`, the token loop or any earlier check.
- Do NOT fix the related backslash/brace bug.
- Do NOT touch a live cluster or the hub.
- Do NOT update `memory-bank/`, commit, push, create a PR, or skip hooks; leave the changes in the working tree.

## Definition of Done

- [ ] Changes 1-2 as specified; R1-R8 present by name.
- [ ] `env -i` bats on `ask_bash_scope.bats`, `ask_kubeconfig.bats`, `ask_bash_network.bats`, `fix_targets.bats` and
      `webhook.bats --filter "k3dm-ask-bash"` green under bash 5 and `/bin/bash` 3.2 (paste output, skips included);
      `python3 -m pytest -q scripts/tests/bin/test_webhook_ask*.py` green; `shellcheck -S warning bin/k3dm-ask-bash` and
      `make lint-python` clean.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `fix(ask-bash): allow the exact Vault seal-status command (P2)`.)

## Open question (operator, at dispatch)

Branch: (a) `k3d-manager-v1.49.0` before the release PR — needs a fresh CI run and a re-promote, and lets the
readonly-kubeconfig E3 vault-status item pass in this release; or (b) a new `k3d-manager-v1.50.0` (with the payment-key
fix). Recommended: (b), unless the operator wants the vault answer fixed in v1.49.0.

## Acceptance

```yaml
must:
  - id: M1
    text: the seal-status command, exactly as the /ask prompt gives it (with or without --context k3d-k3d-cluster) and as the whole command, runs through the wrapper and is logged as allowed
  - id: M2
    text: the prompt's command and the wrapper's allowed command stay the same string; the prompt tells agents to run it on its own; every allowed path is a plain literal
must_not:
  - id: N1
    text: any command that is not byte-for-byte one of the two exact strings gets the exemption (altered, quoted, glued, padded, chained, wrapped, or with extra arguments)
    red_on_prefix: invariant on the base (it exempts nothing; R3-R6 refuse there too); positive controls R1, R2, R7, R8 red on the base; mutant M-a (first comparison's right-hand side changed to `"kubectl get --raw "${_raw_path}*`, a glob suffix) red on R3 (SEALx, SEAL/); mutant M-c (the unique line `if [[ $# -eq 2 && "$1" == "-c" ]]; then` followed by `_ask_raw_cmd="$2"` changed to `$# -ge 2` and `${@: -1}`, the last argument) red on R6 (canary case); all three checked on the prototype 2026-12-10
  - id: N2
    text: an exact match skips anything other than the token scope loop
    red_on_prefix: invariant on the base; mutant M-d (`_scope_src="-c"` replaced by `_record_command "$CMD" allowed; exec /bin/bash "$@"`, which skips the kubeconfig checks and the OS sandbox) red on R1 (the missing-kubeconfig case runs the stub instead of refusing)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2]
    command: by Claude - env -i bats on the suites in the DoD under bash 5 and the /bin/bash 3.2 shim on m4, R7 run outside any sandbox (must not skip on m4); pytest test_webhook_ask*.py; shellcheck v0.9.0; make lint-python; in a scratch worktree on the base, R1, R2, R7 and R8 red; mutants M-a, M-c and M-d applied (count==1) and each red on its named test; diff limited to the three files
    intent: "Tests on a laptop show that /ask can now run the one Vault status command its instructions name, when it is run exactly as written and on its own, that the instructions now say to run it that way, and that the check still refuses everything else: other Vault or cluster addresses, altered or glued spellings of the allowed command, files, and the command chained with or wrapped in anything else."
  - id: E2
    kind: live
    proves: [M1]
    command: after the operator promotes a commit containing the fix - the operator asks in Slack "/ask what is the vault status on the hub?"; Claude reads that job's ask-commands.log on m5 read-only and sees the exact seal-status command logged `allowed`, and the answer quotes the seal state from that call (sealed true/false, with Vault's own fields), not from pod readiness; a kubectl error in the answer counts as a fail even if the log says allowed
    intent: "You ask Claude in Slack for the Vault status and it answers from Vault's own seal report, which shows the fix works on the hub."
interface:
  - bin/k3dm-ask-bash: same arguments, exit codes, refusal text and log format; two more exact commands allowed
  - /ask prompt: one added sentence after the seal-status command
```

## Review history

- rev 1 (Claude, 2026-12-10).
- rev 2 (Claude, 2026-12-10): Fable READY WITH FIXES (1 blocking), Neon READY WITH FIXES (2 blocking). Both found the
  word-level match unsound: the scope text drops quotes and `=`, so glued forms passed while kubectl got another path.
  Rewritten to match on `$CMD` with a terminator, tie the path to a kubectl command, replace the match with a marker,
  and refuse every other kubectl `--raw` value; prototype passes 46/46 cases under bash 3.2 and 5. Also folded in:
  Fact 4 restated as a first filter with RBAC and the sandbox as boundaries (Fable 2); the pre-existing backslash,
  brace and split-dot bypasses captured as a separate P2 bug; the worker leaves changes uncommitted (Neon 2, AGENTS.md);
  pre-fix red list corrected (Neon 3); `--raw SEAL SEAL` case and marker mutant (Neon 4); R2 extraction pinned (both);
  R6 nested-sandbox skip and smoke-test wording (Neon 6, Fable 6); interface matches the shape (Neon 7); webhook link,
  two more suites, E2 `proves` and kubectl-error clause, `env -i` (Neon 8, Fable 9).
- rev 3 (Claude, 2026-12-10): Neon r2 NEEDS REWORK (5 blocking): rev 2's regex let an earlier glued copy be stripped when
  a valid copy ended the command (first-occurrence replace with an empty terminator), failed open on quoted flags,
  newlines and path-qualified kubectl, treated `\r`/`\v`/`\f` as terminators, matched `kubectl` outside command
  position, and lacked pre-`--raw` scope tests. Redesigned to an exact whole-command match (Fact 6): two fixed
  strings compared to `$2` after the prelude unwrap; chained forms stay refused and the prompt says to run the command
  alone (Change 2, new file in scope). Prototype 56 cases under bash 3.2 and 5. The kubectl `--raw` leftover refusal
  of rev 2 is dropped; the pre-existing bypasses stay with the related bug. E1 intent reworded (reconfirmation needed).
- rev 3.1 (Claude, 2026-12-10): Neon r3 READY WITH FIXES, no bypass of the exact match found; 3 blocking test gaps folded
  in: R1 now proves the after-loop checks run for an exact match (missing kubeconfig refused) and M-d is a real skip of
  them; the raw `-c -l` exemption is dropped (Claude Code's prelude reaches the match through the unwrap; R1 covers it
  with `cc_prelude`), so no test runs a login shell; red-on-base list corrected (R1, R2, R7, R8). Also: M-a as a valid
  glob suffix, M-c anchored on its unique line, repo paths via `$BATS_TEST_DIRNAME`, R8 parsed statically. Intents
  unchanged from rev 3.
