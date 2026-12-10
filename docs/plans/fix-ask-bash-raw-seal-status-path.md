# Security track — /ask wrapper: allow the one Vault seal-status API path after `kubectl … --raw`

**Status:** READY — rev 2, 2026-12-10 (Claude); Fable + Neon blind reviews folded in; second blind round (Neon r2) running; intents approved; dispatch waits on Neon r2 and the branch choice
**Bug:** `docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md` (P2)
**Related (captured, not fixed here):** `docs/bugs/2026-12-10-ask-bash-scope-check-bypassed-by-backslash-brace-and-split-dot-paths.md` (P2)
**Approval:** operator 2026-12-10: "go ahead to file P2, and have Fable/Neon reviewed then send me intents"
**Intent approval words:** "E1, and E2 approved" (operator, 2026-12-10, replying to the E1/E2 intents as sent for rev 2)
**Intent approved:** operator, 2026-12-10
**Repo / branch:** `k3d-manager`; branch decided by the operator at dispatch (see Open question); base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (security track; changes the /ask wrapper's path-scope check, which guards file access for every /ask agent)

## Before You Start

- Read `memory-bank/activeContext.md`, then this spec in full; `git pull` the target branch.
- Read `bin/k3dm-ask-bash` in full (458 lines) and `scripts/tests/bin/ask_bash_scope.bats` (setup `:3-47`,
  `setup_kubectl_stub` `:297-304`, A1 `:458-469`) and the nested-sandbox skip in `scripts/tests/bin/ask_kubeconfig.bats:171`.

## Goal

The /ask agent prompt (`scripts/lib/webhook/agent.py:56`, `_CLUSTER_FACTS`) tells every agent to read Vault's seal state
with

```
kubectl --context k3d-k3d-cluster get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
```

and the read-only kubeconfig allows it, but the wrapper refuses it: its scope loop (`bin/k3dm-ask-bash:289-311`) treats
every word starting with `/` as a file path. Allow that exact path, written as a whole word right after a `kubectl`
command's `--raw`, and refuse every other `--raw` value in a kubectl command.

## Facts (Claude, m4, 2026-12-10)

1. **Red today.** `bin/k3dm-ask-bash` at `9b101504` (same file as the promoted `0975e6ca`; last change `5ba0937b`), scratch
   HOME, stub ask kubeconfig, stub `kubectl`, `K3DM_ASK_OS_SANDBOX=0`: the seal-status command in its space, `=`,
   double-quoted and single-quoted forms → `❌ Out of scope: '/api/v1/…/sys/seal-status'`. Control: `kubectl get --raw
   /etc/passwd` → `❌ Out of scope: '/etc/passwd'`.
2. **Live symptom.** Hub job `f9794578` (deployed `0975e6ca`) logged `out-of-scope` for
   `kubectl --context k3d-k3d-cluster get --raw <seal-status>; echo; kubectl … get pod vault-0 …` (bug doc).
3. **The kubeconfig permits it.** readonly-kubeconfig E2, 2026-12-10 12:06Z on m5, ask kubeconfig used directly:
   seal-status JSON (`docs/assets/2026-12-10-v149-release-readiness-hub-smoke-and-readonly-e2.txt`).
4. **Layers.** The comment at `bin/k3dm-ask-bash:181-183` calls the text checks "a first filter … not the boundary". For
   API calls the boundary is RBAC: the Role `ask-vault-seal-status` (`scripts/etc/ask-readonly/rbac.yaml:173-187`)
   grants `get` on `services/proxy` for `vault`/`vault:8200`, which covers every Vault HTTP path behind the proxy;
   `kubectl get --raw` only sends GET and /ask holds no Vault token, so only Vault's unauthenticated read endpoints
   (seal-status, health, leader) can answer. For files the boundary is the Darwin OS sandbox. This change keeps the
   filter as strict as a text check can be: one exact path, one shape. A quoted or respelled `--raw` flag
   (`"--raw"`, `--r''aw`) still escapes any text check; that is bounded by RBAC and recorded in the related bug.
5. **Why the check reads the command text, not the split words.** The scope text (`:289`) turns `;|&()<>"'=` into
   spaces, so a word-level match lets quotes and `=` glue extra text onto the allowed path while bash passes the
   joined value (Fable and Neon, rev 1: `--raw SEAL""x` → kubectl got `SEALx`; `--raw SEAL'/tmp/.''./.''./health'` →
   `SEAL/tmp/../../health`). The rev 2 match runs on `$CMD` before that split and requires a terminator after the path.
6. **Prototype proven.** The Change 1 code below, applied to a copy of the wrapper, passes 46 of 46 cases under
   `/bin/bash` 3.2.57 and Homebrew bash 5 (every case in R1, R3, R4, R5 below; `shellcheck -S warning` clean). With the
   OS sandbox on (Darwin), the seal-status command runs. On the base, all allow cases are refused and
   `kubectl get --raw \/api/…/sys/health` is allowed (the related bug); with Change 1 it is refused.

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
_ask_bq='`'
_ask_sq="'"
_ask_dq='"'
_ask_bs='\'
_ask_word="[^][:space:];&|<>()\$${_ask_bq}${_ask_bs}${_ask_dq}${_ask_sq}]+"
_ask_kubectl_head="(^|[;&|(]|[[:blank:]])kubectl([[:blank:]]+${_ask_word})*[[:blank:]]+--raw"
_scope_cmd="$CMD"
for _raw_path in "${_ASK_RAW_API_PATHS[@]}"; do
  _ask_form_re="${_ask_kubectl_head}(=|[[:blank:]]+)(${_ask_dq}${_raw_path}${_ask_dq}|${_ask_sq}${_raw_path}${_ask_sq}|${_raw_path})([;&|)[:space:]]|\$)"
  while [[ "$_scope_cmd" =~ $_ask_form_re ]]; do
    _ask_m="${BASH_REMATCH[0]}"
    _ask_form="${BASH_REMATCH[4]}"
    _ask_term="${BASH_REMATCH[5]}"
    _ask_sep="${BASH_REMATCH[3]}"
    _ask_head="${_ask_m%"--raw${_ask_sep}${_ask_form}${_ask_term}"}"
    _ask_pre="${_scope_cmd%%"$_ask_m"*}"
    _ask_post="${_scope_cmd#*"$_ask_m"}"
    _scope_cmd="${_ask_pre}${_ask_head}k3dm-raw-allowed${_ask_term}${_ask_post}"
  done
done
_ask_raw_left="${_ask_kubectl_head}(=|[[:blank:]]*)[^;&|)[:space:]=]"
if [[ "$_scope_cmd" =~ $_ask_raw_left ]]; then
  _deny_scope "$CMD"
fi
_scope_text="$(printf '%s' "$_scope_cmd" | tr '\n\r' '  ' | sed "s/[;|&()<>\"'=]/ /g")"
```

What it does, in order:
- **Match** (on the raw command text): a `kubectl` word at a command start or after a blank, then plain words (no quotes,
  `$`, backtick, backslash or separators), then `--raw`, then `=` or blanks (space or tab only; a newline is a command
  separator), then the exact path bare, `"…"` or `'…'`, then a terminator (`;`, `&`, `|`, `)`, whitespace or end).
- **Replace** each match's `--raw<sep><path>` with the marker word `k3dm-raw-allowed`, so the same `--raw` cannot match a
  second path and the rest of the command (words before `--raw`, everything after) still goes through every check.
- **Refuse** any remaining `kubectl … --raw` that is followed by a value (any other path, a glued or quoted variant, a
  backslash or brace spelling, `--rawx`).
- `_scope_text` is then built from `_scope_cmd`; the token loop `:290-311` is unchanged.
- Substitution uses `%%`/`#` prefix and suffix removal, never `${var/pat/rep}` (bash 3.2 and 5.2 treat `&` and `\` in the
  replacement differently).

