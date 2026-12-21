# Review: hub deploy script under the old bash of macOS (spec rev 1)

**Status:** review brief, 2026-12-21
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.52.0`, read only
**Intent approval words:** "next review just go to fable/neo and send intents back to me. this does not need to ask approval" (operator, 2026-12-15, standing rule for reviews)
**Intent approved:** operator, 2026-12-15
**Reviewer:** Neon, blind

Review the spec `docs/bugs/2026-12-21-hub-deploy-empty-pending-array-unbound-under-bash-3-2.md` against the code in this repository. Read only; change nothing; do not run `bin/k3dm-hub-deploy` or `make hub-deploy`.

Answer: READY, READY WITH FIXES or NOT READY. For each finding give the severity (blocking or small), the file and line that prove it, and the smallest fix.
Look for: callers that lose arguments, environment, exit codes or the terminal when the script starts itself again; the second stage of a promote (`K3DM_HUB_DEPLOY_PREV`) and the approval form;
effects of an environment variable that names the shell (`K3DM_BASH_BIN`) on a script that changes the hub; tests that cannot fail on the old code or pass for the wrong reason, also in CI on Linux;
other files that read the first lines of this script; and other scripts started by it that still run under the old bash.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-21-hub-deploy-empty-pending-array-unbound-under-bash-3-2.md` | read only, no change |
