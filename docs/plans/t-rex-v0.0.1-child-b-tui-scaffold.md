# t-rex v0.0.1 child B — Rust scaffold, gates and the read-only two-pane TUI

**Status:** DRAFT — rev 1, 2026-12-10 (Claude); not reviewed; no intents
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (the worker cannot read it: the contract is inline below)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.1` cut from `main` (`9ba6e26`, README only)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.1 --network` (cargo needs crates.io)
**Depends on:** child A landed (`open --json`); Claude replaces `tests/fixtures/open.json` with a real capture before dispatch
**Risk:** medium (new codebase; parses text from other programs and draws it in a terminal)

## Before You Start

The repo holds only `README.md` and `.gitattributes`. Read both. Rust toolchain: install nothing yourself; the pinned
version in `rust-toolchain.toml` is set by the coordinator (see Proof owed).

## Goal

A binary `t-rex` that shows, in one terminal, (1) every open agent dispatch across projects and (2) the operator's
"waiting on you" list, refreshed on a timer. Read-only: it only runs two fixed local commands and reads their JSON
output. It opens no network socket, writes no file outside its own stderr, and has no action keys besides quit and
manual refresh.

## Input contract (inline; from k3d-manager)

The k3d-manager checkout path comes from `--k3dm PATH`, else env `T_REX_K3DM`, else `~/src/gitrepo/personal/k3d-manager`.

**Source 1, dispatches:** argv `[<k3dm>/bin/k3dm-codex-dispatch, open, --json]`. Stdout is one line: a JSON array of
objects with exactly these keys: `version` (string), `slug` (string), `project` (string), `role` (string, `""` or
`review`), `agent` (string), `age_days` (integer), `last_event` (string), `started_ts` (integer). Exit 0. Example:
`[{"version":"v0.0.21","slug":"tsd-v0021h-readme","project":"tw-stock-demo","role":"","agent":"codex","age_days":0,"last_event":"start","started_ts":1797000000}]`

**Source 2, waiting:** argv `[<k3dm>/bin/k3dm-waiting, --json]`. Stdout: a JSON array of objects. Every object has
`source` (string: `ci`, `dispatches` or `prs`) and `status` (string); most have `action` (string, the one-line next
step). Other keys vary by source (`branch`, `sha`, `checks`, `url`, `slug`, `version`, `error`); ignore unknown keys.
Real capture (m4, 2026-12-10T15:52Z, k3d-manager v1.50.0) for `tests/fixtures/waiting.json`:
`[{"source":"ci","status":"waiting","branch":"k3d-manager-v1.50.0","sha":"230af94328ec6d4d4540fe1cf8b4792cf059627b","checks":["test (4)","test-python"],"url":"https://github.com/wilddog64/k3d-manager/actions/runs/48584818647/job/149288223107","action":"fix red CI on k3d-manager-v1.50.0 @230af943: test (4), test-python"}]`
A source failure row looks like `{"source":"prs","status":"unknown","error":"CalledProcessError","action":"unknown prs: CalledProcessError"}`.

Both outputs are **untrusted text**: they contain slugs, branch names and messages written by agents and other people.

## Design

Crate layout (one binary crate):
- `src/sanitize.rs` — `clean(s: &str, max: usize) -> String`: drop every char in C0 (`\u{0}`-`\u{1f}`), DEL
  (`\u{7f}`) and C1 (`\u{80}`-`\u{9f}`) controls, which removes ESC and so every escape sequence; then truncate to `max`
  chars (default 120) appending `…` when cut. Every string shown on screen passes through it.
- `src/source.rs` — `run(argv: &[OsString], timeout: Duration, max_bytes: usize) -> Result<Vec<u8>, SourceError>`:
  `std::process::Command` with the fixed argv (never a shell, never string-built commands), stdin null, stdout piped,
  stderr discarded, killed after `timeout` (5 s); output over `max_bytes` (1 MiB) is an error. Non-zero exit is an
  error. `SourceError` variants: `Spawn`, `Timeout`, `ExitStatus(i32)`, `TooLarge`, `Parse`.
- `src/model.rs` — serde structs `OpenRow` (the eight keys, all required) and `WaitingRow` (`source`, `status`
  required; `action`, `slug`, `version`, `branch` optional; unknown keys ignored). Parsing failure is `Parse`, never a
  panic.
