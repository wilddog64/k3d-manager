# t-rex v0.0.1 child B — source protocol t-rex/v1, Rust scaffold, gates and the read-only TUI

**Status:** LANDED — t-rex@b92ed096 (land 2026-12-10); offline_tested (docs/assets/2026-12-10-trex-b-tui-scaffold-verify.txt), CI green; live E2 partial (no dispatch observed changing state yet); rev 3, 2026-12-10 (Claude); Neon r1 and r2 folded in; redesigned around t-rex's own source protocol; intents approved
**Parent:** `docs/plans/t-rex-v0.0.1-live-agent-view.md` (the worker cannot read it: everything needed is inline)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.1` cut from `main` (`9ba6e26`) and pushed before dispatch
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.1 --network` (cargo needs crates.io)
**Risk:** medium (new codebase; executes configured programs and draws their text in a terminal)
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "Approved" (reply to the A, B and C intents sent 2026-12-10)

## Before You Start

The repo holds only `README.md` and `.gitattributes`; read both. Run cargo with `CARGO_HOME="$TMPDIR/cargo"` (the
sandbox cannot write `~/.cargo`) and `PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"`; `rustup`, the pinned
toolchain 1.100.1 (with rustfmt and clippy) and `cargo-deny` are already installed by the operator.

## Goal

t-rex shows, in one terminal, what every agent is doing and what waits on the operator, for **any** agent or
orchestrator. It knows no agent by name: it runs configured **sources**, local programs that print a document in t-rex's
own protocol `t-rex/v1`, and draws their items. v0.0.1 is read-only: no network, no shell, no writes, no action keys
besides quit and refresh.

## The source protocol t-rex/v1 (t-rex owns it; written to `docs/source-protocol.md`)

A source prints exactly one JSON object on stdout and exits 0:
```
{"schema":"t-rex/v1","generated_ts":<int>,"items":[<item>, ...]}
```
Required keys: top level `schema`, `generated_ts` (int), `items` (array); per item `id` (string, 1-200 chars, unique
in the document), `kind` (string), `state` (string), `title` (string). Optional item keys, `null` when absent:
`parent` (string; an item whose parent id is in the same document is drawn under it), `blocked_kind` (string),
`project`, `agent`, `detail` (strings), `since_ts` (int), `progress` (int 0-100).
Values: `kind` is `"run"` or `"attention"`; `state` is `"idle"`, `"working"`, `"done"`, `"blocked"` or `"error"`
(names follow the OSC 7501 Program Status Protocol); `blocked_kind` is `"permission"`, `"question"`, `"auth"`,
`"review"` or `"other"` and is meaningful only when `state` is `"blocked"`.
Reader rules (t-rex side):
- Forward compatible: unknown top-level or item keys are ignored; an unknown `kind` is drawn as `run`; an unknown
  `state` or `blocked_kind` is shown as `unknown`; a `blocked_kind` on a non-blocked item is ignored.
- `schema` other than `t-rex/v1` → `unsupported schema`. A missing required key, a wrong type, an empty, over-long or
  duplicate `id`, `progress` outside 0-100, or more than 500 items → `parse`. A document over 1 MiB → `too large`.
- `parent` is untrusted: a missing parent, a self-reference or a cycle draws the item at top level (the tree walk
  tracks visited ids; never recursion without a visited set).
- All strings are untrusted.
- Versioning: adding optional keys or enum values is a compatible change within `t-rex/v1`; anything else is
  `t-rex/v2`, and t-rex keeps reading v1.

Example (generic names; `docs/source-protocol.md` carries it):
`{"schema":"t-rex/v1","generated_ts":1797000000,"items":[{"id":"dispatch/v0.0.1/trex-b","parent":null,"kind":"run","state":"working","blocked_kind":null,"title":"build step (v0.0.1)","project":"demo","agent":"agent-a","detail":"last heartbeat","since_ts":1797000000,"progress":null},{"id":"dispatch/v0.0.1/trex-b/check","parent":"dispatch/v0.0.1/trex-b","kind":"run","state":"done","blocked_kind":null,"title":"lint","project":"demo","agent":"agent-a","detail":null,"since_ts":null,"progress":100},{"id":"waiting/0","parent":null,"kind":"attention","state":"blocked","blocked_kind":"review","title":"fix red CI on release-branch @230af943: test (4)","project":null,"agent":null,"detail":"ci","since_ts":null,"progress":null}]}`

