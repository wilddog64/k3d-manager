# wcb-capture sitting-2/3 fixes — Flash: c14 check and the operator card/how-to

**Status:** spec rev 2, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md` (items 4, 6)
plus the operator-path lessons of sitting 2/3
**Intent approved:** operator, 2026-11-28
**Intent approval words:** "intents approved"
**Review:** rev 1 Fable + Neon blind (both NEEDS FIXES; folded, see Dispositions)
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`
**Agent:** Flash (`agy gemini-3.8-flash-medium`)
**Landing order:** Claude lands this **after** the Luna child (`docs/plans/wcb-fix-luna-kit-flow.md`) and checks every
line that describes kit behaviour against Luna's landed code.

## Context (inlined)

`bin/k3dm-wcb-capture c14-plain` (`_c14_plain`, `:71-78`) runs `sudo …/python3 -IS -c 'open("/dev/tty","w").write("ok\n")'`
with `capture_output=True` and prints `ok appeared: yes|no` from **stdout**. The command writes to `/dev/tty`, never
stdout, so it always says `no` (m4-air 2026-11-28: the operator saw `ok`, the check said `no`). Only the operator can see
whether `ok` reached the terminal. `cli.main` catches `Exception` (`:103-105`), and the e2e test
`test_all_cli_subcommands_use_recording_stubs_and_stay_in_scratch` (`test_wcb_capture_e2e.py:215-219`) calls
`main(['c14-plain'], runner=…)` with no input stub.

Kit behaviour after the Luna child (describe this, not today's): local logins in root-checks (c13, c7) need no Return;
c5-exit finishes by itself; window 2 prints `skipping <round> (<word>)`, `recorded <round> = <word>`, and ignores a
`result` typed before a login reaches sshd unless typed as `result <round> <word>`; root-checks accepts the first host
key itself; rootd survives a refused request (one `refused` line) but still stops on safety failures.

Sitting 2/3 lessons (observed 2026-11-28):
- The browser terminal logs in as the Access identity's email prefix, so the part before `@` must equal the m4 login
  name. The operator uses a Cloudflare One-time PIN identity `<login>@<your-domain>` forwarded by Email Routing (sitting
  1: Email Routing rule `<login>@` → your mailbox; Zero Trust login method One-time PIN; that address in the app
  policy). Always a **Private** Safari tab, choose **One-time PIN**, never GitHub (GitHub → the GitHub email's prefix →
  refused). Never enter a key or password at a fallback prompt.
- Restart (never `down`, it deletes the scratch with the connector token and `terms`): Ctrl-C all three windows,
  `git pull`, `stage` (reuses the token), window 1 with the new line it prints, `browser-up`, window 3 with the line
  it prints.
- Stopping: close all three windows; a window left open burns rounds by the 1 h timeout. To redo a burned round, move
  `<scratch>/browser/result-<round>` (and `sshd-<round>.txt`) aside, then `browser-up`.
- Window 2: type a command only when the card says so: c5-notty (Cloudflare shows "unable to open channel … PermitTTY")
  → `result other`; c4-login2 refused → `result refused`.
- c8 "Access required" = the tunnel route's **Protect with Access** (Networking → Tunnels → tunnel → Routes → edit →
  Additional application settings → Access): team name prefilled, AUD tag from the Access app (paste, press Enter to
  make a chip, Save). c8 (a)/(c) wait for the c8 probe fix.
- C2: a self-hosted app has no disable switch; the only switch is "Allow access through browser-based RDP, SSH, or VNC
  sessions" plus its protocol dropdown; turning it back on needs protocol **SSH**. Replace "switch the app off".
- c9 deletes the app and the tunnel hostname as timed steps — never delete them by hand before c9.
- Sitting 3 needs window 1 (rootd) running; window 3 and the iPad are not needed.
- End: also delete the Email Routing rule(s) and the One-time PIN policy entry.

## Changes

1. `bin/k3dm-wcb-capture` `_c14_plain(runner=subprocess.run, input_fn=input)`: keep the `sudo` command; then ask
   `Did "ok" appear above? [y/n] ` via `input_fn` **before** printing `exit code:`; `EOFError`/`OSError` → `no`; print
   `ok seen by operator: yes|no` (only `y`/`yes`, case-insensitive, is yes) and `exit code: <n>`. `main` passes
   nothing new (default `input`).
