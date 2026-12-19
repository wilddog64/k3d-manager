# Open P0/P1 bugs at session start, spec rev 1: blind review by Neon (2026-12-19)

All 10 findings accepted and folded into rev 2. Local links removed.

**Verdict:** READY WITH FIXES

1. **blocker** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L65]
   - **Problem:** An exited dispatch (`exited: true`) — including a crashed worker with non-zero `exit_rc` ([k3dm-codex-dispatch]) or an unlanded build sitting idle — is labeled `build finished, not landed` and treated as a fix in progress, suppressing the P0 rule line. Nobody is actively fixing it, and `exited: true` is untested in Tests 1–11.
   - **Fix:** Check `exit_rc`: render `build failed (rc <N>, <slug>)` when `exited` is true and `exit_rc != 0`, and `build finished, not landed (<slug>)` only when `exit_rc == 0`. Keep the P0 rule line whenever a P0 has no **running** build (`exited` is true or no matching build). Add a test covering both `exited=True, exit_rc=0` and `exited=True, exit_rc=1`.

2. **blocker** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L87]
   - **Problem:** Two spec-linking mismatches with existing repo conventions produce false `NO FIX IN PROGRESS`:
     1. Only `**Bug:**` and `**Parent:**` are matched, omitting `**Fixes:**` (required by [roadmap_plans.py] and [L211], and used in recent `v1.51.0` bug-fix specs) and `**Bugs:**` (used in `docs/plans/v1.50.0-security-public-exposure.md`).
     2. Filtering `project == "k3d-manager"` drops running fixes for cross-repo bugs whose docs live in `k3d-manager/docs/bugs/` (e.g., `tw-stock-demo` bugs), even though [k3dm-codex-dispatch] always resolves `--spec` inside `k3d-manager`.
   - **Fix:** Match `**Bug:**`, `**Bugs:**`, `**Fixes:**`, and `**Parent:**` anywhere in the header (including mid-line, as in [v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md]), running to the next `**…:**` label or end of header. Remove the `project == "k3d-manager"` filter (matching by resolved spec path under `root` already scopes to this repo's `docs/bugs/`), and update Tests 3 and 4 accordingly.

3. **blocker** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md]
   - **Problem:** Two parsing ambiguities can misreport real `docs/bugs/` files:
     1. Scanning is not constrained to top-level `docs/bugs/*.md`. `docs/bugs/archive/2026-08-20-pre-v1.26/` holds 208 archived `.md` files with no `Status` or `Priority`; recursive traversal (`rglob`) would emit 208 missing-priority bugs on every session start.
     2. "first `P0`-`P3` after `**Priority:**` in the header" is not restricted to the `**Priority:**` line. An unset `**Priority:** TBD` followed by `**Parent:** P0 ...` in the header would falsely classify the doc as `P0`.
   - **Fix:** Specify top-level `docs/bugs/*.md` only (ignore subdirectories such as `archive/`), and match `P0`-`P3` immediately after `**Priority:**` on that line (reuse `_PRIORITY_RE` from [prior_art.py] on the header, which matches every existing `**Priority:**` line in `docs/bugs/*.md`).

4. **blocker** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md]
   - **Problem:** `## Files` assigns `.claude/hooks/urgent-bugs.sh` and `.claude/settings.json` to Luna, but [k3dm-codex-dispatch] and [L1571-L1575] treat all `.claude/*` files as instruction files and refuse `land` without `--allow-instruction-files`.
   - **Fix:** Note explicitly in the spec that landing requires operator-approved `--allow-instruction-files` for `.claude/hooks/urgent-bugs.sh` and `.claude/settings.json` (or have Claude/operator apply the `.claude/*` wiring at land).

5. **should** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md]
   - **Problem:** Excluding only `role == "review"` still admits `role == "verify"` ([k3dm-codex-dispatch], [L1183], [L1757]). Also, when multiple open dispatches match one bug (e.g., an exited child and a running second child), no precedence is specified, so sorted dict overwrite can hide a running build behind an exited one.
   - **Fix:** Allowlist `role in ("", "build")`, test `role == "verify"` in Test 3, and specify deterministic precedence (prefer a running build over an exited one, or list all matching build slugs).

6. **should** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L64-L65]
   - **Problem:** (a) If an open P0/P1 or missing-priority file has a name failing `^[0-9A-Za-z._-]+\.md$` (e.g. spaces), the spec does not say whether to drop it (violating M1/N1) or substitute a safe placeholder. (b) The 30-item cap does not bound `<file names>` on the `N open bug(s) without a valid priority:` line, so many such files can blow past 9,000 characters or displace the rule line.
   - **Fix:** Render non-matching filenames as a fixed placeholder (e.g., `<unsafe filename>`) instead of dropping the bug, cap the missing-priority filename list within the 9,000-character budget while always keeping the rule line, and add an unsafe-filename case to Test 9.

7. **should** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L72]
   - **Problem:** Importing `hermes.prior_art` works under `/usr/bin/python3` (Python 3.9.6 on m4, ~43 ms, stdlib-only, no network/disk side effects; note [prior_art.py] parses `K3DM_EMBEDDINGS_MIN_INTERVAL` as `float` at import time). However, `urgent_bugs.py` itself could fail under `/usr/bin/python3` (3.9.6) while passing pytest under Homebrew Python (3.15.3) if it uses 3.10+ syntax (e.g. `X | Y` type annotations without `from __future__ import annotations`).
   - **Fix:** Require Python 3.9 compatibility in `## Rules`, import `hermes.prior_art` inside the top-level error handler (or let `urgent-bugs.sh` emit a hardcoded literal JSON fallback that does not require `python3` or `jq`).

8. **should** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L107]
   - **Problem:** `## Rules` omits `shellcheck .claude/hooks/urgent-bugs.sh` for the new shell hook, and Change 1 re-implements the six-word `Waiting on` parser instead of reusing `doc_waiting_on` from [prior_art.py].
   - **Fix:** Add `shellcheck .claude/hooks/urgent-bugs.sh` to `## Rules`, and reuse `hermes.prior_art.doc_waiting_on`.

9. **nit** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L91]
   - **Problem:** Change 3 and Test 7 describe exit `1` as normal for `open --json`, but [k3dm-codex-dispatch] hits `continue` before `found = True` in JSON mode, so `open --json` always exits `0` (only plain `open` exits `1`; `_dispatch_error` at [L489] exits `2`). Also, non-list JSON (e.g., `null` or `{}`) is not explicitly rejected.
   - **Fix:** Note that `open --json` normally exits `0` (accepting `0` or `1` with a JSON list of objects is fine) and treat non-list JSON as bad JSON.

10. **nit** — [2026-12-19-open-p0-and-p1-bugs-not-raised-at-session-start.md], [L55]
    - **Problem:** Sort position of `age unknown` (missing or invalid calendar date prefix) is unspecified under "P0 first, then oldest first".
    - **Fix:** Specify whether `age unknown` sorts after dated bugs (or first) and add an invalid-date case (e.g. `2026-02-30-….md`) to Test 5.

**Note on `.claude/settings.json` contract readers:** No existing test pins `.claude/settings.json` hook contents (only `scripts/tests/bin/codex_dispatch_scope.bats:169` tests `.claude/hooks/*` as an instruction-file scope block).

**Files changed:** none (read-only review).