## Configuration

`--config PATH`, else `$XDG_CONFIG_HOME/t-rex/sources.json`, else `$HOME/.config/t-rex/sources.json` (resolved from
the `HOME` env var; `~` is never expanded by t-rex). Format:
`{"sources":[{"name":"<1-32 chars [A-Za-z0-9._-]>","argv":["/absolute/path", "arg", ...],"interval_secs":10,"timeout_secs":30}]}`
Rules: 1-16 sources, unique names; `argv[0]` absolute; `interval_secs` 2-600 (default 10); `timeout_secs` 1-120
(default 30). An empty `XDG_CONFIG_HOME` counts as unset; a relative `--config` path resolves against the current
directory (an empty parent is `.`).
Permission check (the config decides what runs): the config file and its directory must not be symlinks
(`symlink_metadata`), must be owned by the current user, and must not be group- or world-writable (`mode & 0o022 ==
0`); the file is opened once and checked through `File::metadata()` on that handle, then read from it. The current
uid comes from `current_uid()` in `source.rs`, which runs `/usr/bin/id -u` through the same no-shell runner (std has no
safe `getuid`, and `unsafe` and extra crates are not allowed); the check itself is a pure function
`check_perms(meta, expected_uid)` so tests can pass another uid.
Missing default config: t-rex starts with no sources and says how to add one. A missing `--config` file, an invalid
config or a failed permission check: message on stderr (`config: unsafe permissions`, `config: <field> invalid`,
`config: not found`) and exit 2. t-rex never writes the config.

## Design

Library crate plus binary: `src/lib.rs` (`#![forbid(unsafe_code)]`, re-exports), `src/main.rs`
(`#![forbid(unsafe_code)]`, args and terminal), modules:
- `sanitize.rs` — `clean(s, max) -> String`: first map `\t`, `\n`, `\r` to a space and collapse runs of spaces to
  one (so `\r\n` is one space); then drop every `char::is_control()` char (C0, DEL, C1, so ESC and every escape
  sequence go), bidi controls U+061C, U+200E, U+200F, U+202A-U+202E, U+2066-U+2069, separators U+2028,
  U+2029, invisible/format chars U+00AD, U+034F, U+200B-U+200D, U+2060, U+FEFF, and tags U+E0000-U+E007F; then at
  most `max` chars total (counting `chars()`), the last being `…` when cut (default 120; `max` 0 gives `""`). Every
  displayed string goes through it.
- `source.rs` — `run(argv, timeout, max_bytes) -> Result<Vec<u8>, SourceError>`: `std::process::Command` with the
  fixed argv (no shell, no string-built command), stdin null, stderr discarded, its own process group
  (`CommandExt::process_group(0)`); stdout read on a thread with `.take(max_bytes + 1)` that reports over-size over a
  channel at once. One deadline covers both child exit and stdout EOF (a grandchild holding stdout open cannot outlast
  it); on timeout or over-size the whole group is killed (`/bin/kill -s KILL -- -<pid>` when pid > 0, with stdin,
  stdout and stderr all null so nothing reaches the screen, then `child.kill()`), then reaped and the reader joined. Precedence:
  `Timeout`, then `TooLarge`, then `ExitStatus`. `SourceError` is `Spawn`, `Timeout`, `TooLarge`, `ExitStatus(Option<i32>)`
  (None = killed by a signal), `Parse`, `UnsupportedSchema`. Display strings, exactly: `spawn failed`, `timeout`,
  `too large`, `exit <n>` / `killed by signal`, `parse`, `unsupported schema`; no stderr or parser text is ever shown.
