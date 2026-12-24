# Neon second review: test lock on m4 (shared budget, part 1), rev 2 (2026-12-20)

**Reviewer:** `gemini-4-neon-high`, dispatch `review-test-lock-r2-neon`, brief `docs/plans/review-2026-12-20-shared-budget-part-1-test-lock-r2.md`
**Result taken over in:** `docs/plans/shared-budget-limits-part-1-test-lock.md` rev 3

**Verdict: READY WITH FIXES**

### 1. Rev 1 Blocking Findings (B1–B8)

- **B1 — Closed** ([shared-budget-limits-part-1-test-lock.md]:46, [:50]:50, [:69]:69, [:76]:76; live-probed on `m4-air.local` that `os.killpg(pgid, 0)` returns `0` while any grandchild is alive even if the leader is a zombie, `EPERM` when only zombies remain, and `ESRCH` once reaped).
- **B2 — Closed** ([shared-budget-limits-part-1-test-lock.md]:41, [:46]:46, [:63]:63, [:69]:69).
- **B3 — Closed** ([shared-budget-limits-part-1-test-lock.md]:49, [:60]:60, [:75]:75, [:80]:80, [:98-99]:98-99).
- **B4 — Closed** ([shared-budget-limits-part-1-test-lock.md]:60, [:72]:72, [:83]:83).
- **B5 — Closed** ([shared-budget-limits-part-1-test-lock.md]:37, [:68]:68; see new defect #2 below on L7's `bash -c` test input).
- **B6 — Closed** ([shared-budget-limits-part-1-test-lock.md]:36, [:39-42]:39-42, [:66-67]:66-67).
- **B7 — Closed** ([shared-budget-limits-part-1-test-lock.md]:30, [:80]:80, [:97]:97; verified [codex_dispatch_land.bats]:60 is the only bash 4+ construct across the target BATS and shell files).
- **B8 — Closed** ([shared-budget-limits-part-1-test-lock.md]:51-55, [:81]:81).

---

### 2. New Defects in Rev 2

1. **G8 cannot fail on the `open ... or die` bug if the stub `ps` exits 1** ([shared-budget-limits-part-1-test-lock.md]:76, [fast_gate.sh]:16-18)
   - **Cause:** G8 specifies `"with a ps on PATH that fails"`. Probed on `m4-air.local` with Perl: an executable `ps` script running `exit 1` causes `open my $ps, "-|", "ps", "-axo", "pid=,ppid="` to return **true** (child PID), skipping `or die "ps: $!\n"` (and `close $ps;` at `:18` ignores exit status). G8 therefore passes even on the unfixed `or die` code.
   - **Fix:** Require G8's stub `ps` on `PATH` to fail `exec` itself — e.g. an executable file with a nonexistent interpreter `#!/nonexistent/interpreter` (probed on `m4-air.local`: `open` returns false and `or die` aborts with exit 1 before `kill "KILL", -$pid`).

2. **L7's `bash -c` case never exercises Change 1 rule (c)** ([shared-budget-limits-part-1-test-lock.md]:37, [:68]:68)
   - **Cause:** Change 1 rule (b) matches any argument that *starts with* `NAME=` and replaces everything after `=` with `***`; rule (c) applies `"Inside every other argument, for example the text after bash -c"`. In L7's second case (`bash -c "TOKEN='pqr 678' true"`), `argv[2]` is `"TOKEN='pqr 678' true"`, which starts with `TOKEN=` and is swallowed by rule (b) before rule (c) ever runs. A worker can omit or break rule (c) completely (leaking secrets in `land --test 'pytest --token "abc 123"'`) and L7 still passes.
   - **Fix:** Change L7's second case so the `-c` script does **not** start with `NAME=`, e.g. `bash -c "true; TOKEN='pqr 678' --token \"stu 901\" true"` (copying the holder file while running), and assert `TOKEN=***`, `--token ***`, and `true` are present while `pqr`, `678`, `stu`, and `901` are absent.

3. **G1's stub lock can hang indefinitely on the `no loop marker (G1)` mutant** ([shared-budget-limits-part-1-test-lock.md]:75, [:135]:135)
   - **Cause:** `fast_gate_lock.bats` defines `"stub lock writes its arguments and then runs them"` with no recursion bound. If `K3DM_FAST_GATE_LOCKED` is missing (worker mistake or the named mutant `no loop marker (G1)`), `fast_gate.sh` and the stub loop via `exec` forever.
   - **Fix:** Specify that the stub lock exits non-zero (e.g., 99) if its call log already has more than 5 lines, so a broken loop marker fails fast instead of hanging.

---

### 3. Remaining Worker Ambiguity Changing Behaviour

1. **Change 3 non-executable lock fallback vs the gate step** ([shared-budget-limits-part-1-test-lock.md]:51)
   - **Ambiguity:** When `$lock` is not executable, Change 3 says `"print land: test lock not found, running without it and run as today"`. If a worker omits `K3DM_TEST_LOCK_BIN` and `K3DM_TEST_LOCK=0` when invoking `scripts/ci/fast_gate.sh` on that fallback path, `fast_gate.sh` falls back to `$tree/bin/k3dm-test-lock` (running the worktree's own lock, contradicting F7) or prints a second warning.
   - **Fix:** State that when `$lock` is not executable, `land` passes `K3DM_TEST_LOCK=0` to the gate step (and treats any non-zero exit, including 75, as today).

---

### Completion Report

- **Machine verified:** `m4-air.local` (`hostname && uname -n`)
- **Files modified:** none (read-only review; `git status --short` is clean; `memory-bank/` untouched)
- **Rules gates / tests:** not applicable to this read-only review brief (no production or test files modified; `shellcheck -S warning scripts/ci/fast_gate.sh bin/k3dm-codex-dispatch` exited 0; live macOS `killpg` and Perl `open`/`ps` probes ran cleanly in memory).
- **Credentials / tests confirmation:** no files changed, no credentials or secrets introduced, no tests deleted or weakened.

