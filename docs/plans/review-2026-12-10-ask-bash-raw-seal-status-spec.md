# Blind review brief — /ask wrapper: allow the Vault seal-status API path after `--raw`

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.49.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "go ahead to file P2, and have Fable/Neon reviewed then send me intents" (blind review requested by the operator; intents follow the reviews)
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

`docs/plans/fix-ask-bash-raw-seal-status-path.md` (risk medium, security track). Bug:
`docs/bugs/2026-12-10-ask-bash-scope-check-blocks-kubectl-raw-api-path-vault-seal-status.md`. The /ask wrapper
`bin/k3dm-ask-bash` refuses the seal-status command its own agent prompt documents; the spec exempts exactly one API path,
only as the token after `--raw`.

## Check especially

- Can the exemption be abused? Think as an /ask agent trying to read a file, reach another service, or smuggle a second
  path: quoting, `=`, newlines, `--raw` placement, a second `--raw`, tokens the scope text splits differently from how
  bash will run the command (`:289` turns `;|&()<>"'=` into spaces), commands other than kubectl, Darwin OS sandbox.
- Whether the earlier checks in the wrapper (read-only verb deny, `_KUBECTL_SCAN`, command-position filter, `--server`
  override, `$`/backtick refusal) already pass the seal-status command, so the scope loop is truly the only blocker.
- Every file:line claim (`bin/k3dm-ask-bash:228-235`, `:289-311`; `ask_bash_scope.bats:297-304`, `:458-469`;
  `agent.py:56`; `rbac.yaml:173-201`; `vault_status.py:27,38`).
- Whether each `must_not` is red on the base or on its named mutant; mutants that would survive the listed tests; tests
  that cannot fail (e.g. a refusal from the stub or from `cat` counted as the wrapper's refusal).
- Bash 3.2 compatibility; shellcheck; R2's extraction of the command from agent.py; R6 on Darwin.
- Anything missing from Files or Contract readers; whether the live E2 is sufficient and safe.

## Output

Verdict READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT), each with the
file:line evidence you checked.

## Files

Read only: the spec, the bug doc, `bin/k3dm-ask-bash`, `scripts/tests/bin/ask_bash_scope.bats`,
`scripts/tests/bin/ask_kubeconfig.bats`, `scripts/lib/webhook/agent.py`, `scripts/etc/ask-readonly/rbac.yaml`,
`scripts/lib/webhook/vault_status.py`, `docs/assets/2026-12-10-v149-release-readiness-hub-smoke-and-readonly-e2.txt`.