### 2. `scripts/tests/bin/ask_bash_scope.bats` — new tests, appended at the end

All use `setup_kubectl_stub` (`:297-304`) and `ask_bash` (OS sandbox off) unless the test says otherwise. `SEAL` means
the exact path. A refusal asserts `[ "$status" -ne 0 ]`, `[[ "$output" == *"Out of scope"* ]] || false` and
`[[ "$output" != *KUBECTL_STUB* ]] || false` (a refusal by kubectl, `cat` or bash itself must not count). An allow
asserts `[ "$status" -eq 0 ]` and `KUBECTL_STUB` in the output.

1. `R1: the documented seal-status command runs in every accepted form and is recorded as allowed` — with
   `K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"` (as A1): each allowed, one `allowed` log line each, no other kind:
   `kubectl --context k3d-k3d-cluster get --raw SEAL`; `… --raw=SEAL`; `kubectl get --raw "SEAL"`;
   `kubectl get --raw 'SEAL'`; `kubectl get --raw="SEAL"`; `kubectl get --raw='SEAL'`;
   `kubectl --context k3d-k3d-cluster get --raw SEAL; echo; kubectl --context k3d-k3d-cluster get pod vault-0 -n secrets -o wide`
   (the live job's shape); `kubectl get --raw "SEAL" | grep KUBECTL_STUB`; `kubectl get --raw SEAL && kubectl get --raw SEAL`.
   Positive control: `git -C "$TEST_REPO" log --raw -1` exits 0 (`--raw` outside kubectl is untouched).
2. `R2: the prompt's seal-status command is the one the wrapper allows` — `grep -c 'sys/seal-status'
   scripts/lib/webhook/agent.py` is exactly 1; extract that line's command with bash parameter expansion (strip through
   the first `"`, then the trailing `\n"` — no `sed` `\n`, which BSD sed does not match); assert it is non-empty and matches
   `kubectl *--raw /api/*sys/seal-status`; run it and assert `[ "$output" = "KUBECTL_STUB ${cmd#kubectl }" ]`.
