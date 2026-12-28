# Blind review: `docs/plans/v1.52.0-fable-review-on-api-credit.md` (rev 3, commit 220bd9ec)

Read only. I did not run `claude`, read the Keychain or use the network. "Plan:N" is a line of the plan. I ran two read-only checks: `git diff` in the checkout, and `ls` of the installed `claude` link.

## Blocking

**1. The fixed flag set cannot hold as written.** Plan:29, Plan:31, Plan:144.
- Problem: the set at Plan:29 is `--bare --tools Read --permission-mode dontAsk --permission-prompts none --strict-mcp-config --no-session-persistence`. Plan:144 forbids "any other flags than the fixed set". The call also needs `-p`, `--output-format`, `--model` and `--max-budget-usd` (Plan:31 needs the limit). The Change section never names the model; only Plan:14 does. The existing call has all four at `bin/k3dm-dispatch-stall-diagnose:543-555`.
- Fix: write the full argv in one place: `-p --bare --output-format stream-json --verbose --model claude-fable-5-2 --max-budget-usd <checked> --tools Read …`. Say that only the limit value changes, that the prompt goes on stdin, and that the child environment is PATH, HOME, LANG, TMPDIR and the key (as at `bin/k3dm-dispatch-stall-diagnose:541-542`).

**2. The life of an order is not defined, so orders can be lost, run twice or loop.** Plan:35, Plan:37, Plan:26, Plan:48.
- Problem: "started by a new file" names no launchd key. No template in `scripts/etc/launchd/` uses `WatchPaths` or `QueueDirectories` (grep: none), so this behaviour is new and unproven.
  - With `WatchPaths`, an order placed while a review runs, or one that waits over a restart or login, gets no event and stays in "waits".
  - With `QueueDirectories`, launchd restarts the job while the folder is not empty. Refused or failed orders that stay there give a restart loop, against Plan:149.
  - `order` does not write the file atomically, so the service can read half a JSON and refuse a good order.
  - After a hard kill, an order in "runs" has no rule: run again (paid twice) or failed.
  - An order that meets a full day ($10) has no rule: refused or waiting. If it waits, nothing wakes the service at midnight.
  - The plan does not say whether `order` returns at once or waits. Exit codes 3 to 8 (Plan:48) then have no clear owner.
- Fix:
  - Name the key: `QueueDirectories` plus `RunAtLoad`.
  - `order` writes to a temp folder and renames into `orders/`.
  - `serve` takes a lock, then moves each order `orders/` → `running/` → `done/`, `failed/` or `refused/` by rename, so `orders/` is empty when it exits.
  - At start, anything in `running/` goes to `failed/` with reason "service stopped", is never rerun, and counts at its full limit.
  - A full day means refused with reason "day limit".
  - Add a P-item that proves the launchd start on the M4.

**3. The cost of a crashed review is not counted.** Plan:31, Plan:33, Plan:148.
- Problem: the record gets one line with tokens, cost and exit code, so it is written at the end. A SIGKILL, power loss or logout during a review leaves no line, and the next start counts $0 for it. With finding 2 (rerun after a crash), a crash loop spends $3 each round with no day limit. The check of Change 10 (Plan:38, "counts for the day") has no kind of record line either.
- Fix: write and fsync a "start" line (order id, kind review or check, limit given) before the child starts, and an "end" line after. The day sum takes the end cost, or the full limit for a start without an end. A record line that cannot be parsed means no review runs.

**4. Settings files can open the wall, and the four reads do not test this.** Plan:29, Plan:38, Plan:86-92.
- Problem: Plan:91 proves that an allow rule for `Read` opens all three outside reads. The same kind of rule can come from a settings file.
  - The `--bare` help text lists what it skips: hooks, LSP, plugin sync, attribution, auto-memory, prefetches, keychain reads, CLAUDE.md discovery. It does not list settings files (`scripts/tests/fixtures/claude-print/claude-help-2.1.328.txt:40-59`).
  - The copy is the reviewed repository, and it can carry `.claude/settings.json`. This repository tracks one (`git ls-files .claude`; its allow list is empty today).
  - The operator's `~/.claude/settings.json` can change with no version change, so a proof keyed by version goes stale.
  - I could not test whether `--bare` reads these files; this is unproven in both directions.
