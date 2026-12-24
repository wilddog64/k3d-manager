# Astra, blind review of the v1.51.1 batch 3 spec rev 1 (2026-12-24)

## Review findings

**BLOCKING — The fast gate retains session credentials.** `bin/k3dm-codex-dispatch:1753-1755,1771-1777`. Change 5 covers two land subshells, but a third executes the worker-controlled `scripts/ci/fast_gate.sh` with the inherited environment and logs its output. It also runs with `--no-test`. The existing fixture demonstrates worker modification of that script at `scripts/tests/bin/codex_dispatch_land.bats:588-595`. Sanitize this path and test both execution modes.

**BLOCKING — Environment enumeration is incomplete.** `docs/plans/v1.51.1-batch-3-agent-environment.md:23-28`. Local probes confirmed that Bash 3.2.57 and 5.3.20 both omit exported functions from `compgen -e` while passing them to child shells. Bash 5.3 also omitted an invalid variable name that survived into a child process. Bash 3.2 enumerated that name but could not unset it. Construct the child environment from validated names using an execution mechanism that keeps values out of process arguments.

**BLOCKING — The credential rule contradicts the existing stub contract.** `scripts/tests/bin/codex_dispatch_helpers.bash:76` and `docs/plans/v1.51.1-batch-3-agent-environment.md:25,41`. `STUB_TOKENS` contains a prohibited substring. The keep list cannot preserve it. Tests requesting custom or absent token reporting will silently receive the stub default. Rename the fixture control and permit the corresponding test changes.

**BLOCKING — The proposed failing-test evidence violates the logging rule.** `docs/plans/v1.51.1-batch-3-agent-environment.md:33,38,67` and `bin/k3dm-codex-dispatch:1763`. Running `env` records values and the failure handler prints the log tail. On pre-fix code this can expose real inherited credentials. Require an isolated synthetic environment for the entire dispatch and explicitly reconcile the prohibition against printing values with the positive logging control.

**BLOCKING — The readonly fixture needs a defined execution boundary.** `bin/k3dm-codex-dispatch:414,424,446-458,479-480` and `docs/plans/v1.51.1-batch-3-agent-environment.md:28,39`. Both tested Bash versions lose the readonly attribute across a fresh shell invocation. Declaring a readonly variable in the parent fixture cannot establish the intended failure in the detached worker. Create the readonly condition inside the worker shell and assert that the agent never starts, the diagnostic identifies the name, and the exit marker records failure. Existing early returns at lines 414 and 423 do not write exit markers.

**BLOCKING — Several mutants survive the proposed tests.** `docs/plans/v1.51.1-batch-3-agent-environment.md:24-26,35-39,47`. M6 survives because `fake_token` is already excluded by the allowlist. Use a mixed-case credential name under an allowed prefix or explicitly include it in the keep list. Mutants dropping individual `PASS`, `KEY`, `CRED`, or `AUTH` checks also survive. The invalid-name test needs an observable consequence. Additional uncovered cases include exported functions, malformed inherited names, individual allowlist entries, and the fast gate.

**NOT BLOCKING — Additional agent-related launches inherit the session.** `bin/k3dm-codex-dispatch:1175,254,479-480`. The agy model lookup precedes worker filtering. Metrics receives an agy usage command, and detach inherits the environment before launching `_worker`. Define whether these informational calls are within scope. Verify and handoff record evidence and attribution without launching another worker at lines 830-871 and 1900-1924.

**NOT BLOCKING — Isolate filtering in a subshell.** `bin/k3dm-codex-dispatch:337-380,446-474` and `scripts/tests/bin/codex_dispatch_helpers.bash:15-22`. In-place removal affects Git bookkeeping, usage collection, metrics and papercut harvesting. The metrics stub requires `METRICS_STARTS`, `METRICS_ACTIVE` and `METRICS_OVERLAP`. Isolating the agent invocation preserves supervisor dependencies and exit handling.

**NOT BLOCKING — Tool compatibility evidence is incomplete.** `docs/plans/v1.51.1-batch-3-agent-environment.md:18,62,91-94`. The reported probes establish limited CLI availability. They do not establish successful worker execution or project-specific tests. Configured environments may require `DOCKER_HOST`, `DOCKER_CONTEXT`, `NODE_EXTRA_CA_CERTS`, `CARGO_TARGET_DIR` or Git configuration variables. The lock fixture specifically requires `LOCK_CALLS`, `LOCK_FAIL_AT` and `LOCK_FAIL_RC` at `scripts/tests/bin/codex_dispatch_land.bats:7-16`. Document these dependencies and exercise the actual commands.

**NOT BLOCKING — Facts verification.** `bin/k3dm-codex-dispatch:415-444,1722-1726,1753-1755` supports the stated inheritance and execution facts. The historical m4 session observations and CLI results cannot be independently established from the permitted files.

## Hand-back

Changed files: none.

Gate output: none. The supplied review brief requires read-only work and defines no Rules gates. The implementation plan remains unmodified.

**NOT READY**

Papercuts:
- The dispatch prompt requests implementation and gates for a read-only review brief.
- The linked plan contains incompatible credential-filter and fixture requirements.
- The proposed logging test conflicts with its prohibition on printing variable values.
- The proposed readonly test does not specify how to establish readonly state inside the detached worker.