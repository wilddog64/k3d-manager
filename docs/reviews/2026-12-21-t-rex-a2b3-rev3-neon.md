# Neon review: t-rex A2b-3a and A2b-3b specs, rev 3

**Date:** 2026-12-21 · **Model:** gemini-4-neon-high · **Result:** taken in as rev 4 of A2b-3b; the points about the landed A2b-3a are its corrections C1 to C5. Different from the advice: C4 keeps the waiting close after another error

**Rev 1 check:** All 8 blocking and 4 non-blocking points from [2026-12-21-t-rex-a2b3-rev1-neon.md] are reflected in rev 3 of both specs (except a small gap in landed A2b-3a `02cebff` noted below).

---

### A2b-3a ([t-rex-v0.0.2-child-a2b3a-close.md], rev 3) — **READY WITH FIXES**

**Blocking**
1. **Close all + waiting split misses two paths** ([t-rex-v0.0.2-child-a2b3a-close.md:50-55]; landed [session.rs:188], [session.rs:378]):
   - With 1 pane and a split waiting (`pending.is_some()`), `X` treats 1 pane as `x` (`Question::One`), so `y` never sets `close_waiting_split` and leaves the split pane alive.
   - With 2+ panes and a split waiting, if existing panes exit before `pane_created` arrives, `session.rs:378` returns `Step::LastPaneExited` on the last known pane and exits without closing the arriving split (leaving it and the server running).
   - **Fix:** Treat `X` as `Question::All` whenever `panes.len() > 1 || pending.is_some()`, and defer `LastPaneExited` while `close_waiting_split` is set until `pane_created` (then close it) or `new_pane` error.
2. **`Question::All` when pane count drops to 1 while open** ([t-rex-v0.0.2-child-a2b3a-close.md:51-52]; landed [session.rs:365-385], [session.rs:422-426]):
   - If 2 panes drop to 1 while `Question::All` is open, the prompt becomes `Close the last pane and leave t-rex? y/n`, yet `closing` stays `Question::All`, exiting with `t-rex: all panes closed` (and causing A2b-3b `a` to save the wrong key).
   - **Fix:** Downgrade `Question::All` to `Question::One(remaining)` on `pane_exited` when 1 pane and no waiting split remain.

**Non-blocking**
1. **Test 13 & landed `02cebff` test gaps** ([t-rex-v0.0.2-child-a2b3a-close.md:86-87], [session.rs:1029-1064], [session.rs:1168-1208], [session.rs:394-400]): Test 13 omits prefix in `X, y in one batch`; landed `close_all_asks_and_closes_each` skipped both `[Ctrl+B, X, y]` and `single = false`, `paste_never_answers` ran `[Ctrl+B, x, y, z]` only with the question already open, and `close_pane` errors don't clear `close_waiting_split`. **Fix:** Specify `[Ctrl+B, X, y]`, test mid-batch `x`/`X` from closed state, and clear `close_waiting_split` on non-`pane exited` `close_pane` errors.

---

### A2b-3b ([t-rex-v0.0.2-child-a2b3b-settings.md], rev 3) — **READY WITH FIXES**

**Blocking**
1. **Unlisted landed tests broken by A2b-3b** ([t-rex-v0.0.2-child-a2b3b-settings.md:71-76], [keys.rs:187], [session.rs:1172], [session.rs:1207], [attach.rs:596], [attach.rs:696]):
   - `keys.rs:187` (`close_actions_require_plain_x_after_prefix`) uses `Keys(true)` (breaks compile once `Keys` adds the prefix field).
   - `session.rs:1172,1207` (`close_all_asks_and_closes_each`) assert exact `status_text()` without `, a = never ask again` (broken by Change 7).
   - `tests/attach.rs` direct `blocking::Command` starts are now at lines 596 and 696 (not 603 and 703).
   - **Fix:** Add both tests to "Landed tests that change" and update the `tests/attach.rs` line numbers.
2. **End-to-end persistence of `ask_before_close_all` / `SE-N4` untested & `attach_to` XDG trap** ([t-rex-v0.0.2-child-a2b3b-settings.md:80-90], [attach.rs:78]):
   - Test 8 tests `SaveNeverAsk` only in pure `Session`; Test 10 tests only `x` across restart; Tests 2/5 don't require distinct booleans or saving each key separately. A wiring bug in `attach.rs`/`settings.rs` mapping both keys together passes all 15 tests (`SE-N4`/`SE-E1` gap).
   - `Harness::attach_to` creates a fresh `short_tempdir()`; placing `XDG_CONFIG_HOME` there hides Test 10's saved file.
   - **Fix:** Test distinct booleans and independent saves in Tests 2/5; extend Test 10 to check `X` still asks after `a` on `x` + restart, then `a` on `X` persists across restart; require `attach_to` to share `XDG_CONFIG_HOME` under `home`.
3. **Save race check misses in-place edits; `X` + 1 pane/waiting split ambiguity** ([t-rex-v0.0.2-child-a2b3b-settings.md:38-44]):
   - Rechecking only `(dev, ino)` before `rename` misses in-place edits (`fs::write`/truncate-write keep the same inode), overwriting concurrent changes and breaking Test 6 if it uses `fs::write`.
   - With 1 pane + waiting split and `ask_before_close: false, ask_before_close_all: true`, Change 4 would close without asking and miss the split; with 2 → 1 pane while `X` is open, `a` saves the wrong key unless downgraded.
   - **Fix:** Compare `(dev, ino, len, mtime, mtime_nsec)` on the file and `(dev, ino)` on `dir` before `rename` (test both in-place edit and replace in Test 6); align Change 4 with A2b-3a's fix above.

**Non-blocking**
1. **Prefix + Alt entry & status-row test** ([t-rex-v0.0.2-child-a2b3b-settings.md:52-54], [keys.rs:90]): Exclude `ALT` when entering prefix (`keys.rs:90`), and assert `Ctrl+A: press the next key` in Test 15 or `session.rs`.
2. **Batch after `ask == false` & pasted `a`** ([t-rex-v0.0.2-child-a2b3b-settings.md:38-40,85]): Specify whether `[Ctrl+B, x, z]`/`[Ctrl+B, X, z]` with `ask == false` drops trailing keys like `Detach`, and add multi-key `[a, Enter]`/`[Ctrl+B, x, a]` to Test 8.
3. **Missing `~/.config` parent, notice precedence & Test 4 uid** ([t-rex-v0.0.2-child-a2b3b-settings.md:37,43,47,81]): Confirm refusing to create missing `~/.config` on macOS is intended; don't let initial `new_pane_folder not found` overwrite a load-time notice; pass wrong `uid` into `settings::load`'s inner function in Test 4.
