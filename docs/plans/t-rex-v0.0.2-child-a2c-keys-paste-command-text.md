# t-rex v0.0.2 child A2c: keys arrive whole, a paste is only text, the status row shows the command key

**Status:** SPLIT, rev 2, 2026-12-23. The work, tests and acceptance are in the three parts; do not dispatch this file. Rev 1: `git show 6f5bfeaf:docs/plans/t-rex-v0.0.2-child-a2c-keys-paste-command-text.md`
**Approval:** operator, 2026-12-23: "can you get started to write -trex A2c and have neon/fable review. send asd-ste100 intent back to me after that"
**Parent:** [`t-rex-v0.0.2-panes.md`](t-rex-v0.0.2-panes.md), A2c and "Show the command key". The settings file and the prefix key landed in A2b-3b.

## Parts, in this order

| Part | Spec | New tests |
|---|---|---|
| **A2c-1** whole keys | [`t-rex-v0.0.2-child-a2c1-whole-keys.md`](t-rex-v0.0.2-child-a2c1-whole-keys.md) | 4 |
| **A2c-2** safe paste | [`t-rex-v0.0.2-child-a2c2-safe-paste.md`](t-rex-v0.0.2-child-a2c2-safe-paste.md) | 6 |
| **A2c-3** key text | [`t-rex-v0.0.2-child-a2c3-key-text.md`](t-rex-v0.0.2-child-a2c3-key-text.md) | 4 |

They share files, so one dispatch at a time. Each part lands alone. The three live checks can be done in one session after A2c-3.

## Where this differs from the parent plan

- The parent says to remove each byte `0x9b` from a paste. That byte is part of Chinese characters (`電` is `e9 9b bb`). The parts remove the characters U+001B and U+009B.
- The parent asks for the keypad mode. crossterm cannot tell a keypad digit from a normal digit, so t-rex sends digits.

## Review record

- 2026-12-23, rev 1, Neon: READY WITH FIXES, 5 findings (`docs/reviews/2026-12-23-trex-a2c-r1-neon.md`). Fable, blind: READY WITH FIXES, 6 findings (`docs/reviews/2026-12-23-trex-a2c-r1-fable.md`). Claude checked them against the code. All are taken in, except one: Fable asked for F13 to F20, but crossterm gives F13 for both `ESC[25~` and `ESC[28~`, so they stay unsent and are a known limit.
- Most important: a key in the same batch as a paste could answer a question (Neon); the first test for "a paste is never a command" was green on the old code (Fable).
