# t-rex v0.0.2 child A2b-1: the server keeps the layout of the panes (rev 1)

**Status:** DRAFT — rev 1, 2026-12-21 (Claude); waits for Neon's blind review, then intents LA-E1, LA-E2
**Parent:** [`t-rex-v0.0.2-child-a2b-split-focus-close.md`](t-rex-v0.0.2-child-a2b-split-focus-close.md) (operator's answers and approved mock-up)
**Depends on:** A2a, LANDED on `v0.0.2` (head `e78e1e1`)
**Repo:** `wilddog64/t-rex` (private), branch `v0.0.2`; the worker leaves its changes uncommitted
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2`; **Verifier:** Claude
**Risk:** low: a pure module and one new message; nothing on the screen changes

## Goal

The operator wants the panes "at the old position" after detach and attach. Today the server knows each pane's number and
size, not which pane is beside which. After this child there is a tested layout module, and the server keeps the last
layout a client sent and gives it back. No client uses it yet (A2b-2 does).

## Facts (t-rex `e78e1e1`, read 2026-12-21)

- `src/server/session.rs:1631` `process_request` handles messages; unknown `t` gives `unknown message`; success of
  `resize`, `input` and `close_pane` gives no reply.
- `src/server/session.rs:1524` `send_list_with` builds `{"t":"panes","panes":[…]}` while it holds the reporter state lock.
- `src/server/session.rs:323` `Engine` lives as long as the server; pane numbers come from `next_id` and are never used
  twice; `PANE_LIMIT` is 64.
- `docs/ui-protocol.md`: unknown JSON keys are ignored; protocol version stays 1.
- serde_json 1.0.157 refuses JSON nested deeper than 128 levels.

## Change

1. **`src/layout.rs`** (new, pure: no input, output, clock or lock). A layout is a tree:
   - `Node::Pane(u32)` or `Node::Split { dir, percent, a, b }`; `dir` is `Right` (`a` left, `b` right) or `Below`
     (`a` above, `b` below); `percent` is the share of `a`, 10..=90.
   - `Layout { tree: Node, focus: u32 }`.
   - JSON: a pane is its number; a split is `{"d":"right"|"below","p":50,"a":…,"b":…}`.
   - `Layout::parse(tree: &Value, focus: &Value) -> Option<Layout>`: `None` for another shape, a missing or unknown
     field, a percent outside 10..=90, a pane number of 0 or above `u32::MAX`, the same pane twice, more than 64 panes,
     or a `focus` that is not in the tree. `to_json(&self) -> (Value, u32)` gives back exactly what `parse` accepts.
   - `rects(&self, area: ratatui::layout::Rect) -> Vec<(u32, Rect)>`: in tree order. `Right`: `a` gets
     `width * percent / 100`, `b` the rest; `Below` the same with the height. When the side is 2 or more, each part gets
     at least 1. No gap, no overlap: the parts fill the area.
   - `can_split(&self, area, pane, dir) -> bool`: `Right` needs a width of at least 24, `Below` a height of at least 10
     (each new box then has at least 10 columns or 3 rows inside its border).
   - `split(&mut self, pane, dir, new)`: the leaf becomes a 50 percent split, `a` the old pane, `b` the new one; focus
     goes to `new`. Unknown `pane`, or `new` already in the tree: no change, returns `false`.
   - `remove(&mut self, pane) -> bool`: the other part of its split takes the whole place. If the pane had the focus, the
     focus goes to the first pane of that other part. The only pane, or an unknown one: no change, `false`.
   - `neighbour(&self, area, from, way) -> Option<u32>` with `way` `Left`, `Down`, `Up`, `Right`: of the panes that touch
     that side and share at least one row (or column), the one that shares the most; equal: the first from the top (or
     left). `None` at the edge.
   - `reconcile(saved: Option<Layout>, alive: &[u32]) -> Option<Layout>`: remove every pane that is not alive; then, in
     ascending order, add each living pane that is missing at the right of everything: a new root `Right` split with
     `percent = 100 * n / (n + 1)`, `n` the panes so far, limited to 10..=90. Focus: the saved one if it lives, else the
     first pane. No living pane: `None`. Pane numbers in `alive` twice count once.
2. **Server.** New message `{"t":"set_layout","tree":…,"focus":N}`. The server parses it with `Layout::parse` and keeps
   it in the engine (one value, replaced each time). Success: no reply. `None`:
   `{"t":"error","msg":"malformed message","re":"set_layout"}`, and the old value stays. The server does **not** check
   that the panes exist: the client calls `reconcile`.
   `panes` replies get `"layout":{"tree":…,"focus":N}` when a layout is kept; without one the reply is byte for byte as
   today. The new lock is taken last, held only to copy the value, and no other lock is taken under it.
3. **Docs.** `docs/ui-protocol.md`: one table row for `set_layout`, the `layout` key of `panes`, and the JSON shape.
   `CHANGELOG.md`: no line (nothing a user can see).

## Landed tests that change

None.

## New tests

`src/layout.rs` unit tests:
1. `parse_accepts_and_gives_back` — one pane; three nested splits; `to_json` equals the input.
2. `parse_refuses` — table: percent 9 and 91; percent missing; `d` `"left"`; pane 0; pane 4294967296; `"1"`; the same
   pane twice; 65 panes; focus not in the tree; an array; `null`. Control in the same table: percent 10 and 90 and
   64 panes are accepted.
3. `rects_fill_the_area` — for a set of trees and areas from 1x1 to 200x60: the sum of the areas equals the whole, no
   two overlap; for sides of 2 or more each part is at least 1.
4. `rects_exact` — 80x23, right 50, then below 50 in the left part: exact rectangles.
5. `split_and_focus`, `split_refuses` (unknown pane; pane already there; tree unchanged).
6. `can_split_limits` — 24 yes, 23 no; 10 yes, 9 no.
7. `remove_gives_place_to_the_other_part` — also with a split as the other part; focus rules; the only pane stays.
8. `neighbour_table` — the picture of the mock-up (left column split in two, one pane on the right): every pane, every
   way; edges give `None`; a neighbour that shares more rows wins; equal gives the top one; a pane that touches only at
   a corner is not a neighbour.
9. `reconcile_table` — dead panes removed; missing ones added at the right in ascending order; both at once; focus dead;
   nothing saved; nobody alive; three panes with nothing saved give columns of about equal width (each within 1 column of 80/3).

`tests/pane.rs` (real server, socket client):
10. `layout_survives_detach` — two panes, `set_layout`, `detach`, a new connection, `list`: the same tree and focus.
11. `list_without_layout_has_no_key` — `panes` reply before any `set_layout` has only the keys `t` and `panes`.
12. `bad_layout_keeps_the_old_one` — good, then bad (percent 5): the error with `re`, `list` shows the good one, and the
    same connection still answers `list`.
13. `layout_of_dead_panes_is_accepted` — a tree with a pane number that never existed is kept.

## Mutants (Claude, one at a time, each must turn a test red)

1. `parse` accepts the same pane twice. 2. `parse` does not check the focus. 3. `remove` drops the whole split.
4. `neighbour` accepts a corner. 5. `reconcile` does not add missing panes. 6. The server stores before it checks.
7. The layout is kept per connection instead of in the engine. 8. `layout: null` is sent when none is kept.

## Files

| File | Change |
|---|---|
| `src/layout.rs` | new |
| `src/lib.rs` | `pub mod layout;` |
| `src/server/session.rs` | the engine field, `set_layout`, the `layout` key |
| `docs/ui-protocol.md` | row, key and shape |
| `tests/pane.rs` | tests 10 to 13 |

## Contract readers

| Contract | Readers and writers today | After |
|---|---|---|
| `panes` reply | writer `src/server/session.rs:1524`; readers `src/client/attach.rs:135`, `tests/pane.rs`, `tests/attach.rs` | a new optional key; readers use `panes` only |
| messages to the server | reader `src/server/session.rs:1631`; writers `src/client/attach.rs`, tests | one new message |

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test` (all) and `cargo deny check` green on m4.
- No new crate, no new feature; `#![forbid(unsafe_code)]` stays. No `unwrap()` on data from a client.
- Report each test name with its result.

## What NOT to do

- Do not change `src/client/`, the viewer, or the protocol version.
- Do not name a socket type or write the word `Command` in `src/layout.rs`.
- Do not save the layout to a file.
- Do not skip hooks, do not open a pull request, do not touch `memory-bank/`. If a step cannot be done as written, stop
  and report which step and why.

## Acceptance

```yaml
must:
  - id: LA-M1
    text: After detach and a new connection, the server gives back the layout and focus that the last client sent.
  - id: LA-M2
    text: From a saved layout and the living panes, the module always gives a layout with exactly the living panes.
must_not:
  - id: LA-N1
    text: A malformed layout replaces the kept one, ends the connection or stops the server. (Mutants 1, 2, 6.)
  - id: LA-N2
    text: The panes reply changes when no layout was ever sent. (Mutant 8.)
evidence:
  - id: LA-E1
    proves: [LA-M1, LA-N1, LA-N2]
    mode: offline
    intent: A test makes two panes and saves their positions. It detaches and connects again. The server returns the same positions. A wrong message does not change them.
  - id: LA-E2
    proves: [LA-M2]
    mode: offline
    intent: A test closes panes and adds panes while nobody is attached. The new picture shows each living pane one time. It shows no closed pane.
interface:
  - "set_layout"
```
