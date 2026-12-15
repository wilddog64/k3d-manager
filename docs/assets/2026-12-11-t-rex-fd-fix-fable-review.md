# Fable blind review — t-rex inherited-fd fix spec rev 1 (2026-12-11)

Verdict NOT READY. Blocking, each checked by Claude on m4:
1. Premise wrong: `nix::unistd::close(i32)` is safe (std implements `IntoRawFd` for `RawFd`). Claude built the
   direct-close prototype: clippy clean, pane 28/28 x3 with fds 7 and 12 inherited, static_scan 6/6, fd test red
   without it.
2. macOS `/bin/sh` (bash 3.2.57) leaks the closed fd at fd 10 on `exec "$0" … 7>&-` (Claude: `open: 0 1 2 3 10`).
3. dash parses `12>&-` as an argument plus `>&-` (closes stdout).
4. `tests/static_scan.rs:10,:72` forbid `Command` and `"-c"` in `server/daemon.rs`.
Should-fix folded: marker removed (N2/N3/test 3 gone), unreadable `/dev/fd` fails closed, fds 7 and 12 in the
regression test, clean-up before `flag::register`, static_scan as a contract reader, M3 inspection-only.
Folded into rev 2 of `docs/plans/t-rex-v0.0.2-fix-serve-inherited-fds.md`.
