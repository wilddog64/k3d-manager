# Fable review: t-rex A2c rev 1 (2026-12-23, blind, read-only; findings shortened by Claude)

Verdict: READY WITH FIXES.

1. KP-N1 has no test that is red on the current code for the forbidden effect: `Event::Paste` is dropped today (`src/client/session.rs:412`), and crossterm makes `Event::Paste` from marks even when the mode is off. Fix: the harness wraps a paste only after it saw `ESC[?2004h`, else it sends it raw; paste `0x02 d` and text.
2. `prefix_ctrl_a` (`tests/attach.rs:1648`) looks for `^A` on the whole screen; the status row would satisfy it. Fix: look in the pane box.
3. Two maximum pastes make 18 inputs for 16 slots; the start mark can be lost and the shell then runs unmarked lines. Fix: say so in the known limits.
4. A terminal without bracketed paste still sends keys; `single` is made from keys only (`src/client/attach.rs:389`), so `[y, paste]` answers a question. Fix: a batch with a paste is never `single`.
5. F13 to F20 are not sent; Ctrl+Alt+H/J/K/L moves the focus (`src/client/keys.rs:130`); crossterm loses `ESC O x`, `ESC [ x` and one Esc of `ESC ESC`.
6. The result table leaves open: no room, Ctrl+Alt names, `X` with one pane, `x` in a batch with a paste.

Checked and fine: facts, keypad, each row of the key table, prefix and questions with Alt, paste with resize and a waiting split, no typed secret in the key text.