- `protocol.rs` — serde types for t-rex/v1 and validation per the reader rules above.
- `config.rs` — load and validate the config, permission check.
- `app.rs` — state: per source, its last good items, last refresh time, last error. A failed refresh keeps the last good
  items and sets the error; it never touches another source.
- `ui.rs` — ratatui: "Agents" pane (tree: source → project → items of kind `run`, children under parents; state
  coloured, `blocked` highlighted), "Needs you" pane (every item with state `blocked`, or kind `attention`, from all
  sources: source, project, title), status line (per source: last refresh time or its error string). Empty panes say
  `nothing running` / `nothing waiting`.
- Refresh: one `std::thread` per source waits on its own control channel with `recv_timeout(interval)` (messages
  `Refresh`, `Shutdown`), runs `source::run`, parses, and sends the result over `std::sync::mpsc`; the UI thread polls
  keys with a 100 ms timeout, so keys stay instant while a source runs. `r` sends `Refresh` to every source; quit sends
  `Shutdown`, restores the terminal at once and does not wait for a running source. `--once` prints sources in config
  order whatever order they finish in.
- Keys: `q`, `Esc`, `Ctrl+C` quit; `r` refreshes all sources now. The terminal is restored on exit and on panic.
- `--once`: refresh every source once (in parallel, each with its timeout), print a plain sanitized snapshot of both
  panes and the status line to stdout, no terminal setup; exit 0, or 1 when every source failed or there are none.
  Unknown or malformed arguments exit 2 (as do config errors, above).

Dependencies (exact versions in committed `Cargo.lock`): `ratatui`, `crossterm`, `serde` (derive), `serde_json`. No
other runtime crates (times are shown from `SystemTime`, no date crate). Dev-only crates allowed for tests (e.g.
`tempfile`).

## Gates and CI

- `rust-toolchain.toml`: `channel = "1.100.1"`, components `rustfmt`, `clippy`.
- `deny.toml` (cargo-deny v2 schema): `[advisories]` default deny; `[licenses] allow = ["MIT", "Apache-2.0",
  "Unicode-3.0", "BSD-2-Clause", "BSD-3-Clause", "Zlib", "ISC"]`; `[bans] deny = ["reqwest", "hyper", "hyper-util",
  "tokio", "async-std", "smol", "openssl", "native-tls", "rustls", "ureq", "curl", "socket2"]` (not `mio`, which
  crossterm needs); `[sources]` crates.io only.
- `.github/workflows/ci.yml`: push and pull_request; `permissions: contents: read`; one `ubuntu-latest` job: `cargo fmt
  --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test --locked`, `cargo deny check` via
  `EmbarkStudios/cargo-deny-action@v2`; actions pinned to tags (`actions/checkout@v4`). macOS is verified locally on
  m4 (macOS runners cost ten times the minutes on a private repo).
- `.gitignore`: `/target`.

## Tests (names exact; `cargo test`)

Unit tests in modules; integration tests in `tests/` with fixtures and stub sources written into a temp dir per test.
1. `sanitize_strips_controls_and_escapes` — input with `\x1b[31m`, `\x1b]52;c;Zm9v\x07`, `\u{9b}2J`, `\x7f`, `\r`,
   `\n`, `\t`: no char with `is_control()`, text kept, whitespace collapsed to spaces.
2. `sanitize_strips_bidi_invisible_and_tags` — `\u{202e}`, `\u{2066}`, `\u{200b}`, `\u{2028}`, `\u{feff}`,
   `\u{e0041}`: all removed.
3. `sanitize_truncates_by_chars` — 500 ASCII chars → exactly 120 chars ending `…`; 200 multi-byte chars (e.g. `測`)
   → 120 chars, valid UTF-8.
4. `protocol_parses_example` — the example above parses; field values match; the `lint` item is a child of
   `trex-b`; a minimal item with only the four required keys parses with nulls.
5. `protocol_rejects_bad_documents` — missing `title`; `progress` `"101"` (string); `progress` 101 and -1 (ints);
   empty `id`; 201-char `id`; duplicate ids; 501 items → `Parse`; `schema` `t-rex/v2` → `UnsupportedSchema`; unknown
   keys, unknown `kind`, unknown `state` accepted (drawn as `run` / `unknown`).