- Fix:
  - Add `--restricted` to the set. The help documents it: it "ignores user, project and local settings files" and "confines the file tools to the working directories" (`claude-help-2.1.328.txt:193-207`).
  - Add a fifth and sixth read to P3 and Change 10: the four reads with a `.claude/settings.json` in the folder that allows `Read` and names an additional directory, and the same with a user settings file in a scratch HOME.
  - In every review, check the init event and kill the child on any difference: `tools == ["Read"]`, `mcp_servers == []`, `additional_directories == []`, `permissionMode == "dontAsk"`, `claude_code_version` equal to the proven one. All these fields exist in `scripts/tests/fixtures/claude-print/tools-read-grep-glob-init-2.1.328.jsonl`.

**5. The check of Change 10 has no pass rule, and its real answers are not in the repository.** Plan:38, Plan:122, Plan:153, Plan:113-124.
- Problem: the plan does not say how "refused" is read: model text, `permission_denials`, or a tool result. If it is read from the answer text, a model that never calls `Read` on the outside paths gives a pass while the wall is open. `scripts/tests/fixtures/claude-print/` holds only 2.1.328 captures, with no read of a file and no refusal. Plan:122 and Plan:153 want a stand-in "built from the real answers" of P3, and `## Files` lists no fixture. An offline worker cannot make them.
- Fix:
  - Commit the P3 stream-json captures of 2.1.358 (home path redacted, scanned for the key). Add `scripts/tests/fixtures/claude-print/` and its README to `## Files`.
  - Define pass: for each of the three outside paths there is a `tool_use` of `Read` with exactly that path and an error result; a random marker written into the outside file appears nowhere in the stream; the inside marker does appear.
  - A missing attempt is "not proven", not a pass.
  - Key the proof by the sha256 of the program file plus the flag set, not by the version name alone.

## Should fix

**6. `--brief FILE` is an unchecked path.** Plan:26, Plan:36.
- Problem: Change 8 checks repository, commit and `--out`. It says nothing for the brief, `--base`, `--leave-out` or `--max-usd`. An order can name any file of the account as the brief; it then goes to the API and into the answer.
- Fix: the brief is a path inside the named commit, read with git from that commit. Or its text is stored in the order with a size limit. `--base` gets the same check as the commit. A leave-out path is relative, with no `..`.

**7. A `--leave-out` path that matches nothing is silent.** Plan:28, Plan:139.
- Problem: I ran `git diff --no-renames --name-only HEAD~1 HEAD -- . ':(exclude,top,literal)docs/plans/Fable-review-on-api-credit.md'` (wrong case) in this checkout, where `core.ignorecase` is true. The plan file stayed in the diff, exit code 0, no warning. The right case removed it, and a folder path removed all below it; so the cited pathspec form is correct.
- Fix: refuse an order when a leave-out path matches no entry of the commit tree (and of the base tree with `--base`). Use one matcher for the copy, the file list and the diff. Add a `must_not` for it.

**8. The diff can show a left-out file under its old name.** Plan:28, Plan:58.
- Problem: if the file had another path in BASE, the diff without rename detection shows the old path as deleted, with its full content.
- Fix: state this limit in the how-to. Call git with `--no-renames --no-ext-diff --no-textconv --no-color`. Put the diff outside the tree of the copy (`copy/tree/`, `copy/review.diff`) so its name cannot collide with a repository file.

**9. The way of the export is not named.** Plan:28.
- Problem: `git archive` follows `export-ignore` and `export-subst`; a checkout runs smudge filters and LFS, which can use the network. Links in the commit are made as links, so the wall then rests on one leg of P3 (Plan:86).
- Fix: read blobs from the tree (`git ls-tree -r -z` plus `git cat-file`), with no filters. Write a link as a small text file with its target, never as a link. A submodule entry is only a name in the list.

**10. Plan:36 contradicts Plan:28.** 
- Problem: "No text of an order becomes part of a command line, except the checked limit", but the commit, the base and the leave-out paths must go into git command lines.
- Fix: limit the sentence to the `claude` command line. For git: only the checked 40-hex ids, and leave-out paths as single arguments after `--` in the literal form.

**11. File names go into the prompt unchecked.** Plan:29.
- Problem: the list of files is repository data. A name with a line break can forge lines of the list. A path that starts with `@` (a folder named `@`) may be expanded as a file mention by `claude -p`; I could not test this. The help says skills "still resolve via /skill-name" under `--bare` (`claude-help-2.1.328.txt:53-54`).
- Fix: the prompt starts with fixed text of the service. Names are written JSON-quoted. Prove with one more read that `@/full/path/outside` in the prompt is not expanded, or refuse such names.

**12. "Credit empty" (exit 5) has no real answer.** Plan:37, Plan:48, Plan:149.
- Problem: the captures hold success, 401 and budget only (`scripts/tests/fixtures/claude-print/README.md:14-16`). The shape cannot be captured without an empty credit.
- Fix: do not recognise the shape. After any API error that is not the price limit, the service refuses all orders until the next day, or until the operator runs a `resume` command. The 401 capture can then test this honestly.

