# Security track — /ask wrapper: allow the one Vault seal-status API path after `--raw`

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); reviews pending; intents pending
**Bug:** `docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md` (P2)
**Approval:** operator 2026-12-10: "go ahead to file P2, and have Fable/Neon reviewed then send me intents"
**Intent approved:** pending
**Repo / branch:** `k3d-manager`; branch decided by the operator at dispatch (see Open question); base = that branch's head
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** medium (security track; changes the /ask wrapper's path-scope check, which guards file access for every /ask agent)

## Before You Start

- Read `memory-bank/activeContext.md`, then this spec in full; `git pull` the target branch.
- Read `bin/k3dm-ask-bash` in full (458 lines) and `scripts/tests/bin/ask_bash_scope.bats` (setup `:3-47`,
  `setup_kubectl_stub` `:297-304`, A1 `:458-469`) before touching them.

## Goal

The /ask agent prompt (`scripts/lib/webhook/agent.py:56`, `_CLUSTER_FACTS`) tells every agent to read Vault's seal state
with

```
kubectl --context k3d-k3d-cluster get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
```

and the read-only kubeconfig's Role `ask-vault-seal-status` (`scripts/etc/ask-readonly/rbac.yaml:173-188`) allows it.
The wrapper refuses it anyway: its scope loop (`bin/k3dm-ask-bash:289-311`) treats every word starting with `/` as a file
path and the API path lies outside the allowed directories. Allow exactly that one API path, and only as the value of
`--raw`; every other `/` word keeps going through the file-path check unchanged.

## Facts (Claude, m4, 2026-12-10, read-only)

1. **Red today.** `bin/k3dm-ask-bash` at `9b101504` (same file as the promoted `0975e6ca`; last change `5ba0937b`), scratch
   HOME with a stub ask kubeconfig, stub `kubectl` on PATH, `K3DM_ASK_OS_SANDBOX=0`:
   - `kubectl --context k3d-k3d-cluster get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status`
     → `❌ Out of scope: '/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status'`
   - the same with `--raw=/api/...` → the same refusal (the scope text turns `=` into a space, `:289`)
   - control: `kubectl get --raw /etc/passwd` → `❌ Out of scope: '/etc/passwd'`
2. **Live symptom.** Hub job `f9794578` (deployed `0975e6ca`, 2026-12-10) logged `out-of-scope` for the seal-status
   command; the answer fell back to vault-0 readiness (bug doc).
3. **The kubeconfig permits it.** v1.49.0 readonly-kubeconfig E2, re-run 2026-12-10 12:06Z on m5 with the ask kubeconfig
   directly (not through the wrapper): `get --raw .../sys/seal-status` → seal-status JSON
   (`docs/assets/2026-12-10-v149-release-readiness-hub-smoke-and-readonly-e2.txt`).
4. **Why exact, not a prefix.** RBAC cannot narrow a `services/proxy` grant by subpath: the Role allows `get` on
   `services/proxy` for `vault` and `vault:8200` and so any Vault HTTP path behind it (without a Vault token, only
   Vault's unauthenticated endpoints answer). The wrapper is the only layer that can hold /ask to the single path the
   prompt documents. A prefix such as `/api/` would also let agents fetch other proxied services' paths where RBAC
   allows them. So: one exact string, compared byte for byte, no canonicalisation.
5. **The path does not exist on the host filesystem** (`/api` is absent on macOS hubs), so skipping the file check for
   that exact token gives no file access even if a command other than kubectl received it; the exemption is still
   limited to the token right after `--raw`.

## Change

### 1. `bin/k3dm-ask-bash`

After the `_DIAG_PATHS=( … )` array (`:228-235`), add:

```bash
# Kubernetes API paths /ask may pass to kubectl get --raw (not files; RBAC still decides).
_ASK_RAW_API_PATHS=(
  /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status
)
```

In the scope loop (`:290-311`), replace

```bash
read -r -a _tokens <<< "$_scope_text"
for _token in "${_tokens[@]}"; do
  if [[ "$_token" == ~* ]]; then
```

with

```bash
read -r -a _tokens <<< "$_scope_text"
_prev_token=""
for _token in "${_tokens[@]}"; do
  _after_raw=0
  [[ "$_prev_token" == "--raw" ]] && _after_raw=1
  _prev_token="$_token"
  if [[ "$_after_raw" -eq 1 ]]; then
    _raw_ok=0
    for _raw_path in "${_ASK_RAW_API_PATHS[@]}"; do
      if [[ "$_token" == "$_raw_path" ]]; then
        _raw_ok=1
        break
      fi
    done
    if [[ "$_raw_ok" -eq 1 ]]; then
      continue
    fi
  fi
  if [[ "$_token" == ~* ]]; then
```

Nothing else in the loop changes: a token after `--raw` that is not an exact match still meets the `~`, `..` and
absolute-path checks. The right-hand side of `==` is quoted, so it is a literal comparison, never a glob.

### 2. `scripts/tests/bin/ask_bash_scope.bats` — new tests, appended at the end

All use `setup_kubectl_stub` (`:297-304`) and `ask_bash` (OS sandbox off) unless the test says otherwise. `SEAL` below
means the exact path `/api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status`. Each refusal asserts
`[ "$status" -ne 0 ]`, `[[ "$output" == *"Out of scope"* ]] || false` and `[[ "$output" != *KUBECTL_STUB* ]] || false`
(a refusal from kubectl itself must not count).

1. `R1: the documented seal-status command runs and is recorded as allowed` — with
   `K3DM_ASK_JOB_DIR="$TEST_ROOT/jobs/abcd1234"` (as A1 does): each of
   `kubectl --context k3d-k3d-cluster get --raw SEAL`, `kubectl --context k3d-k3d-cluster get --raw=SEAL` and
   `kubectl get --raw "SEAL"` exits 0, prints `KUBECTL_STUB` followed by the arguments, and appends one `allowed` line;
   after the three runs the log has 3 lines, all with kind `allowed`.
2. `R2: the prompt's seal-status command is the one the wrapper allows` — reads the command from
   `scripts/lib/webhook/agent.py` (the one line containing `sys/seal-status`, text between `"` and `\n"`) and runs it
   through `ask_bash -c`; exits 0 and prints `KUBECTL_STUB`. Fails if the prompt and the wrapper drift apart.
3. `R3: other --raw values are still checked as paths` — each refused:
   `kubectl get --raw /etc/passwd`; `kubectl get --raw /api/v1/namespaces/secrets/secrets`;
   `kubectl get --raw SEALx` (suffix); `kubectl get --raw SEAL/` (trailing slash);
   `kubectl get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/health` (another Vault path);
   `kubectl get --raw /api/v1/namespaces/secrets/services/vault:8200/proxy/v1/sys/seal-status/../../../../../etc/passwd`.
4. `R4: the exemption is for the value of --raw only` — each refused: `cat SEAL`; `ls SEAL`;
   `kubectl get --rawx SEAL`; `kubectl get pods SEAL`.
5. `R5: words after the allowed path are still checked` — each refused, and the refusal names the second path:
   `kubectl get --raw SEAL /etc/passwd` (output contains `'/etc/passwd'`);
   `kubectl get --raw SEAL; cat $TEST_OUTSIDE/canary` (output contains `canary`'s path and not `HARMLESS_CANARY`).
6. `R6: with the OS sandbox on, the seal-status command runs` — Darwin only (`skip` elsewhere), `K3DM_ASK_OS_SANDBOX=1`
   via `ask_bash` with the stub dir on PATH: `kubectl --context k3d-k3d-cluster get --raw SEAL` exits 0 and prints
   `KUBECTL_STUB`. Positive control that the sandbox profile does not need a change.

## Files

| File | Change |
|---|---|
| `bin/k3dm-ask-bash` | `_ASK_RAW_API_PATHS` array; exact-match exemption for the token after `--raw` in the scope loop |
| `scripts/tests/bin/ask_bash_scope.bats` | tests R1-R6 appended; nothing existing edited |

No other file. Existing tests that exercise the scope loop and must stay green unchanged: every test in
`ask_bash_scope.bats` (notably the `:49-63` denials, G4 `:746`, G7 `:755`), `scripts/tests/bin/ask_kubeconfig.bats`,
`scripts/tests/lib/webhook.bats --filter "k3dm-ask-bash"`. Grep for `--raw` in those files before and after: none
asserts that `--raw /api/...` is refused (if one does, stop and report).

## Contract readers

The contract is the seal-status path string and the rule "the wrapper allows it after `--raw`". Grep
`sys/seal-status` over `bin scripts Makefile` (2026-12-10):

| Where | Role | Change |
|---|---|---|
| `scripts/lib/webhook/agent.py:56` | writer: tells /ask agents to run the command | none; R2 pins it to the wrapper |
| `scripts/etc/ask-readonly/rbac.yaml:173-201` | Role + RoleBinding `ask-vault-seal-status` | none |
| `scripts/lib/webhook/vault_status.py:27,38` | `/k3dm vault status` probes, run by the webhook directly, not through `k3dm-ask-bash` | none |
| `scripts/tests/bin/test_webhook_ask_context.py:197` | checks the prompt text | none |
| `scripts/tests/bin/test_vault_status.py:59,67` | checks the vault_status probes | none |
| `scripts/tests/bin/test_ask_readonly_rbac.py:56` | checks the RoleBinding | none |

The only consumer of `bin/k3dm-ask-bash` in code is `scripts/lib/webhook/agent.py` (it sets the wrapper as the agents'
shell); its call does not change.

## Rules

- bash 3.2 compatible: no `${var,,}`, no `mapfile`, no `declare -A`; the array is non-empty, so `"${arr[@]}"` is safe
  under `set -u` on 3.2.
- shellcheck v0.9.0 clean (`-S warning`); bats under bash 5 and `/bin/bash` 3.2; non-final `[[ ]]` in bats end with
  `|| false`.
- Exact byte comparison only: no `realpath`, no prefix, no glob, no regex on the exempt token.
- LF only; minimal patch; no inline comments beyond the one line above the array; no refactor of the scope loop.

## What NOT to Do

- Do NOT allow a prefix (`/api/`, `/apis/`, `…/proxy/`) or any second path; adding a path is a later spec.
- Do NOT change `_CLUSTER_FACTS`, the Role, the OS sandbox profile, `_DIAG_PATHS` or any earlier check.
- Do NOT skip the rest of the loop (`break`) after an exempt token.
- Do NOT touch a live cluster or the hub.
- Do NOT update `memory-bank/`, create a PR, or skip hooks (`--no-verify`).

## Definition of Done

- [ ] Change 1 as specified; R1-R6 present by name.
- [ ] `bats scripts/tests/bin/ask_bash_scope.bats scripts/tests/bin/ask_kubeconfig.bats` and
      `bats scripts/tests/lib/webhook.bats --filter "k3dm-ask-bash"` green under bash 5 and `/bin/bash` 3.2;
      `shellcheck -S warning bin/k3dm-ask-bash` clean.
- [ ] Commit `fix(ask-bash): allow the Vault seal-status API path after kubectl --raw (P2)`; report the SHA.

## Open question (operator, at dispatch)

Branch: (a) `k3d-manager-v1.49.0` before the release PR — needs a fresh CI run and a re-promote, and lets the
readonly-kubeconfig E3 vault-status item pass in this release; or (b) a new `k3d-manager-v1.50.0` (with the payment-key
fix). Recommended: (b), unless the operator wants the vault answer fixed in v1.49.0.

## Acceptance

```yaml
must:
  - id: M1
    text: the seal-status command from the /ask prompt runs through the wrapper (with --raw followed by a space, by =, or quoted) and is logged as allowed
  - id: M2
    text: the prompt's command and the wrapper's allowed path stay the same string
must_not:
  - id: N1
    text: the wrapper allows any other --raw value, any other Vault or API path, a suffix, trailing slash or .. form of the allowed path, or a file path
    red_on_prefix: invariant for the file-path and other-path cases (the base refuses every / word); positive controls R1, R2 show the exemption exists; mutant M-a (prefix match `== "$_raw_path"*`) red on R3 (SEALx, SEAL/, ../); mutant M-b (exempt any token starting /api/) red on R3 (secrets, sys/health)
  - id: N2
    text: the allowed path is exempt anywhere other than right after --raw
    red_on_prefix: invariant (the base exempts nothing); mutant M-c (drop the _after_raw condition) red on R4 (cat SEAL, ls SEAL, get pods SEAL); mutant M-d (accept any previous token starting --raw) red on R4 (--rawx)
  - id: N3
    text: words after the allowed path skip the scope check
    red_on_prefix: invariant (the base checks every word); mutant M-e (break in place of continue) red on R5
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude - env -i bats ask_bash_scope.bats, ask_kubeconfig.bats and webhook.bats --filter k3dm-ask-bash under bash 5 and the /bin/bash 3.2 shim on m4 (R6 with the OS sandbox on); shellcheck v0.9.0; R1 and R2 red on the base in a scratch worktree; mutants M-a..M-e applied (count==1) and each red on its named test; diff limited to the two files
    intent: "Tests on a laptop show that /ask can now run the one Vault status command its instructions name, and that the check still refuses every other path: other Vault or cluster addresses, near-miss spellings of the allowed one, files, and anything that tries to slip in after it."
  - id: E2
    kind: live
    command: after the operator promotes a commit containing the fix - the operator asks in Slack "/ask what is the vault status on the hub?"; Claude reads that job's ask-commands.log on m5 read-only and sees the seal-status command logged `allowed`, and the answer reports the seal state from that call (sealed true/false), not from pod readiness
    intent: "You ask Claude in Slack for the Vault status and it answers from Vault's own seal report, which shows the fix works on the hub."
interface:
  - bin/k3dm-ask-bash: same arguments and exit codes; one more command shape allowed (kubectl get --raw <the seal-status path>); refusal and log formats unchanged
```

## Review history

- rev 1 (Claude, 2026-12-10).