6. `config_validates_and_checks_permissions` — temp dirs `chmod 0700` first (CI umask). Relative `argv[0]`, duplicate
   names, 0 sources, 17 sources, interval 1, `timeout_secs` 0 and 121 → invalid; file modes 0620 and 0602, directory
   modes 0720 and 0702, a symlinked file, a symlinked directory, and `check_perms` with another `expected_uid` →
   `unsafe permissions`; a 0600 file in a 0700 directory → loads; the binary with an unsafe or missing `--config`
   exits 2.
7. `source_times_out_and_kills_the_group` — stub `sleep 30 & echo $! > "$PIDFILE"; wait`, timeout 1 s → `Timeout`
   within 3 s; the grandchild pid is gone.
8. `source_caps_output` — stub writing 2 MiB → `TooLarge` (not `ExitStatus`) and t-rex memory stays bounded (read
   stops at 1 MiB + 1).
9. `source_exit_and_signal` — stub `exit 3` → `ExitStatus(Some(3))`; stub `kill -9 $$` → `ExitStatus(None)`.
10. `source_never_uses_a_shell` — stub path with a space and `;` in its file name, `argv[1]` =
    `"; touch <abs sentinel in temp dir>"`: `run` returns Ok, the stub records `$0` == argv[0] and `$1` == argv[1],
    the sentinel does not exist. Positive control in the same test: `sh -c "<joined>"` does create the sentinel.
11. `once_shows_items_from_two_sources` — config with two stub sources printing protocol documents (one with a
    parent/child pair): stdout has both sources' titles, the child under its parent, the blocked item in "Needs you";
    exit 0; stubs saw exactly their configured argv.
12. `once_sanitizes_hostile_text` — a source whose titles, ids, project, agent and detail contain
    `\x1b]52;c;Zm9v\x07`, `\x1b[2J`, `\u{9b}2J` and `\u{202e}`: stdout has no byte 0x1b or 0x07 and, decoded as
    UTF-8, no U+009B and no U+202E.
13. `once_survives_failed_sources` — one source exits 1, the other prints a document: its items shown, status shows
    `exit 1`; reversed roles too; one source exits 0 with invalid JSON: the other's items shown, status `parse`; all
    sources failing → exit 1; no default config → exit 1 with the how-to line. Output lists sources in config order
    even when the first source is the slower one.
14. `app_keeps_last_good_items_on_error` — feed app state a good result then an error for the same source: items kept,
    error shown; the other source untouched.
14b. `tree_is_cycle_safe` — items A→B→A, C→C, D→missing: all four drawn once each at top level, no hang (test under a
    2 s timeout).
15. `ui_renders_with_test_backend` — ratatui `TestBackend` 100x30: both pane titles, one run item, one needs-you item,
    the empty-pane texts when there are no items.
16. `static_no_network_no_shell_no_unsafe` — walks `Path::new(env!("CARGO_MANIFEST_DIR")).join("src")` recursively,
    asserts it scanned `main.rs`, `lib.rs`, `source.rs`; no `std::net`, `std::os::unix::net`, `TcpStream`,
    `TcpListener`, `UdpSocket`, `UnixStream`, `UnixListener`, and no quoted literals `"sh"`, `"bash"`, `"-c"` (matched
    with their quotes); `Command` only in `source.rs`; no product names, case-insensitive (`k3d-manager`, `k3dm`,
    `codex`, `claude`, `agy`, `gemini`); `#![forbid(unsafe_code)]` present in `main.rs` and `lib.rs`. Positive control:
    the same scan over a planted string in memory finds each banned token.

## Files