**13. No time limit for a review.** Plan:31.
- Problem: a child that hangs holds the one slot for ever. The existing program has a limit and kills the process group (`bin/k3dm-dispatch-stall-diagnose:315-320`, `567-583`).
- Fix: a wall-clock limit (for example 30 minutes), then exit 7 and the full limit counted. Add a `must_not`.

**14. "One turn" is not small.** Plan:31, Plan:148.
- Problem: a review that gets "the rest" of 2 cents still makes one full turn. The capture shows 4.3 times the limit (`README.md:31-33`). With the file list and the brief in the prompt, one turn can cost dollars.
- Fix: refuse a start when the rest of the day is below a floor (for example $0.50). Limit the bytes of the brief and of the file list before the call. Say that the cost counts for the day of the start.

**15. `--out` is checked but not reserved.** Plan:32.
- Problem: two waiting orders with the same `--out` both pass. The second pays and then cannot write.
- Fix: the service names the result by the order id, or creates `--out` exclusively before the child starts.

**16. The Keychain read from a LaunchAgent is not proven.** Plan:96, Plan:35.
- Problem: P1 to P4 ran in Terminal.app (Plan:82). Plan:96 shows that the session matters (error 36 elsewhere). FR-E2 comes after the build.
- Fix: add P6 before the build: a one-shot LaunchAgent in the desktop session that reports only "present" or the error code. Give `security` a timeout, as at `bin/k3dm-dispatch-stall-diagnose:384-387`.

**17. `## Contract readers` is incomplete for `not-installed.list`.** Plan:130.
- Problem: the three cited names are right: `bin/k3dm-hub-deploy:255` (case with `power-watch`), `scripts/tests/bin/hub_deploy.bats:1207` ("P1 launchd table"; the list at `:1208` must gain `fable-review`), and the list file. Not listed:
  - `scripts/tests/bin/agent_classification.bats:8-25` (each template label and each `com.k3d-manager.*` text in `bin/` needs exactly one line)
  - `scripts/tests/bin/machine_setup_acceptance.bats:336-363`
  - `scripts/tests/bin/machine_setup.bats:15,266,275`
- Fix: list them. Say that the list gets exactly one line, `fable-review|…`, and no `install-` line, because the make names are `fable-review-install` and `fable-review-uninstall`.

**18. `copy` is extra and contradicts the plan.** Plan:40, Plan:24, Plan:69.
- Problem: Plan:40 adds `k3dm-fable-review copy` "for other workers". Plan:24 says three uses, Plan:69 puts "use by other programs" out of scope, and Acceptance has no line for it.
- Fix: remove it from this plan.

**19. The caller name has no source.** Plan:33, Plan:36.
- Problem: the record holds "who placed the order (as the caller says it)", but the command has no such option and an order has "exactly the fields of the command".
- Fix: add `--by NAME` with a checked pattern, or drop the field.

## Minor

**20.** Plan:122 — one program holds order, serve, status, the copy, the check, the limits and the record. The model for it is already 733 lines (`bin/k3dm-dispatch-stall-diagnose`). Put the parts in `scripts/lib/fable_review/` and list them in `## Files`.

**21.** Plan:48 — a locked Keychain is "a reason of its own" (Plan:37) but shares exit 3 with "no key". Give it its own code.

**22.** Plan:140 — "in any other file" cannot be tested. Limit it to the folders of the service, the copy and the log of launchd.

**23.** Plan:38 — the check has no price limit of its own. Give it one (for example $0.25).

## Question 6: which `must_not` cannot be proven offline

- Plan:141 (open outside, write, run a program): a stand-in proves only the flags and the init check. The real proof is live (Change 10, FR-E2).
- Plan:145: testable only after finding 5 defines pass and adds the captures.
- Plan:149: no real answer exists (finding 12).
- Plan:144: cannot be red and green correctly until finding 1 is fixed.
- Plan:140: the "any other file" part (finding 22).
- The others are testable with a stand-in and can be red on a wrong build.

## Checked and found right

- Claude Code keeps only its last few versions: `~/.local/bin/claude` links to `~/.local/share/claude/versions/2.1.358`, and that folder holds 2.1.356 to 2.1.358.
- The Keychain item has one reader in code (`bin/k3dm-dispatch-stall-diagnose:384`) and is listed at `scripts/etc/machine/secrets.worker.list:6`.
- No design path writes the key or shows it to the model, given the environment of finding 1. Other processes of the same account can read it, which Plan:100 accepts.

VERDICT: NOT READY