2. `docs/howto/web-console-b-captures-card.md` — **replace**, not append:
   - `:13-15` (add GitHub), `:25-28` (GitHub email, "GitHub only") → One-time PIN + Email Routing identity
     `<login>@<your-domain>` (prefix = m4 login), policy includes that address.
   - Remove the `Done 2026-11-28` markers on steps 0, 2, 3 (the app and tunnel were deleted; they are rebuilt next time).
   - `:23,32` real domain and `workers.dev` subdomain → `<your-domain>`, `<account>.workers.dev`; `:32`
     `ssh://localhost:42723` → `ssh://127.0.0.1:42723`.
   - `:62` "switch the app off … `api --after-disable`" → the browser-rendering toggle + protocol SSH.
   - Add: sitting 2 login line; a "Restart / stop" box (restart recipe, stopping, redo a burned round); the window-2
     typing rule; c8 Protect with Access steps; c9 warning; sitting 3 "window 1 running"; End: Email Routing rule +
     One-time PIN policy entry. Keep it to about one page.
3. `docs/howto/web-console-b-captures.md` — the same facts with reasons, replacing `:63-64,169,178,188,193` (GitHub
   login/email, "Try disabling the app"), syncing sitting 1 token permissions with the card (4 Read permissions,
   7-day expiry), replacing `:149-151` (attended start for every profile, old control-key step) and `:228` (C7 text)
   with the post-Luna behaviour, and adding the End items.

## Files

| File | Change |
|---|---|
| `bin/k3dm-wcb-capture` | `_c14_plain` only |
| `scripts/tests/bin/test_wcb_capture_e2e.py` | new `_c14_plain` tests; stub `input` in `test_all_cli_subcommands_use_recording_stubs_and_stay_in_scratch` |
| `docs/howto/web-console-b-captures-card.md` | replacements + lessons |
| `docs/howto/web-console-b-captures.md` | replacements + lessons |

## What NOT to do

No change to any `scripts/lib/wcb_capture/*.py` or other test file (the Luna child owns them). No real email address,
account ID, domain, team name, AUD tag or token in either doc — placeholders only (`<login>`, `<your-domain>`,
`<team>`, `<aud>`, `<account>`).

## Acceptance

```yaml
must:
  - id: C-M1
    text: "c14-plain asks 'Did \"ok\" appear above? [y/n]' before printing 'exit code:', prints 'ok seen by operator: yes' for y/yes and 'no' for anything else, EOF or OSError"
  - id: C-M2
    text: "card and how-to: GitHub login/email lines replaced by One-time PIN <login>@<your-domain> (prefix = m4 login), Private tab, never GitHub, no key/password; Done markers removed; restart (Ctrl-C all three, git pull, stage, window 1, browser-up, window 3) and never down; stop = close windows; redo a burned round; window-2 typing rule (c5-notty result other, c4-login2 result refused); Protect with Access + AUD chip; no app disable switch (browser rendering + protocol SSH); never delete app/tunnel before c9; sitting 3 needs window 1; End deletes Email Routing rule and OTP policy entry; 127.0.0.1:42723"
must_not:
  - id: C-N1
    text: "c14-plain decides 'ok' from captured stdout (red on pre-fix: prints 'ok appeared: no' when the tty shows ok)"
  - id: C-N2
    text: "either doc contains an email address, account ID, real domain, workers.dev subdomain, team name, AUD tag or token (red on pre-fix: card names the real domain)"
evidence:
  - id: C-E1
    proves: [C-M1, C-N1]
    kind: offline
    intent: "Shows the c14 check asks you whether 'ok' appeared, instead of always reporting 'no'."
    how: "pytest scripts/tests/bin/test_wcb_capture_e2e.py: stub runner + input_fn (y → yes, n → no, EOF → no, prompt before 'exit code:'); the all-subcommands test passes with input stubbed; red on pre-fix"
  - id: C-E2
    proves: [C-M2, C-N2]
    kind: offline
    intent: "Shows the card tells you, before the next sitting, exactly how to log in, restart, stop and handle c8/c9, without your personal details."
    how: "Claude reads both docs against the C-M2 list after Luna lands; runs scan.scan_file on both docs with the scratch terms file, plus generic patterns (any email, any non-placeholder *.cloudflareaccess.com, 32/64-hex) — none found; make check-doc-links passes"
interface:
  - "bin/k3dm-wcb-capture subcommand names and other output unchanged"
```

## Dispositions (rev 1 reviews)

Fable: 14 input stub (taken). 15 "line above" (taken: ask before `exit code:`). 16 replace contradicting lines (taken).
17 prefix = login, redo a burned round, c4-login2 refused, window 3 in restart (taken). 18 depends on Luna (taken: land
after Luna; describe post-Luna behaviour). 19 domain and grep needles (taken: placeholders, exemption dropped, scan with
terms file). Neon: 10 literals in spec (taken). 11 input breaks e2e test; files exact (taken). 12 replacements, Done
markers, token permissions, `:62` (taken). 13 window 3, sitting 3 window 1, Email Routing cleanup (taken). 14 prompt
wording, 127.0.0.1 (taken).
