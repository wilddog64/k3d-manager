# A failed cluster job posts raw make output and a Python traceback to Slack

**Status:** LANDED — `a8d97fde`, v1.51.2 batch 6, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 — operator, 2026-12-20: "for those two reasons you provide let's keep this as P2" (the wrong failure analysis misleads, and the message shows internals: an environment variable, a local port, file paths)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — differs from P2: "Slack output hygiene exposing tracebacks and filenames; no secrets leaked and cluster commands still function."
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** `docs/bugs/2026-10-15-cluster-down-short-job-no-slack-output.md` — read, the opposite complaint (no output at all): the plain line must still say how it ended

## What happened

Operator, 2026-12-13, on the reply to `cluster-down gcp`: "we should not expose make error, only tell gcp is up".

The terminal message showed the make command, the script's error lines and a Python traceback with file names and line numbers. The failure analysis
before it named an environment variable and a local port, and its guess (a tunnel that is down) had nothing to do with the cause.

## Code

`scripts/lib/webhook/lifecycle.py`: `_run_cluster` (`Command exit`, then the output excerpt) and `_run_cluster_resume`; `traceback.format_exc()` is
written into the job output that the excerpt is taken from.

## Wanted (wording approved)

Operator, 2026-12-13: "yes", to "Is that wording OK, or would you like it changed?" after these three messages:

1. It works: "✅ gcp is down" (or "✅ aws is up" after a `cluster-up`).
2. Nothing to tear down: "ℹ️ gcp: nothing to tear down, no GCP sandbox is set up".
3. It fails: "❌ gcp could not be torn down. Log: job <id>".

No make output, no Python error, no file names. The message must not claim a state that was not checked. The full log stays in the job folder on the
hub. The automatic failure analysis was not part of the question: ask whether it stays. Planned with Slack admin child 2, which changes the same files.
