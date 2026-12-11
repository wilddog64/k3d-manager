# t-rex v0.0.2 child A1a — gates, session socket, UI protocol

**Status:** READY — rev 1, 2026-12-11 (Claude); intents approved; Neon spec review before dispatch
**Parent:** `docs/plans/t-rex-v0.0.2-panes.md` rev 4a (the worker cannot read it: everything needed is inline)
**Repo / branch:** `t-rex` (private, `wilddog64/t-rex`), branch `v0.0.2` at `d6ebfd6` (child Z landed)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project t-rex --branch v0.0.2 --network` (cargo needs crates.io)
**Risk:** medium (first Unix-socket code; widens two static-scan bans to named files; new dependency `nix`)
**Intent approved:** operator, 2026-12-11
Intent approval words: "approved intent for A1a" (reply to the E1 intent sent 2026-12-11, which also asked to send the spec to Neon for review, then dispatch).

## Before You Start

t-rex is a Rust terminal viewer (Ratatui). v0.0.2 adds local terminal panes served by a background server process
over a Unix socket. **This child builds only the plumbing, as library code with tests: no pane, no PTY, no new
command.** Later children add the PTY server (A1b) and `t-rex attach` (A2).

Read: `src/lib.rs` (`#![forbid(unsafe_code)]`, module list), `src/source.rs` (`current_uid` :108, `check_perms`
:119, which masks `0o022` and is **not** strict enough for the runtime directory), `src/config.rs` :100-126 (the
lstat / open / fstat / `(dev, ino)` pattern), `tests/static_scan.rs` (whole file), `deny.toml`,
`.github/workflows/ci.yml`, `docs/source-protocol.md` (style for the new protocol doc). Run cargo with
`CARGO_HOME="$TMPDIR/cargo"` and `PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"`.

Rules that already hold and stay: no network of any kind; no shell (`"sh"`, `"bash"`, `"-c"` banned); `Command`
only in `src/source.rs`; the words `k3d-manager`, `k3dm`, `codex`, `claude`, `agy`, `gemini` never appear in `src/`
(avoid them in identifiers and comments, e.g. "legacy" is fine, but check); `#![forbid(unsafe_code)]` in `main.rs`
and `lib.rs`.

## Proven facts this spec relies on (Claude, 2026-12-11)

Probe crate under `#![forbid(unsafe_code)]`, `nix =0.32.0`, on macOS (m4, Darwin 25.5.0) and Linux (OrbStack kernel
7.2.12), toolchain 1.100.1, `cargo deny` with t-rex's `deny.toml` green:
- `nix::sys::stat::umask` returns the previous mask; setting `0o077` around `UnixListener::bind` gives a `0700`
  socket, and the previous mask can be restored right after.
- Peer uid: `nix::unistd::getpeereid(&stream)` on macOS; `nix::sys::socket::getsockopt(&stream,
  sockopt::PeerCredentials)` then `.uid()` on Linux. Works on both the accepted (server) and connected (client) fd.
- `nix::fcntl::Flock::lock(file, FlockArg::LockExclusiveNonblock)`: a second holder gets `EAGAIN`. A `File` opened
  with `custom_flags(O_NOFOLLOW | O_CLOEXEC)` has `FD_CLOEXEC` set, and `O_NOFOLLOW` refuses a symlink (`ELOOP`).
- `sun_path` limit: a path of 103 bytes binds on macOS, 104 fails; 107 binds on Linux, 108 fails. std reports
  "path must be shorter than SUN_LEN".
- `nix::unistd::getuid()` needs no `unsafe`.

## Change

### 1. Dependency

`Cargo.toml`: `nix = { version = "=0.32.0", default-features = false, features = ["socket", "fs", "user"] }`.
`Cargo.lock` updated. No other new crate. `deny.toml` unchanged (its licence list already allows MIT; `tokio`,
`socket2` stay banned).

### 2. Runtime directory — `src/runtime.rs` (new)

- `pub fn runtime_dir_from(env: impl Fn(&str) -> Option<OsString>, uid: u32) -> PathBuf`, a pure function:
  1. `T_REX_RUNTIME_DIR` if set, non-empty and absolute → that path, used as is;
  2. else `XDG_RUNTIME_DIR` if non-empty and absolute → `<it>/t-rex`;
  3. else `TMPDIR` if non-empty and absolute → `<it>/t-rex-<uid>`;
  4. else `/tmp/t-rex-<uid>`.
  Empty or relative values are ignored (fall through), never joined.