- `src/ui.rs` — ratatui layout: top pane "Agents" (table: project, version, slug, agent, role, age, last event; review
  rows dimmed), bottom pane "Waiting on you" (one line per row: source, status, action), status line (last refresh time
  per source, or that source's error kind in red, e.g. `dispatches: timeout`). A failing source keeps its last good rows
  and shows the error; it never clears the other pane.
- `src/main.rs` — args: `--k3dm PATH`, `--interval-dispatch SECS` (default 5, 2..=60), `--interval-waiting SECS`
  (default 60, 30..=600), `--once`. Keys: `q`/`Esc` quit, `r` refresh both now. Restores the terminal on exit and on
  panic. `--once` prints a plain-text snapshot of both panes to stdout (sanitized, no colours, no terminal setup) and
  exits 0, or 1 when every source failed.

Dependencies (exact versions pinned in `Cargo.lock`, committed): `ratatui`, `crossterm`, `serde` (derive),
`serde_json`. Nothing else at runtime; dev-only crates allowed for tests. No async runtime, no HTTP or socket crate.

## Gates and CI

- `rust-toolchain.toml`: `channel = "<pinned version>"`, components `rustfmt`, `clippy`.
- `deny.toml`: advisories deny; licenses allow MIT, Apache-2.0, Unicode-3.0, BSD-2/3-Clause, Zlib, ISC; bans: deny
  `reqwest`, `hyper`, `tokio`, `openssl`, `native-tls`, `ureq`, `curl`; sources: crates.io only.
- `.github/workflows/ci.yml`: on push and pull_request; `permissions: contents: read`; one `ubuntu-latest` job and one
  `macos-14` job: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --locked`; one
  `cargo deny check` step via `EmbarkStudios/cargo-deny-action@v2`. Actions pinned to tags (`actions/checkout@v4`).
- `.gitignore`: `/target`.

## Tests (names exact; `cargo test`)

Unit tests in each module plus `tests/` integration tests with fixtures `tests/fixtures/open.json`,
`tests/fixtures/waiting.json` (the captures above) and stub scripts written into a temp dir per test.
1. `sanitize_strips_escape_sequences` — input with `\x1b[31m`, `\x1b]0;title\x07`, `\x9b2J`, `\r`, `\n`, `\t`: output
   contains no char below U+0020, no U+007F, no U+0080-U+009F; printable text kept.
2. `sanitize_truncates_long_fields` — 500-char input → 120 chars ending in `…`.
3. `model_parses_open_fixture` and `model_parses_waiting_fixture` — fixtures parse; field values match.
4. `model_rejects_open_row_missing_key` — an object without `slug` → `Parse`, no panic.
5. `model_ignores_unknown_waiting_keys` — extra keys accepted.
6. `source_times_out` — stub that sleeps 30 s, timeout 1 s → `Timeout` within 3 s, child killed.
7. `source_refuses_oversized_output` — stub printing 2 MiB → `TooLarge`.
8. `source_nonzero_exit_is_error` — stub exits 3 → `ExitStatus(3)`.
9. `source_never_uses_a_shell` — stub path containing a space and `;` runs as one argv element (the stub records its
   `$0`); a second file named after the `;` suffix is never created.
10. `once_snapshot_shows_both_panes` — `t-rex --once --k3dm <tmp>` with stub `bin/k3dm-codex-dispatch` and
    `bin/k3dm-waiting` printing the fixtures: stdout contains the slug, project and the CI action text; exit 0.
11. `once_snapshot_sanitizes_hostile_text` — stubs print a slug and action containing `\x1b]52;c;Zm9v\x07` (clipboard
    write) and `\x1b[2J`: stdout contains no ESC byte (0x1b) and no BEL (0x07).
12. `once_snapshot_survives_one_failed_source` — dispatch stub exits 1, waiting stub prints the fixture: waiting rows
    shown, status shows `dispatches: exit 1`, exit 0; both failing → exit 1.
13. `ui_renders_with_test_backend` — ratatui `TestBackend` 100x30 renders both pane titles and one row each from the
    fixtures.
14. `static_no_network_or_shell` — a test that reads `src/**/*.rs` and asserts no `std::net`, `TcpStream`,
    `UdpSocket`, `"sh"`, `"bash"`, `"-c"` and no `Command::new` outside `source.rs`.

## Files

All new in the t-rex repo: `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `deny.toml`, `.gitignore`,
`.github/workflows/ci.yml`, `src/main.rs`, `src/sanitize.rs`, `src/source.rs`, `src/model.rs`, `src/ui.rs`,
`tests/fixtures/open.json`, `tests/fixtures/waiting.json`, `tests/snapshot.rs`, `tests/source.rs`; `README.md` gains a
"Run" section (build, `t-rex --once`, keys) without host names or addresses.

## Proof owed before dispatch

- Rust toolchain: operator installs rustup on m4; Claude records `rustc --version` and pins that exact version in the
  spec and in `rust-toolchain.toml` guidance (host m4, date).
- Crate versions: current releases of ratatui, crossterm, serde, serde_json checked on crates.io at dispatch; recorded
  here; `cargo deny check` clean on them.
- `open --json` real capture replaces the inline example (after child A lands).

## Rules

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --locked`, `cargo deny check` all pass.
- No `unsafe`. No `unwrap()`/`expect()` on data from a source. LF endings.

## What NOT to Do

- Do NOT add network, async, HTTP or socket crates; do NOT call a shell; do NOT build command strings.
- Do NOT add keys or commands that change anything (no land, abandon, promote, open-URL or copy actions).
- Do NOT write files (no config, cache or log files) in v0.0.1.
- Do NOT put host names, IPs, user names or emails in code, README or fixtures beyond the capture given above.
- Do NOT run git add, commit or push; do NOT create a PR; do NOT skip hooks.

## Definition of Done

- [ ] All files above; all four gates pass locally; tests 1-14 present by name and passing.
- [ ] Changes left in the working tree; list every file. (Coordinator's commit message:
      `feat: v0.0.1 read-only two-pane agent and waiting view`.)

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex shows open dispatches across projects and the waiting-on-you rows from the two fixed local commands, refreshing on its timers, and --once prints the same as a plain snapshot
  - id: M2
    text: a failing, slow, oversized or malformed source shows its error kind and keeps the other pane working
  - id: M3
    text: the repo has pinned toolchain and lockfile and four gates (fmt, clippy -D warnings, test --locked, cargo deny) in CI with read-only permissions
must_not:
  - id: N1
    text: any control character or escape sequence from source text reaches the terminal
    red_on_prefix: tests 1, 11 red on a mutant M-a (clean() returns its input unchanged) and M-b (strip only ESC, keep C1 0x9b); the repo has no code before this child, so pre-fix = the empty crate (all tests absent/red)
  - id: N2
    text: t-rex runs a shell, builds a command string, or opens a network socket
    red_on_prefix: tests 9, 14 red on mutants M-c (Command::new("sh").arg("-c")) and M-d (add a std::net::TcpStream use in main.rs)
  - id: N3
    text: a bad source crashes t-rex, hangs it, or blanks the other pane
    red_on_prefix: tests 4, 6, 7, 12 red on mutants M-e (unwrap the parse), M-f (no timeout), M-g (no size cap), M-h (clear both panes on error)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3]
    command: by Claude - on m4 outside the worker sandbox, cargo fmt --check, clippy -D warnings, cargo test --locked, cargo deny check; mutants M-a..M-h applied (count==1) and each red on its named test; CI green on the pushed branch (both OS jobs)
    intent: "Tests on a laptop show that the new t-rex screen lists what each agent is running in every project and what is waiting on you, keeps working when one of its sources fails, never lets text from an agent run control your terminal, and cannot run a shell or reach the network."
  - id: E2
    kind: live
    proves: [M1]
    command: by the operator - in a tmux pane on m4, cargo run --release, then watch a real dispatch appear and a waiting item change; q quits and the terminal is restored
    intent: "You open t-rex in a terminal pane and see your real agent runs and waiting items update by themselves, and quitting leaves your terminal as it was."
interface:
  - binary t-rex with --k3dm, --interval-dispatch, --interval-waiting, --once; keys q, Esc, r
```

## Review history

- rev 1 (Claude, 2026-12-10).
