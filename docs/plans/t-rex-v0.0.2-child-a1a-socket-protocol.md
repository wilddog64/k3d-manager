# t-rex v0.0.2 child A1a — gates, session socket, UI protocol

**Status:** VERIFIED — t-rex@fe5e489f + test fix 361b1b11 (2026-12-11, Claude): mac 59/59, Linux, deny, mutants 13/13 (+1), CI green both OS (`docs/assets/2026-12-11-t-rex-a1a-verify.txt`); no live evidence in this child (A2 covers it); was LANDED — t-rex@fe5e489f (auto: land 2026-12-11; verify pending); rev 2, 2026-12-11 (Claude); intents approved; Neon spec review (READY WITH FIXES, 9 blocking) folded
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
  1. `T_REX_RUNTIME_DIR` if set, non-empty and absolute → that path, with trailing `/` stripped (`/` itself kept);
  2. else `XDG_RUNTIME_DIR` if non-empty and absolute → `<it>/t-rex`;
  3. else `TMPDIR` if non-empty and absolute → `<it>/t-rex-<uid>`;
  4. else `/tmp/t-rex-<uid>`.
  Empty or relative values, and values whose last component is `.` or `..`, are ignored (fall through), never
  joined.
- `pub fn runtime_dir() -> PathBuf` calls it with `std::env::var_os` and `nix::unistd::getuid().as_raw()`.
- `pub fn checked_dir(dir: &Path) -> Result<(), RuntimeError>`: `Unsafe` unless `dir` is absolute, its bytes do not end
  in `/` (except `/` itself) and its last component is not `.` or `..`. **Why:** `lstat("link/")` and `lstat("link/.")`
  follow the symlink on macOS and Linux (checked on m4 2026-12-11), which would defeat `symlink_metadata`. Called first
  by `ensure_dir`, `listen` and `connect`.
- `pub fn check_dir(dir: &Path, meta: &Metadata, uid: u32) -> Result<(), RuntimeError>` (pure, takes
  `symlink_metadata`; `dir` is only for the error text): must be a directory (not a symlink), owned by `uid`, and
  `mode & 0o077 == 0`.
- `pub fn ensure_dir(dir: &Path, uid: u32) -> Result<(), RuntimeError>`: `checked_dir`; then
  `DirBuilder::new().recursive(false).mode(0o700).create(dir)` (atomic `0700`, no later `chmod`, as `src/main.rs:80`
  already does): `AlreadyExists` → leave it untouched, `NotFound` → `MissingParent`; then `symlink_metadata` +
  `check_dir`. Refuses (does not fix) an existing directory that fails `check_dir`.
- `pub fn socket_path(dir: &Path) -> Result<PathBuf, RuntimeError>`: `dir/sock`; error `PathTooLong` when its byte
  length (`as_os_str().as_bytes().len()`) exceeds 103 (macOS) / 107 (Linux) (`cfg(target_os)`).
- `pub enum RuntimeError { Unsafe(PathBuf), MissingParent(PathBuf), PathTooLong(PathBuf), ServerRunning(PathBuf),
  ServerNotRunning(PathBuf), NotYours(PathBuf), PeerNotYours(PathBuf), Io(PathBuf, std::io::ErrorKind) }`, `Display`
  with fixed messages, each naming the path (through `crate::clean(.., 200)`):
  `runtime dir unsafe: <path>`, `runtime dir missing parent: <path>`,
  `socket path too long (set T_REX_RUNTIME_DIR to a shorter directory): <path>`, `server already running: <path>`,
  `server not running: <path>`, `server is not yours: <path>`, `peer is not yours: <path>`,
  `runtime io error: <path>: <kind>`. OS-error mapping: `open(lock)` `ELOOP` → `Unsafe`; `connect`
  `ConnectionRefused` or `NotFound` → `ServerNotRunning`; anything else unexpected → `Io`.

### 3. Server listener — `src/server/listen.rs` (new; `src/server/mod.rs`)

