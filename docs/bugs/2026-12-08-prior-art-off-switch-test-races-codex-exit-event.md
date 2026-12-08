# codex_dispatch_prior_art.bats "off switch is silent" races the supervisor's codex_exit event (CI red on v1.49.0)

**Status:** LANDED b140391d — Luna `v149-prior-art-race`, Claude-verified 2026-12-08 (bash 5 and 3.2 10/10; Linux 3/3; mutant red 3/3); CI on the pushed head pending
**Priority:** P1 (test-only, but it fails CI shard `test (3)` on every run of the release branch head since ed5ba96f and
f9e7098b, which blocks the v1.49.0 release PR merge gate; no product defect)
**Introduced by:** 2245f70f (the test; exposed now by shard timing)
**Should have been caught by:** offline test
**Introducing change reviewed:** unknown
**Waiting on:** scheduled run — since 2026-12-08 (CI on the release branch head)
**Prior art:** not run (embeddings key unavailable in this session); exact-slug and grep pass: none
**Approval:** operator, 2026-12-08 — enabling work for the v1.49.0 release gate (no release slot); one test file only.
**Intent approved:** operator, 2026-12-08
**Intent approval words:** operator, 2026-12-08: "yes" (answering "may I write the spec and send it to Luna?" after the two proofs below were shown)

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

## Before You Start

1. Read `memory-bank/activeContext.md`; `git pull` on `k3d-manager-v1.49.0`.
2. Read `scripts/tests/bin/codex_dispatch_prior_art.bats` in full (note the `event` helper at `:31`, which selects only
   `prior_art` events for a slug) and `bin/k3dm-codex-dispatch:171-184` (`_dispatch_prior_art`; the off switch is `:173`).

## Change

In `scripts/tests/bin/codex_dispatch_prior_art.bats`, test `prior art: off switch is silent` (`:131-136`), replace the one line

```bash
  [ "$(jq -r 'select(.slug=="t8")|.event' "$K3DM_WORKTREE_ROOT/ledger.jsonl" | paste -sd, -)" = 'start,primary_coordinator' ]
```

with exactly these two lines (keep the following `[ ! -e "$PA_ARGV" ]` line unchanged):

```bash
  [ "$(jq -r 'select(.slug=="t8")|.event' "$K3DM_WORKTREE_ROOT/ledger.jsonl" | head -1)" = start ]
  [ -z "$(event t8)" ]
```

The first line is the positive control: the dispatch did run and recorded `start`. The second asserts the meaning of the
test: with `K3DM_DISPATCH_PRIOR_ART=0` no `prior_art` event is written. Later events written by the background supervisor
(`codex_exit`) no longer matter.

Claude's proof before dispatch (2026-12-08, `bats/bats:1.11.0` Linux container, `/bin/bash` linked to bash 5.2): the
replacement passes 3/3 on the current dispatcher; with `bin/k3dm-codex-dispatch:173` deleted it fails 3/3; the whole file
passes 10/10 on macOS bash 5. The old line fails in the same container (events `start,primary_coordinator,codex_exit`).

## Files

| File | Change |
|---|---|
| `scripts/tests/bin/codex_dispatch_prior_art.bats` | the one-line replacement above, nothing else |

## Rules

- Change only the line named above. LF endings. No other test, helper or production file.
- Run the gates under bash 5 and macOS `/bin/bash` 3.2 (shim: `ln -sf /bin/bash <tmp>/b32/bash`, PATH starting `<tmp>/b32:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin`):
  `bats scripts/tests/bin/codex_dispatch_prior_art.bats </dev/null`
- Mutant check (do not commit it): delete `bin/k3dm-codex-dispatch:173` (`[[ "${K3DM_DISPATCH_PRIOR_ART:-}" == 0 ]] && return 0`),
  confirm the off-switch test fails, restore the file and show `git diff --stat` holds only the test file.

## What NOT to Do

- Do NOT update `memory-bank/`, create a PR, or skip hooks (`--no-verify`).
- Do NOT change `bin/k3dm-codex-dispatch` or any other file; do NOT add sleeps or waits to the test.
- Do NOT touch the other tests in the file.

## Definition of Done

- [ ] The two-line replacement in place; both shells green for the whole file; mutant red, then restored.
- [ ] Commit: `test(dispatch): prior-art off-switch test asserts no prior_art event, not the exact event list (P1)`
- [ ] Report the commit SHA and the gate and mutant output to Claude.

## Acceptance

```yaml
must:
  - id: M1
    text: With K3DM_DISPATCH_PRIOR_ART=0 the off-switch test passes whether or not codex_exit is already in the ledger when it reads it, on Linux and macOS.
  - id: M2
    text: The test still proves the dispatch ran (first t8 event is start) and the lookup client never ran (no PA_ARGV file).
must_not:
  - id: N1
    text: The off-switch test passes when the switch is ignored and a prior_art event is written.   # mutant - delete bin/k3dm-codex-dispatch:173: red 3/3 in Linux (Claude, 2026-12-08)
  - id: N2
    text: The off-switch test fails because codex_exit was appended before the read.   # red on ae778ec4 in bats/bats:1.11.0 Linux (events start,primary_coordinator,codex_exit)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N2]
    intent: "Shows the CI test shard that blocks the v1.49.0 release goes green again, because the test no longer depends on how fast a background step finishes, while still checking that dispatch ran."
  - id: E2
    kind: offline
    proves: [N1]
    intent: "Shows the test still catches the real failure: if the off switch stopped working and a prior-art lookup ran anyway, the test would go red."
interface:
  - scripts/tests/bin/codex_dispatch_prior_art.bats ("prior art: off switch is silent")
```
