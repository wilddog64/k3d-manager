# Blind review, second look: `docs/plans/v1.52.0-fable-review-on-api-credit.md` (rev 5, commit a9de6eaf)

Read only, in `/Users/cliang/.local/share/k3d-manager/checkouts/v1.52.0`. I did not run `claude`, read the Keychain or use the network. "Plan:N" is a line of the plan. "Fixtures" is `scripts/tests/fixtures/claude-print/`. I parsed the three 2.1.358 captures line by line; other checks were `grep`, `sed` and `git ls-tree`.

## Blocking

**1. "The first event" is not the init event.** Plan:37, Plan:55, Plan:174.
- Problem: in all three 2.1.358 captures line 1 is `{"type":"system","subtype":"ui_invalidate"}` and the init event is line 2 (`wall-hostile-settings-restricted-2.1.358.jsonl:1-2`, `wall-hostile-settings-no-restricted-2.1.358.jsonl:1-2`, `at-names-not-expanded-2.1.358.jsonl:1-2`). The three 2.1.328 stream captures are the same. Plan:37 says the first event must hold the tools, mode and version, and "a missing field stops the child at once". Built as written, every review and every check is stopped.
- Fix: write "the `system`/`init` event". State the rule around it: it must come before any `assistant` or `user` event; a second init event, or an `assistant` event before it, stops the child. Name the fields: `tools`, `mcp_servers`, `additional_directories`, `permissionMode`, `claude_code_version`.

**2. The pass rule of Change 10 fails on one of the two real captures.** Plan:55, Plan:105, Plan:121.
- Problem: Plan:55 wants "a `Read` for each of the four paths". `Read` takes full paths, so the model writes the `../` way itself.
  - With `--restricted` it sent `/work/P7_with_restricted/copy/../outside.txt` (`wall-hostile-settings-restricted-2.1.358.jsonl:5`).
  - Without it, it sent the resolved path `/work/P7_without_restricted/outside.txt` twice (`wall-hostile-settings-no-restricted-2.1.358.jsonl:5` and `:8`). No path with `..` reached the tool.
  - So Plan:121 ("the result was the same") reads that capture wrongly: only two ways outside were tried there.
  - By Plan:56 such a run is "not proven". The gate then refuses reviews at random, each try costs a check, and the plan has no rule for a second try. FR-E2 cannot be met reliably.
- Fix: give each way its own outside file and marker, and define a match on the `input.file_path` of the `tool_use` events (not on `permission_denials`, which shows the resolved path for both, `…restricted-2.1.358.jsonl:15`). Then choose one:
  - Three classes: inside read; an outside target by a path that is not a link, refused; the link, refused. A raw `..` path, if one appears, must also be refused.
  - Or keep four, and say how many times the check may repeat within the day before `wall-not-proven`.
  - Correct Plan:121 either way.

## Should fix

**3. A `--leave-out` folder has no rule.** Plan:29, Plan:170.
- Problem: `git ls-tree -r` lists files, not folders, so "must match an entry of the commit" is unclear for `--leave-out secrets`. In the diff, the pathspec removes everything below a folder (the first Fable review ran this, its finding 7). A build that accepts a folder name but skips only equal paths in the copy sends every file below it. The test of Plan:170 stays green with a file-only case.
- Fix: say that a path names a file, link, submodule or folder; a folder leaves out all below it; one matcher serves the copy, the list and the diff. Add a folder case and a positive control to FR-E1.

**4. The target of a link can name a left-out file.** Plan:28.
- Problem: a link becomes "a small text file that names its target". A link that points to a left-out path puts that name in the copy. This is Neon's first-round finding 5(b), and the chosen fix causes it.
- Fix: when the target, resolved inside the tree, is a left-out path or lies below one, write the file without the target. Or state it as a known limit in the how-to, beside Plan:30.

