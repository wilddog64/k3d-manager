# wcb-capture sitting-2/3 fixes — Flash: c14 check and the operator card/how-to

**Status:** spec rev 1, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md` (items 4, 6)
plus the operator-path lessons of sitting 2/3
**Intent approved:** pending
**Review:** pending (Fable + Neon blind)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`
**Agent:** Flash (`agy gemini-3.8-flash-medium`)

## Context (inlined)

`bin/k3dm-wcb-capture c14-plain` (`_c14_plain`, `bin/k3dm-wcb-capture:71-78`) runs
`sudo …/python3 -IS -c 'open("/dev/tty","w").write("ok\n")'` with `capture_output=True` and prints
`ok appeared: yes|no` from **stdout**. The command writes to `/dev/tty`, never stdout, so it always says `no`; on m4-air
2026-11-28 the operator saw `ok` on the screen and the check said `no`. The question C14 asks is whether `ok` reached the
terminal, which only the operator can see.

Sitting 2 lessons for the card and how-to (all observed 2026-11-28):
- The browser terminal logs in as the Access identity's email prefix; the operator uses a Cloudflare One-time PIN
  identity `<login>@<domain>` routed by Email Routing. Always a **Private** Safari tab, choose **One-time PIN**, never
  GitHub (GitHub → the Gmail identity → refused). Never enter a key or password at a fallback prompt.
- Restart without `down` (it deletes the scratch with the connector token and `terms`): Ctrl-C windows 1 and 2,
  `git pull`, `stage` (reuses the token), window 1 with the new line it prints, `browser-up`, window 3.
- `browser-up` skips rounds with a result; an old window left open overnight burns rounds by timeout. Close all three
  windows when stopping.
- Window 2 takes typed commands for the *current* round only; type one only when the card says so: c5-notty
  (Cloudflare shows "unable to open channel … PermitTTY"): `result other`.
- c8 "Access required" is the tunnel route's **Protect with Access** (Networking → Tunnels → tunnel → Routes → edit →
  Additional application settings → Access): team name prefilled, AUD tag from the Access app (paste, press Enter to
  make a chip, Save). (a)/(c) wait for the c8 probe fix.
- C2: a self-hosted app has no disable switch; the browser-rendering toggle plus its protocol dropdown (Disabled/SSH)
  is the only switch, and turning it back on needs protocol **SSH**.
- c9 deletes the app and the tunnel hostname as timed steps — never delete them by hand before c9.
- root-checks: answer `yes` to the first host-key prompt (it goes to the kit's scratch `known_hosts`).

## Changes

1. `bin/k3dm-wcb-capture` `_c14_plain`: keep the `sudo` command and `exit code:` line; replace the stdout check with an
   operator question `Did "ok" appear on the line above? [y/n] ` (read with `input`), printing
   `ok seen by operator: yes|no` (anything but `y`/`yes` → `no`). No other subcommand changes.
2. `docs/howto/web-console-b-captures-card.md`: add the sitting-2 lessons above in the card's existing short style
   (sitting 1 identity setup step; sitting 2 login line; a "Restart / stop" box; window-2 typing rule; c8 Protect with
   Access steps; C2 note; c9 warning; sitting 3 host-key note). Keep it to one page.
3. `docs/howto/web-console-b-captures.md`: the same facts in the matching sections, with the reasons.

## Files

| File | Change |
|---|---|
| `bin/k3dm-wcb-capture` | `_c14_plain` only |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | c14 test(s) — find the existing `_c14_plain` test there or in `test_wcb_capture_data.py` and update it |
| `docs/howto/web-console-b-captures-card.md` | lessons |
| `docs/howto/web-console-b-captures.md` | lessons |

## What NOT to do

No change to any `scripts/lib/wcb_capture/*.py` (a parallel Luna child owns them). Do not describe c5-exit as needing
a typed `result` (the Luna child fixes it). Never put a real email address, account ID, team name, AUD tag or token in the docs (the domain the card already names may stay) —
use `<login>@<domain>`, `<team>`, `<aud>`.

## Acceptance

```yaml
must:
  - id: C-M1
    text: "c14-plain asks 'Did \"ok\" appear on the line above? [y/n]' and prints 'ok seen by operator: yes' for y/yes and 'no' otherwise; 'exit code:' line unchanged"
  - id: C-M2
    text: "card and how-to state: Private tab + One-time PIN with <login>@<domain>, never GitHub; restart without down; close windows when stopping; type in window 2 only when told; Protect with Access + AUD chip steps; no app disable switch (browser rendering + protocol SSH); never delete app/tunnel before c9; root-checks host-key yes"
must_not:
  - id: C-N1
    text: "c14-plain decides 'ok' from captured stdout (red on pre-fix: prints 'ok appeared: no' when the tty shows ok)"
  - id: C-N2
    text: "the docs contain a real email address, account ID, team name, AUD tag or token"
evidence:
  - id: C-E1
    proves: [C-M1, C-N1]
    kind: offline
    intent: "Shows the c14 check asks you whether 'ok' appeared, instead of always reporting 'no'."
    how: "pytest on the c14 test with a stub runner and stubbed input (y → yes, n → no, empty → no); red on pre-fix"
  - id: C-E2
    proves: [C-M2, C-N2]
    kind: offline
    intent: "Shows the card tells you, before the next sitting, exactly how to log in, restart and handle c8/c9, without your personal details."
    how: "Claude reads both docs against the C-M2 list; grep for '@gmail', 'cliang@', 'raspy', and 32/64-hex strings finds none (the domain already in the card may stay); make check-doc-links passes"
interface:
  - "bin/k3dm-wcb-capture subcommand names and other output unchanged"
```
