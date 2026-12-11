# t-rex v0.0.2 child Z — v0.0.1 release review follow-ups

**Status:** LANDED — t-rex@d6ebfd6e (auto: land 2026-12-11; verify pending); rev 1, 2026-12-11 (Claude); intents approved
**Parent:** `docs/plans/t-rex-v0.0.2-panes.md` (child Z; the worker cannot read it: everything needed is inline)
**Source:** Neon blind review of `wilddog64/t-rex#1`, 2026-12-11 (APPROVE WITH FIXES, 0 blocking, 5 SHOULD, 7 NIT)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.2` at `72edd30` (v0.0.1 merged to `main`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2 --network` (cargo needs crates.io)
**Risk:** low (tests, one parse-order change, one length cap, wording and tidy-ups; no new dependency, no new feature)
**Intent approved:** operator, 2026-12-11
Intent approval words: "approved" (reply to the child Z intent E1 sent 2026-12-11).

## Before You Start

Read `src/source.rs` (`run` :43-55, the `.stderr(Stdio::null())` at :51), `src/protocol.rs` (`Document` :4-9, `parse`
:31-53, `display_blocked` :64-75, tests from :76), `src/app.rs` (`apply` :15-27, test :33-69), `src/main.rs`
(`init_fail` :147-157, hint `match` :185-195, `print_snapshot` hint line :288-293, init identity check :110-114),
`src/config.rs` (file recheck :113-126), `src/ui.rs` (:16-17, :22, :91, :97, test :157-158), `tests/once.rs`
(helpers `setup`/`write_source`/`invoke`/`source_config` :2-27, `once_sanitizes_hostile_text` :119-129),
`tests/init.rs` (helpers :8-46, `init_honours_xdg_and_config_flag` :75-127, :234), `tests/static_scan.rs` (banned
words; `Command` is allowed only in `src/source.rs`; avoid the substring `agy`, e.g. "legacy"), `CHANGELOG.md`.
Run cargo with `CARGO_HOME="$TMPDIR/cargo"` and `PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"`.

## Change

### 1. Guard: a source's stderr never reaches the terminal (test only)

`src/source.rs:51` sends the source's stderr to `Stdio::null()`, but no test proves it: changing it to `inherit()`
leaves the suite green while a hostile source could write escape sequences straight to the user's terminal. Add test
Z-1 (below). No production change.

### 2. `once_sanitizes_hostile_text` cannot false-pass (test only)

It checks only that bad bytes are absent, so a run that printed nothing would pass. Add: exit code `Some(0)`, and stdout
contains the printable remnant of the title, `]52;c;Zm9v` (ESC and BEL removed, the rest kept), which proves the item
was rendered.

### 3. `app_keeps_last_good_items_on_error` proves the other source is untouched (test only)

Seed source `"b"` with its own item, `refreshed: Some(5)`, `error: None` before `"a"` errors; after, assert `"b"` still
has that item, `refreshed == Some(5)` and `error == None`.

### 4. Unknown schema is reported as unsupported, not as a parse error (`src/protocol.rs`)

