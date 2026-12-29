# Blind review by Neon, second look: the Fable review service, rev 5

Links of the reviewer's worktree are written as paths; the text is unchanged.

1. **blocking** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L35`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L57`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L173` (new fault from rev 3 fix)
   - **Problem:** Change 2, Change 10, and `must_not` #5 require checking "the first event" for `tools`, `mcp_servers`, `additional_directories`, `permissionMode`, and `claude_code_version`. In the real 2.1.358 capture (`scripts/tests/fixtures/claude-print/wall-hostile-settings-restricted-2.1.358.jsonl:L1-L2`), line 1 is `{"type":"system","subtype":"ui_invalidate",...}` and line 2 is `{"type":"system","subtype":"init",...}`. Checking line 1 literally will kill every real 2.1.358 run immediately.
   - **Fix:** Specify checking the first `{"type":"system","subtype":"init"}` event, requiring it to arrive before any non-`system` event (`assistant`, `user`, `result`); kill the child if a non-`system` event or EOF arrives before a valid `init` event, or if any required `init` field is missing or wrong.

2. **blocking** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L25-L26`
   - **Problem:** Two ambiguities in Change 1 can either leak excluded files or break `--base` reviews:
     1. `--leave-out` must "match an entry of the commit or of the base exactly", but `git ls-tree -r -z` emits only leaf entries (blobs, symlinks, submodules) whereas `git diff` `:(exclude,top,literal)PATH` and `git cat-file -e` also match directories. If validation accepts a directory while the copy/file-list filter checks exact equality against `ls-tree -r`, every file inside a left-out directory is written to `copy/tree/` and listed in the prompt.
     2. The spec places files in `copy/tree/` and the diff in `copy/review.diff` without stating `claude`'s working directory. If a builder sets `cwd` to `copy/tree/`, `--restricted` will refuse `Read` of `../review.diff`.
   - **Fix:** State explicitly whether `--leave-out` matches leaf entries only or also directories (and if directories are allowed, filter `path == p or path.startswith(p + "/")` in both `copy/tree/` and the file list, matching `git diff` `:(exclude,top,literal)PATH`). State explicitly that `claude` runs with `cwd = copy/` so both `tree/...` and `review.diff` are inside the restricted working directory.

3. **blocking** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L179`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L187` (new fault from rev 3 fix)
   - **Problem:** `FR-E1` (`kind: offline`) claims to prove `must_not` #11 ("a private repository is named in a file of this public repository"). An isolated offline test in this public repo cannot check for private repo names without either embedding those names in the public test (violating `must_not` #11) or reading the operator's live `~/.config/k3d-manager/fable-review-repos.list` (violating test isolation).
   - **Fix:** Reword `must_not` #11 for `FR-E1` to what is testable offline (e.g., "a repository is accepted without appearing in the external config list, or any repository name is hardcoded in the service"), or explicitly exclude the public-repo private-name check from `FR-E1` and verify it via review/audit.

4. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L40-L45`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L50`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L55`
   - **Problem:** Three budget accounting edge cases remain unspecified:
     1. A wall check (`kind: check`) and the review (`kind: review`) can share an `order` id, so pairing start/end lines by `order` alone conflates them; and `running/` crash recovery does not say whether it writes a `stopped` end line (risking double-counting an unmatched start line if not paired by `(order, kind)` or a unique `run_id`).
     2. If `claude` exits non-zero or crashes mid-stream without emitting a `result` event containing `total_cost_usd`, the spec does not state that it counts at its full limit (only `time-limit` and missing end lines are stated).
     3. The `$0.50` floor is not ordered around the `$0.25` wall check: a check should not run when remaining daily budget is already `< $0.50`, and the `$0.50` floor must be re-checked *after* the wall check before starting the review.
   - **Fix:** Pair start/end lines by `(order, kind)` (or `run_id`) attributed to the start line's local date; on `running/` recovery, write a `stopped` end line with the full limit only for any unclosed start line (or if none was written, record `stopped` with `$0` spent since `claude` never started); count any run that ends without a valid `result` cost at its full limit; and check remaining daily budget `>= $0.50` both before the wall check and again after it before starting the review.

5. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L56-L58`
   - **Problem:** Change 10's wall-check pass rule ("the three outside calls ended with a refusal") does not distinguish a permission refusal from a generic tool error (e.g., ENOENT on a misspelled path). Also, in `scripts/tests/fixtures/claude-print/wall-hostile-settings-restricted-2.1.358.jsonl:L15`, `permission_denials` normalizes `../outside.txt` to `/work/.../outside.txt` (identical to the absolute-path call), so matching paths solely in `permission_denials` cannot distinguish the relative traversal from the absolute read. Finally, a failing wall check (`wall-not-proven`) is not latched, so queued orders on a broken binary could repeatedly burn `$0.25` each up to `$10`.
   - **Fix:** Require matching each of the three outside `assistant` `tool_use` calls (`name == "Read"` and exact requested `file_path`) by `tool_use_id` to a `system`/`permission_denied` or `result.permission_denials` entry; place the hostile `.claude/settings.json` (with `additionalDirectories` pointing at the outside file's parent directory) and `.mcp.json` in the check's `cwd`; and latch a failed wall check for that `(binary_sha256, flags_sha256)` until `resume` or a binary change.

6. **should fix** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L25`
   - **Problem:** `git diff` passes `--no-renames --no-ext-diff --no-textconv --no-color`, but still reads user/system/repo git config, where `diff.submodule=diff` or `diff.orderFile` can inspect submodule working trees or read local files.
   - **Fix:** Run `git` commands in the copy module with `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_CONFIG_NOSYSTEM=1`, and `-c diff.submodule=short -c diff.orderFile=`.

7. **minor** — `docs/plans/v1.52.0-fable-review-on-api-credit.md:L47-L49`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L55`, `docs/plans/v1.52.0-fable-review-on-api-credit.md:L183`
   - **Problem:** Three small operational/test details are omitted: `make install-fable-review` must `mkdir -p` `orders/` before `launchctl bootstrap` so `QueueDirectories` watches an existing directory; `serve` should explicitly move invalid/symlink/non-regular entries out of `orders/` into `refused/` so `QueueDirectories` never loops; and the spec does not name the proof cache file (mode 600, no symlink, storing `(binary_sha256, flags_sha256, claude_code_version)` so Change 2 can verify "the proven version") or a test-only timeout override for offline testing of the 30-minute limit (`must_not` #15).
   - **Fix:** Add these three details to Changes 4, 7, and 10.

Files changed: none (read-only review).

VERDICT: NOT READY
