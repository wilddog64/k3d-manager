# t-rex `tests/socket.rs` flakes: counter read races the accept thread, then a poisoned mutex fails a second test

**Status:** OPEN — captured, not triaged
**Priority:** P3 (proposed; Neon classifies)
**Introduced by:** t-rex A1a (`fe5e489f` + `361b1b11`, branch `v0.0.2`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** fix running — since 2026-12-11 (operator "let's get that fix first": folded into t-rex A1b-1 correction 2, dispatch trex-v002-a1b1-server-panes resume 4)
**Prior art:** docs/bugs/v1.6.0-bugfix-webhook-concurrent-job-race.md (0.708) — read, different root cause

## What happened

Found while verifying t-rex A1b-1 (m4-air, 2026-12-11, rustc 1.100.1). `cargo test --locked --test socket` fails
intermittently with two failures together:

```text
thread 'client_refuses_unsafe_dir_before_connecting' panicked at tests/socket.rs:102:5:
assertion `left == right` failed
  left: 0
 right: 1
thread 'listen_creates_owner_only_socket_and_restores_umask' panicked at tests/socket.rs:29:32:
called `Result::unwrap()` on an `Err` value: PoisonError { .. }
```

Rate: base t-rex `361b1b1` failed 1 of 30 runs (and again on run 23 of a later loop); the A1b-1 candidate failed 4 of
30 (the socket tests do not call the new code, so the difference is noise at this sample size).

Cause (read from the test, not yet proven by a fix): in `client_refuses_unsafe_dir_before_connecting` the accept thread
does `tx.send(())` and only then `C.fetch_add(1)` (`tests/socket.rs:93-94`). The main thread wakes on `recv_timeout`
and can read `C` (`:102`) before the increment. That test panics while holding `TEST_UMASK`, poisoning it, so the next
test's `TEST_UMASK.lock().unwrap()` (`:29`) fails too.

Test-only: production code is not involved. Effect: a red CI run or a failed `land` test gate needs a rerun.

## Fix options (for triage)

- Increment `C` before `tx.send(())`, and lock `TEST_UMASK` with `unwrap_or_else(|e| e.into_inner())` so one failure
  cannot cascade.
