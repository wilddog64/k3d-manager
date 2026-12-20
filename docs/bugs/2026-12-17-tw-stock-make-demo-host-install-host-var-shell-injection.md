# tw-stock-demo `make demo-host-install` expands HOST/REF/ARGS inside shell quotes (injection from make's command line)

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies at triage)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Local Makefile quoting hygiene run only by the operator; no privilege boundary is crossed."
**Introduced by:** unknown (tw-stock-demo Makefile `demo-host-install`, present at v0.0.21 `960e1d5c`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** triage — since 2026-12-16
**Prior art:** exact slug and `grep demo-host-install + inject` over docs/bugs — none

## What happened

The recipe is `@HOST="$(HOST)" REF="$(REF)" ARGS="$(ARGS)" bash -c '…'` (tw-stock-demo `Makefile:22`). Make substitutes
`$(HOST)` textually before `/bin/sh` parses the line, so a value containing `"` ends the quote and the rest runs in
make's shell, before `install-remote.sh` validates anything.

Probe (Claude, m4, GNU Make 3.81, 2026-12-16, scratch Makefile): `make a HOST='x"; touch pwned-a; "'` with that recipe
shape created `pwned-a`. The safe shape reads the variable make exports from its command line instead,
`@bash -c '… "$$HOST" …'` (no `$(HOST)` in the recipe): the same value printed as data, no file created.

Only the operator runs this target on their own Mac, so no privilege boundary is crossed: hygiene, not exposure.
Found while verifying child M (`child-m-deploy-key-luna`), whose new `demo-host-deploy-key` target is being fixed in
its own correction round.

## Fix options (for triage)

Use the exported-variable shape for `demo-host-install` too, with a test that a quote in HOST creates no file.