- `pub fn runtime_dir() -> PathBuf` calls it with `std::env::var_os` and `nix::unistd::getuid()`.
- `pub fn check_dir(meta: &Metadata, uid: u32) -> Result<(), RuntimeError>` (pure, takes `symlink_metadata`): must be
  a directory (not a symlink), owned by `uid`, and `mode & 0o077 == 0`.
- `pub fn ensure_dir(dir: &Path, uid: u32) -> Result<(), RuntimeError>`: if absent, create it alone (`create_dir`,
  not `create_dir_all`; the parent must exist) with mode `0o700` set explicitly after creation; then
  `symlink_metadata` + `check_dir`. Refuses (does not fix) an existing directory that fails `check_dir`.
- `pub fn socket_path(dir: &Path) -> Result<PathBuf, RuntimeError>`: `dir/sock`; error `PathTooLong` when its byte
  length exceeds 103 (macOS) / 107 (Linux) (`cfg(target_os)`).
- `RuntimeError` implements `Display` with fixed messages, each naming the path (through `crate::clean(.., 200)`):
  `runtime dir unsafe: <path>`, `runtime dir missing parent: <path>`,
  `socket path too long (set T_REX_RUNTIME_DIR to a shorter directory): <path>`, `server already running: <path>`,
  `server not running: <path>`, `server is not yours: <path>`.

### 3. Server listener — `src/server/listen.rs` (new; `src/server/mod.rs`)

`pub fn listen(dir: &Path, uid: u32) -> Result<Listener, RuntimeError>`:
1. `ensure_dir(dir, uid)`.
2. Open `dir/lock` with `create(true)`, `custom_flags(O_NOFOLLOW | O_CLOEXEC)`, mode `0o600`; `Flock::lock(..,
   LockExclusiveNonblock)`; `EAGAIN`/`EWOULDBLOCK` → `ServerRunning`. The `Flock` guard lives in `Listener` for the
   server's whole life.
3. Holding the lock: if `dir/sock` exists, `symlink_metadata` must say socket owned by `uid` (else `Unsafe`), then
   remove it (it is stale: nobody holds the lock).
4. `let old = umask(0o077); let r = UnixListener::bind(&sock); umask(old);` — restore before checking `r`, on every
   path.
5. `symlink_metadata(sock)`: socket, owned by `uid`, `mode & 0o077 == 0`, else remove it and `Unsafe`.
6. `Listener::accept(&self) -> Result<UnixStream, RuntimeError>` checks the peer uid of every accepted stream with
   `pub fn verify_peer(s: &UnixStream, uid: u32) -> Result<(), RuntimeError>` in `src/server/listen.rs` (`cfg` per
   OS as above); a peer that is not `uid` is dropped before any byte is read or written.

### 4. Client connect — `src/client/connect.rs` (new; `src/client/mod.rs`)

`pub fn connect(dir: &Path, uid: u32) -> Result<UnixStream, RuntimeError>`:
1. `symlink_metadata(dir)` + `check_dir` (absent → `ServerNotRunning`).
2. `symlink_metadata(dir/sock)`: socket, owned by `uid` (else `NotYours`); absent → `ServerNotRunning`.
3. `UnixStream::connect`; then the server's peer uid must equal `uid` **before the client writes anything** (else
   `NotYours`, stream dropped). The check is `pub fn verify_peer(s: &UnixStream, uid: u32) -> Result<(), RuntimeError>`
   in `src/client/connect.rs`, called by `connect` and tested directly.

### 5. UI protocol framing and handshake — `src/wire.rs` (new) and `docs/ui-protocol.md` (new)

- Frame: 4-byte big-endian unsigned length, then that many bytes of UTF-8 JSON. `pub const MAX_FRAME: u32 =
  1_048_576`. `read_frame` reads the 4-byte length, rejects `0` and `> MAX_FRAME` **before allocating**, then
  `read_exact`. `write_frame` refuses a body over `MAX_FRAME`.