`pub fn listen(dir: &Path, uid: u32) -> Result<Listener, RuntimeError>`:
1. `socket_path(dir)?` first (so a too-long path leaves no directory behind), then `ensure_dir(dir, uid)`.
2. Open `dir/lock` with `OpenOptions::new().read(true).write(true).create(true).truncate(false)`,
   `custom_flags((OFlag::O_NOFOLLOW | OFlag::O_CLOEXEC).bits())` (nix constants, no `libc` written), `mode(0o600)`;
   `ELOOP` → `Unsafe`. `Flock::lock(.., LockExclusiveNonblock)`; `EAGAIN`/`EWOULDBLOCK` → `ServerRunning`. The
   `Flock` guard lives in `Listener` for the server's whole life. Then re-run `symlink_metadata(dir)` + `check_dir`
   (closes the window between steps 1 and 2).
3. Holding the lock: if `dir/sock` exists, `symlink_metadata` must say socket owned by `uid`, else `Unsafe` **and the
   file is left untouched**; a socket owned by `uid` is removed (it is stale: nobody holds the lock).
4. Bind under a `static UMASK_LOCK: Mutex<()>` with an RAII guard that restores the previous mask on drop, so every
   exit path (including a panic or a bind error) restores it: `let old = umask(0o077); bind; restore(old)`. The mask
   is process-wide, so the mutex keeps two concurrent `listen` calls from saving each other's `0o077`.
5. `symlink_metadata(sock)`: socket, owned by `uid`, `mode & 0o077 == 0`, else `Unsafe`; on that failure remove it
   only if it is a socket owned by `uid`.
6. `Listener` does **not** unlink `dir/sock` on `Drop` (stale sockets are cleaned in step 3 under the lock).
7. `pub fn accept_expecting(&self, expected_uid: u32) -> Result<UnixStream, RuntimeError>`: `accept()`, then
   `stream.set_nonblocking(false)` (on macOS an accepted stream inherits `O_NONBLOCK` from a non-blocking listener;
   Linux does not), then `verify_peer`; on a mismatch the stream is dropped before any byte is read or written and
   `PeerNotYours` is returned. `Listener::accept(&self)` is `accept_expecting(self.uid)`.
   `pub fn verify_peer(sock: &Path, s: &UnixStream, uid: u32) -> Result<(), RuntimeError>` (`cfg` per OS as above).
8. `pub fn serve_handshakes(l: &Listener, stop: &AtomicBool)` (here, not in `wire.rs`): sets the listener
   non-blocking; loop: return when `stop` is set; `accept_expecting(l.uid)`: `WouldBlock` → sleep 10 ms and retry,
   `PeerNotYours` → continue the loop (the server keeps running), other errors → continue; each accepted stream gets
   its own thread that runs `wire::server_handshake(&mut s, wire::PROTOCOL_VERSION)` and then (A1a only) echoes
   frames back until EOF.

### 4. Client connect — `src/client/connect.rs` (new; `src/client/mod.rs`)

`pub fn connect(dir: &Path, uid: u32) -> Result<UnixStream, RuntimeError>`:
0. `socket_path(dir)?` and `checked_dir(dir)?` first (a too-long path is `PathTooLong`, never `ServerNotRunning`).
1. `symlink_metadata(dir)` + `check_dir` (absent → `ServerNotRunning`).
2. `symlink_metadata(dir/sock)`: socket, owned by `uid`, `mode & 0o077 == 0` (else `NotYours`); absent →
   `ServerNotRunning`.
3. `connect_socket(&sock, uid)`: `pub fn connect_socket(sock: &Path, expected_uid: u32) -> Result<UnixStream,
   RuntimeError>` calls `UnixStream::connect` (`ConnectionRefused`/`NotFound` → `ServerNotRunning`), then
   `verify_peer`; the server's peer uid must equal `expected_uid` **before the client writes anything**, else the
   stream is dropped and `NotYours` returned. `pub fn verify_peer(sock: &Path, s: &UnixStream, uid: u32) ->
   Result<(), RuntimeError>` in `src/client/connect.rs`.

### 5. UI protocol framing and handshake — `src/wire.rs` (new) and `docs/ui-protocol.md` (new)

