# t-rex v0.0.3 (stub) — random-input tests for the code that reads outside data

**Status:** STUB — not specced; first child of t-rex v0.0.3, placed by Claude at the operator's request 2026-12-19 (OOB project, no groom)
**Repo:** `wilddog64/t-rex`, managed from k3d-manager with `bin/k3dm-codex-dispatch --project t-rex`
**Operator words (2026-12-19):** "this might help t-rex as we use Rust" (Google Anneal); "OOB project are not governed by ideas.md. however, you can add this to repo and plan out what release to implment it"
**Depends on:** v0.0.2 merged (`src/wire.rs` exists only on the `v0.0.2` branch)

## Why v0.0.3, and first

v0.0.3 adds SSH panes and agent input, so t-rex starts to handle input from other machines. The tests should exist before
that code does. v0.0.2 is not widened for this. If v0.0.3 becomes the waiting page instead (open question 4 in
`t-rex-waiting-page.md`), this stub stays with the SSH release.

## Idea

`proptest` as a dev-dependency only (1.12.0 on 2026-12-19, MIT OR Apache-2.0, Rust 1.88+), exact pin like the others. It
generates many inputs per rule and shrinks a failure to the smallest example.

| File | Rules to test |
|---|---|
| `src/wire.rs` | write then read returns the same bytes; any byte string gives a frame or a `WireError`, never a panic; a length above `MAX_FRAME` is refused before the body is allocated; every cut-short frame is an error |
| `src/protocol.rs` | `parse` never panics; an accepted document keeps the limits (500 items, unique ids of 1 to 200 characters, progress 0 to 100); `tree_order` returns each item exactly once for any parent links, cycles included |
| `src/sanitize.rs` | the result has no control or invisible character, at most `max` characters and no double space; cleaning twice equals cleaning once |

## Found while writing this (2026-12-19, v0.0.2 at `05324821`)

`clean("a \u{200b} b", 120)` returns two spaces: a removed character resets `in_space`. Same for a removed control
character. Cosmetic, not a security hole: the hidden character itself is removed. Fix it in this child; the rule above is
its red test.

## To settle in the spec

- Runs per rule in CI, so the Ubuntu and macOS jobs stay short; failing examples are committed as fixed cases.
- `cargo deny` accepts the new dev-dependencies (licences and the banned list).
- Planted faults per rule, as in the other children.

## Later: Google Anneal

[google/anneal](https://github.com/google/anneal) checks Lean 4 proofs about Rust code. Read 2026-12-19: alpha
(v0.2.0-alpha.19), its README calls it "not yet a trustworthy oracle for program correctness", and its main target is
`unsafe` code, which t-rex forbids in its own crate.

**When to look again (operator, 2026-12-19: "you can make a note for that. it hard to track their progress"):** at the
start of each t-rex release, Claude runs the command below and adds one line to the table. Worth a real look when a
release is not marked pre-release, or when t-rex needs `unsafe`.

`gh release list -R google/anneal -L 200 --json tagName,isPrerelease,publishedAt -q '[.[]|select(.tagName|startswith("anneal-v"))]|.[0],([.[]|select(.isPrerelease|not)]|.[0])'`

It prints the newest Anneal version, then the newest one that is not a pre-release (empty line: none yet). Other tags
(`ci-engine-*`, `anneal-toolchain-*`) are build files, some of them marked as full releases, so they are left out.

| Checked | Newest full release | Newest pre-release | Decision |
|---|---|---|---|
| 2026-12-19 | none | v0.2.0-alpha.19 (2026-12-16) | wait |