- Handshake, first frame each way: client sends `{"proto":"t-rex-ui","version":1}`; server answers
  `{"proto":"t-rex-ui","version":1,"ok":true}` or, on a different version, `{"proto":"t-rex-ui","version":1,"ok":false,
  "error":"protocol version mismatch: client 2, server 1"}` and closes. The client turns a mismatch into
  `protocol version mismatch: client <c>, server <s>` (same text both directions). Unknown `proto` or invalid JSON →
  close without reply.
- Timeouts: the server sets a read timeout of 2 s on each accepted stream for the handshake; a peer that sends nothing
  is dropped after it. Each accepted connection is handled on its own thread, so a silent peer never delays another
  connection. The client sets a 2 s timeout for the reply.
- `pub fn serve_handshakes(l: &Listener, stop: &AtomicBool)`: accept loop used by tests (and later by A1b): checks
  peer, spawns a thread per connection, runs the server handshake, then (A1a only) echoes frames back until EOF.
  `pub fn client_handshake(s: &mut UnixStream) -> Result<(), WireError>`.
- `docs/ui-protocol.md`: framing, cap, handshake, version rule, timeouts, error texts, and "message bodies after the
  handshake are defined by later versions of this document". Style of `docs/source-protocol.md`.

### 6. Static scan — `tests/static_scan.rs` (gates changed)

- `walk()` records each file's path **relative to `src/`** with `/` separators (e.g. `server/listen.rs`), not
  `file_name()`; every check runs **per file**, never on concatenated text.
- Existing `BANNED` tokens (case-insensitive, as today) stay banned in every file, **except** `std::os::unix::net`,
  `UnixStream`, `UnixListener`, which are allowed only in `server/listen.rs`, `client/connect.rs` and `wire.rs`.
- New case-sensitive tokens banned in every file: `Inet`, `INET`, `SocketAddrV4`, `SocketAddrV6`, `AddressFamily`,
  `socket(` and `rustix`. New token `nix::sys::socket` allowed only in `server/listen.rs` and `client/connect.rs`.
- `Command` stays allowed only in `source.rs`. `#![forbid(unsafe_code)]` stays required in `main.rs` and `lib.rs`.
- Refactor the checks into `fn violations(files: &[(String, String)]) -> Vec<String>` and keep the existing test name
  `static_no_network_no_shell_no_unsafe` calling it on the real tree (must be empty). Add self-tests on planted
  in-memory files (below).

### 7. CI

`.github/workflows/ci.yml`: run the existing steps on a matrix `os: [ubuntu-latest, macos-latest]` (the deny action
step on ubuntu only, as it is a Linux container action). Keep `permissions: contents: read` and the pinned actions.

## Tests (names exact)

`tests/runtime.rs` (new):

| # | Test | Proves |
|---|---|---|
| A-1 | `runtime_dir_prefers_override_then_xdg_then_tmpdir` | each step of the order, with an injected env closure |
| A-2 | `runtime_dir_ignores_empty_and_relative_values` | `""` and `rel/dir` for each variable fall through; final fallback `/tmp/t-rex-<uid>` |
| A-3 | `check_dir_refuses_wider_than_0700` | real tempdir at `0700` ok; `0710`, `0750`, `0755`, `0701` refused |
| A-4 | `check_dir_refuses_other_owner_and_symlink` | injected `uid + 1` refused; a symlink to a good `0700` dir refused |
| A-5 | `ensure_dir_creates_0700_and_refuses_bad_existing` | creates with `0700` under umask `022`; refuses an existing `0755` dir without changing it; missing parent → error |
| A-6 | `socket_path_too_long_names_override` | a dir long enough to pass the limit → error text contains `T_REX_RUNTIME_DIR`; a short one ok |

`tests/socket.rs` (new; each test uses its own tempdir and `T_REX_RUNTIME_DIR`-style explicit dirs, never the real
runtime dir):

