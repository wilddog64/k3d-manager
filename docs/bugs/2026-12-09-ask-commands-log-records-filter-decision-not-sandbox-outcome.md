# ask-commands.log records the filter's decision, not the outcome: sandbox-denied commands show as `allowed`

**Status:** OPEN — captured, triaged 2026-12-13
**Priority:** P3 (proposed; Neon classifies) — audit accuracy (A09); the sandbox still denies, the log just does not say so
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Audit log wording hygiene; sandbox still blocks denied commands, only the log lacks outcome status."
**Introduced by:** 592b6e29 (the /ask command audit log; it logs before exec by design)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (Neon)
**Triage:** carry → v1.51.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Branch:** k3d-manager-v1.51.0
**Waiting on:** dispatch — since 2026-12-13
**Prior art:** docs/bugs/2026-12-07-ask-allowed-commands-not-audited.md (grep of docs/bugs for ask-commands.log + outcome/exit code) — read, the fix that created the log (LIVE-VERIFIED); this is a gap in what it records, not a recurrence. Similarity pass not run (embeddings credential rc 36).

## What happened

2026-12-09 02:25Z, Claude probed the deployed `bin/k3dm-ask-bash` on m5 (aac591fb5). `touch /opt/homebrew/bin/…` failed
with `Operation not permitted` and `pbpaste | wc -c` with `/usr/bin/pbpaste: Operation not permitted`, both denied by
the sandbox profile, yet both lines in the job's `ask-commands.log` read `allowed`. `_record_command "$CMD" allowed`
(`bin/k3dm-ask-bash:380`) runs before `exec`, so the log can only record the filter's decision. Someone auditing an
injected /ask from the log would read a denied write or clipboard read as one that ran.

## Fix direction (for triage)

Keep the pre-exec line, rename its state (`passed-filter`), and add an outcome line (exit code, and a `sandbox-denied`
marker when stderr carries `Operation not permitted`) by running the command as a child instead of `exec`, or by a
wrapper trap; or document plainly that the log is a filter log.