| File | Change |
|---|---|
| `Cargo.toml` | new |
| `Cargo.lock` | new |
| `rust-toolchain.toml` | new |
| `deny.toml` | new |
| `.gitignore` | new |
| `.github/workflows/ci.yml` | new |
| `docs/source-protocol.md` | new: t-rex/v1 as specified above |
| `src/lib.rs` | new |
| `src/main.rs` | new |
| `src/sanitize.rs` | new |
| `src/source.rs` | new |
| `src/protocol.rs` | new |
| `src/config.rs` | new |
| `src/app.rs` | new |
| `src/ui.rs` | new |
| `tests/fixtures/example.json` | new: the example document above |
| `tests/once.rs` | new |
| `tests/source.rs` | new |
| `tests/static_scan.rs` | new |
| `README.md` | gains "Run" and "Write a source" sections (config example with a placeholder path, no host names) |

## Proof owed before dispatch

- Done: child C LIVE-VERIFIED on m4 2026-12-10 (`docs/assets/2026-12-10-lf0516-trex-c-rust-installers-live-e2.txt`):
  rustup 1.29.3 at `~/.cargo/bin/rustup`, cargo-deny 0.22.3 at `~/.local/bin/cargo-deny`, self-update off. (Run from
  the lib-foundation checkout; the k3d-manager subtree pull waits for the lib-foundation v0.5.16 release.)
- Done: pin chosen from upstream (static.rust-lang.org `channel-rust-stable.toml`, m4, 2026-12-10T17:25Z): Rust
  `1.100.1 (20ddd0171 2026-11-25)`. crates.io latest stable at the same time: ratatui 0.30.2, crossterm 0.29.0,
  serde 1.0.230, serde_json 1.0.157, tempfile 3.27.0 (dev). The worker uses these; `cargo deny check` runs on the
  resulting `Cargo.lock` in E1.
