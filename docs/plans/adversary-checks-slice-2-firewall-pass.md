# adversary-checks slice 2 follow-up: report the firewall as pass when it is on (rev 2)

**Status:** LANDED — adversary-checks@de9aedd3 (auto: land 2026-12-12; verify pending); , 2026-12-12 (Claude); Astra blind review of rev 1 (READY WITH FIXES, 1 blocking / 2 should) folded in; intents approved; DISPATCHED to Luna (slug `adc-slice2-firewall-pass`)
**Intent approval words:** "Yes" (2026-12-12, to "Firewall fix: approve E1 and E2?", both intents shown in full earlier)
**Intent approved:** operator, 2026-12-12
**Waiting on:** fix running
**Project:** OOB, private repo `wilddog64/adversary-checks`, branch `slice-2` (base `b4cd84c`)
**Parent:** [`adversary-checks-slice-2-host-posture.md`](adversary-checks-slice-2-host-posture.md), "Note on the firewall": once
the operator turns it on, Claude captures the enabled reply and a follow-up maps it to pass.
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks`

## Problem

`host-posture` reports `firewall` as `unknown` on a Mac whose firewall is on, because `adversary_checks/checks/host_posture.py:262` knows only the captured disabled reply.

## Proof of external behaviour

`/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate`, 2026-12-12, read-only, on macOS
26.5: rc 0, stdout `Firewall is enabled. (State = 1)`, stderr empty. Recorded in the private capture file. The
block-all form (State = 2) and stealth mode on were not captured.

## Change

`adversary_checks/checks/host_posture.py`, the two lines that read and classify the global state. Old:

```python
        rc,o,e=command("socketfilterfw",["--getglobalstate"]); val=o.decode().strip()
        item("firewall","high","fail" if rc==0 and not e and val=="Firewall is disabled. (State = 0)" else "unknown")
```

New:

```python
        rc,o,e=command("socketfilterfw",["--getglobalstate"])
        item("firewall","high","unknown" if rc!=0 or e else {b"Firewall is disabled. (State = 0)\n":"fail",b"Firewall is enabled. (State = 1)\n":"pass"}.get(o,"unknown"))
```

The raw bytes are compared, newline included, so padded, doubled or undecodable output is `unknown` (the old
`.decode()` raised on a non-UTF-8 byte). `firewall-stealth` does not change: its "on" reply is not captured, so it still reports `fail` or `unknown`.

## Tests (`tests/test_host_posture.py`)

1. `test_firewall_enabled_form_is_pass` - the captured enabled reply gives `firewall` `pass`; control in the same test:
   the disabled reply gives `fail`. Red on `b4cd84c`.
2. `test_firewall_unrecognised_replies_stay_unknown` - subtests, each `unknown`: `Firewall is enabled. (State = 2)`;
   `Firewall is enabled. (State = 1) extra`; the enabled reply with rc 1; the enabled reply with text on stderr; empty
   output; the enabled reply with a leading space, without its newline, and with two newlines; the single byte `0xff`.
   Red on `b4cd84c` (the `0xff` case raises there); the rest guards the new code.
3. Existing `test_firewall_has_no_pass_until_enabled_form_captured` (`:253`): rename to
   `test_firewall_stealth_has_no_pass_until_on_form_captured`, keep only its `firewall-stealth` half.

Total: 93 existing + 2 new = 95.

## Files

| File | Change |
|---|---|
| `adversary_checks/checks/host_posture.py` | the two lines above |
| `tests/test_host_posture.py` | tests 1-3 |

## Contract readers (grep at b4cd84c)

- Item id `firewall`: written only at `host_posture.py:262`; read by `tests/test_host_posture.py:245` (fake reply to item
  map), `:257` (the assertion test 3 removes) and `:483`, `:494` (comments on the default disabled fixture, unchanged).
- Outcome precedence (`fail` over `unknown`) is unchanged; `firewall-stealth` still never passes, so a
  run with every other item passing exits 2, as before.

## Rules

- `python3 -I -m unittest` from the repo root: 95 tests OK; paste the last lines. Apply each mutant, paste the red test,
  restore. No other existing test changes. No credential-shaped literal.

## What NOT to do

- Do not match on a substring or a regular expression; only the two exact captured strings count.
- Do not change `firewall-stealth`, run the real `socketfilterfw`, use sudo, update `memory-bank/`, commit, push, open a PR
  or use `--no-verify`. Do not touch files outside Files.

## Definition of Done

- [ ] The change and tests 1-3 present; 95 tests OK; all three mutants red then restored.
- [ ] Changes left uncommitted; Claude verifies, commits and lands
      (`fix(host-posture): report the enabled firewall as pass`).

## Acceptance

```yaml
must:
  - id: M1
    text: The exact captured enabled reply with rc 0 and empty stderr gives firewall pass; the disabled reply gives fail.
must_not:
  - id: N1
    text: Any other reply (another state number, extra text or whitespace, a missing newline, undecodable bytes, a non-zero rc, stderr output, empty output) gives pass.   # mutants: match with startswith("Firewall is enabled") -> test 2 red; drop the rc and stderr check -> test 2 red; compare o.strip() -> test 2 red
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    intent: "With fake system replies, shows that the check says pass only for the exact message your Macs print with the firewall on, still says fail when it is off, and says unknown for anything it does not recognise, with each sabotaged copy caught by a test."
  - id: E2
    kind: live
    proves: [M1]
    intent: "Claude reruns the read-only host check on m2, m4 and m5, and the firewall line says pass on all three."
```
