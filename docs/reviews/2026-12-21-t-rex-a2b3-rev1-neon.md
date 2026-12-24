# Neon review: t-rex A2b-3a and A2b-3b specs, rev 1

**Date:** 2026-12-21 · **Model:** gemini-4-neon-high · **Result:** taken in as rev 2 of both specs (all blocking and all other points)

Host: `m4-air.local`. Read-only review; **files changed: none** (no edits made, no rules gates run).

### A2b-3a (t-rex-v0.0.2-child-a2b3a-close.md) — **READY WITH FIXES**

**Blocking**
1. **Test 9 fails on macOS `/bin/sh`** (tests/attach.rs:64, src/server/session.rs:802-840,874): Interactive `/bin/sh` (bash 3.2 on m4) enables job control, placing `sleep 1000 &` in its own process group (`pgid = $! != sh_pid`), and defers `SIGHUP` until the 2 s `killpg(sh_pid, SIGKILL)` fallback, which leaves `sleep 1000` alive. **Fix:** Run the process in the shell's pgrp (`set +m; sleep 1000 & echo pid-$!` or `echo pid-$$; exec sleep 1000`), and note the 2 s `SIGKILL` (`signal: 9`) fallback in Facts.
2. **Mid-batch `Action::Close` leaks keys** (src/client/session.rs:124-215): Change 2 leaves `[Ctrl+B, 'x', 'y']` in one batch unspecified. Checking `closing` only at entry sends `'y'` to the pane (`CP-N3`); checking inside the loop without returning lets a 4th key through. **Fix:** On `Action::Close`, flush prior `buffered` bytes, set `closing = Some(focus)` and `dirty = true`, and if keys remain in that batch, cancel `closing` and return immediately; add a unit test for `[Ctrl+B, 'x', 'y']`.
3. **Unlisted broken landed tests** (src/client/keys.rs:155-158, src/client/session.rs:781-785): `prefix_behavior` asserts `Ctrl+B` then `x` == `Action::Nothing`, and `dirty_table` asserts `!s.take_dirty()` on the second `x` after `Ctrl+B, x` (which now closes the prompt and sets `dirty`). **Fix:** Add both to "Landed tests that change" (use an unbound key like `q`).

**Non-blocking**
1. **Resize mid-paste** (src/client/attach.rs:321-345): If `Event::Resize` splits `[Key('y'), Resize, Key('z')]` while `closing` is open, the second `session.input` sends `'z'`. **Fix:** Drop remaining keys in that `Msg::Input` batch once a question ends.
2. **20-column truncation** (src/client/widget.rs:159-179): `Close this pane? y/n` is 20 cols; clarify for Test 7 whether "too short" checks `prompt.len() > width` or `(prompt + notice).len() > width`.

### A2b-3b (t-rex-v0.0.2-child-a2b3b-settings.md) — **READY WITH FIXES**

**Blocking**
1. **Save permission/symlink gaps and race** (src/config.rs:88-120): `config::load` returns `Ok(None)` on `NotFound` (`:94`) before checking `dir` (`:101-108`) and skips `is_file()` (a FIFO blocks `attach`) and `O_NOFOLLOW`. Reusing that path on Save writes into a symlinked or group/world-writable `t-rex/` dir when `settings.json` is absent. Change 5 also omits `create_new(true)`, unique temp names, error cleanup, and refusing non-object JSON (`[]`) on Save. **Fix:** Check `dir` (not symlink, `is_dir`, `check_perms`) on Save even when `settings.json` is absent; open with `O_NOFOLLOW` and `is_file()`; cap read at 65,537 bytes; refuse non-object JSON on Save; write a unique `create_new(true)` `0600` temp file, remove on error, and recheck `dir`/target before rename. Add `[]` and unsafe-dir-without-file to Tests 4/6.
2. **Mutant 8 untested and `Session` purity conflict** (src/client/session.rs:168-206, src/client/attach.rs:148-181): A pure `Session` cannot check `new_pane_folder.is_dir()` "when the pane is made," and Mutant 8 has no test in Tests 1–15 and is unmapped in `Acceptance`. **Fix:** Emit `Step::NewPane` so `attach.rs` resolves `cwd` (and calls a public `session.set_notice`) for initial and split panes; add a missing-folder test mapped to `SE-M2`.
3. **Missing 1-pane text and unlisted broken tests** (src/client/keys.rs:38,206-270, src/client/widget.rs:226,336): Change 7 omits the 1-pane close prompt (`Close the last pane and leave t-rex? y/n`). Adding a prefix field breaks 9 `Keys(true)` literals in `prefix_table` (`keys.rs:206-270`), and Change 7 breaks A2b-3a's `question_is_drawn`. **Fix:** Define the 1-pane prompt in Change 7 and add "Landed tests that change" listing `prefix_table`, `question_is_drawn`, and `Session::new` callers if its signature changes.
4. **Ambient `XDG_CONFIG_HOME` leak in reattach tests** (tests/attach.rs:77-105,601-609,693-701): `Harness::attach_to` and two direct `blocking::Command` spawns do not set `XDG_CONFIG_HOME`, leaking real user settings and breaking Test 10 (which also needs the scratch `XDG_CONFIG_HOME` dir to exist). **Fix:** Create the scratch `XDG_CONFIG_HOME` dir in `Harness`, pass and assert it in `start_at`, `attach_to`, and both raw spawns.
5. **Unspecified notices and Mutant 5 / `SE-N3` gap** (Change 3, Tests 3–4): Change 3 gives no notice for `> 64 KiB` or `[]` in Test 3; Test 4 omits wrong-owner (Mutant 5) and non-default values proving `SE-N3`. **Fix:** Name both notices in Change 3; add non-default content and wrong-owner checks to Test 4.

**Non-blocking**
1. **Folder validation** (Change 6, src/server/pty.rs:46): Clarify whether "no variables" bans `$` inside absolute paths, and reject NUL bytes.
2. **Double-prefix + Alt & uid** (src/client/keys.rs:69-74, src/source.rs:108): Require `!ALT` on double-prefix; use `nix::unistd::getuid()` (src/client/attach.rs:71) rather than `source::current_uid()`.