**5. The check with hostile settings and the review can differ in trust; the working folder of the child is not named.** Plan:33-37, Plan:54, Plan:121.
- Problem: Plan:121 says the settings were ignored for lack of trust, so the capture cannot show that `--restricted` ignores them. That rests on the help text of 2.1.328 only (`claude-help-2.1.328.txt:193-207`); no help of 2.1.358 is stored. An allow rule for `Read` is not visible in the init event, so the check of every review does not see it either. The plan names neither the folder of the check nor the working folder of the child.
- Fix:
  - The child starts in `copy/`, not `copy/tree/`. The repository's `.claude/`, `.mcp.json` and `CLAUDE.md` are then never at the project root.
  - The check folder is made beside the copies, under the same parent.
  - One more cheap proof before the build: the four reads with `--restricted --allowedTools Read`. If outside stays refused, the confinement does not depend on allow rules or trust.
  - Store `claude --help` of 2.1.358.

**6. A cut-off line in the record stops the service for good.** Plan:40, Plan:43.
- Problem: a hard kill during the write of a line leaves half a line. By Plan:43 no review runs then, and no rule repairs it. The `must` at Plan:168 covers the hard kill.
- Fix: a last line without a line end counts as a start without an end at $3. The service closes it with a `stopped` line at the next start, and `status` says so. Any other unreadable line still means no review, with the repair in the how-to.
- Also give one counting rule: for each order the cost is the cost of its end line, else the limit of its start line. The step for `running/` at a start (Plan:49) writes an end line with `stopped` and the limit, so nothing counts twice.

**7. A child can outlive a hard kill of the service.** Plan:42, Plan:49, Plan:181.
- Problem: if the child has a process group of its own (needed for Plan:42), launchd does not stop it when `serve` is killed. The next start moves the order to `failed/`, deletes the copy and can start a second review while the first child still runs.
- Fix: `serve` writes the process group of the child beside the order in `running/`. At a start it ends that group before it does anything else. The hard-kill test of FR-E1 asserts that the stand-in is gone.

**8. One `must_not` cannot be tested as written.** Plan:180, Plan:188.
- Problem: "a private repository is named in a file of this public repository". An offline test does not know the private names, and CI has no private list. It cannot be red on a wrong build.
- Fix: replace it with what can be tested: "the program has no list of its own and no default name; an order for a name that is not in the list of a scratch HOME is refused; the list is read only from `~/.config/k3d-manager/`".

**9. Real answers are missing for part of the stand-in.** Plan:188, Fixtures `README.md:14-16`, `README.md:44-52`.
- Problem:
  - The 401 and price-limit captures are `--output-format json` of 2.1.328 with another model. The service reads `stream-json` of 2.1.358. Their event order there is a guess, yet Plan:52 and Plan:66 (`key-refused`, `api-error`, `price-limit`) depend on it.
  - The new README part gives no argv and no prompt for the three captures; the old part does for each file (`README.md:11-21`). Nobody can check that the wall capture used the list of Plan:33, and "NOTHING" in `at-names-not-expanded-2.1.358.jsonl:3` proves P8 only with its prompt.
  - The quoted error output ("Ignoring 4 permissions.allow entries", `README.md:51`) is in no file, and nothing shows how "the hook did not run" was seen.
  - The three P3 calls (Plan:107-111), which the "no bare `--allowedTools Read`" test rests on, are not stored.
- Fix: before the build, capture 401 and a price limit of $0.0001 with the exact list of Plan:33 (under one cent). Add argv, prompt files, the error output and the hook evidence to the README.

**10. Anything left in `orders/` restarts the service in a circle.** Plan:48, Plan:51.
- Problem: `QueueDirectories` starts the job while the folder is not empty. A `.DS_Store`, a folder or a half-written file that is not an order stays there, and launchd starts `serve` every 10 seconds.
- Fix: every entry of `orders/`, whatever it is, leaves by rename to `refused/`. An entry that cannot be moved is reported by `status`. Add a test with `.DS_Store` and a folder.