`parse` deserialises the whole v1 `Document` before checking `schema`, so a `t-rex/v2` document whose top level
differs (for example `items` renamed, which the protocol's versioning rule allows) returns `Parse`. Change `parse` to
read only the top-level `schema` first (a private `#[derive(Deserialize)] struct Head { schema: String }`; unknown
fields are ignored): `Head` fails → `Parse`; `schema != "t-rex/v1"` → `UnsupportedSchema`; then deserialise
`Document` and keep every existing check in its current order. The 1 MiB size check stays first.

### 5. Setup hint is not cut short in `--once` (`src/main.rs`)

The hint holds a path cleaned to 200 characters inside a sentence (up to about 272), the TUI shows it with
`clean(hint, 300)` (`src/ui.rs:22`), but `print_snapshot` uses `clean(h, 200)` (`src/main.rs:292`), cutting the end
of the sentence when the path is long. Use 300 there.

### 6. Tidy-ups (Neon nits)

- a. `CHANGELOG.md`: add an `## [Unreleased]` section at the top listing this child's changes; correct the v0.0.1 CI
  line to `cargo fmt --check`, `cargo clippy --all-targets -D warnings`, `cargo test --locked`, `cargo deny check`.
- b. File identity is `(dev, ino)`: compare `dev()` as well as `ino()` in `src/config.rs` (:120-125) and
  `src/main.rs:114`; in `src/config.rs` call `f.metadata()` once and reuse it for `check_perms` and the identity check.
- c. `init_fail` prints `init: cannot create <path>` (no colon, as child D specified); `init: unsafe permissions: <path>`
  keeps its colon.
- d. `src/main.rs:186`: drop the unused `path.is_some()` from the `match` (match on `&resolved` only).
- e. `display_blocked` (no caller yet; the "Needs you" view will use it in a later child) gets unit test Z-5.
- f. `src/ui.rs:16-17`: drop the `"Agents"` / `"Needs you"` first content lines; the block titles (:91, :97) stay.
  `--once` text headings (`src/main.rs:237`, `:271`) are unchanged.
- g. `init_honours_xdg_and_config_flag`: replace `assert!(!xdg.join("a").exists())` with a check that the run with
  `--config` leaves the XDG tree exactly as it was (list every path under `xdg` before and after; equal).

Not taken: adding `within(...)` to `tests/init.rs` tests 3-6 (their paths are built inside the test's own tempdir;
the check adds nothing there).

## Tests (names exact)

| # | Test | File | Proves |
|---|---|---|---|
| Z-1 | `source_stderr_never_reaches_terminal` | `tests/once.rs` | A source that writes `printf '\033]52;c;Zm9v\007\033[2Jstderr-leak\n' >&2` and then a valid one-item document (title `stderr-control`): t-rex exits 0, its stdout and stderr contain no byte `0x1b`, no `0x07` and not `stderr-leak`. Positive control: stdout contains `stderr-control` (the source ran). |
| Z-2 | `once_sanitizes_hostile_text` (extended) | `tests/once.rs` | As today, plus exit `Some(0)` and stdout contains `]52;c;Zm9v`. |
| Z-3 | `app_keeps_last_good_items_on_error` (extended) | `src/app.rs` | As today, plus source `"b"` seeded first and unchanged (item, `refreshed`, `error`) after `"a"` errors. |
| Z-4 | `protocol_v2_reports_unsupported_schema` | `src/protocol.rs` | `{"schema":"t-rex/v2","generated_ts":1,"entries":[]}` → `UnsupportedSchema`. Controls: `{"schema":"t-rex/v1","generated_ts":1,"entries":[]}` → `Parse`; `{"generated_ts":1,"items":[]}` → `Parse`; the existing example still parses. |
| Z-5 | `protocol_display_blocked_maps_values` | `src/protocol.rs` | Each of `permission`, `question`, `auth`, `review`, `other` maps to itself when state is `blocked`; `"bogus"` → `unknown`; `None` → `None`; any value with state `working` → `None`. |
| Z-6 | `once_hint_keeps_long_path` | `tests/once.rs` | `--config` path between 150 and 190 characters (nested dirs in a tempdir, 0700) to a file `{"sources":[]}` (0600): `--once` exits 0 and stdout has a line equal to `No sources configured. Add a source to <full path>.` |
| Z-7 | `init_refuses_unsafe_or_wrong_parent` (extended at :234) | `tests/init.rs` | The `cannot create` case's stderr starts with `init: cannot create ` and does not contain `init: cannot create:`. |
| Z-8 | `init_honours_xdg_and_config_flag` (changed) | `tests/init.rs` | Item 6g. An invariant guard: green on 72edd30 too (init never wrote into XDG with `--config`); it replaces a check that looked at the wrong path. |

## Files

| File | Change |
|---|---|
| `src/protocol.rs` | items 4, 6e (tests Z-4, Z-5) |
| `src/main.rs` | items 5, 6b, 6c, 6d |
| `src/config.rs` | item 6b |
| `src/ui.rs` | item 6f |
| `src/app.rs` | test Z-3 only |
| `tests/once.rs` | tests Z-1, Z-2, Z-6 |
| `tests/init.rs` | tests Z-7, Z-8 |
| `CHANGELOG.md` | item 6a |

`src/source.rs` is not changed.

## Rules

- Gates before reporting done, all green: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`,
  `cargo test --locked`, `cargo deny check`.
- Each new or extended test fails on `72edd30` for the reason it names, except Z-1, Z-2, Z-3 (guards: red only under mutants M-a, M-b, M-c) and Z-5, Z-8 (invariants of existing behaviour).
- Commit on `v0.0.2` with a conventional message; push is done by the coordinator at land.

## What NOT to Do

- Do NOT change `src/source.rs` or the source protocol fields; do NOT add a dependency or touch `Cargo.lock` beyond
  what `cargo` rewrites for no new crate (expected: none).
- Do NOT name anything `Command` outside `src/source.rs`, and avoid the substring `agy`.
- Do NOT weaken or delete an existing assertion; extend tests in place.
- Do NOT start child A (panes) work here.

## Definition of Done

All gates green; tests Z-1..Z-8 present with these names; every `must_not` red on pre-fix code or its mutant; worker
reports the gate output and each test's pre-fix result.

## Acceptance

```yaml
must:
  - id: M1
    text: a source's stderr output, including escape sequences, never appears in t-rex's stdout or stderr
  - id: M2
    text: a document whose schema is not t-rex/v1 is reported as unsupported schema even when its top level differs from v1
  - id: M3
    text: the --once setup hint shows the full sentence and path for paths up to 190 characters
must_not:
  - id: N1
    text: the hostile-source tests pass when the source's stderr is inherited or when nothing is rendered
    red_on_prefix: mutant M-a (src/source.rs run's `.stderr(Stdio::null())` after `.stdout(Stdio::piped())` changed to `Stdio::inherit()`) red on Z-1; mutant M-b (print_snapshot's agents-list `t_rex::clean(&item.title, 120)` after `display_state(&item.state),` replaced by `""`) red on Z-2 and green on the pre-change Z-2
  - id: N2
    text: an error from one source changes another source's items, refresh time or error
    red_on_prefix: mutant M-c (top of `apply`: `if result.is_err() { for o in self.sources.iter_mut().filter(|o| o.name != name) { o.items.clear(); o.refreshed = None; } }`) red on Z-3 and green on the pre-change test
  - id: N3
    text: a t-rex/v2 document with a different top level is reported as a parse error
    red_on_prefix: Z-4 red on 72edd30 (returns Parse); mutant M-d (schema check moved back after the full Document deserialise) red on Z-4
  - id: N4
    text: the --once hint is cut at 200 characters
    red_on_prefix: Z-6 red on 72edd30; mutant M-e (cap back to 200 at the print_snapshot hint line) red on Z-6
  - id: N5
    text: init's cannot-create message keeps the extra colon
    red_on_prefix: Z-7 red on 72edd30; mutant M-f (`init_fail`'s `"init: {kind}: {}"` restored for every kind) red on Z-7
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5]
    command: by Claude - on m4 outside the worker sandbox, cargo fmt --check, clippy --all-targets -D warnings, cargo test --locked, cargo deny check; new and extended tests run on 72edd30 (red where named); mutants M-a..M-f applied with count==1 and each red on its named test, files restored; CI green on the pushed v0.0.2 head (Linux)
    intent: "Tests show that a misbehaving source program can never write raw control codes onto your screen, that one broken source never wipes another's results, that a future protocol version gets a clear 'unsupported' message, and that the setup hint is printed in full."
interface:
  - t-rex [--config PATH] [--once] and t-rex init [--config PATH] (unchanged)
  - t-rex/v1 source protocol (unchanged; error for a non-v1 schema is now always UnsupportedSchema)
```

No live evidence: nothing here changes what a user does or sees beyond the hint length and one error message, both
covered offline.

## Review history

- rev 1, 2026-12-11: written from Neon's PR #1 review; small enabling child of the v0.0.2 plan, so no separate spec
  review round (parent plan under Fable review in parallel); goes to the operator for intent approval.
