# Review: agy quota on the Agent Cost page (spec rev 1)

**Status:** REVIEW BRIEF
**Reviewer:** Neon, blind

Review the spec `docs/bugs/2026-12-21-agent-cost-says-agy-has-no-quota-feed.md` against the code in this repository. Read only; change nothing; do not run `agy`.

Answer: READY, READY WITH FIXES or NOT READY. For each finding give the severity (blocking or small), the file and line that prove it, and the smallest fix.
Look for: facts that the code contradicts; tests that cannot fail on the old code or that pass for the wrong reason; existing tests that break and are not named;
readers or writers of the metrics that are missing; ways in which a failed reading still shows a number (Prometheus and Pushgateway keep old values: check how the
program publishes); effects of a call of up to 15 s on the metrics lock; and dashboard positions that collide.
