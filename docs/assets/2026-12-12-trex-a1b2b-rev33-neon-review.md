# Neon review: t-rex A1b-2b live updates, rev 3.3

**Reviewer:** Neon (gemini-4-neon-medium, read-only run). **Date:** 2026-12-12. File links flattened to text and the host name shortened; otherwise as received. B2 checked against the code by Claude and confirmed; the others go to rev 4.

# Blind Review — `t-rex` v0.0.2 child A1b-2b live updates spec (rev 3.3)

**Verdict:** **READY WITH FIXES** (4 BLOCKING, 4 SHOULD, 4 NIT)

Reviewed t-rex-v0.0.2-child-a1b2b-live-updates.md read-only against `/Users/cliang/src/gitrepo/personal/t-rex` (session.rs, daemon.rs, listen.rs, wire.rs, pane.rs, ui-protocol.md).

Overall, the concurrency model (`SentState` sequencing lock, `ClaimBy`, `OutFrame.more` atomic batch admission, defer-on-full without `resync`, duty-cycle cap, OQ1 final-screen path, and 4 MiB early stop) is sound. The four blockers are concrete defects in `updater_pass`'s lock ownership, a pre-existing `status` check in `process_request` that bypasses `SentState`, and two mutants (`M-u`, `M-q`) that survive their named tests.

---

## BLOCKING

### B1. `updater_pass` takes `st: &mut SentState`, making mutants `M-l` and `M-ac` unapplicable and `U10`/`U23` vacuous
- **Where:** t-rex-v0.0.2-child-a1b2b-live-updates.md#L256-L265, `U10` (L532-L534), `U23` (L570-L573), `M-l` (L595), `M-ac` (L612).
- **Failing scenario:** `updater_pass` takes `st: &mut SentState` while `updater_loop` locks `sent` around the call (`L261`). Because `updater_pass` does not own the `MutexGuard<SentState>`, there is no guard inside `updater_pass` for `M-l` ("drop the `SentState` guard before `before_queue`") or `M-ac` ("the final-screen path drops the `SentState` guard before `before_queue`") to drop. Likewise, if `U10` and `U23` lock `sent` in the test body to pass `&mut *guard`, `sent.try_lock()` only tests the test's own guard, and `U23` cannot observe `snapshot` unblocking "only after the pass releases `sent`".
- **Fix:** Change `updater_pass` to take `sent: &Mutex<SentState>`, lock `sent` inside `updater_pass`, start the `work` timer *after* acquiring the lock (preserving "`work` excludes time spent waiting for `sent`"), and release the guard on return.

