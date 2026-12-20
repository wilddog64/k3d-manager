# adversary-checks: `host-posture` cannot read two items on macOS 27

**Status:** LIVE-VERIFIED — 2026-12-20: all eleven items read on m4, m5 and m2; of 30 reported ports 29 answer a connection test from outside, one (Apple's `sharingd` on m2) is listed by macOS but refuses. adversary-checks@a31a8d8 on `v0.1.0` (Luna, 2 correction rounds; Claude: 175 tests, 31 of 31 deliberate breaks noticed)
**Fix commit:** a31a8d8749e6f8cfb90e0c9cd679eeff32c7cbc8 (adversary-checks)
**Live evidence:** 2026-12-20 · run adc-host-posture-three-macs-20261220 · env macs-m4-m5-m2 · scenario host-posture-and-outside-port-test · commit a31a8d8 · proves fix
**Live evidence detail:** private, `results/2026-12-20-hp-e2-live.txt` in adversary-checks on m4
**Accepted exception (HP-E2):** "Accept" (operator, 2026-12-20, tapped on a question card that named the one port that is listed but refuses)
**Priority:** P2 (degraded: two of eleven items say `unknown`; nothing is wrongly reported as fine)
**Severity:** Medium
**Introduced by:** macOS 27 (the check was built against captures from macOS 26.5)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (both)
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Approve both" (operator, 2026-12-20, tapped on a question card that held both intents in full: "Do you approve these two statements, so Luna can fix the Mac security check for macOS 27?")
**Repo:** `wilddog64/adversary-checks` (private), branch `v0.1.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks --branch v0.1.0`; **Verifier:** Claude
**Review:** Neon, READY WITH FIXES, 3 blocking, 4 others; all seven folded in (`docs/reviews/2026-12-20-adc-host-posture-macos-27-neon.md`)
**Prior art:** `docs/bugs/2026-12-12-adversary-checks-listen-ports-counts-loopback-listeners.md` (list of slugs read; find-similar-docs has no credential on m4) — same item, other cause: there the rows were judged wrongly, here there are no rows

## Facts

Read-only, macOS 27.3 (26C62), arm64, 2026-12-20, by Claude, started from a Claude session:

| Item | macOS 26.5.2 | macOS 27.3 |
|---|---|---|
| `listen-ports` | `netstat -an -p tcp` lists the connections | rc 0, no output and no error, also with an empty environment; `-f inet` and `-anv` show no TCP rows either; `netstat -an` and `-i` still show other parts |
| `auto-login` | `defaults read ... autoLoginUser` without the key: time stamp, then "The domain/default pair of (...) does not exist" | one line: `Error: Could not find key 'autoLoginUser' in domain 'com.apple.loginwindow'.`, rc 1 |

The strict reply rules worked: an answer nobody has captured is `unknown`, never `pass`.

Answers to the open points, same day:

- Not the place it is started from: the operator ran `/usr/sbin/netstat -an -p tcp | wc -l` in an ordinary Terminal on a second Mac with 27.3: 0 lines.
  All three Macs of the operator run macOS 27, so nothing for macOS 26 has to keep working except where it costs nothing.
- `lsof -nP -iTCP -sTCP:LISTEN` without sudo shows only the user's own programs: no SSH, no Screen Sharing. Not usable.
- `/usr/bin/nettop -m tcp -L 1 -n -x -J state` without sudo shows every listener, with rc 0, nothing on the error output, at once, also with only
  `LC_ALL=C` in the environment. Compared with a connection test of all 65,535 ports on two of the Mac's own addresses: every port that answered is in
  the list as reachable from outside, and nothing more than one port that answers on one address only.

Format of the reply, bytes as captured (addresses replaced by documentation ones):

```
,state,
launchd.1,,
tcp6 *.22<->*.*,Listen,
tcp4 *:22<->*:*,Listen,
tcp6 ::1.8021<->*.*,Listen,
tcp4 127.0.0.1:443<->*:*,Listen,
AirPlay Receive.2958,,
tcp4 *:7000<->*:*,Listen,
ssh.26227,,
tcp4 192.0.2.7:49500<->198.51.100.9:22,Established,
tcp6 2001:db8::7.49501<->2001:db8::9.443,SynSent,
```

First line `,state,`; a line per program, `<name>.<process id>,,` (names may hold spaces); then its connections. `tcp4` writes `address:port`, `tcp6` writes
`address.port`. The output ends with a line end. Measured on m4 over 45 s, 685 replies: every line has one of the forms
in Fix 2; all began with `,state,`, ended with a line end and had code 0. States seen: `Listen`, `Established`, `SynSent`, `SynReceived`, `CloseWait`, `FinWait1`,
`FinWait2`, `Closed`, `TimeWait`. No line had an empty state. Link-local addresses carry a zone (`%en0`, `%awdl0`, `%utun4`).

The update switches: when the operator switched "Install system data files and security updates" on in System Settings (27.3), `ConfigDataInstall` and
`CriticalUpdateInstall` went from 0 to 1. So these keys still follow the switches on macOS 27.

## Fix

In `adversary_checks/checks/host_posture.py`:

1. `BINS`: `netstat` goes, `"nettop": "/usr/bin/nettop"` comes. `_listen` calls it with exactly `-m tcp -L 1 -n -x -J state`.
2. The reply is judged as bytes, whole lines only (`fullmatch`); only the local side of a `Listen` line is decoded, as ASCII, because program names may hold other bytes.
   - After splitting at line ends the last part is empty, the first line is `,state,`, and `,state,` occurs once. If not, the item is `unknown` at once, before any
     line is looked at.
   - Every line between them is one of these, otherwise it is malformed (also an empty one):
     - a connection: `(tcp4|tcp6|tcp46) (LOCAL)<->(REMOTE),(STATE),` with LOCAL and REMOTE of `[A-Za-z0-9.:*%_-]+` and STATE of `[A-Za-z0-9]+`. So two lines that
       ran into one never count as one connection;
     - a socket without any address: exactly `*:*<->*:*` or `*.*<->*.*` with an empty state;
     - a program: at least one byte, `.`, digits, `,,`, not beginning with `tcp4 `, `tcp6 ` or `tcp46 `.
3. Only the state `Listen` is judged. The local port is what follows the last `:` for `tcp4` and the last `.` for `tcp6`; for `tcp46` the last of either.
   It has 1 to 5 digits and lies in 1..65535. The remote side of a listener is `*:*` or `*.*`. Anything else is malformed. The address goes through `_bind_kind`, which stays as it is.
4. Result, as today: an exposed port that is not allowed is `fail` with the sorted ports, also beside malformed lines; otherwise malformed is `unknown`. New:
   **a reply without a single `Listen` line is `unknown`**, so an emptied or renamed list can never be `pass`. A code other than 0, or anything on the error output, is `unknown`.
   No program name and no address appears in a result.
5. `auto-login`: `pass` also for exactly `Error: Could not find key 'autoLoginUser' in domain 'com.apple.loginwindow'.` and a line end on the error output, with code 1
   and nothing on the normal output. The old reply stays accepted. Nothing else changes.
6. Remove what only `netstat` needed.

In `tests/captures/macos-27.3-host-posture.md` (new): the two replies above, "read-only, no sudo, m4-air, macOS 27.3, 2026-12-20, by Claude".

## Files

| File | Change |
|---|---|
| `adversary_checks/checks/host_posture.py` | 1 to 6 |
| `tests/test_host_posture.py` | fixtures moved to `nettop`, tests below |
| `tests/captures/macos-27.3-host-posture.md` | new |

## Tests (`tests/test_host_posture.py`)

The landed tests that feed `netstat` (`test_listen_row_with_unexpected_shape_is_unknown`, `test_listen_ports_parsing`, the helper `_listen_rows` with its five tests, the
default replies) feed `nettop` instead. Every case keeps its meaning and its expected
status; no case is dropped. One exception: `netstat` padded its lines, so `LISTEN` with spaces behind it was `fail`; with `nettop` that line is malformed and the case
becomes `unknown` (test 6), and a plain `*:9999` is the `fail` control. `_listen_rows` takes the whole local side as text (`127.0.0.1:23001`, `::1.23003`) and the family
from its caller, so `address23401` without any separator stays a case. New:

| # | Name | Asserts |
|---|---|---|
| 1 | `test_nettop_captured_reply` | the captured reply above: `fail` with ports 22 and 7000; the same with both allowed: `pass`; no program name and no address in the item |
| 2 | `test_nettop_without_listeners_is_unknown` | `unknown`: empty reply with code 0 (what `netstat` does today); only `,state,`; header and `Established` lines only; `Listen` written `LISTEN` everywhere; a good loopback reply with code 1, and with code 0 and a text on the error output. Control: that loopback reply with code 0 and no error output is `pass` |
| 3 | `test_nettop_program_names` | names with spaces, dots, a comma, `<->`, and `tcp4 *` as the beginning of a name: the last is `unknown`, the others change nothing; a listener of such a program is still found |
| 4 | `test_nettop_families` | `tcp4 192.0.2.1:8080`, `tcp6 2001:db8::1.8080`, `tcp6 fe80::1%en0.8080`, `tcp46 *.8080`: each `fail` with 8080; `tcp4 127.0.0.1.8080` and `tcp6 ::1:8080` (wrong mark for the family): not `pass` |
| 5 | `test_auto_login_reply_of_macos_27` | exact reply: `pass`; other key, other domain, one byte more, on the normal output, code 0: `unknown` |
| 6 | `test_nettop_lines_must_be_whole` | each with a loopback listener beside it, each `unknown`: `tcp4 *:8080<->*:*,Listen,tcp4 192.0.2.1:50000<->198.51.100.1:443,Established,` on one line; an empty line in the middle; two line ends at the end; no line end at the end; `,state,` twice; `,state,` as the second line; a space after `Listen,`; an empty state with a port (`tcp4 *:8080<->*:*,,`). Not malformed: `tcp4 *:*<->*:*,,`, a program name with the bytes `\xc3\xa9`, a state `FinWait2` |
| 7 | `test_exact_nettop_call` | the ledger holds one call with exactly `["-m","tcp","-L","1","-n","-x","-J","state"]`; `BINS` has no `netstat` |

## Mutants (Claude)

No `Listen` line counted as `pass`; malformed lines ignored; the header not asked for; a second header accepted; the missing last line end accepted; empty lines skipped; LOCAL allowed to hold `,` and `<->`; an empty state accepted with a port; the state compared without regard to
letter case; the error output ignored; the code ignored; `tcp6` left out; `tcp46` left out; port 0 accepted; the remote side not looked at; a program line that begins like a connection accepted; the new login reply matched only at its beginning; the new login reply accepted with code 0.

## Rules

1. Standard library only. Change only the files above. Leave the changes uncommitted.
2. Where a landed assertion line changes because its input changes, the new line carries `# agent-audit: allow assert-removed nettop replaces netstat`.
3. Run `python3 -I -m unittest discover -s tests -t .`, paste the last lines, name the seven tests one by one: done or not done.

## What NOT to do

- No `sudo`, no connection to any port, no `lsof`. Do not make a status milder. Do not touch the other checks or `targets.toml`.
- No pull request, no `--no-verify`, nothing in k3d-manager.

## Contract readers

- `BINS["netstat"]`: `adversary_checks/checks/host_posture.py:20` and `:243`, `tests/test_host_posture.py` (fixtures). No other reader (grep over `adversary_checks`, `tests`, `bin`, `README.md`, `TOOLS.md`, `CHARTER.md`).
- Result items `listen-ports` and `auto-login`: names, severity and the form of the detail stay.

## Acceptance

```yaml
must:
  - id: M1
    text: On macOS 27 the check lists every TCP port of the Mac that is reachable from outside and not allowed, also those of system services, without sudo.
  - id: M2
    text: A Mac without automatic login passes that item on macOS 27.
must_not:
  - id: N1
    text: An empty, cut or unknown reply is reported as pass.
    red_on_prefix: the captured reply gives unknown on the landed code; mutant "no Listen line counted as pass"
  - id: N2
    text: A program name or an address from the reply appears in a result.
    red_on_prefix: mutant that puts the line into the detail
evidence:
  - id: HP-E1
    proves: [M1, M2, N1, N2]
    kind: offline
    how: "the seven tests and the moved ones, the mutants above, full suite, by Claude on m4"
    intent: "With recorded replies of macOS 27, the Mac check finds every open port that others can reach, and an empty or unknown reply never counts as fine."
  - id: HP-E2
    proves: [M1, M2]
    kind: live
    how: "one run on each of m4, m2 and m5; on m4 compared with a connection test of its own ports"
    intent: "On your three Macs the check reads all eleven items again, and the open ports it names are the ones that really answer."
interface: []
```
