# A t-rex pane that gets narrower loses the ends of its lines

**Status:** OPEN
**Priority:** P2
**Severity:** Medium
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Waiting on:** investigation — since 2026-12-24
**Prior art:** exact-slug search only, no match; `make find-similar-docs` could not run (the Keychain is locked on the m4).

## Symptom

Live check SC-E2 (copy), 2026-12-24, t-rex `6aa16ee` on the m4. The operator copied lines that a shell had printed at its start.
Three of them end after exactly 97 characters, and the rest is missing. The pane is 97 columns wide now; a pane over the full window has 196.
The copy itself is right: it sends what the pane holds.

## Cause

`src/server/session.rs` calls `set_size` of the `vt100` crate (0.18.1) when a pane changes its size. For a smaller width that crate
cuts each row **of the picture** (`grid.rs`, `set_size`: `for row in &mut self.rows`; `row.rs`, `resize`: `self.truncate(len)`), and it does not wrap the row again.
The cut text is gone, also after the pane gets wide again. Rows that have already left the picture (`scrollback.rows`) are not changed and keep their length.

Repeated 2026-12-24 on the m4 with `vt100` 0.18.1 alone: 6 lines of 28 characters on a screen of 4 x 30, then width 12, then 30 again.
The 3 lines in the picture have 12 characters after that, also at width 30. The 3 lines above the picture still have all 28.
That the operator's pane was wide when the lines were printed is a conclusion from the widths.

## Effect

Each split to the side, each border move and each smaller window can cut the lines that are in the picture at that moment. Programs that draw their own screen (Claude Code, vim)
draw again and are not affected. Shell output is affected.

## Fix direction

Keep the full text of a row: wrap again on a new width (as tmux does), or keep the cut part and show it again when the pane gets wider.
The crate has no function for either. It can write all its rows with colors as text (`BasicFormattedCaptureRange::Full`, `capture.rs`), so a new
parser with the new width can read them again, which wraps them. To prove first: cursor, saved cursor, modes, a program with its own screen (no change
there), 10,000 kept lines in an acceptable time, and how zsh with powerlevel10k draws its prompt after it.
First a red test: print 150 characters at width 196, change to 97, copy, and expect all 150. Target release: t-rex v0.0.2 (operator, 2026-12-24: "yes").