- API: `pub const PROTOCOL_VERSION: u32 = 1; pub const MAX_FRAME: u32 = 1_048_576;`
  `pub fn read_frame<R: Read>(r: &mut R) -> Result<Vec<u8>, WireError>`,
  `pub fn write_frame<W: Write>(w: &mut W, body: &[u8]) -> Result<(), WireError>`,
  `pub fn server_handshake(s: &mut UnixStream, server_version: u32) -> Result<(), WireError>`,
  `pub fn client_handshake_with(s: &mut UnixStream, client_version: u32) -> Result<(), WireError>`,
  `pub fn client_handshake(s: &mut UnixStream) -> Result<(), WireError>` (= `client_handshake_with(s,
  PROTOCOL_VERSION)`), and `pub enum WireError { FrameTooLarge(u32), EmptyFrame, Truncated, Timeout,
  Io(std::io::ErrorKind), BadHandshake, VersionMismatch { client: u32, server: u32 } }` with `Display`;
  `VersionMismatch` displays `protocol version mismatch: client <c>, server <s>`. `WouldBlock`/`TimedOut` map to
  `Timeout`, `UnexpectedEof` inside a body to `Truncated`.
- Frame: 4-byte big-endian unsigned length, then that many bytes of UTF-8 JSON. `read_frame` reads the 4-byte length,
  rejects `0` (`EmptyFrame`) and `> MAX_FRAME` (`FrameTooLarge`) **before allocating or reading the body**, then
  `read_exact`. UTF-8 and JSON validity are checked by the handshake, not by `read_frame`. `write_frame` refuses an
  empty body and a body over `MAX_FRAME`.
- Handshake, first frame each way: client sends `{"proto":"t-rex-ui","version":1}`; server answers
  `{"proto":"t-rex-ui","version":1,"ok":true}` or, on a different version, `{"proto":"t-rex-ui","version":1,"ok":false,
  "error":"protocol version mismatch: client 2, server 1"}` and closes. The client turns a mismatch into
  `protocol version mismatch: client <c>, server <s>` (same text both directions). The client accepts only
  `proto == "t-rex-ui"`, `version ==` its own and `ok == true` (so `{"version":2,"ok":true}` is a mismatch too), and
  builds the error from the two integers, never from the reply's `error` bytes. Unknown `proto` or invalid JSON →
  the server closes without reply. Unknown JSON keys are ignored (forward compatibility, as in
  `docs/source-protocol.md`).
- Timeouts: the server sets a read timeout of 2 s on each accepted stream for the handshake; a peer that sends nothing
  is dropped after it. Each accepted connection is handled on its own thread, so a silent peer never delays another
  connection. The client sets a 2 s timeout for the reply. After a successful handshake both sides clear the read
  timeout (`set_read_timeout(None)`), so an idle client is not dropped later. The accept loop is
  `server::listen::serve_handshakes` (item 3.8).
- `docs/ui-protocol.md`: framing, cap, handshake, version rule, timeouts, error texts, and "message bodies after the
  handshake are defined by later versions of this document". Style of `docs/source-protocol.md`.

### 6. Static scan — `tests/static_scan.rs` (gates changed)

- `walk()` records each file's path **relative to `src/`** with `/` separators (e.g. `server/listen.rs`), not
  `file_name()`; every check runs **per file**, never on concatenated text.
- Existing `BANNED` tokens (case-insensitive, as today) stay banned in every file, **except** `std::os::unix::net`,
  `UnixStream`, `UnixListener`, which are allowed only in `server/listen.rs`, `client/connect.rs` and `wire.rs`.
- New case-sensitive tokens banned in every file: `Inet`, `INET`, `SocketAddrV4`, `SocketAddrV6`, `AddressFamily`,
  `SockaddrIn` (also matches `SockaddrIn6`), `SockType`, `rustix`, and `socket(` **only when the character before it
  is absent or not `[A-Za-z0-9_]`** (so `socket(` and `::socket(` are banned and `.is_socket()` is allowed). New token
  `nix::sys::socket` allowed only in `server/listen.rs` and `client/connect.rs` (banned in `wire.rs` and elsewhere).
