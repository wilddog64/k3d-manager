# Bug: the M4 waits without a word when the M2 goes half asleep during a remote test job

**Status:** OPEN — captured 2026-12-27 by Claude in the live check E3 of the M2 test runner
**Priority:** P3 (Claude's proposal, first P2): it does not happen in real use. Operator, 2026-12-27: "I never use sleep until you told me to. my way to let screen sleep instead of laptop". The result was correct; the way out is to wake the M2, or Ctrl-C and `LOCAL=1`
**Introduced by:** 41e6a481
**Should have been caught by:** live check (it was; capture C7 only had the Wi-Fi case, since the lid of the M2 stays closed)
**Introducing change reviewed:** yes (both)
**Waiting on:** triage — since 2026-12-27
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

## Fix idea

While a job runs, `serve.py` asks Docker for the container every 10 s with a short time limit. After three misses in a row it ends the job, and the M4 reports it as lost and runs it once itself. The clean-up must not wait for Docker
either; the next job's sweep removes the container. Test: a stand-in for `docker` that stops answering; control: one slow answer does not end the job.