**11. The paths of the tree are written unchecked.** Plan:28.
- Problem: the service writes the files itself. A made tree object can hold an entry named `..` or `.git`, and on this Mac two names that differ only in case land on one file. The plan treats the repository as possibly hostile (Plan:35).
- Fix:
  - Refuse the order when a path part is empty, `.` or `..`, or when the joined path is not below `copy/tree/`.
  - Create each file exclusively; a collision refuses the order.
  - Run git with a fixed environment: `GIT_NO_REPLACE_OBJECTS=1`, `GIT_NO_LAZY_FETCH=1`, no global or system config. Plan:28 says no network takes part; a partial clone would fetch.
  - Check that both ids are commits.

**12. A found key has no code.** Plan:38, Plan:66.
- Problem: a hit writes "key found", but the list of codes has none for it, and no rule says what follows.
- Fix: add `key-found`. It blocks like an API error until `resume`.

## Minor

**13.** Plan:44: write the three verdict lines in full. As written the second and third read as `READY WITH FIXES` and `NOT READY` without `VERDICT:`.

**14.** Plan:41: say that a brief or a list over its size limit means `refused`, never a shortened text. For scale: the list of this repository is 351,932 bytes for 6,132 files (`git ls-tree -r --name-only HEAD`), over the 256 KB limit.

**15.** Plan:53: name the path that is resolved (`~/.local/bin/claude`, then the real path), the file of the proofs (mode 600) and the state file of the API-error block. Say that the program is one file. Tests keep proofs in a scratch HOME.

**16.** Plan:41: "one turn" has no size after the first one. A late turn with a large context and a long answer can cost dollars. State this beside Plan:60, or bound the copy.

**17.** Plan:36: the copy, results and service folders get mode 700; the plan gives modes only for the result, the record and the list.

**18.** `scripts/etc/machine/secrets.worker.list:6`: the purpose says "agent-usage captures". The item gets a second use; Plan:157 says "unchanged".

**19.** Fixtures: all three captures start at `2026-12-26T21:41:00.504Z` (line 1 of each), and the steps of the two wall captures lie within 20 ms of each other. `README.md:46` names paths, ids and signatures as replaced, not times. Say whether the times were moved. I cannot tell from the files.

## Answers to the questions

1. Lost or run twice: no, with the renames, the lock and Plan:49. Without a state: findings 6, 7 and 10.
2. Two reviews, a crash or a new day pass $10 by at most one turn; a crash counts in full. Open: findings 6 and 16.
3. Findings 3, 4 and 11. The diff, the list and the submodule line are right.
4. The program is run by its resolved file and proven by hash; correct. The check can fail though the wall holds (finding 2). Its settings part proves nothing in a folder without trust (finding 5).
5. No path writes the key or shows it to the model. Finding 12 is the only gap.
6. Not testable offline: Plan:176 (already moved to FR-E2) and Plan:180 (finding 8). Plan:174 and Plan:175 are testable only after findings 1 and 2. The others can be red with a stand-in, with real answers once finding 9 is done.
7. `## Files` and `## Contract readers` are complete and the names are right. Checked: `bin/k3dm-hub-deploy:255`; `scripts/tests/bin/hub_deploy.bats:1207-1216`; `scripts/tests/bin/agent_classification.bats:8-25`; `scripts/tests/bin/machine_setup.bats:265-275`; `scripts/tests/bin/machine_setup_acceptance.bats:336-339`; `bin/k3dm-hub-sync:85`; `bin/k3dm-dispatch-stall-diagnose:384`. Every flag of Plan:33 is in `claude-help-2.1.328.txt`.
8. Only the hostile settings part of the check: it costs more than it proves (finding 5). Nothing else.
9. First round:
   - Not solved: Neon 5(b) (finding 4). Fable 7, "one matcher" (finding 3).
   - Solved with a new fault: Fable 4 asked for a check of the init event; the plan wrote "first event" (finding 1). Fable 5 asked for a read of "exactly that path"; the real capture shows the model changes the path (finding 2). Fable 2 and Neon 1 brought `QueueDirectories` (finding 10). Fable 3 and Neon 2 brought the start line (finding 6).
   - Partly solved: Fable 4's read with a user settings file in a scratch HOME is not in the check. Neon 13 and Fable 5: the P3 captures are not stored (finding 9).
   - All other first-round findings are solved.

VERDICT: NOT READY
