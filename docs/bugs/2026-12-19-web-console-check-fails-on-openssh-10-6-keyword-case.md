# The web console check calls a correct setup broken on macOS 27.3, and its tests stop every push that runs them

**Status:** VERIFIED — fix `106a6fee0eefa9e17193915623a5e8171463f700`, 2026-12-19 (Claude): whole suite green in bash 5 and bash 3.2 on m4 with OpenSSH 10.6, new test red on the old code, 11 of 11 breaks red
**Fix commit:** 106a6fee0eefa9e17193915623a5e8171463f700
**Priority:** P2 (proposed: the check fails safe; pushes that touch `docs/roadmap.md` or this tool are blocked on m4)
**Severity:** Medium
**Introduced by:** macOS 27.3 update (OpenSSH_10.6p1), 2026-12-17
**Should have been caught by:** none
**Introducing change reviewed:** no
**Branch:** k3d-manager-v1.51.0
**Implementer:** Claude, one-time exception (the push that Luna needs is blocked by this bug)
**Intent approval words:** "approved" (operator, 2026-12-19, to "Do you approve the check (the web console check accepts a correct setup on the updated macOS and still refuses an unsafe one), and me making this one fix myself instead of Luna?"; WK-E1)
**Intent approved:** operator, 2026-12-19
**Prior art:** `docs/bugs/2026-12-18-wcb-capture-c8-sitting-openssh-10-6-readback-and-stale-run-signals.md` (read; same OS update, other tool; its fix did not look for other readers of `sshd -G` and `-T`)

## Facts (m4, 2026-12-19, macOS 27.3, OpenSSH_10.6p1)

- `/usr/sbin/sshd -G` and `-T` print `ListenAddress 127.0.0.1:42722` and `SetEnv ZDOTDIR=…`. Before the update the keywords were in lower case.
- Readers, by `grep -rnE "sshd[\"']? +-[GT]"` over `bin scripts Makefile`:
  - `bin/k3dm-web-console-sshd:166-173` (check C2): finds no `listenaddress` or `setenv` line, so a correct config is `FAIL C2`.
  - `bin/k3dm-web-console-sshd:359-363` (check C8): password login off in the system's sshd is still reported as `WARN C8`.
  - `scripts/tests/bin/web_console_sshd.bats:205-208`, `:1233-1240`: tests 10 and 41 are red. They run the real sshd, on macOS only, so GitHub's Linux runs skip them.
- Both checks fail safe: no wrong setup is reported as good.
- The pre-push gate runs the suite when `docs/roadmap.md` changes (`web_console_sshd.bats:126` names it). Two pushes were refused, after 559 s and 576 s.

## Fix

Keywords of sshd are not case-sensitive, values are. Accept both spellings of the keyword, compare the value exactly.

1. `bin/k3dm-web-console-sshd`, C2 and C8: patterns such as `[Ll]isten[Aa]ddress\ *`, value compared with `${line#* }`. Works in bash 3.2 (`/bin/bash`).
2. Tests 10 and 41: ignore the case of the keyword.
3. New test `C2 and C8 read both keyword spellings of sshd and still refuse wrong values`: a correct setup passes in both spellings; a single wrong, a missing or a repeated ListenAddress or SetEnv is `FAIL C2`; password or keyboard login on is `WARN C8`.

| File | Change |
|---|---|
| `bin/k3dm-web-console-sshd` | 1 |
| `scripts/tests/bin/web_console_sshd.bats` | 2, 3 |

No change to the sshd template, the installer or the pre-push gate.

## Acceptance

```yaml
must:
  - id: M1
    text: A correct console setup passes checks C2 and C8 with both spellings.
must_not:
  - id: N1
    text: A second listen address, an extra SetEnv or an open password login passes, in either spelling.
    red_on_prefix: the new test is red on the old code (M1); for N1, breaks that drop the value comparison or the count are red on it
evidence:
  - id: WK-E1
    proves: [M1, N1]
    kind: offline
    how: "whole suite in bash 5 and bash 3.2 on m4 (real OpenSSH 10.6), new test red on the old code, breaks of each changed line, by Claude"
    intent: "Claude shows with tests that the web console check accepts a correct setup on the updated macOS and still refuses an unsafe one."
interface:
  - "bin/k3dm-web-console-sshd check [--strict]: output unchanged"
```
