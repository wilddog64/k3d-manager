# Brief: review the spec "--help starts nothing, and a timed-out job always ends" before the build

**Status:** review brief, 2026-12-28
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer role:** blind, read-only; change no file; do not run whole test suites; never start `bin/k3dm-webhook` or `bin/k3dm-vectordb-metrics`

Read `docs/plans/v1.52.0-batch-webhook-start-and-waits.md` and the files below. Another agent wrote it. It changes how the webhook starts and how it ends commands that run too long.

Answer these questions, each with file and line:

1. **Start order:** does anything between taking the port and `serve_forever()` need the port to be free, or must something run before the port is taken? What happens to a request that arrives in between?
2. **Before the arguments are read:** what do the two programs already do while they are loaded (folders, Keychain, network, threads)? Does `--help` still do any of it?
3. **`stop_group`:** can it end a process group that is not ours, for example when the number was given to another process after the child was reaped? Is there a caller for which "SIGKILL always" is wrong?
4. **`_run_make_target`:** can the job thread still wait without an end after the change?
5. **Readers:** who starts, stops or tests these programs and is missing in the spec?
6. **Tests:** which `must_not` could stay green with the fault still in the code? Can a test touch port 7443, a real Pushgateway or the real job folder?

Report only what you can show. At most 12 findings, the most serious first, each: `BLOCKER`, `MAJOR` or `MINOR`, file:line, what goes wrong, the smallest repair. Last line exactly one of: `VERDICT: READY`, `VERDICT: READY WITH FIXES`, `VERDICT: NOT READY`.

## Files

- `docs/plans/v1.52.0-batch-webhook-start-and-waits.md`
- `bin/k3dm-webhook`
- `bin/k3dm-vectordb-metrics`
- `scripts/lib/webhook/proc.py`
- `scripts/lib/webhook/lifecycle.py`
