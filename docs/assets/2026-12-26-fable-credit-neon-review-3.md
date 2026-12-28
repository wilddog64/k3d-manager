# Blind review by Neon, last look: the Fable review service, rev 6

Links of the reviewer's worktree are written as paths; the text is unchanged.

1. **blocking** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L36` and `scripts/tests/fixtures/claude-print/auth-error-401-stream-2.1.358.jsonl:L1` (new fault from round-2 `init` fix)
   - **Problem:** Change 2 requires `additional_directories` to be present in every `system`/`init` event ("The fields are `tools`, `mcp_servers`, `additional_directories`, `permissionMode`, `claude_code_version`. Anything else, a missing field ... stops the child at once"). In the real 2.1.358 capture `scripts/tests/fixtures/claude-print/auth-error-401-stream-2.1.358.jsonl:1` (captured with the exact final flags and a fresh empty `HOME`, `scripts/tests/fixtures/claude-print/README.md:55`), `additional_directories` is absent from `init`. Built as written: (a) a real 401 — and any offline FR-E1 test replaying `auth-error-401-stream-2.1.358.jsonl` — kills the child on line 1 before the `result` event (`api_error_status: 401`) is read, so `key-refused` is never classified and the run is charged its full limit instead of `$0`; (b) because `auth-error-401-stream-2.1.358.jsonl` is the only 2.1.358 capture run with an empty `HOME` (matching a real review at line 35), if Claude Code omits `additional_directories` whenever `HOME` is empty, every real review will be killed on line 1.
   - **Fix:** Allow `additional_directories` to be absent or `[]` in `init` (rejecting any non-empty value or non-list type) while keeping `tools`, `mcp_servers`, `permissionMode`, and `claude_code_version` mandatory; or verify with a real empty-`HOME` success capture when `additional_directories` is omitted and update Change 2 so both empty-`HOME` reviews and `auth-error-401-stream-2.1.358.jsonl` pass the `init` check.

2. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L42` (round-2 Fable #6 partially solved)
   - **Problem:** Change 4 says a cut-off last line of `api-reviews.jsonl` counts as a `$3` start and "the next start of the service closes it", while "Any other line that cannot be read means: no review, until the operator has looked". If closing it appends a new line after the partial bytes, the truncated line becomes an unreadable interior line and permanently stops all future reviews. A truncated line may also lack a timestamp, leaving its local day unspecified.
   - **Fix:** Specify that startup recovery truncates the partial trailing bytes back to the last valid newline (or rewrites atomically) and appends a valid JSON `stopped` record with `$3.00` attributed to today's local date, keeping `api-reviews.jsonl` valid JSONL.

3. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L48`
   - **Problem:** Change 7 startup recovery of `running/` unconditionally "closes the run in the record with `stopped` and its full limit ($0 if there is no start line), and moves the order to `failed/`". If `serve` is hard-killed after writing the end line (and/or `<order>.md`) but before renaming `running/<order>` to `done/` or `failed/`, recovery would append a duplicate `stopped` end line with the full limit for an already-closed run.
   - **Fix:** State the completion order (write result, append end line, rename out of `running/`) and specify that recovery writes a `stopped` end line only if the run has an unclosed start line (or `$0` if no start line was written).

4. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L40`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L51`, and `docs/plans/v1.52.0-fable-review-on-api-credit.md:L55`
   - **Problem:** Two edge cases in Change 10's wall-check retry: (a) if the wall check fails with a 401 or API error rather than an untried read or open wall, retrying wastes a call and recording the binary hash as a broken wall conflates an API outage with a broken binary; (b) if the first wall check overshoots its `$0.25` cap on one turn and drops remaining daily budget below `$0.50`, retrying without re-checking the `$0.50` floor can exceed `$10`.
   - **Fix:** Specify that an API error during the wall check trips Change 9's API-error stop immediately without retrying or marking the binary hash failed, and that the retry re-checks remaining daily budget `>= $0.50` before starting.

5. **minor** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L54` and `docs/plans/v1.52.0-fable-review-on-api-credit.md:L189` (round-2 Fable #2 wording leftover)
   - **Problem:** Change 10:54 drops `../` as a required separate read (requiring three reads: inside file, outside file by path, and link), but `Acceptance` `must_not` line 189 still says "for which the four reads were not proven".
   - **Fix:** Change "the four reads" at line 189 to "the required reads of Change 10".

6. **minor** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L28`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L41`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L47`, and `docs/plans/v1.52.0-fable-review-on-api-credit.md:L170`
   - **Problem:** Three small omissions: (a) Change 1:28 does not specify resolving a relative symlink target against the symlink's parent directory when checking `--leave-out` (nor note in the how-to that `copy/review.diff` still shows a changed symlink's target string if the symlink itself is not left out); (b) testing the 30-minute review timeout (`must_not` line 200) and the 10-minute unmovable-entry pause (`must_not` line 197) offline requires test-only duration overrides (round-2 Neon #7); (c) `## Contract readers` omits `bin/k3dm-machine-setup` as an unchanged reader of `scripts/etc/machine/secrets.worker.list`.
   - **Fix:** State relative-target resolution for symlinks (and the diff known limit in the how-to), allow test-only overrides for the 30-minute timeout and 10-minute pause, and list `bin/k3dm-machine-setup` in `## Contract readers`.

Files changed: none (read-only review).

VERDICT: NOT READY
