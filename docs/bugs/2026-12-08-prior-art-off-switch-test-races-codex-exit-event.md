# codex_dispatch_prior_art.bats "off switch is silent" races the supervisor's codex_exit event (CI red on v1.49.0)

**Status:** OPEN — captured 2026-12-08 by Claude
**Priority:** P1 (test-only, but it fails CI shard `test (3)` on every run of the release branch head since ed5ba96f and
f9e7098b, which blocks the v1.49.0 release PR merge gate; no product defect)
**Introduced by:** 2245f70f (the test; exposed now by shard timing)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** dispatch — since 2026-12-08
**Prior art:** not run (embeddings key unavailable in this session); exact-slug and grep pass: none

## What happened

CI runs 47982519216 (f9e7098b) and 47983673306 (ed5ba96f): `not ok 8 prior art: off switch is silent`
(`scripts/tests/bin/codex_dispatch_prior_art.bats:134`), assertion
`[ "$(jq -r 'select(.slug=="t8")|.event' ledger.jsonl | paste -sd, -)" = 'start,primary_coordinator' ]`.

Reproduced by Claude in a Linux container (`bats/bats:1.11.0`, 2026-12-08) with the events printed: the ledger holds
`start,primary_coordinator,codex_exit`. The stubbed codex exits at once and the dispatcher's background supervisor
appends `codex_exit`; on a fast host that lands before the test reads the ledger. On m4 the test passes 3/3 (the read
wins). The last green CI run (ba1e703d) predates 592b6e29, whose larger `ask_bash_scope.bats` reshuffled shard timing;
592b6e29 does not touch the dispatcher or this test.

## Fix direction

Assert what the test means — with `K3DM_DISPATCH_PRIOR_ART=0`, no `prior_art` event for `t8` and the lookup stub never
ran — instead of the exact event list: e.g. `[ -z "$(event t8)" ]` (the file's existing `event` helper selects
`prior_art` events) plus the existing `[ ! -e "$PA_ARGV" ]`, keeping a positive control that `start` was recorded. Check the
file's other exact-list assertions for the same race.