| # | Test | Proves |
|---|---|---|
| S-1 | `listen_creates_owner_only_socket_and_restores_umask` | socket `mode & 0o077 == 0`, `is_socket`; process umask equal before and after `listen` |
| S-2 | `second_server_refused_while_first_runs` | second `listen` on the same dir → `ServerRunning`; the first still accepts a client |
| S-3 | `stale_socket_replaced_under_lock` | a socket file left by a dropped `Listener` is replaced; a client then connects |
| S-4 | `lock_file_symlink_refused` | `dir/lock` as a symlink → error, the symlink target is unchanged |
| S-5 | `client_refuses_unsafe_dir_before_connecting` | dir `0755` → error; server's accept count stays 0 |
| S-6 | `client_checks_peer_before_sending` | `client::connect::verify_peer` on a connected stream with expected uid `uid + 1` → `NotYours`; the stream is then dropped and the server end reads EOF with 0 bytes. Positive control: with the real uid it returns `Ok` |
| S-7 | `server_drops_peer_of_other_uid` | `server::listen::verify_peer` on an accepted stream with expected uid `uid + 1` → error; positive control with the real uid → `Ok` |
| S-8 | `client_reports_server_not_running` | empty dir → `ServerNotRunning` |

`tests/wire.rs` (new):

| # | Test | Proves |
|---|---|---|
| W-1 | `frame_round_trip` | write then read a frame over a `UnixStream::pair` |
| W-2 | `oversized_frame_rejected_before_allocation` | a header of `MAX_FRAME + 1` followed by no body → error immediately (does not wait for or allocate the body); a `0` length → error |
| W-3 | `truncated_frame_is_an_error` | header says 10, 3 bytes then EOF → error |
| W-4 | `handshake_succeeds` | client and server handshake over a real `listen`/`connect` pair, then one echo frame |
| W-5 | `handshake_version_mismatch_both_directions` | client v2 vs server v1 and client v1 vs a server answering v2: both give `protocol version mismatch: client <c>, server <s>` |
| W-6 | `silent_peer_does_not_stall_others` | one client connects and sends nothing; a second client completes its handshake within 1 s; the silent one is dropped within 3 s |

`tests/static_scan.rs`: existing `static_no_network_no_shell_no_unsafe` (now per file) plus:

| # | Test | Proves |
|---|---|---|
| G-1 | `scan_allows_sockets_only_in_named_files` | planted `UnixStream` in `server/listen.rs` → no violation; same text in `app.rs` → violation |
| G-2 | `scan_bans_inet_and_raw_socket_apis_everywhere` | planted `AddressFamily::Inet`, `SocketAddrV4`, `rustix::net` in `server/listen.rs` → violations |
| G-3 | `scan_checks_per_file_paths` | two planted files `server/listen.rs` and `client/listen.rs` (same basename): socket token allowed in the first, refused in the second |

## Files

| File | Change |
|---|---|
| `Cargo.toml`, `Cargo.lock` | `nix` dependency |
| `src/lib.rs` | `pub mod runtime; pub mod server; pub mod client; pub mod wire;` |
| `src/runtime.rs` | new (item 2) |
| `src/server/mod.rs`, `src/server/listen.rs` | new (item 3, `serve_handshakes`) |
| `src/client/mod.rs`, `src/client/connect.rs` | new (item 4) |
| `src/wire.rs` | new (item 5) |
| `docs/ui-protocol.md` | new (item 5) |
| `tests/runtime.rs`, `tests/socket.rs`, `tests/wire.rs` | new |
| `tests/static_scan.rs` | item 6 |
| `.github/workflows/ci.yml` | item 7 |
| `CHANGELOG.md` | `## [Unreleased]`: one line per item 2-7 |

Not changed: `src/main.rs` (no new command), `src/source.rs`, `src/config.rs`, `src/ui.rs`, `src/app.rs`,
`src/protocol.rs`, `src/sanitize.rs`, `deny.toml`, `README.md` (A2 documents the feature).

## Contract readers

New contracts, no existing readers (grep of `src/` and `tests/` for `XDG_RUNTIME_DIR`, `TMPDIR`, `T_REX_`,
`temp_dir`: none, 2026-12-11):
- env `T_REX_RUNTIME_DIR` (reader: `src/runtime.rs`; writers: the user, tests);
- runtime dir and files `sock`, `lock` (writer: `src/server/listen.rs`; reader: `src/client/connect.rs`);
- UI protocol `t-rex-ui` v1 (writer and reader: `src/wire.rs`; documented in `docs/ui-protocol.md`).

## Rules

- Gates before reporting done, all green: `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`,
  `cargo test --locked`, `cargo deny check`.
- No `unsafe`, no `pre_exec`, no `libc` calls written in t-rex (use `nix`), no `std::process::Command` outside
  `source.rs`.
