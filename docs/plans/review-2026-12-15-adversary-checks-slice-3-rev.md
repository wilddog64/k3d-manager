# Review brief — adversary-checks slice 3 rev 2 and its landed code (blind, read-only)

**Status:** READY — 2026-12-15 (Claude); rerun 2026-12-17 after 14:00 PST read-only (operator "Yes", 2026-12-17)
**Reviewers:** Neon (`gemini-4-neon-medium`) and Fable, each blind: judge the spec and the code, not any verdict. Do not read another review's output, `docs/assets/`, `memory-bank/` or `docs/plans/review-2026-12-13-adversary-checks-slice-3-spec.md`.
**Approval:** operator, 2026-12-15
**Intent approval words:** "can we ge review-adc-slic3-neon started?" and "send it to fable/neon to review and hand over inents to me" (2026-12-15, review run only)
**Intent approved:** operator, 2026-12-15
**Spec:** `docs/plans/adversary-checks-slice-3-outside-in.md` in k3d-manager (rev 2)
**Code:** `/Users/cliang/src/gitrepo/personal/adversary-checks`, branch `slice-3`, commit `1d3836a9` (`git -C ... show 1d3836a9`); base `main` `00e1b44`

**Intent:** An independent reviewer confirms that the built check can only contact a server on the operator's private
list after the provider's approval is recorded, never prints its address, and never reports "safe" when it could not
really look, before the slice-3 pull request and before any live run.

## Task

Review read-only. Report BLOCKING / SHOULD / NIT findings with the spec section or file:line, a concrete failing case and
the smallest fix, then a verdict: READY TO MERGE / READY WITH FIXES / NOT READY.

1. **Code against spec:** does `1d3836a9` do what rev 2 says, section by section (Change 1-5, Files, What NOT to do)?
   Anything built that the spec does not ask for, or asked for and missing?
2. **False safety:** every way a run could end as `pass` although a port is open or was not really tried: lost network,
   a block in the middle, a wrong address, a stale, forged or partial home result, IPv6 missing on a hotspot, running
   out of descriptors, Ctrl-C, an exception in a worker thread.
3. **Scope:** any way to contact an address that is not allowlisted or not approved; the two control addresses are the
   only exception. Is scope checked before `outside_in` is imported?
4. **Leaks:** the address in output, result files, file names, exceptions, tracebacks or the progress line.
5. **Tests and mutants:** do the 23 named tests exist and can each go red; do M1-M13 each turn their named test red; do
   all tests stay on loopback (audit hook)? Judge this by reading the tests and code only: **do not run any test
   suite, pytest, mutant or script** (rerun 2026-12-17: the 2026-12-15 Neon run hung for two days inside a pytest it
   started).
6. **Limits:** 50 new connections a second, 100 at once, 2 s timeout, about 22 minutes per address: true in the code?

## Files

| File | Use |
|---|---|
| `docs/plans/adversary-checks-slice-3-outside-in.md` (k3d-manager) | the spec |
| `adversary_checks/checks/outside_in.py`, `adversary_checks/cli.py`, `adversary_checks/scope.py`, `adversary_checks/model.py` at `1d3836a9` | code under review |
| `tests/test_outside_in.py`, `tests/test_scope.py`, `tests/test_cli.py` at `1d3836a9` | tests under review |
| `CHARTER.md`, `README.md`, `targets.toml` at `1d3836a9` | rules, usage, allowlist example |

## Rules

Read-only: no file edits, commits, checkouts that change the working tree, network calls, name lookups, Keychain, live
hosts. Never run the check against a real server. Never print an environment. Tests only on loopback, one run at a time,
`nice -n 15`.

## Output

A verdict, findings as BLOCKING / SHOULD / NIT with file:line evidence and a concrete fix, and what you checked and
found fine.