- Done (Claude, m4, 2026-12-10T17:54Z, on the operator's "Approved"): `rustup toolchain install 1.100.1 --profile
  minimal --component rustfmt,clippy`. `rustc 1.100.1 (20ddd0171 2026-11-25)`; installed components cargo, clippy,
  rust-std, rustc, rustfmt (aarch64-apple-darwin); `CARGO_HOME="$TMPDIR/cargo" cargo --version` = `cargo 1.100.1
  (3acc79c0c 2026-11-05)`. rustup set 1.100.1 as the default toolchain (none existed before).
- Done: child A landed (`1eaee649`), so `--project t-rex` resolves; branch `v0.0.1` cut from t-rex
  `main` (`9ba6e26`) and pushed 2026-12-10.

## Rules

- All four gates pass; `#![forbid(unsafe_code)]`; no `unwrap()`/`expect()` on data from a source or the config. LF.

## What NOT to Do

- Do NOT name k3d-manager or any agent product in code; t-rex knows only sources and t-rex/v1.
- Do NOT add network, async, HTTP or socket crates; do NOT call a shell; do NOT build command strings.
- Do NOT add keys or commands that change anything; do NOT write files (config, cache, logs).
- Do NOT put host names, IPs, user names or emails anywhere.
- Do NOT run git add, commit or push; do NOT create a PR; do NOT skip hooks.

## Definition of Done

- [ ] All files in the table; four gates pass; tests 1-16 and 14b present by name and passing.
- [ ] Changes left in the working tree; list every file. (Coordinator's commit message:
      `feat: v0.0.1 source protocol t-rex/v1 and read-only agent view`.)

## Acceptance

```yaml
must:
  - id: M1
    text: t-rex runs each configured source on its interval and shows run items as a tree per source and project, and blocked or attention items in a Needs-you pane; --once prints the same snapshot
  - id: M2
    text: a failing, slow, oversized, malformed or wrong-schema source shows its error string, keeps its last good items, and never affects another source or blocks the keys
  - id: M3
    text: the protocol is documented in the repo, and the repo has a pinned toolchain, a committed lockfile and four gates in CI with read-only permissions
must_not:
  - id: N1
    text: any control, escape, bidi, invisible or tag character from source text reaches the terminal
    red_on_prefix: no code exists before this child (all tests absent); mutants M-a (clean returns its input) red on 1, 2, 12; M-b (keep C1) red on 1, 12; M-c (keep bidi) red on 2, 12
  - id: N2
    text: t-rex runs a shell, builds a command string, opens a socket, uses unsafe, or names an agent product
    red_on_prefix: mutants M-d (Command::new("sh").arg("-c")) red on 10, 16; M-e (std::net::TcpStream use) red on 16; M-f (remove forbid(unsafe_code)) red on 16; M-m (a "codex" string in ui.rs) red on 16
  - id: N3
    text: a bad source crashes or hangs t-rex, leaks its child processes, or blanks other sources
    red_on_prefix: mutants M-g (unwrap the parse) red on 13 (invalid-JSON case); M-h (no timeout) red on 7; M-i (kill only the child, not the group) red on 7; M-j (no size cap) red on 8; M-k (clear all sources on one error) red on 14; M-n (recursive tree walk without a visited set) red on 14b
  - id: N4
    text: an unsafe config (group- or world-writable file or directory, a symlink, another owner, relative argv[0]) is accepted
    red_on_prefix: mutants M-l (skip the permission check) red on 6; M-o (check only the group-write bit) red on 6 (0602); M-p (skip the directory check) red on 6 (0720 dir); M-q (metadata instead of symlink_metadata) red on 6 (symlink)
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4]
    command: by Claude - on m4 outside the worker sandbox, cargo fmt --check, clippy -D warnings, cargo test --locked, cargo deny check; mutants M-a..M-l applied (count==1) and each red on its named test; CI green on the pushed branch
    intent: "Tests on a laptop show that t-rex shows what each agent is running and what is waiting on you, from any program that speaks its documented format, keeps working when one of those programs fails or hangs, never lets their text control your terminal, refuses a settings file someone else could change, and cannot run a shell or reach the network."
  - id: E2
    kind: live
    proves: [M1, M2]
    command: by the operator - on m4, a sources.json pointing at k3d-manager's bin/k3dm-trex-source; cargo run --release --locked -- --once (both panes filled within the timeouts), then the TUI in a tmux pane: a real dispatch appears and changes state, r refreshes, q quits and the terminal is restored
    intent: "You point t-rex at k3d-manager, see your real agent runs and waiting items update by themselves in a terminal pane, refresh them by hand, and quitting leaves your terminal as it was."
interface:
  - binary t-rex: --config, --once; keys q, Esc, Ctrl+C, r
  - docs/source-protocol.md (t-rex/v1)
```

## Review history

- rev 1 (Claude, 2026-12-10): fixed two-command TUI.
- rev 2 (Claude, 2026-12-10): operator principle "t-rex should provide an interface to allow integration with different
  agents and not tightly couple with k3d-manager" -> t-rex/v1 protocol, configured sources, no product names. Neon r1
  (NEEDS REWORK, 8 blocking) folded in: per-source timeouts and background refresh threads; process-group kill, bounded
  reads, error precedence and signal exit; sanitizer extended to bidi/invisible/tags with char-count truncation and
  matching tests; `src/lib.rs`; Files as a table; `CARGO_HOME` in the sandbox and cargo-deny in Proof owed; shell test
  with an absolute sentinel and positive control; static scan with a scanned-files control, more banned tokens and
  `forbid(unsafe_code)`; contract types; `HOME`-based paths; fixture variety; SPDX list and bans corrected; Ctrl+C;
  last-good-items test; exact error strings; Linux-only CI with macOS verified locally; exit 2 for bad arguments.
- rev 3 (Claude, 2026-12-10): Neon r2 (READY WITH FIXES, 4 blocking; coupling confirmed clean) folded in: current uid
  via `/usr/bin/id -u` in `source.rs` with a pure `check_perms`; invalid-JSON case in test 13 for M-g; required vs
  optional keys, id/progress/kind rules, versioning rule, cycle-safe tree (test 14b); symlinks, directory and
  world-write checks, relative paths, exit 2, CI umask; one deadline over child exit and EOF, silent `/bin/kill`;
  product-name scan with a positive control; per-source control channels; UTF-8-safe test 12; sanitizer order;
  toolchain components proof; generic example.