- Tests never touch the real runtime dir, `$HOME` or `$XDG_RUNTIME_DIR`: each uses its own tempdir passed explicitly.
- Every new test fails for its stated reason on the code without the named control (see Acceptance mutants); report
  each test's result.
- Commit on `v0.0.2` with a conventional message; push is done by the coordinator at land.

## What NOT to Do

- Do NOT add a PTY, a pane, a terminal emulator crate, or a `serve` / `attach` command.
- Do NOT add `tokio`, `socket2`, `rustix` as a direct dependency, or any network type.
- Do NOT reuse `check_perms` for the runtime dir or socket (its `0o022` mask allows `0755`).
- Do NOT `create_dir_all` the runtime dir or `chmod` an existing unsafe one to fix it.
- Do NOT unlink a socket before holding the lock.
- Do NOT weaken or delete an existing test or static-scan token.

## Definition of Done

All gates green on macOS (worker) and in CI on both OS jobs; tests A-1..A-6, S-1..S-8, W-1..W-6, G-1..G-3 present
with these names; `docs/ui-protocol.md` written; every `must_not` red under its mutant.

## Acceptance

```yaml
must:
  - id: M1
    text: a server can start in an owner-only runtime directory, and a client of the same user completes the versioned handshake over its socket
  - id: M2
    text: the runtime directory is chosen as T_REX_RUNTIME_DIR, XDG_RUNTIME_DIR/t-rex, TMPDIR/t-rex-UID, /tmp/t-rex-UID, ignoring empty or relative values
  - id: M3
    text: a socket path too long for the OS fails with a message naming T_REX_RUNTIME_DIR
must_not:
  - id: N1
    text: a server or client uses a runtime directory that is a symlink, not the user's, or wider than 0700
    red_on_prefix: no listener exists on d6ebfd6; mutant M-a (check_dir's `0o077` mask changed to `0o022`) red on A-3; mutant M-b (check_dir's symlink/is_dir test removed) red on A-4; mutant M-c (client skips check_dir) red on S-5
  - id: N2
    text: a pane shell later spawned by the server inherits umask 077 (umask not restored after bind)
    red_on_prefix: mutant M-d (the `umask(old)` restore after bind removed) red on S-1
  - id: N3
    text: a second server or a race replaces the socket of a running server
    red_on_prefix: mutant M-e (Flock acquisition removed, socket unlinked unconditionally) red on S-2
  - id: N4
    text: a client sends bytes to, or a server reads bytes from, a peer of another uid
    red_on_prefix: mutant M-f (client peer-uid check removed) red on S-6; mutant M-g (server accept peer check removed) red on S-7
  - id: N5
    text: an oversized or hostile frame makes the reader allocate or wait for its body, or a silent peer stalls other connections
    red_on_prefix: mutant M-h (MAX_FRAME check moved after the body allocation and read) red on W-2; mutant M-i (handshake handled on the accept thread with no read timeout) red on W-6
  - id: N6
    text: socket or raw-socket APIs appear outside the named files, or the scan cannot tell two files with the same name apart
    red_on_prefix: mutant M-j (scan back to basenames) red on G-3; mutant M-k (allow-list check removed, socket tokens allowed everywhere) red on G-1
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5, N6]
    command: by Claude - on m4 (macOS) and in a Linux container (rust:1-slim, toolchain 1.100.1) outside the worker sandbox, cargo fmt --check, clippy --all-targets -D warnings, cargo test --locked, cargo deny check; mutants M-a..M-k applied with count==1, each red on its named test, files restored; CI green on both OS jobs for the pushed v0.0.2 head
    intent: "Tests on Mac and Linux show the new pane server's socket can only be used by you: another user, a lookalike folder or an impostor server is refused before any keystroke is sent, a second copy cannot take over a running one, and a broken or silent connection cannot hang or bloat it."
interface:
  - t-rex [--config PATH] [--once] and t-rex init [--config PATH] (unchanged; no new command in this child)
  - env T_REX_RUNTIME_DIR (new)
  - UI protocol t-rex-ui v1 framing and handshake (new, docs/ui-protocol.md)
```

No live evidence: nothing a user runs changes in this child; A2's live checks cover the socket end to end.

## Review history

- rev 1, 2026-12-11: written from plan rev 4a (Fable + Neon plan reviews folded, crate proofs done). Medium risk:
  Neon spec review recommended before dispatch.
