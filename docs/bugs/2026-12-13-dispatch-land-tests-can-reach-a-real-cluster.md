# The land test command can reach a real cluster

**Status:** LANDED — `51fa76a0`, `docs/plans/v1.51.2-batch-4b-5-dispatcher.md`, checked offline by Claude 2026-12-26; was: OPEN — captured, triaged 2026-12-13
**Priority:** P2 (proposed; security track)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Unisolated land tests can execute writes against a live cluster; manual tripwire wrapper works around it."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Prior art:** `docs/bugs/2026-11-12-test-hygiene-batch-tripwire-host-writes-and-fresh-clone.md` — read, different root cause (tests that wrote to the host; here the runner that has no guard)

## What happened

m4, 2026-12-13 16:31Z, while landing `slack-admin-c1-console-only`. The `--test` command ran the webhook pytest files directly. One of them
(`test_cluster_up_progress_and_terminal_payloads_keep_parent_thread`) had lost its preview flag in the approved spec and so ran the real
`_record_acg_state`: `kubectl create configmap ... --dry-run=client -o yaml | kubectl apply -f -` in namespace `platform-ops`, on whatever context was
current. On that Mac it was the production app cluster. The namespace does not exist there, so nothing was written (checked read-only afterwards).

The fast gate, which runs under `scripts/tests/tripwire.sh`, refused the same test minutes later ("2 blocked call(s) were not reads"). The worker's
report had shown the same line; the verifier (Claude) did not follow it up.

## Cause

`bin/k3dm-codex-dispatch` runs the operator's or verifier's `--test` string as `env "${land_env[@]}" bash -c "$test_cmd"` before the fast gate.
`land_env` isolates the state folders, not `KUBECONFIG`, and nothing puts the command under the tripwire.

## Fix options (for triage)

1. Add `KUBECONFIG=/dev/null` to `land_env`, so neither the test command nor the fast gate can reach a cluster. Small; covers kubectl and helm only.
2. Also run `--test` under the task's own `scripts/tests/tripwire.sh` when that file exists. Covers every guarded host tool.
3. Run the fast gate before `--test`.

Recommended: 1 and 2, with a test that a `--test` command calling `kubectl apply` is refused and leaves no call to a real binary.

Until then (Claude, 2026-12-13): every `--test` is wrapped as `KUBECONFIG=/dev/null bash scripts/tests/tripwire.sh bash -c "..."`.
