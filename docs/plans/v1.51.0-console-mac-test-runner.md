# Run one light test job at a time on the console Mac (M2)

**Status:** PLANNED for v1.51.0 — policy answered, full spec and proofs to follow; not reviewed, not dispatched
**Priority:** P2 (operator, 2026-12-14: lower the load on the M4 earlier)
**Release:** v1.51.0 (operator, 2026-12-14: "yes"; the Engineering Decision Digest moved to v1.52.0, Work Tracking to v1.53.0)
**Approval:** operator, 2026-12-12: "yes" to writing this plan. Nothing on the M2 is changed before the operator approves the design
**Related:** `docs/plans/v1.43.11-two-machine-work-distribution.md` (the full design; its D2b already gives the M2 light work only) and the 2026-12-12 "Multi-machine dispatch" row in `docs/ideas.md`. This plan is a small first step and can be dropped if step 0 is enough

## Why

2026-12-12, operator: "m4 seems to be a bit warm". At that moment the M4 (10 cores) had a load of 5.7 to 6.2. Five Python processes used about one core each: four Hermes test runs in parallel from one spec-writing
agent, and the dispatch metrics job. macOS had recorded no thermal warning. After the agent was told to run one suite at a time and the rest was moved to background priority, the load was 3.4 to 3.7 within about 8 minutes.

The models run on their vendors' servers, so moving a review or a chat moves almost no heat. Test suites and mutants are the local load.

## Step 0: limit the M4 first (no new tool)

One heavy test run at a time on the M4, at background priority (`nice -n 15`, `taskpolicy -b`), for Claude and for every agent Claude starts. Mutants run only the affected test files. Full suites that CI already runs on
the pushed commit are not repeated locally unless a gate (`land`) needs them.

Step 0 stays in force. The week of waiting was dropped by the operator on 2026-12-14.

Measured 2026-12-14 ~13:37Z, nothing heavy running: M4 load 1.8 to 3.3, 26% memory free (41% after the dirused VM was shut down); M2 load 2.3, 53% free; M5 load 3.1, 85% free. Codex, bats,
shellcheck and Docker are installed on all three.

## Step 1: one test job on the M2

- **What moves:** one job type, "run these test files on this commit". Never a dispatch, a land, a model CLI, a live check, or anything that needs the hub, the sandbox or a credential.
- **How:** the M4 sends a `git archive` of one commit plus an optional patch over the existing SSH path. The M2 runs the tests in a Linux container and returns the output, the exit code, and the commit and patch hash it
  tested. The M2 keeps nothing afterwards.
- **Isolation:** the code under test was just written by a model, and the M2 holds personal files and keys. So: no host folder mounted, no network, no Docker socket, a non-root user, a read-only base image pinned by digest,
  and limits of 2 CPUs and 2 GB. Input goes in and results come out through the container's stdin and stdout only.
- **Being polite:** at most one job, refused when the M2 is on battery or short of memory. If the M2 does not answer in 5 seconds, the job runs on the M4 and the output says so.
- **Trust:** a result from the M2 can guide work. It never replaces the test run inside `land`, which stays on the landing machine.

macOS-only behaviour (bash 3.2, `launchctl`, BSD tools) cannot be tested in a Linux container. Those tests stay on the M4. CI already runs the Python suites on Linux, so they are the first candidates.

## Continuation: any node can leave (operator, 2026-12-12)

Operator: "if we can build up web console ssh access then the chance I travel with m2 will be lower. though laptop is still more powerful then iPad. so job running on every node should consider contiunation". This is a rule for
every job on every node (M2, M4, M5), not only for this runner. Each job type declares one of these before it may run anywhere:

| What happens when its node leaves | Job types |
|---|---|
| **Run again elsewhere, automatically.** Nothing to save: the input is a commit and a patch | test runs, mutants, lint, reviews |
| **Resume from the last pushed checkpoint, or restart from its frozen spec.** The coordinator decides and records it | builds by a worker |
| **Never repeated automatically.** It stops and asks the operator | landing, promotes, anything that changes a cluster or the sandbox |

A job that has declared nothing may not run on a node that can leave. A lost job is always reported as lost, never as passed and never silently. The scratch files, waits and timers of a coordinator session are part of this: today
they exist only on the M4 and end with the session.

For this runner it means: the M4 keeps the input until the result is back, and a job whose M2 stops answering is run again on the M4, once.

The web console lowers how often the M2 travels. It does not remove the need: a Mac at home can still sleep, lose power or lose its network.

## Not proven yet

- The M4 could not reach the M2 on 2026-12-12 (connection timed out; the operator was away). It could on 2026-12-14 from home. Both cases must work.
- That the Hermes suite passes in a container with no network, a non-root user and 2 GB. It passes on GitHub's Linux runners, which have network.
- How much heat this saves. Measure the M4's load during one mutant run with and without the M2.
- Whether a forced command or a separate account is needed on the M2, so that the M4's key can only submit a test job.

## Policy answers (operator, 2026-12-14)

1. May the M2 run AI-written tests at all? "yes". Asked as: only inside the sealed container.
2. Should the M4 only be allowed to send test jobs to the M2, with its own key? "sounds good to me". It limits the key used for tests, not the operator's own login.
3. May it run while the operator uses the M2? "yes". Asked as: one job at a time, at most 2 processor cores and 2 GB, with a simple off switch.

## Draft Acceptance

```yaml
must:
  - id: M1
    text: a job returns the test output, the exit code and the tested commit and patch hash; when the M2 is unreachable or refuses, the same job runs on the M4 and says so
  - id: M2
    text: when the M2 leaves in the middle of a job, the job is reported as lost and runs again on the M4, once, from the same commit and patch
must_not:
  - id: N1
    text: a test job can read a file of the M2 user, reach the network, see the Docker socket, or leave anything behind
  - id: N2
    text: a failed, timed-out or cut-off remote run is reported as passed
  - id: N3
    text: a remote result is accepted by land in place of its own test run
evidence:
  - id: E1
    kind: live
    proves: [M1, M2, N1, N2]
    command: to be written with the spec; a probe job on the M2 that tries to read a planted file, open a connection and leave a file, plus a job killed half way
    intent: "A test job on your M2 tries to read your files, use the network and leave something behind, and each attempt fails. A job that is cut off half way is reported as lost and runs again on your M4, never as passed."
```

Intents are drafts and are not approved.