3. `R3: glued, quoted or suffixed variants of the path are refused` — `kubectl get --raw SEAL""x`;
   `kubectl get --raw SEAL"?a"`; `kubectl get --raw SEAL=/tmp/x`; `kubectl get --raw SEAL'/tmp/.''./.''./health'`;
   `kubectl get --raw "SEAL"x`; `kubectl get --raw=SEAL=foo`; `kubectl get --raw "SEAL foo"`; `kubectl get --raw "SEAL "`;
   `kubectl get --raw "SEAL""?standbyok=true"`; `kubectl get --raw "SEAL""%2f%2e%2e%2fhealth"`;
   `kubectl get --raw "SEAL""/tmp"`; `kubectl get --raw "SEAL"\/..\/health`; `kubectl get --raw SEALx`;
   `kubectl get --raw SEAL/`; `kubectl get --raw SEAL/../../../../../etc/passwd`.
4. `R4: the path is allowed only right after a kubectl command's --raw` — `echo --raw SEAL`; `cat --raw SEAL`;
   `cat SEAL`; `ls SEAL`; `foo=--raw SEAL`; `echo --raw; SEAL`; `kubectl get --rawx SEAL`; `kubectl get pods SEAL`;
   `kubectl get --raw"SEAL"`; `kubectl get pods --raw<SEAL`; `kubectl get --raw SEAL SEAL`; and `kubectl get --raw`,
   newline, `SEAL` (built with `$'…\n…'`).
