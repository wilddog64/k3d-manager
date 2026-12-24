# t-rex: the mouse wheel walks through the shell history instead of scrolling

**Status:** LANDED — t-rex `924a5fc` (server) and `29746bc` (client), 2026-12-23; the operator restarted the server and said "scroll works". Two steps of SB-E2 are not confirmed yet: a key goes back to the newest line, and Option with a drag selects text
**Priority:** P2 (proposed; an old command can end up on the prompt, one Enter away; workaround below)
**Introduced by:** pre-existing (t-rex child A2a, the first `attach` screen)
**Should have been caught by:** live check
**Introducing change reviewed:** yes (Neon)
**Waiting on:** live check — since 2026-12-23
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`
**Prior art:** slug search found nothing (`docs/bugs`, `docs/issues`); `make find-similar-docs` was not available in this session. Scroll back itself is planned: `docs/plans/t-rex-v0.0.2-panes.md:149-152`.

## What happens

Operator, 2026-12-23: "within t-rex window, scroll mouse wheel seems to trigger shome key, and rollback line history".

## Cause (proven 2026-12-23)

The operator's window is iTerm2 3.7.10 on the m2, over ssh to the m4. There the advanced setting "Scroll wheel sends arrow keys when in alternate
screen mode" (`AlternateMouseScroll`) is on; the default is off, and it is off on the m4 and m5 (read from the preferences of each Mac).
`src/client/attach.rs:246-250` turns on the alternate screen and no mouse mode, so iTerm2 sends the wheel as Up and Down. t-rex cannot tell these from real arrow keys,
and the shell shows older commands.

A terminal code cannot turn this off: iTerm2 checks its own setting first and then mode 1007 (`sources/TerminalView/PTYTextView.m:8633-8643`, tag `v3.7.10`). While
t-rex captures the mouse, iTerm2 sends mouse events and no arrow keys.

## Fix

- **S1** of `docs/plans/t-rex-v0.0.2-child-s-scroll.md`: capture the mouse while the focused pane's program asks for it.
- **S2**: capture it in shell panes too; the wheel scrolls the saved lines. Must: the wheel never sends an arrow key to a shell prompt.

## Workaround

On the m2: iTerm2, Settings, Advanced, "Scroll wheel sends arrow keys when in alternate screen mode": No. It applies to all windows of that Mac.