- `Command` stays allowed only in `source.rs`. `violations` checks `#![forbid(unsafe_code)]` only on entries named
  `main.rs` and `lib.rs`; `static_no_network_no_shell_no_unsafe` asserts the real tree contains `main.rs`, `lib.rs`,
  `source.rs`, `server/listen.rs`, `client/connect.rs` and `wire.rs`, so self-tests on planted files need not.
- Refactor the checks into `fn violations(files: &[(String, String)]) -> Vec<String>` and keep the existing test name
  `static_no_network_no_shell_no_unsafe` calling it on the real tree (must be empty). Add self-tests on planted
  in-memory files (below).

### 7. CI

`.github/workflows/ci.yml`: run the existing steps on a matrix `os: [ubuntu-latest, macos-latest]` (the deny action
step on ubuntu only, as it is a Linux container action), `fail-fast: false` so one OS failing does not cancel the
other. Keep `permissions: contents: read` and the pinned actions.

## Tests (names exact)

`tests/runtime.rs` (new):

| # | Test | Proves |
|---|---|---|
| A-1 | `runtime_dir_prefers_override_then_xdg_then_tmpdir` | each step of the order, with an injected env closure |
| A-2 | `runtime_dir_ignores_empty_and_relative_values` | `""`, `rel/dir`, `/x/..` and `/x/.` for each variable fall through; `/x/y/` becomes `/x/y`; final fallback `/tmp/t-rex-<uid>` |
| A-3 | `check_dir_refuses_wider_than_0700` | real tempdir at `0700` ok; `0710`, `0750`, `0755`, `0701` refused |
| A-4 | `check_dir_refuses_other_owner_and_symlink` | injected `uid + 1` refused; a symlink to a good `0700` dir refused; a `0600` regular file owned by `uid` refused (fails only `is_dir`, so it catches M-b on both OSes, where a symlink's own mode already fails the mask); positive control: the real `0700` dir is ok |
| A-5 | `ensure_dir_creates_0700_and_refuses_bad_existing` | creates with `0700` under umask `022`; refuses an existing `0755` dir without changing it; missing parent → `MissingParent`; a symlink to a `0700` dir → `Unsafe`; `<symlink>/` (trailing slash) → `Unsafe` |
| A-6 | `socket_path_too_long_names_override` | exact boundary: socket path of 103 bytes ok and 104 → `PathTooLong` on macOS, 107 / 108 on Linux; error text contains `T_REX_RUNTIME_DIR` |

`tests/socket.rs` (new; each test uses its own tempdir and `T_REX_RUNTIME_DIR`-style explicit dirs, never the real
runtime dir; keep subdirectory names short, macOS `$TMPDIR` is about 50 bytes; every test that calls `listen` or reads
the umask holds one shared `static TEST_UMASK: Mutex<()>`):

| # | Test | Proves |
|---|---|---|
| S-1 | `listen_creates_owner_only_socket_and_restores_umask` | sets umask `0o022` first (guard restores the old one); socket `mode & 0o077 == 0`, `is_socket`; umask still `0o022` after `listen` (an ambient `077` cannot hide M-d) |
| S-2 | `second_server_refused_while_first_runs` | second `listen` on the same dir → `ServerRunning`; the first still accepts a client |
| S-3 | `stale_socket_replaced_under_lock` | after dropping the first `Listener`, `dir/sock` still exists; a second `listen` replaces it; a client then connects |
| S-4 | `lock_file_symlink_refused` | `dir/lock` as a symlink → error, the symlink target is unchanged |
| S-5 | `client_refuses_unsafe_dir_before_connecting` | `listen` in a `0700` dir, acceptor thread running, then `chmod 0755` → `connect` errors, accept count 0; positive control: `chmod 0700` → `connect` ok, accept count 1; `connect` on a symlink to the `0700` dir → error, accept count unchanged |
| S-6 | `client_checks_peer_before_sending` | `connect_socket(&sock, uid + 1)` → `NotYours`, and the server end reads EOF with 0 bytes (proves `connect_socket` itself drops the stream unwritten). Positive control: `connect_socket(&sock, uid)` → `Ok` |
| S-7 | `server_drops_peer_of_other_uid` | `listener.accept_expecting(uid + 1)` → `PeerNotYours`, and the client reads EOF with 0 bytes; positive control `accept_expecting(uid)` → `Ok` |
| S-8 | `client_reports_server_not_running` | absent dir, empty `0700` dir, and a stale `dir/sock` left by a dropped `Listener` → each `ServerNotRunning` |
| S-9 | `listen_refuses_non_socket_at_sock_path` | a regular file, then a symlink, at `dir/sock` → `Unsafe`, each left untouched (content / link target unchanged) |

`tests/wire.rs` (new):

| # | Test | Proves |
|---|---|---|
| W-1 | `frame_round_trip` | write then read a frame over a `UnixStream::pair` |
| W-2 | `oversized_frame_rejected_before_allocation` | over a `UnixStream::pair` whose writer stays open (reader read timeout 2 s): a header of `MAX_FRAME + 1`, then `u32::MAX`, each → `WireError::FrameTooLarge` in under 200 ms (not EOF, not `Timeout`); a `0` length → `EmptyFrame` |
| W-3 | `truncated_frame_is_an_error` | header says 10, 3 bytes then EOF → error |
| W-4 | `handshake_succeeds` | client and server handshake over a real `listen`/`connect` pair, then one echo frame |
| W-5 | `handshake_version_mismatch_both_directions` | `client_handshake_with(.., 2)` vs `server_handshake(.., 1)`, and `client_handshake_with(.., 1)` vs `server_handshake(.., 2)` (which answers `{"version":2,"ok":true}`): both give `protocol version mismatch: client <c>, server <s>` |
| W-6 | `silent_peer_does_not_stall_others` | one client (read timeout 4 s) connects and sends nothing; a second client completes its handshake within 1 s; the silent one reads EOF within 3 s |
| W-7 | `write_frame_refuses_oversized_and_empty` | body of `MAX_FRAME + 1` → `FrameTooLarge`, empty body → `EmptyFrame`, nothing written |
| W-8 | `client_times_out_on_silent_server` | a test acceptor that never replies → `client_handshake` returns `Timeout` within 3 s |
| W-9 | `server_closes_without_reply_on_bad_hello` | invalid JSON, then `{"proto":"x","version":1}` → the client reads EOF with 0 reply bytes |

`tests/static_scan.rs`: existing `static_no_network_no_shell_no_unsafe` (now per file) plus:

| # | Test | Proves |
|---|---|---|
| G-1 | `scan_allows_sockets_only_in_named_files` | planted `UnixStream` in `server/listen.rs` → no violation; same text in `app.rs` → violation; `nix::sys::socket` in `client/connect.rs` → none, in `wire.rs` → violation |
| G-2 | `scan_bans_inet_and_raw_socket_apis_everywhere` | planted `AddressFamily::Inet`, `SocketAddrV4`, `SockaddrIn6`, `rustix::net`, `socket(` and `nix::sys::socket::socket(` in `server/listen.rs` → violations; `meta.file_type().is_socket()` → no violation |
| G-3 | `scan_checks_per_file_paths` | two planted files `server/listen.rs` and `client/listen.rs` (same basename): socket token allowed in the first, refused in the second |

## Files

| File | Change |
|---|---|
| `Cargo.toml`, `Cargo.lock` | `nix` dependency |
| `src/lib.rs` | `pub mod runtime; pub mod server; pub mod client; pub mod wire;` |
| `src/runtime.rs` | new (item 2) |
| `src/server/mod.rs`, `src/server/listen.rs` | new (item 3, including `accept_expecting` and `serve_handshakes`) |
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
- Leave all changes uncommitted in the working tree (the dispatch harness makes `.git` read-only); the coordinator
  commits and pushes at land.

## What NOT to Do

- Do NOT add a PTY, a pane, a terminal emulator crate, or a `serve` / `attach` command.
- Do NOT add `tokio`, `socket2`, `rustix` as a direct dependency, or any network type.
- Do NOT reuse `check_perms` for the runtime dir or socket (its `0o022` mask allows `0755`).
- Do NOT `create_dir_all` the runtime dir or `chmod` an existing unsafe one to fix it.
- Do NOT unlink a socket before holding the lock.
- Do NOT weaken or delete an existing test or static-scan token.

## Definition of Done

All gates green on macOS (worker) and in CI on both OS jobs; tests A-1..A-6, S-1..S-9, W-1..W-9, G-1..G-3 present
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
    red_on_prefix: no listener exists on d6ebfd6; mutant M-a (check_dir's `0o077` mask changed to `0o022`) red on A-3; mutant M-b (check_dir's symlink/is_dir test removed) red on A-4 (regular-file case); mutant M-c (client skips check_dir) red on S-5; mutant M-l (`checked_dir` trailing-slash rule removed) red on A-5
  - id: N2
    text: a pane shell later spawned by the server inherits umask 077 (umask not restored after bind)
    red_on_prefix: mutant M-d (the `umask(old)` restore after bind removed) red on S-1
  - id: N3
    text: a second server or a race replaces the socket of a running server
    red_on_prefix: mutant M-e (Flock acquisition removed, socket unlinked unconditionally) red on S-2
  - id: N4
    text: a client sends bytes to, or a server reads bytes from, a peer of another uid
    red_on_prefix: mutant M-f (`verify_peer` call removed from `connect_socket`) red on S-6; mutant M-g (`verify_peer` call removed from `accept_expecting`) red on S-7
  - id: N5
    text: an oversized or hostile frame makes the reader allocate or wait for its body, or a silent peer stalls other connections
    red_on_prefix: mutant M-h (MAX_FRAME check moved after the body allocation and read) red on W-2; mutant M-i (handshake handled on the accept thread with no read timeout) red on W-6; mutant M-m (`set_nonblocking(false)` on accepted streams removed) red on W-4 on macOS (Linux does not inherit O_NONBLOCK; the CI macOS job is the check)
  - id: N6
    text: socket or raw-socket APIs appear outside the named files, or the scan cannot tell two files with the same name apart
    red_on_prefix: mutant M-j (scan back to basenames) red on G-3; mutant M-k (allow-list check removed, socket tokens allowed everywhere) red on G-1
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, M3, N1, N2, N3, N4, N5, N6]
    command: by Claude - on m4 (macOS) and in a Linux container (rust:1-slim, toolchain 1.100.1) outside the worker sandbox, cargo fmt --check, clippy --all-targets -D warnings, cargo test --locked, cargo deny check; mutants M-a..M-m applied with count==1, each red on its named test, files restored; CI green on both OS jobs for the pushed v0.0.2 head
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
- rev 2, 2026-12-11: Neon (`review-trex-a1a-spec`, `gemini-4-neon-high`) READY WITH FIXES, 9 blocking, all taken:
  (1) `socket(` matched `.is_socket()` → identifier-boundary rule; (2) M-b survived A-4 (symlink modes fail the mask
  anyway) → regular-file case, symlink cases on `ensure_dir`/`connect`; (3) M-f/M-g survived direct `verify_peer`
  tests → `connect_socket` / `accept_expecting` tested; (4) `serve_handshakes` placement, stop polling, macOS
  `O_NONBLOCK` inheritance → item 3.8; (5) process-wide umask race and ambient `077` → mutex + RAII, S-1 sets `022`;
  (6) M-h could pass W-2 via EOF → open pair, exact variant, timing, `u32::MAX`; (7) signatures lacked `&Path` →
  added, variants and OS-error mapping listed; (8) trailing-slash `lstat` follows symlinks (confirmed on m4) and the
  `0755` creation window → `checked_dir`, `DirBuilder` mode; (9) worker cannot commit → uncommitted. SHOULDs taken:
  wire API and W-7..W-9, S-3/S-5/S-8/S-9, connect mode check, `socket_path` first, lock re-check, static-scan details,
  exact `sun_path` boundary, `fail-fast: false`; NITs taken: `.as_raw()`, `PeerNotYours`, careful cleanup, unknown
  keys ignored. Intent E1 unchanged in meaning (same guarantees, more tests).