### B2. `process_request` checks `p.state.status.is_some()` before calling `send_snapshot`, bypassing `SentState`
- **Where:** Item 6 (L351-L356), Item 8 (L389-L396), `U23` (L570-L573), and session.rs#L1067-L1092.
- **Failing interleaving:** A pane in `ResyncSent` exits (`status` and `reader_done` set). The updater enters Step 3 holding `sent`, clones the final screen, and pauses in `before_queue` before queueing `screen` and `pane_exited`. A client `snapshot` arrives at `process_request` (session.rs#L1074-L1081), which checks `p.state.lock().status.is_some()` *before* calling `send_snapshot` (duplicating session.rs#L1090). It returns `Err(error("pane exited"))` immediately without taking `sent`, and `handle` (session.rs#L931-L932) queues `error` `pane exited` *before* the updater's pushed `screen` and `pane_exited`.
- **Fix:** Remove the redundant `status.is_some()` check at session.rs#L1074-L1081 so `snapshot` always enters `send_snapshot`, acquires `sent` first when subscribed, and checks `state.status.is_some()` under `sent`.

### B3. Mutant `M-u` survives `U12` because a full channel also blocks `pane_exited`
- **Where:** `U12` (L537-L539), `M-u` (L604), Item 5 Step 3 (L294-L306).
- **Failing scenario:** `U12` fills the channel so Step 2 defers `rows` (`FINAL`), then asserts Step 3 queues no exit. With `M-u` applied ("the exit step ignores `generation == pane.generation`"), Step 3 calls `claim_exit_by` and `tx.try_send(pane_exited)` — which *also* returns `Err(Full)` on the full channel, calls `release_exit`, and sends nothing. After the drain, the next pass sends `rows` then `pane_exited`, so `U12` passes and `M-u` survives.
- **Fix:** In `U12`, trigger Step 2 deferral by exhausting update permits (`UPDATE_ENTRIES` or `UPDATE_BYTES`) while leaving free capacity in `tx`. Because `pane_exited` requires no permit, `M-u` will queue `pane_exited` before `FINAL` and `U12` will go red.

### B4. Mutant `M-q` survives `U16` because `claim_exit_by` still enforces `closing` and `to_report`
- **Where:** `U16` (L550-L552), `M-q` (L600), Item 2 (L181-L186).
- **Failing scenario:** In `U16`, `orderly_shutdown_with` expires its 100 ms wait and `admit_bye` sets `state.in_flight = Some(1)` and `att.closing = true`, queueing `pane_exited` and `bye`. When `U16` runs `updater_pass` with `M-q` ("the exit step claims without checking `owed_to_updater`"), the exit step still calls `claim_exit_by(pane, Some(1), Updater)`, which still checks `current.closing` and `state.to_report(1)` (`in_flight != Some(1)`) and returns `None`. Nothing is queued and the pane is still dropped, so `U16` passes and `M-q` survives.
- **Fix:** Redefine `M-q` so the exit step sends `pane_exited` directly from `pane.state.status` without calling `claim_exit_by`, which directly tests the atomic claim (Fable S1) and fails `U16` with a duplicate `pane_exited`.

---

## SHOULD

### S1. Item 5 Step 3 drops a shutdown-claimed pane only when `in_flight == Some(id)`, missing `delivered == true`
- **Where:** Item 5 Step 2 & Step 3 (L273, L291-L293), session.rs#L735-L745 (`after_write`).
- **Failing interleaving:** `admit_bye` claims a `NeedResync` pane (`in_flight = Some(id)`) and queues `pane_exited` + `bye`. The writer writes `pane_exited` and runs `after_write`, setting `delivered = true` and `in_flight = None`. Before `handle` sets `stop = true`, `updater_pass` runs: `owed_to_updater(id)` is `false` (so Step 2 does not skip `NeedResync`), Step 2 queues a `resync` for an already-delivered exited pane, and Step 3 sees `in_flight == None != Some(id)`, leaving the pane in `SentState`.
- **Fix:** At the top of the per-pane loop (before Step 2), drop the pane and `continue` whenever `state.delivered || (state.status.is_some() && state.in_flight == Some(id))`.

### S2. `I8` (`slow_subscriber_never_blocks_the_pane_or_the_server`) fails on fast machines if `visible.pl` finishes 16 MiB within 2.0 s
- **Where:** `visible.pl` (L438-L440), `I8` (L469-L476).
- **Failing scenario:** On fast hardware (e.g., M4 arm64), `visible.pl` can finish writing 16 MiB in under 2.0 s (or under 0.5 s) and overwrite `MARKER_FILE` with `"DONE"`. Sampling `MARKER_FILE` as a numeric byte count at 0.5 s and 2.0 s then fails to parse `"DONE"`, and if it finished before 0.5 s, `second > first` is false. In addition, rewriting `MARKER_FILE` in place can be observed empty mid-write.
- **Fix:** Update `MARKER_FILE` atomically (`write temp + rename`), and in `I8` accept `second == "DONE"` (all 16 MiB drained during the stall) OR `second > first && second >= 512 KiB`.

### S3. The proposed 2b-1 / 2b-2 split puts 6 `rows`-dependent tests in 2b-1 and misplaces `U13` and `M-t`
- **Where:** "Where to cut this into two Luna runs" (L614-L626), `U8` (`L528`), `U20` (`L560`), `I1` (`L455`), `I6` (`L465`), `I7` (`L468`), `I12` (`L486`), `U13` (`L540`), `M-t` (`L603`).
- **Failing scenario:** 2b-1's interim rule produces no `rows` frames and has no row hashes, yet 2b-1 includes `U8`, `U20`, `I1`, `I6`, `I7`, and `I12`, every one of which asserts a pushed `rows` frame (and `U20` asserts blank hashes). They cannot pass in 2b-1 without changing their assertions and violating "Each part keeps the other's tests untouched and green". Also, `M-t` (named test `I14`, teardown in item 7) is listed under 2b-2 while both teardown and `I14` are in 2b-1, and `U13` is repurposed as `U22` in 2b-1 and omitted from 2b-2.
- **Fix:** Move `M-t` to 2b-1, move `U13` to 2b-2, and move `U8`, `U20`, `I1`, `I6`, `I7`, `I12` to 2b-2 (or define separate 2b-1-only control assertions if splitting).

### S4. `I14` never creates a pane, leaving its reattach assertions vacuous
- **Where:** `I14` (L490-L494).
- **Failing scenario:** `I14` never spawns a pane before testing attach A / attach B / reattach C. With zero live panes, `read_any(500 ms)` on unsubscribed reattach has no pane that could push, and `subscribe` -> "one `resync` per live pane" asserts 0 `resync`s (vacuous).
- **Fix:** Spawn a live `cat.sh` pane on attach A before detaching so `base` includes its threads and attach C's `subscribe` asserts 1 `resync`.

---

## NIT

- **N1 (`L666` vs `L689-L690`):** "What NOT to do" says "do not change A1b-2a's tests or call sites", while "Contract readers" updates 2a's `orderly_shutdown_with(limit, seam)` test callers to pass `UPDATER_WAIT`. Keeping `orderly_shutdown_with(limit, seam)` as a wrapper calling `orderly_shutdown_with_wait(limit, UPDATER_WAIT, seam)` (like `claim_exit`) avoids touching 2a's tests.
- **N2 (`L677-L679`):** The `OutFrame` producer list in "Contract readers" omits `finish_create` (session.rs#L787) and `send_list_with` (session.rs#L854), plus test literals (`exit_frame`, `full_channel_releases_the_claim`).
- **N3 (`L608`):** `M-y` (`no 16 ms floor`) is paired with `I4`, which only catches it when `work < 5.3 ms`; `U18` (`next_sleep(1 ms) == 16 ms`) catches `M-y` deterministically on any runner.
- **N4 (`L3`, `L268`):** `L3` still says `one open question for the operator (OQ1)` although OQ1 is answered and recorded at `L34-L37`; `L268` writes `st.start % n` without noting the `n == 0` guard.

---

## Completion Report

- **Files changed:** None (read-only review; `git status --short` clean in both `k3d-manager` worktree and `/Users/cliang/src/gitrepo/personal/t-rex`).
- **Gate / verification output:**
  ```
  $ hostname && uname -n
  m4
  m4

  $ git status --short && git -C /Users/cliang/src/gitrepo/personal/t-rex status --short
  (empty — exit code 0)
  ```
- **Shellcheck / tests:** Not applicable (no files modified; read-only review brief).
- **Credentials / secrets:** None present (no files changed).
- **Tests deleted or weakened:** None.
