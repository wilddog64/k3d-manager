# Review: part C (code) and part D (spec) of the review service

**Reviewer:** Neon (`gemini-4-neon-medium`), blind, 2026-12-27, brief `docs/plans/review-2026-12-27-fable-review-c-code-d-spec.md`
**Answer of Claude, 2026-12-27:**

- C: 5 and 7 are right; each has a test that was red first. 8 is not changed: after the child is waited for, its number would have to be given out again within microseconds (or within the 20 ms between two looks at a group that has just gone), and macOS counts through about 99,000 numbers first. `os.waitid` does not exist on macOS before Python 3.13.
- D: 1 to 4, 6 and 9 to 12 are worked into rev 2 of the spec. New by Claude: `order` refuses a brief with a text like an API key.

## The review

1. **BLOCKER | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L62` & `state.py:L115-L117`**
   - **What goes wrong:** In section 4, step 2 calls `state.blocked(now)` (with `program=None`) before step 4 (`resolve_program`) and step 5 (`state.blocked(now, sha256)`). In `state.py:116`, `if wall is not None and (program is None or wall["program"] == program): return "wall"`. Once a `wall` pause is set for an old binary, step 2 refuses every subsequent order before `resolve_program` or `state.blocked(now, sha256)` is ever reached, so a newly installed Claude Code binary can never clear a `wall` pause (contradicting Parent Change 10 and test D10).
   - **Smallest repair:** Remove the pre-`resolve_program` `state.blocked(now)` call and check `state.blocked(now, program.sha256)` once after `resolve_program`, or change `state.py:116` so `program is None` only checks non-wall pauses.

2. **BLOCKER | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L63` & `record.py:L24-L25`**
   - **What goes wrong:** `record.py:24` defines its own `class Refused(ValueError)` instead of using `fable_review.errors.Refused` (`errors.py:L4-L9`, which has `.reason`), whereas `orders.py`, `repos.py`, `tree_copy.py`, and `call.py` all raise `errors.Refused`. When `record.allowed(...)` raises `record.Refused("price limit of the day")`, a `service.py` handler catching `errors.Refused` misses it and routes the order into the unexpected-error path (`failed/` instead of `refused/`). Part D point 2 does not list unifying this exception.
   - **Smallest repair:** Add to Part D point 2 for `record.py`: inherit `record.Refused` from `(errors.Refused, ValueError)` so both existing `ValueError` checks and `errors.Refused` handlers catch it with `.reason`.

3. **BLOCKER | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L68`**
   - **What goes wrong:** If the API key appears in the brief, `order` writes it into `orders/<number>.json`, `serve` renames it to `running/<number>.json`, and step 8 ("the key in the prompt") detects `key-found` and moves `running/<number>.json` to `failed/<number>.json` intact. The key remains on disk inside `failed/<number>.json`, violating Parent Change 3, Acceptance D-N7 ("The key is in any file of the service"), and Test D12 ("in no file below HOME (all are read)").
   - **Smallest repair:** Specify in section 4 that on `key-found` (at step 8 or after `run_child`), `serve` replaces the order file with a redacted stub (clearing `brief` before moving to `failed/`) and `fsync`s it so the key is removed from disk.

4. **BLOCKER | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L45`**
   - **What goes wrong:** In section 4, `record.end` is written before `state.pause(...)`, `proofs.forget(...)`, and `<number>.outcome.json`. If `serve` is killed hard right after `record.end` for a `key-found`, `wall-not-proven`, `api-error`, or `key-refused` run: (a) step 3c moves the order to `failed/` without recording the pause in `state.json` or calling `proofs.forget`, so the next order runs unpaused with a still-trusted `proofs.json`; (b) step 3c never writes `<number>.outcome.json` when moving recovered orders out of `running/`, leaving `status` with no outcome file for them.
   - **Smallest repair:** Call `state.pause(...)` and `proofs.forget(...)` before `record.end`, and have step 3c write `<number>.outcome.json` in the target folder if missing before renaming the order out of `running/`.

5. **BLOCKER | C | `call.py:L138-L149` & `call.py:L219-L225`**
   - **What goes wrong:** `_Reader._line` checks `contains_key(raw, self.key)` only on the raw JSON bytes *before* `json.loads(raw)`. Because `key.py:61` (`json.dumps(secret, ensure_ascii=True)[1:-1]`) does not generate `\u00XX` escapes for ASCII characters, a JSON string containing even one unicode-escaped character of the key (e.g. `\u0073k-ant-...`) passes `contains_key(raw, self.key)`, is decoded by `json.loads(raw)` into the plaintext key, and is returned in `Outcome.answer` and `Outcome.events` (violating C-N2).
   - **Smallest repair:** Also scan `parser.answer` and the decoded event strings with `contains_key` after `json.loads` (in `_Reader._line` or before returning `Outcome` in `run_child`), returning `Outcome("key-found", "", "incomplete", ...)` on a hit.

