# A worker that writes code runs on the M2

**Status:** DRAFT, 2027-01-02 (Claude). A design to decide on, not a spec
**Asked by:** operator, 2027-01-02: "let's do first step and plan for 2"
**Before it:** [`v1.54.0-remote-test-for-more-projects.md`](v1.54.0-remote-test-for-more-projects.md)
**Security review:** the security lead reads it before a spec is written
**History:** "M2 as the development node" was dropped at the groom of 2026-12-06: 16 GB memory, shared with other programs, and the disk of the M4 is not short. This plan is smaller: one worker, no move of the workplace.

## What is missing today

`codex-dispatch` makes the working copy, starts the worker and lands the result on the M4. All of its records are files on the M4.

## Proposal

The M4 stays the only place that decides: approval, records, checks, landing. The M2 only runs one worker in a closed copy and gives a patch back.

1. The M4 packs the commit and the order, as for the tests.
2. A second restricted key on the M2 starts one program that takes only such an order. The key for the tests gets no new right.
3. The worker runs there as a user of its own, without the operator's files, Keychain or GitHub login.
4. Back come a patch, the last message and the count of tokens. The M4 checks the patch against the files named in the plan, then tests and lands it as today.
5. One worker at a time. It refuses on battery, with little memory, and while tests or an e2e run are at work.

## Questions that decide it

1. **The login of the model.** The worker needs a login of its own on the M2. Whose, how is it taken away, and can the worker read it?
2. **Network.** The tests run without any. A worker must reach its model and nothing else. Which wall does that on macOS?
3. **Memory.** Is 16 GB enough for a worker, its tests and the programs of the operator? Measure first.
4. **The gain.** At most 3 dispatches are open at once, and the checks on the M4 take longer than the workers. Is the M4 really the narrow place? Measure waiting times for two weeks first.

Recommended: start with 3 and 4, which cost nothing, and write a spec only if they say yes.
