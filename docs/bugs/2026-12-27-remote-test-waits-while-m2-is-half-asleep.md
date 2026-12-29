# Bug: the M4 waits without a word when the M2 goes half asleep during a remote test job

**Status:** LANDED — `4624d677` on `k3d-manager-v1.52.0`, 2026-12-27 (Luna; Claude: 192 tests green, 6 of 6 planted faults found, one test made stricter); captured the same day by Claude in the live check E3 of the M2 test runner. SL-E2, 2026-12-27 19:34 PST: the M4 takes over 35 seconds after its first warning (passed); the container stays on the M2 after waking (failed), see `docs/bugs/2026-12-27-remote-test-container-stays-after-m2-sleep.md`
**Priority:** P3 (Claude's proposal, first P2): it does not happen in real use. Operator, 2026-12-27: "I never use sleep until you told me to. my way to let screen sleep instead of laptop". The result was correct; the way out is to wake the M2, or Ctrl-C and `LOCAL=1`
**Triage:** v1.52.0, built before child C of the runner, live with it in one update of the M2 — operator, 2026-12-27: "it worth to notice the problem and schedula fix in cause it happened"
**Introduced by:** 41e6a481
**Should have been caught by:** live check (it was; capture C7 only had the Wi-Fi case, since the lid of the M2 stays closed)
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-12-27
**Intent approved:** operator, 2026-12-27
**Intent approval words:** "yes" (SL-E1 and SL-E2, shown in full)
**Prior art:** none (exact-slug glob; vector store unavailable: no embeddings credential in this session)
**Detected by:** Claude and the operator, M4 and M2, 2026-12-27 11:58 to 12:03 PST

## Symptom

A job with a test that sleeps 120 s ran on the M2. The operator chose Apple menu > Sleep at 11:59:16. The M4 printed nothing. After the operator woke the M2 at 12:03:36, the job went on and passed at 12:03:37, after
270 s in place of 120 s. The result was correct. The approved intent E3 says "reported as lost within about a minute".
Evidence: `docs/assets/2026-12-27-m2-runner-e3-sleep.txt`.

## Root cause

The M2 did not really sleep. Its power log says `Entering DarkWake state due to 'Software Sleep'`; a `caffeinate -is` process, five days old, prevents real sleep. In this state `sshd` answers each keep-alive (`ServerAliveInterval=5`,
`ServerAliveCountMax=3`, `scripts/lib/remote_test/client.py`, `ssh_options`), but the container does not run and `docker ps` does not return. So the connection looks healthy, and only the time limit of the job (900 s,
`scripts/lib/remote_test/serve.py`, `_wait`) or of the client (960 s) would end the wait. That this limit works in this state is not tested.

## Fix

Asked by the operator, 2026-12-27: "it worth to notice the problem and schedula fix in cause it happened".
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude. **Branch:** `k3d-manager-v1.52.0`

In `scripts/lib/remote_test/serve.py`, `_Job._wait`, while the job runs:

1. 10 s after the start, and then 10 s after each good answer, it asks Docker for the container by name (`docker container inspect --format {{.State.Status}} <name>`, through `_tool`, limit 5 s). A good answer is exit 0 within the limit,
   whatever the state is: a container that ended is seen by `poll()` as today.
2. An answer that does not come within the limit is a miss; the next question follows at once. Exit code other than 0 is **not** a miss: Docker answered (the container is not there yet, or already gone).
3. At the first miss in a row it writes one plain line to its error output: `remote-test: the M2 does not answer for this job, waiting`. The client shows such lines already (`client.py`, `_line`). Once for each row of misses. It does not start
   with the protocol prefix, so it can never be read as a status.
4. After three misses in a row the cause is `docker_failed`. The end is as today: clean-up (each call has its own limit), final line, and the M4 runs the job once itself.

No change to the client, the protocol, the key line, the container flags or the limits. The M2 gets the change when the operator moves the clone `~/.k3dm/remote-test-src`, together with child C of the runner.

## Files

| File | Change |
|---|---|
| `scripts/lib/remote_test/serve.py` | `_Job._wait` |
| `scripts/tests/bin/test_remote_test_host.py` | tests 1 to 5 |
| `docs/howto/remote-test.md` | the new line and what it means |

## Contract readers

- Error output of `serve.py`: writer `serve.py`; reader `scripts/lib/remote_test/client.py` (`_line`), which passes on lines without the prefix and is unchanged.
- Reason `docker_failed`: exists; reader `scripts/lib/remote_test/protocol.py` (`decide`), unchanged.

## Tests (a stand-in for `docker`, short times set through `Config`)

1. Docker stops answering during the job: one notice line, then the final line with `docker_failed`; no process of the job is left.
2. One slow answer, then good ones: one notice line, the job passes.
3. Two misses, one good answer, two misses: two notice lines, the job passes (the count starts again).
4. `inspect` answers with an error: no notice, the job passes.
5. The stop switch works while an answer is missing: the job ends as `stopped` within the limit of one question.

## What NOT to do

- No change to a file that is not listed. No restart of Docker or OrbStack. No wake-up of the M2, no change to its energy settings.

## Acceptance

```yaml
must:
  - id: SL-M1
    text: When Docker on the M2 stops answering during a job, the M4 says so and, after three questions without an answer, runs the job once itself.
must_not:
  - id: SL-N1
    text: The M4 waits until the time limit of the job for a container that is frozen.
  - id: SL-N2
    text: One or two slow answers end a healthy job, or the notice is read as a result.
evidence:
  - id: SL-E1
    proves: [SL-M1, SL-N1, SL-N2]
    kind: offline
    intent: "On my M4, with a stand-in for Docker that stops answering, the runner first says that the M2 does not answer, then gives up after three tries and runs the tests on the M4; a Docker that is only slow once does not end the job."
    command: python3 -m pytest scripts/tests/bin/test_remote_test_host.py
  - id: SL-E2
    proves: [SL-M1, SL-N1]
    kind: live
    intent: "After the next update of my M2, I put it to sleep once during a job: within about a minute the M4 says so and runs the job itself, and nothing is left on the M2 after I wake it."
```
