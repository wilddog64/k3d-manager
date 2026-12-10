# tw-stock-demo: test_deploy_order kubectl stub never reads stdin, so deploy.sh can die of SIGPIPE (exit 141) in CI

**Status:** VERIFIED — tw-stock-demo@4794e81b (offline_tested 2026-12-09; CI test-all green on 4794e81). Was: OPEN — captured 2026-12-09 by Claude from tw-stock-demo CI on `v0.0.21` head `3e06a0b`
**Priority:** P2
**Introduced by:** tw-stock-demo@99795c9 (child A test stub; latent until it lost a race on 3e06a0b)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Intent approved:** operator, 2026-12-09
**Intent approval words:** "Yes" (E1 as worded)
**Prior art:** exact-slug glob `*sigpipe*`, `*deploy-order*`: no match; `make find-similar-docs` not run (embeddings credential unavailable in this session)
**Project / branch:** tw-stock-demo, `v0.0.21`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`

## Symptom

CI `test-all` on `3e06a0b` (ubuntu-24.04): `1 failed, 97 passed`. `test_deploy_order`: `assert 141 == 0`
(`deploy.sh` exit 141 = SIGPIPE, empty stderr). The same test passed on `99795c9` and `fdf63aa`.

## Root cause

`deploy.sh` (`set -o pipefail`) pipes `render … | kubectl apply -f - …`. In `test_deploy_order` the `kubectl` stub
prints three lines for `kustomize` and exits for `apply` **without reading stdin**. If `apply` exits before
`kustomize` writes, the writer gets SIGPIPE, `pipefail` makes the pipeline fail with 141, and `set -e` exits. The real
`kubectl apply -f -` reads all of stdin, so production is not affected. The shared `deploy_harness` stub used by the
child B tests already reads stdin for `apply -f -` and `label --local` (`tests/test_demo_host.py:384,386`).

## Proofs

| # | Fact | Evidence |
|---|---|---|
| P1 | A slow writer makes the race deterministic: exit 141, the CI failure | Claude, m4, 2026-12-09, scratch worktree at `origin/v0.0.21`: `sleep 0.3` before the stub's `kustomize` printf → `assert 141 == 0` |
| P2 | Draining stdin in the stub for `-f -` fixes it, even with the slow writer | same worktree: add `case " $* " in *" -f - "*) cat >/dev/null ;; esac` → `1 passed` |

## Fix

`tests/test_demo_host.py`, `test_deploy_order` stub only: add `case " $* " in *" -f - "*) cat >/dev/null ;; esac`
before the existing `wait` case. No production change.

## What NOT to do

- Do not change `deploy.sh`, drop `pipefail`, or retry the test.
- Do not read stdin unconditionally (`cat` on an inherited terminal would hang); only for `-f -`.

## Files

| File | Change |
|---|---|
| `tests/test_demo_host.py` | `test_deploy_order` stub drains stdin for `-f -`; new test below |

## Tests

1. `test_deploy_order_survives_slow_manifest_writer` (new): the same stub with the drain plus `sleep 0.3` before the
   `kustomize` output → `deploy.sh` exits 0 and the call order holds. Mutant: remove the drain → exit 141, test red.
2. `test_deploy_order` (existing, fixed): passes 50 times in a row.

## Acceptance

```yaml
must:
  - id: M1
    text: test_deploy_order cannot fail by a pipe race; its stub reads manifest input like real kubectl
must_not:
  - id: N1
    text: a slow manifest writer makes deploy.sh exit 141 in the test
    red_on_prefix: test 1 (no drain on 3e06a0b)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: by Claude - env -i pytest tests/test_demo_host.py; test_deploy_order x50; the mutant red; full gate; then tw-stock-demo CI test-all green on the pushed head
    intent: "The deploy-order test stops failing at random in CI: its stand-in for kubectl now reads its input like the real one, and a deliberately slow input proves it."
interface:
  - none (test-only change)
```

## Verification

- 2026-12-09 (Claude): mutant (drain removed from the new test) → exit 141, red; `test_deploy_order*` 50 runs, 0
  failures; gate green; tw-stock-demo CI `test-all` green on `4794e81`.
