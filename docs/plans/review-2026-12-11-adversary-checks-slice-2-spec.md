# Review brief — adversary-checks slice 2 host-posture spec (blind, read-only)

**Status:** READY — 2026-12-11 (Claude)
**Reviewer:** Neon (`gemini-4-neon-medium`), blind: judge the spec against the code it changes, not against any verdict
**Intent approved:** operator, 2026-12-11
Approval given in session ("approved", to the question asking to send the slice 2 laptop-check spec to Neon for a blind review with the intent below).
**Spec:** [`adversary-checks-slice-2-host-posture.md`](adversary-checks-slice-2-host-posture.md)

**Intent:** An independent reviewer confirms the laptop check is safe before a worker builds it: it can only run on the
operator's own listed Macs, reads only its fixed list of files, never reveals a secret, key or user name, never uses
sudo or the network, and says "unknown" rather than "pass" when unsure, with a test that fails if any of these breaks.

## Task

Review the spec read-only against `wilddog64/adversary-checks` branch `slice-2`, identical to `main` (`adversary_checks/scope.py`,
`adversary_checks/cli.py`, `adversary_checks/checks/secret_exposure.py`, `tests/test_scope.py`, `tests/test_cli.py`) and
the parent plan's slice order. Report BLOCKING / SHOULD / NIT findings with the spec section or file:line, and a verdict:
READY TO DISPATCH / READY WITH FIXES / NOT READY.

Check:
- **Host gate:** is LocalHostName a sound identity for "own machine"? Spoofing by renaming a family Mac; whether the gate
  truly runs before every other command; the kind-to-check binding against slice 1's refusal rules.
- **Read scope:** the fixed file list and the `~/.ssh` rule: symlinks, hard links, FIFOs or devices in place of a file,
  TOCTOU between check and open, oversized files, HOME taken from `pwd` versus the environment.
- **Value leakage:** rule matching keeps only rule and count; the OpenSSH 64-character decode really stops before key
  material; error paths and exception text; the auto-login name.
- **Parsing:** captured reply forms, `unknown` on anything else, `defaults` "does not exist" on stderr, netstat IPv4 and
  IPv6 port parsing, PEM variants.
- **Tests and mutants:** each must_not has a mutant caught by its named test and not by an earlier failure; the scratch
  HOME is asserted before use; fakes come from the capture.
- **Scope:** nothing outside the Files table needs to change; no third-party tool on a laptop.

## Files

| File | Use |
|---|---|
| `docs/plans/adversary-checks-slice-2-host-posture.md` | the spec under review |
| `docs/plans/adversary-checks-harness-bootstrap.md` | parent plan, charter rules, slice 1 contract |
| `adversary_checks/scope.py`, `adversary_checks/cli.py` (private repo) | code it changes |
| `adversary_checks/checks/secret_exposure.py`, `tests/test_scope.py`, `tests/test_cli.py` (private repo) | slice 1 patterns and the test it changes |

## What NOT to Do

- Read-only: do not edit any file, commit, or run any command on a real host or the network.
- Report findings only; do not rewrite the spec.