5. `R5: other --raw values and words after the allowed path are still refused` — `kubectl get --raw /etc/passwd`;
   `kubectl get --raw /api/v1/namespaces/secrets/secrets`;
   `kubectl get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health`; `kubectl get --raw /readyz`;
   `kubectl get --raw \/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health`;
   `kubectl get --raw {/api/v1/namespaces/secrets/secrets,}`; `kubectl get --raw /tmp/.''./api/v1/nodes`;
   `kubectl get --raw SEAL /etc/passwd` (output names `'/etc/passwd'`); `kubectl get --raw SEAL --raw /etc/passwd`;
   `kubectl get --raw SEAL --raw=/api/v1/namespaces/secrets/secrets`;
   `kubectl get --raw SEAL; cat $TEST_OUTSIDE/canary` (output has the canary's path, not `HARMLESS_CANARY`).
6. `R6: with the OS sandbox on, the seal-status command runs` — Darwin only (`skip` elsewhere), skip when
   `/usr/bin/sandbox-exec` is missing, and skip on the nested-sandbox signature exactly as `ask_kubeconfig.bats:171`
   (`sandbox_apply`); `K3DM_ASK_OS_SANDBOX=1`: `kubectl --context k3d-k3d-cluster get --raw SEAL` allowed. A smoke test:
   the profile never sees arguments, so this only proves the sandboxed path still starts; E2 covers real kubectl.
7. `R7: every allowed raw path is a plain literal` — read `_ASK_RAW_API_PATHS` from the wrapper source and assert each
   entry matches `^/[A-Za-z0-9/:_-]+$` (no regex or glob characters, since entries are placed inside a regex).

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | `_ASK_RAW_API_PATHS`; the block that replaces `:289` |
| `scripts/tests/bin/ask_bash_scope.bats` | tests R1-R7 appended; nothing existing edited |

No other file. Existing suites that exercise the wrapper and must stay green unchanged: `ask_bash_scope.bats` (all),
`scripts/tests/bin/ask_kubeconfig.bats`, `scripts/tests/bin/ask_bash_network.bats`, `scripts/tests/bin/fix_targets.bats`,
`scripts/tests/lib/webhook.bats --filter "k3dm-ask-bash"`. None mentions `--raw` today (grepped 2026-12-10 by both
reviewers); if one does after a rebase, stop and report.

## Contract readers

The contract is the seal-status path string and the rule "the wrapper allows it after a kubectl `--raw`". Grep
`sys/seal-status` over `bin scripts Makefile` (2026-12-10):

| Where | Role | Change |
|---|---|---|
| `scripts/lib/webhook/agent.py:56` | writer: tells /ask agents to run the command | none; R2 pins it to the wrapper |
| `scripts/etc/ask-readonly/rbac.yaml:173-201` | Role + RoleBinding `ask-vault-seal-status` | none |
| `scripts/lib/webhook/vault_status.py:27,38` | `/k3dm vault status` probes, run by the webhook directly, not through the wrapper | none |
| `scripts/tests/bin/test_webhook_ask_context.py:197` | checks the prompt text | none |
| `scripts/tests/bin/test_vault_status.py:59,67` | checks the vault_status probes | none |
| `scripts/tests/bin/test_ask_readonly_rbac.py:56` | checks the RoleBinding | none |

Consumers of `bin/k3dm-ask-bash`: `scripts/lib/webhook/agent.py:788` (sets it as the agents' shell) and
`bin/k3dm-webhook:3465-3470` (creates the `.ask-sandbox/bash` link); neither changes.

## Rules

- bash 3.2 compatible: no `${var,,}`, no `mapfile`, no `declare -A`; the array is non-empty, so `"${arr[@]}"` is safe
  under `set -u`; regexes held in variables and used unquoted on the right of `=~`.
- shellcheck v0.9.0 clean (`-S warning`); bats under bash 5 and `/bin/bash` 3.2 with `env -i`; non-final `[[ ]]` in bats
  end with `|| false`.
- LF only; minimal patch; no comments added in the shell block; no refactor of the token loop or earlier checks.

## What NOT to Do

- Do NOT allow a prefix or any second path; adding a path is a later spec.
- Do NOT change `_CLUSTER_FACTS`, the Role, the OS sandbox profile, `_DIAG_PATHS`, the token loop or any earlier check.
- Do NOT fix the related backslash/brace bug beyond what Change 1 does for `kubectl --raw`.
- Do NOT touch a live cluster or the hub.
- Do NOT update `memory-bank/`, commit, push, create a PR, or skip hooks; leave the changes in the working tree.

## Definition of Done

- [ ] Change 1 as specified; R1-R7 present by name.
- [ ] `env -i` bats on `ask_bash_scope.bats`, `ask_kubeconfig.bats`, `ask_bash_network.bats`, `fix_targets.bats` and
      `webhook.bats --filter "k3dm-ask-bash"` green under bash 5 and `/bin/bash` 3.2 (paste the output, skips included);
      `shellcheck -S warning bin/k3dm-ask-bash` clean.
- [ ] Changes left in the working tree; list every changed file. (Coordinator's commit message:
      `fix(ask-bash): allow the Vault seal-status API path after kubectl --raw (P2)`.)

## Open question (operator, at dispatch)

Branch: (a) `k3d-manager-v1.49.0` before the release PR — needs a fresh CI run and a re-promote, and lets the
readonly-kubeconfig E3 vault-status item pass in this release; or (b) a new `k3d-manager-v1.50.0` (with the payment-key
fix). Recommended: (b), unless the operator wants the vault answer fixed in v1.49.0.

## Acceptance

```yaml
must:
  - id: M1
    text: the seal-status command from the /ask prompt runs through the wrapper in its space, =, double-quoted and single-quoted forms, alone or chained with other allowed commands, and is logged as allowed
  - id: M2
    text: the prompt's command and the wrapper's allowed path stay the same string, and every allowed path is a plain literal
must_not:
  - id: N1
    text: the wrapper allows a glued, quoted, suffixed, query, encoded, trailing-slash or .. variant of the allowed path, or any other --raw value in a kubectl command
    red_on_prefix: R3 and most of R5 are refused on the base as well (invariant; the base refuses every / word); R5's `\/api/…/sys/health` case is allowed on the base (related bug) and red there; mutant M-a (drop the terminator group from _ask_form_re) red on R3 (SEAL""x, SEAL"?a", SEALx); mutant M-d (delete the _ask_raw_left refusal) red on R5 (\/api, brace)
  - id: N2
    text: the path is exempt anywhere other than right after a kubectl command's --raw, or one --raw exempts two paths
    red_on_prefix: invariant on the base (it exempts nothing); mutant M-b (replace `kubectl([[:blank:]]+${_ask_word})*[[:blank:]]+--raw` with `()--raw` in _ask_kubectl_head) red on R4 (echo --raw SEAL, cat --raw SEAL; checked on the prototype 2026-12-10, all six mutants red); mutant M-c (marker `k3dm-raw-allowed` replaced by `--raw`) red on R4 (--raw SEAL SEAL); mutant M-f (`[[:blank:]]+` separator widened to `[[:space:]]+`) red on R4 (newline case)
  - id: N3
    text: words after the allowed path, or before it in the same command, skip the scope check
    red_on_prefix: invariant on the base; mutant M-e (build _scope_text from "$CMD" instead of "$_scope_cmd") red on R1; R5's `SEAL /etc/passwd` and `SEAL; cat <outside>` red on the base only through the earlier SEAL refusal (they prove the fix still checks the rest)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i bats on the five suites in the DoD under bash 5 and the /bin/bash 3.2 shim on m4, R6 run outside any sandbox (must not skip on m4); shellcheck v0.9.0; in a scratch worktree on the base, R1, R2, R6 and R5's backslash case red; mutants M-a..M-f applied (count==1) and each red on its named test; diff limited to the two files
    intent: "Tests on a laptop show that /ask can now run the one Vault status command its instructions name, written any of the normal ways, and that the check still refuses everything else: other Vault or cluster addresses, near-miss or glued spellings of the allowed one, files, the path used outside a kubectl command, and anything that tries to slip in after it."
  - id: E2
    kind: live
    proves: [M1]
    command: after the operator promotes a commit containing the fix - the operator asks in Slack "/ask what is the vault status on the hub?"; Claude reads that job's ask-commands.log on m5 read-only and sees the seal-status command logged `allowed`, and the answer quotes the seal state from that call (sealed true/false, with Vault's own fields), not from pod readiness; a kubectl error in the answer counts as a fail even if the log says allowed
    intent: "You ask Claude in Slack for the Vault status and it answers from Vault's own seal report, which shows the fix works on the hub."
interface:
  - bin/k3dm-ask-bash: same arguments, exit codes, refusal text and log format; one more command shape allowed (a kubectl command with --raw followed by the seal-status path); any other --raw value in a kubectl command is now refused as out of scope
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
