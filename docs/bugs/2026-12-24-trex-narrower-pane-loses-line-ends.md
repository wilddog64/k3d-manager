# A t-rex pane that gets narrower loses the ends of its lines

**Status:** LIVE-VERIFIED 2026-12-24
**Live evidence:** 2026-12-24 · run trex-f1a-luna · env m4 · scenario RF-E2-split-drag-close · commit ae2f3302 · proves fix
**Evidence file:** [`docs/assets/2026-12-24-trex-wrapped-lines-live-rf-e2.txt`](../assets/2026-12-24-trex-wrapped-lines-live-rf-e2.txt)
**Fix commit:** `ae2f330` (repo `t-rex`, branch `v0.0.2`)
**Priority:** P2
**Severity:** Medium
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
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

## Design notes for the spec (Claude, 2026-12-24, from the source of `vt100` 0.18.1, not proven yet)

- `write_contents_formatted_basic(.., Full(..))` gives all rows with colors, and wrapped rows as one line. A new parser with the new size reads it, which wraps it.
- Do not replace the parser of the pane, because a half read escape sequence would be lost. Replace only its screen: `*parser.screen_mut() = new.screen().clone()`.
- To carry over: input modes (`input_mode_formatted`), attributes (`attributes_formatted`), the cursor as (logical line from the end, offset in it), its visibility and style. The saved cursor cannot be read, so it is lost.
- With a program on the second screen: the way of today. The first screen under it cannot be read, so it still loses its line ends (known limit).
- The prompt: tmux wraps the prompt lines too, and the shell draws again after the size signal. Try it with zsh and powerlevel10k before the spec, as its first prompt line fills the whole width.

## Trial (Claude, 2026-12-24, m4, `vt100` 0.18.1, a recording of zsh with powerlevel10k)

A shell in a terminal of its own, 20 x 120. Its output was recorded around four changes of the width (120, 60, 120, 50, 120), also with a typed line that was not sent.

| Way | Output | Prompt |
|---|---|---|
| today (`set_size`) | cut, stays cut | right |
| wrap all lines again | whole | **broken**: the first prompt line fills the width, falls into pieces, and the shell draws a second one below |
| wrap the output again, cut only the prompt | whole after all four changes | right after each change |

- The prompt, for this rule: the line of the cursor, and the lines directly above it that reach the last 3 columns without a wrap. The shell draws them again after the size signal.
- 10,000 kept lines of about 180 characters: 44 ms in an optimized build.
- `write_contents_formatted_basic` is not enough for the prompt part. `rows_formatted` of a copy that was cut first gives it.
- Known limits: an output line that ends in the last 3 columns directly above a one-line prompt is cut, as today. Older prompts further up are wrapped.
- Not tried yet: bash and a one-line prompt, wide characters at the edge, a program on the second screen, a half read escape sequence, a change of the height, and many changes in a row while a border is dragged (44 ms each is too slow for that: wrap only at the end, or only the picture first).

## Built (t-rex `27ee994`, `4b203e0`, 2026-12-24)

The rule for the prompt became narrower than in the trial: the row above the cursor line belongs to it only if it fills the width and has a line or a prompt symbol at one end. With the rule of the trial, a dragged border
passes the width of the last output line, and that line would be cut. Neon found the first form of this fault in the plan. Open: code review, the restart of the server, the live check RF-E2.