6. **BLOCKER | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L92` & `state.py:L106-L120`**
   - **What goes wrong:** Section 5 requires `status` to print "each pause with its reason" while "It writes nothing and takes no lock" (test D16). `state.py` has no read-only inspection method: `State.blocked(now)` rewrites `state.json` (`state.py:111-112,118-119`) when an `api-error` pause has expired or a `wall` pause is cleared, and only returns a single pause kind without its reason.
   - **Smallest repair:** Add to Part D point 2 for `state.py`: a read-only `active_pauses(now)` method that returns each active `(kind, reason)` (or `("state-unreadable", ...)`) without writing `state.json`.

7. **MAJOR | C | `call.py:L208-L212`**
   - **What goes wrong:** In `run_child`, if `selector.select(min(0.1, left))` times out and the child writes its final `result` line and exits before `returncode = proc.poll()` executes (`call.py:209`), the `else` branch calls `reader.finish()` and `break`s without draining `proc.stdout`, and `finally:` closes `proc.stdout` (`call.py:217`). The unread `result` event in the kernel pipe buffer is lost, turning a successful review into `api-error`.
   - **Smallest repair:** When `proc.poll() is not None` in the `else` branch, drain any remaining readable bytes from `proc.stdout` (via `selector.select(0)` loop) before calling `reader.finish()` and breaking.

8. **MAJOR | C | `call.py:L86-L96` & `call.py:L201-L214`**
   - **What goes wrong:** When the child exits on its own, `proc.poll()` at `call.py:201` or `209` reaps `proc` and frees `proc.pid` for reuse before `finally:` calls `_end_group(proc)` (`call.py:214`), which sends `SIGTERM`/`SIGKILL` to process group `proc.pid`. If another process reuses `proc.pid` as its pgid in that window, `_end_group` signals a foreign process group.
   - **Smallest repair:** Check for child exit without reaping (e.g., `os.waitid(os.P_PID, proc.pid, os.WEXITED | os.WNOHANG | os.WNOWAIT)`) or signal the process group before calling `proc.poll()`/`proc.wait()`, keeping `proc.pid` pinned as a zombie until signaling completes.

9. **MAJOR | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L43`, `L82:L82`, `L141:L141`**
   - **What goes wrong:** (1) Step 3a compares `/bin/ps -o lstart=,comm= -p <pid>` against `"start time, path"` in `running/<number>.child`, but on macOS `comm=` for a `#!` script (including the test stand-in) is the interpreter path rather than `program.path`, and `lstart=` is a formatted timestamp string; unless `on_start` stores the exact `ps` output, recovery will never match. (2) Step 3a never specifies unlinking `running/<number>.child` after recovery. (3) Test D4 can stay green with a broken step 3a if the stand-in child exits on stdin EOF/`SIGPIPE` when `serve` is `SIGKILL`ed.
   - **Smallest repair:** Have `on_start` record the exact `(lstart, comm)` from `/bin/ps -o lstart=,comm= -p <pid>`, unlink `.child` at the end of step 3a, and require D4's "while the child runs" case to ignore stdin EOF/`SIGPIPE` and assert the child is still alive after `serve` is `SIGKILL`ed and gone only after the next `serve` starts.

10. **MAJOR | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L46`, `L66:L66`, `L73:L73`**
    - **What goes wrong:** (1) Section 4 does not place `check_wall`'s `workdir` inside `copies/<number>/`; if it is placed beside `copies/` (per Parent Change 10) or under a non-order name in `copies/`, a hard kill during `check_wall` leaks the trap folder forever because step 3d only deletes order-number folders in `copies/`. (2) Section 4 sets the process-global `tempfile.tempdir` to `copies/<number>/tmp`, which is deleted in `finally:`, without restoring `tempfile.tempdir`; the next order's `resolve_program` (`wall.py:100`) will then fail with `FileNotFoundError`.
    - **Smallest repair:** Put `check_wall`'s `workdir` at `copies/<number>/wall/` so both `finally:` and step 3d delete it, and save/restore `tempfile.tempdir` in the same `try`/`finally`.

11. **MINOR | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L27` & `record.py:L230-L245`**
    - **What goes wrong:** Even after adding `O_NONBLOCK` per Part D point 2, `record.py:repair_tail` reads the descriptor to EOF before checking `stat.S_ISREG(os.fstat(fd).st_mode)` (unlike `_read` at `record.py:67`). A FIFO with an active writer sending bytes without `\n` would be read instead of failing immediately with `RecordUnreadable`.
    - **Smallest repair:** Check `stat.S_ISREG(os.fstat(fd).st_mode)` immediately after `os.open` in `record.py:repair_tail`.

12. **MINOR | D | `v1.52.0-fable-review-on-api-credit-d-service.md:L97-L105` & `orders.py:L76-L78`**
    - **What goes wrong:** `orders.py:76-78` calls `mkdir(mode=0o700, parents=True, exist_ok=True)`, which creates missing parent folders (such as `fable-review/`) with `0o755` under `umask 022` instead of `0o700` (failing D17 if `order` runs before `install-fable-review`). Also, section 6 says `install-fable-review` makes the folders of point 1, which omits `~/.local/share/k3d-manager/logs/` required for `logs/fable-review.log`.
    - **Smallest repair:** Ensure `Places` / `order` creates `fable-review/` with `0o700` explicitly before `write_order`, and have `make install-fable-review` also create `$(HOME)/.local/share/k3d-manager/logs` (matching `install-power-watch` in `Makefile:L157`).

Files changed: none (read-only review).

VERDICT: NOT READY
