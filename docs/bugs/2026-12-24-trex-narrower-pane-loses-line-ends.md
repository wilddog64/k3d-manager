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
The cut text is gone, also after the pane gets wide again. Rows that have already left the picture (`scrollback.rows`) are not changed and keep their length;
whether t-rex shows and copies their full length is not checked yet.

Read from the source. Not repeated yet with a test; that the pane was wide when the lines were printed is a conclusion from the widths.

## Effect

Each split to the side, each border move and each smaller window can cut the lines that are in the picture at that moment. Programs that draw their own screen (Claude Code, vim)
draw again and are not affected. Shell output is affected.

## Fix direction

Keep the full text of a row: wrap again on a new width (as tmux does), or keep the cut part and show it again when the pane gets wider.
First a red test: print 150 characters at width 196, change to 97, copy, and expect all 150. Target release: t-rex v0.0.2 (operator, 2026-12-24: "yes").
