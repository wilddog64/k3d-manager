# t-rex: the mouse wheel walks through the shell history instead of scrolling

**Status:** OPEN — captured 2026-12-23 (seen live by the operator in `t-rex attach`)
**Priority:** P2 (proposed; an old command can end up on the prompt, one Enter away; workaround below)
**Introduced by:** pre-existing (t-rex child A2a, the first `attach` screen)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
**Waiting on:** spec — since 2026-12-23
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Prior art:** slug search found nothing (`docs/bugs`, `docs/issues`); `make find-similar-docs` was not available in this session. Scroll back itself is planned: `docs/plans/t-rex-v0.0.2-panes.md:149-152`.

## What happens

Operator, 2026-12-23: "within t-rex window, scroll mouse wheel seems to trigger shome key, and rollback line history".

## Cause (read in the code at `bf7fcb7`; the terminal's part is not proven yet)

`src/client/attach.rs:246-250` turns on the alternate screen and bracketed paste, and no mouse mode. In the alternate screen many terminals send
the wheel as Up and Down keys ("alternate scroll", private mode 1007). t-rex cannot tell these from real arrow keys, so it
passes them to the pane, and the shell shows older commands.

## Fix options

1. **Small, now:** `attach` sends `ESC[?1007l` at the start and restores the mode at the end (`src/client/terminal.rs` `restore`). The wheel then does nothing.
   **Prove first:** the operator's terminal must obey mode 1007. Side effect: in `less` or `vim` inside a pane the wheel no longer moves the text.
2. **Full, with scroll back (planned after A2d):** `attach` captures the mouse. The wheel scrolls the pane's saved lines. If the program in the pane asks
   for the mouse, it gets the wheel event. If it uses the alternate screen without the mouse, it gets arrow keys, as today.

Proposed: option 2 as a must in the scroll-back spec, with a test "the wheel never sends an arrow key to a shell prompt". Option 1 only if scroll back is late.

## Workaround

iTerm2: Settings, Advanced, search "alternate screen", and set the option that sends arrow keys for the scroll wheel to No. It applies to all windows.
