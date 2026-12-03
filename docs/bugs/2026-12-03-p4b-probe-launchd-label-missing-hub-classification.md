# New p4b probe launchd label had no hub classification; release-branch CI went red

**Status:** LANDED — one-line fix in `scripts/etc/machine/not-installed.list`, same commit as this doc
**Priority:** P1 (blocked the release branch's CI and the promote it gates)
**Introduced by:** 331849c5 (v148-p4b-probe)
**Should have been caught by:** spec
**Introducing change reviewed:** yes (both)
**Prior art:** exact-slug scan: none; the p4 probe's own classification line (`not-installed.list:53`) is the pattern followed

## What happened

CI on `85cda27e` (GitHub run 47197343888, job `test (3)`, 2026-12-03): `scripts/tests/bin/agent_classification.bats`
"M4: literal code labels have exactly one hub classification" failed with `plan2-probe-p4b has 0 classifications`. The
p4b mode added the label `com.k3d-manager.plan2-probe-p4b` to `bin/k3dm-plan2-probe`; every literal label must appear in
exactly one of `scripts/etc/machine/{hub-local,hub-singletons,not-installed}.list`. The spec's Contract readers missed
that registry, and Claude's land gate ran only `plan2_probe.bats`.

## Fix

`plan2-probe-p4b|not installed by setup: …` added after the p4 line in `not-installed.list`. Claude, m4: the test is red
without the line and 3/3 green with it under bash 5.3 and bash 3.2.

## Lesson

A new launchd label is a shared contract: list the machine lists under Contract readers and include
`agent_classification.bats` in the land gate.
