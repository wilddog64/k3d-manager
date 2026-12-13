# A failed cluster job posts raw make output and a Python traceback to Slack

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed)
**Introduced by:** pre-existing
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-13
**Prior art:** `docs/bugs/2026-10-15-cluster-down-short-job-no-slack-output.md` — read, the opposite complaint (no output at all): the plain line must still say how it ended

## What happened

Operator, 2026-12-13, on the reply to `cluster-down gcp`: "we should not expose make error, only tell gcp is up".

The terminal message showed the make command, the script's error lines and a Python traceback with file names and line numbers. The failure analysis
before it named an environment variable and a local port, and its guess (a tunnel that is down) had nothing to do with the cause.

## Code

`scripts/lib/webhook/lifecycle.py`: `_run_cluster` (`Command exit`, then the output excerpt) and `_run_cluster_resume`; `traceback.format_exc()` is
written into the job output that the excerpt is taken from.

## Wanted (wording to be confirmed with the operator)

One plain line per outcome, for example "gcp is down", "gcp could not be torn down: no GCP sandbox is set up on the hub", "aws is up". The message must
not claim a state that was not checked. The full log stays in the job folder on the hub; the post gives only the job id. Same rule for the analysis
post. Natural home: Slack admin child 2, which changes the same files.
