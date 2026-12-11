# Fable blind review — t-rex v0.0.2 child A1b spec rev 1 (2026-12-11)

Verdict: NOT READY (fixable by spec edits). Full report delivered to the coordinator in session; summary of findings:

BLOCKING
- B1 PTY write timeout not achievable (pty-process set_nonblocking only under `async`, sys.rs:49); head-of-line blocking
  from the single connection thread (16 frames x 1 s). Fix: per-pane input writer thread + bounded channel, try_send,
  drop when full (uses `impl Write for &Pty`, blocking/pty.rs:73); or nix `poll` + O_NONBLOCK on both reader and writer.
- B2 Sender/queue model contradictory (pull vs push); a 1000x1000 full snapshot (>= 10 MB) can never enter a 4 MiB
  queue. Fix: one updater thread per attachment, readers set dirty flags, multi-frame full with a last marker,
  streaming encoder (no serde_json::Value tree).
- B3 Ending an attachment needs shutdown(Both); read timeout is cleared after handshake (wire.rs:103); session cannot
  name UnixStream. Fix: listen.rs passes read half, write half and a closer; slot released before close; lock order.
- B4 Two reapers; EOF-only finish wrong with background jobs holding the slave; close_pane needs SIGKILL escalation;
  output_drained_while_detached contradicts "exit when last pane closes"; dead-pane retention undefined.
- B5 Uncaught mutants: skip reaping (init reaps after exit), skip killpg (kernel hangs up anyway), blocking send
  (writer timeout unblocks), write without timeout (needs newlines), no N4 fd mutant, no env_clear canary.

SHOULD: fixtures as #!/usr/bin/perl scripts not `perl -e` in SHELL; fd test by stat /dev/fd/N (dir handle); eprintln!
panics on closed stderr (use let _ = writeln!; test with closed-pipe stderr + SIGHUP); pane-count cap; accept loop
only after setsid; timing/flakiness (idle secs only in idle test, injectable writer timeout, 1-2 MiB volumes, RSS via
ps); macOS accept+cloexec race (fork lock); protocol gaps (modes, dim, error tags, attach push semantics, resize ->
needs_full); env/cwd/NUL/start-up exit codes, serve before load(config) (main.rs:182); split A1b into A1b-1
(daemon, pty, hygiene, snapshot-only protocol) and A1b-2 (diff, updater, queue, slow client, frame splitting).

NIT: static scan `Command` substring; listener socket-removal method; scrollback is a const; signal-hook iterator
allowed; worst-case row ~130 KB test; CI clippy without --locked; N5 scoped to process group; SIGHUP default check;
chdir("/").

Verified sound by Fable: setsid after bind keeps the flock; NOCTTY master/pts; env_clear, current_dir, Pty::resize
exist; signal-hook blocks nothing and SIG_IGN cannot leak; OSC 1024 cap holds without vt100 `std`; 65536-byte input
as JSON ints fits MAX_FRAME; usage text unaffected; deny.toml unchanged if only nix `poll` is added.
