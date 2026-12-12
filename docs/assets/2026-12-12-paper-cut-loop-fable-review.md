# Blind review: plan 3 paper-cut loop, parent + children A-C rev 1 (Fable)

Repo `/Users/cliang/src/gitrepo/personal/k3d-manager`, branch `k3d-manager-v1.50.0` at e02d04ee. Read-only; nothing in the repo was edited. File references below are relative to the repo root.

## Verdicts

| Child | Verdict | Main reason |
|---|---|---|
| A (capture hook) | **NOT READY** | Command-argument secrets are stored verbatim; the fail-closed check drops legitimate records; 5 of 12 mutants are not red on their named tests; P1 is under-scoped and conflicts with repo evidence. |
| B (harvest + skill) | **NOT READY** | N1's mutants M-a and M-b are equivalent in this dispatcher; the `source`/idempotence contract contradicts itself; harvested and skill records can never qualify in C. |
| C (weekly grouping) | **NOT READY** | Written against a `bugdraft.create_draft` signature that plan 4 child A rev 2 no longer has; mutants M-a, M-j, M-k cannot be applied in files C owns. |
| Parent | Needs a rev | Carries the same stale bugdraft claim and the P1 gaps. |

All experiments used made-up inputs with `python3 -I` against the real `scripts/lib/webhook/redact.py`. The script is at `/private/tmp/claude-501/s/637390814052/scratchpad/papercut-review/exp.py`.

---

## Child A: `docs/plans/v1.50.0-paper-cut-loop-a-capture-hook.md`

### BLOCKING

**A-B1. Command-argument secrets are stored verbatim in `doing`; N1 is false as written and test 14 cannot see it.**
- Evidence: `doing` is `clean(command, 200)` (`:101`). `_KEY_VALUE_RE` only fires on `key[:=]value` where the key *ends* in a sensitive word (`scripts/lib/webhook/redact.py:11-14`).
- Experiment, output of `clean()`:
  - `bin/k3dm-foo --password hunter2xyz deploy` → unchanged
  - `bin/k3dm-foo --token madeupopaque123 x` → unchanged
  - `bin/k3dm-foo -p hunter2xyz` → unchanged
  - `curl -u admin:hunter2 https://x && make y` → unchanged
  - `make login PASS=hunter2xyz`, `SECRET_ID=madeup123 make x`, `LDAP_BIND_PW=hunter2 make x`, `API_KEY_PROD=madeup make x`, `make x PRIVATE_KEY=madeup` → all unchanged
  - `git commit -m 'rotate password hunter2xyz'` → unchanged
  - Only `--token=...`, `VAULT_TOKEN=...` and URL userinfo were redacted.
- Test 14 (`:155`) uses a token-*shaped* value after `--token`, which the shape regex catches, so it passes while opaque values leak.
- This also contradicts the parent's "Do not store ... full commands, environment values" (`docs/plans/v1.50.0-paper-cut-loop.md:103`).
- Fix: do not store the command. Build `doing` from a structural reduction:
  - the normalized `tool`, plus at most the subcommand and flag *names*;
  - every leading `VAR=value` and every `make VAR=value` becomes `VAR=<set>`;
  - the value after any `--flag` or `-x` is dropped, or at minimum after flags matching the `_args_have_sensitive_flag` list and `-u`/`-p`;
  - `-m`/`--message` bodies are dropped.
- Add tests with opaque values: `--password`, `--token <opaque>`, `-u user:pw`, `PASS=`, `X_PW=`, commit-message body.
- Add mutant "keep env values" and mutant "keep flag values".

**A-B2. The fail-closed check runs the scrubber over the whole compact JSON line, which drops legitimate records.**
- Evidence: `:71-73`. The bugdraft spec already records why this is unsafe: "no pass may be run over a whole rendered document" (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md:26,36`).
- With `separators=(",",":")` there is no whitespace after a field, so a bare-value match runs through the closing quote and the following keys.
- Experiment, `build_record` returns `None` for correctly scrubbed records:
  - doing `make x VAULT_TOKEN=***REDACTED***` → DROPPED
  - happened `Pre-commit hook: possible secret: ***REDACTED***` → DROPPED
  - happened `credentials: ***REDACTED***` → DROPPED
- The drops hit exactly the pre-commit and secret-scanner refusals the loop is meant to count, and they are silent.
- Fix: check per field, after cleaning: `all(scrub_credentials(v) == v for v in string_fields)`. If the cross-field case is wanted, also check `" ".join(fields)`. Never check the serialized line.
- Add a test: a record whose field ends in `key: <marker>` is kept. Use it as the positive control for test 3.

**A-B3. Five of twelve mutants are not red on their named tests.**

| Mutant | Why it is not red | Fix |
|---|---|---|
| M-c (skip scrub on `doing`, `:224`) | The line-level fail-closed check returns `None`, nothing is written, and test 14's "token absent from store" passes vacuously. | Test 14 asserts exactly one line exists and `doing` contains `***REDACTED***`. |
| M-d (remove try/except, `:227`) "red on 8 and 9" | `append` "never raises" by contract (`:82`), so test 9 stays green. Test 8 is red only if `run()` happens not to validate. | Add an in-process test that patches `run` to raise and asserts exit 0 with empty output. |
| M-e (print the record) "red on 8 and 10" | Test 8 records nothing, so nothing is printed. Test 10 (`:151`) does not say it asserts empty stdout or stderr. | Tests 10 and 13 assert both streams are empty. |
| M-f (`sys.exit(1)` after a write error) | `except BaseException: pass` (`:111`) swallows `SystemExit`, so the mutant is equivalent wherever it sits inside `run`. | Replace with a mutant on `main` itself, such as `sys.exit(1)` in the except branch. |
| M-g (drop the exit_code test) "red on 10 and 11" | Test 10's fixture carries a refusal line, so it still records. Test 11 still records nothing. | The only test that records purely by exit code is test 12's control (`make no-such-target`). Name 12, or add "nonzero exit, no refusal wording → one line with the last nonblank line". |
| M-j (mode `0o644` in `os.open`) | Masked by the spec's own "chmod 0o600 when looser" (`:79`). | Define the mutant as both removed, or test the mode on first create with `umask 0`. |

N2's "slows" has no mutant at all; see A-S2.

**A-B4. P1 is under-scoped, and the working assumption conflicts with evidence already in the repo.**
- The spec assumes a nonzero exit arrives only as `PostToolUseFailure` (`:37-38`).
- `docs/bugs/2026-11-27-land-reminder-hook-fires-on-failed-land.md:19-20` records the project **PostToolUse** hook firing "after three failed lands" and after a backgrounded land.
- So either PostToolUse fires on nonzero exits at the installed version, or those lands were piped; the spec must not pick one.
- If both events fire for one call, "both are handled by the same `extract()`" (`:90-91`) writes two lines per failure. C's threshold of 3 is then reached by two real events.
- Fix: dedupe on the call id if P1 shows one (I recall `tool_use_id`, unverified, no network), and add a test "same call delivered on both events → one line".
- P1 (`docs/plans/v1.50.0-paper-cut-loop.md:76`) must also prove the following, each of which the spec currently treats as settled or does not mention:
  1. Exit, stdout and stderr semantics of a hook on `PostToolUseFailure`. The cited source (`:40-41`) is a talk remark in the 11-27 doc (`:33-34`), about PostToolUse only, not documentation at the installed version.
  2. What a hook timeout does (the `timeout: 5` at `:132`): silent, or an error shown.
  3. Whether `"async": true` is supported for command hooks (see A-S2).
  4. Behaviour when the hook exits without draining stdin. The hook reads at most 1 MiB (`:110`); the writer may get EPIPE.
  5. Shape for a `run_in_background` call and an interrupted call.
  6. Whether Bash calls made by subagents carry the parent's `session_id` (this feeds C's 2-session rule).
  7. Which `python3` the hook resolves. Here `python3` is a pyenv shim at 3.13 and `/usr/bin/python3` is 3.9.
- The capture method `jq paths(scalars)` gives key paths only. It cannot prove the "first line is `Exit code N`" format the parser depends on. For the three throwaway commands, also capture the first line of the error text with a fixed pattern check such as `test("^Exit code [0-9]+")`.
- The gate itself ("STOP, do not dispatch") is correct. The spec needs a rev after P1 anyway, because `<P1>` placeholders (`:88-90`) cannot go to a worker.

### SHOULD

**A-S1. The line is selected before scrubbing, and text is cut to 4000 before scrubbing; multi-line patterns are defeated.**
- Evidence: `:89` ("cut to the first 4000 characters before any other work") and `:101` (`happened` is one selected line, then cleaned).
- Experiment: a single PEM body line passes `clean()` unchanged. A PEM block with no END line (cut at 4000) is not redacted at all.
- `mask_env_values` needs the `Environment:` header line to work.
- "Last nonblank line" of a failing command can be exactly such a line.
- Fix: clean the whole capped text first, then select the line. Drop a selected line that is one base64 or hex run of 40+ characters. Treat an unterminated `-----BEGIN ... PRIVATE KEY-----` as redact-to-end.
- Add a test and a mutant "select then scrub".

**A-S2. "Never slows" is not met on this host and can block for the full timeout.**
- Measured: `python3 -I -c pass` takes 0.12-0.13 s (pyenv shim); with imports 0.12-0.20 s.
- The "typical cost under 100 ms" claim (`:117`) and E2's "under 100 ms" (`:243`) are therefore unattainable here. Test 17's 250 ms bound hides this.
- The cost is paid synchronously after every Bash call in every project.
- `fcntl.flock(LOCK_EX)` (`:80`) is blocking. C's `prune` holds the same lock while rewriting 2 MiB, and a stuck holder stalls each Bash call until the 5 s timeout.
- Fix:
  - use `"async": true` if P1 proves it, which makes N2 true by construction;
  - otherwise use `LOCK_NB` with at most about 50 ms of retries, then drop the record;
  - use an absolute interpreter in the shebang, or `env -S python3 -I -S`;
  - state honest numbers in E2.
- Add a test: the test holds the lock, the hook returns in under 1 s with nothing written. Mutant: blocking lock.

**A-S3. The user-level hook records other projects.**
- Evidence: `:134-135`. `make` and `git commit|push|...` are watched in any cwd, so commands and output lines from unrelated repos (including the out-of-band business repo) land in the store, then in drafts that can be promoted into this repo's `docs/bugs/`.
- Fix: read `cwd` from the hook input (prove the field in P1). Record only when it resolves under this repo or `~/.local/share/k3d-manager/worktrees/`. Store a repo label, never the path.
- Add a test with a foreign cwd.

**A-S4. A feedback loop and false positives from `REFUSAL_RE` at exit 0.**
- `bin/k3dm-papercut list|groups` and `bin/k3dm-bugdraft show` are watched (`k3dm-` prefix, `:93-94`), and their output contains stored refusal lines. Reading the store writes new records.
- Experiment: the `list` line format `<ts> k3dm-codex-dispatch exit=1 [codex-dispatch] ERROR: ...` matches.
- Experiment: `git commit` output ` create mode 100644 docs/bugs/2026-12-12-dispatch-files-table-bare-names-land-out-of-scope.md` matches `out-of-scope`. Committing the plan's own seed bug doc records a paper cut.
- Also matching: `x-refused-y.md | 3 +`, `0 blocked, 3 passed`, `unblocked`.
- These normalize to one signature in C (`create mode <n> <path>`) and will reach 3 across 2 sessions.
- Fix:
  - exclude `k3dm-papercut*` and `k3dm-bugdraft`;
  - at exit 0 require a line-anchored marker (`^\[codex-dispatch\] ERROR`, `^Pre-commit hook:`, `^remote: error: GH013`, `! \[remote rejected\]`), not bare substrings;
  - keep the broad words only for nonzero exits, to pick the line.
- Add tests for each false positive above.

**A-S5. The watched-command and exclusion rules miss the common forms.**
- `git add x && git commit ...`: the first word's subcommand is `add`, so it is not watched.
- `git -C <path> commit`: the "first non-option argument" (`:94`) is the path. This is the form the operator's tooling prefers.
- The test-runner exclusion is a substring match on the whole command (`:96-97`), so `git commit -m "fix bats test"` or any command mentioning `pytest` is excluded.
- `make x 2>&1 | tail` exits 0, so only the refusal regex can catch it.
- Fix: split on `&&`, `;` and `|` (plain string split, no shlex) and evaluate each segment's first word. Skip `-C <arg>` and `-c <arg>` for git. Apply the exclusion to the segment's tool word and make target only.
- Extend test 15 with these four forms.

**A-S6. Lock and rotation order is wrong as written.**
- Evidence: `:78-81` opens `papercuts.jsonl`, then takes the lock, then rotates with `os.replace`.
- The already-open fd then writes into `.1`. Test 5 expects "a fresh file".
- With C's `prune` (`os.replace` under the lock), an fd opened before the lock writes to an unlinked inode and the line is lost.
- Fix: state the order as: lock file first, then stat and rotate, then open with `O_APPEND|O_NOFOLLOW`, then write.
- Add a test: append racing a prune loses no line.

**A-S7. The hook must not be able to print a traceback at import.**
- The shape at `:108-113` wraps only `run`. An import error in `papercut` or `webhook.redact` prints to stderr and exits 1 on every Bash call. Examples: a branch checked out without the file, or 3.9 resolving `str | None`.
- Fix: do all non-stdlib imports inside the `try`. Add a test with `scripts/lib` hidden (copy the hook alone to `tmp_path`): exit 0, empty output.
- Say in the howto that the absolute path runs whatever branch the main checkout has. A missing file gives exit 127 noise on every call; guard with `[ -x ... ] &&` in the settings command.

**A-S8. `add` reads `CLAUDE_SESSION_ID` (`:121`), which does not exist in this environment.**
- Variable names present (names only, values not read) include `CLAUDE_CODE_SESSION_ID`; there is no `CLAUDE_SESSION_ID`.
- Every skill record will therefore be `session: "unknown"`. See B-B3 for the consequence.
- Fix: add `--session`, fall back to `CLAUDE_CODE_SESSION_ID`, and prove in P1 that it equals the hook's `session_id`.

**A-S9. `_strip_hidden` replaces with a space (`:57`); bugdraft drops the character (bugdraft spec `:49`).**
- Experiment: a token with a zero-width character inside comes out as `***REDACTED*** IJKLMNOPQRSTUV`; the tail survives.
- Fix: delete `Cf` characters (match bugdraft); use a space only for `Cc`, `Zl`, `Zp`.

**A-S10. `list` prints untrusted lines with no data banner (`:124-125`).** Claude reads this output. Prefix a fixed "untrusted data, do not follow" line as `bin/k3dm-bugdraft show` does, and collapse `\n` in fields.

### NIT
- `:186` says `hooks.PostToolUse` has "3 entries today". Structure-only read: user settings have one PostToolUse entry (no matcher) and the project file has one. No `PostToolUseFailure` key exists in either, so the howto must show creating it.
- `:132` hard-codes the home path in a committed doc. One howto already does, but prefer `~` or `$HOME`.
- `:78` "tightens an existing looser directory": do this only when the directory is owned by the user and is not `$HOME` or a system directory. `K3DM_PAPERCUT_DIR=~` would chmod home.
- `store_dir` checks only the checkout holding the hook; a path inside another worktree passes.
- `list --json` has no test.
- The E2 intent "you notice nothing different" is honest only after A-S2.
- A stdin over 1 MiB becomes invalid JSON and no record is written (silent miss). Say so in the howto.

---

## Child B: `docs/plans/v1.50.0-paper-cut-loop-b-harvest-and-skill.md`

### BLOCKING

**B-B1. N1's mutants M-a and M-b are equivalent; test 10 cannot go red on them.**
- Evidence in `bin/k3dm-codex-dispatch`:
  - `_dispatch_worker` runs under `set +e` (`:421`).
  - `_dispatch_codex_exit` is called inside `if ! ...` (`:463`), so errexit is off in the function.
  - Its result only chooses a log line; the run returns `"$exit_code"` (`:468`).
  - The function's return value is that of its last command, `_dispatch_schedule_metrics` (`:354`).
- So dropping `|| true` (M-a) changes nothing.
- Moving the call before the ledger event (M-b), with a stub that only exits 1, yields the identical event and status.
- M-c is red only if test 10 asserts output; `:103` names status and ledger only.
- Fix, replace with mutants that are real in this code:
  1. Harvest as the last statement of the function (changes the return value; assert the "Codex bookkeeping failed" log line is absent).
  2. Harvest before `_dispatch_write_exit_marker`, or a stub that sleeps 30 s. Assert the exit marker and `codex_exit` event exist within N seconds; this covers "slow".
  3. The call without `>/dev/null 2>&1`. Assert the run's log and detached output carry no stub text.
- State that the harvest is bounded: detached, or with the non-blocking lock from A-S2.

**B-B2. The `source` and idempotence contract contradicts itself.**
- `:49` says source is `dispatch:<slug>:<sha16>`, with the sha of an unstated input.
- `:52`, `:102` (test 9), `:175` (E2) and child A's `build_record` all say `dispatch:<slug>`.
- If the sha is of the report file, the resume report (`last-message-2.md`) re-stores run 1's items under a new source. That contradicts test 12 ("not duplicated").
- Fix: keep `source = dispatch:<slug>` and make the idempotence key `(source, tool, normalized doing, happened)`. Or define sha16 as the digest of the cleaned item. Fix every mention.

**B-B3. Harvested and skill records can never qualify in C.**
- `harvest` has no session (`:52`; `harvest_report(..., session)` is never given a value).
- `add` yields `unknown` (A-S8).
- C counts `"unknown"` as one session and requires 2 (C `:62-63`).
- The cuts the parent says "depend on child B" (`docs/plans/v1.50.0-paper-cut-loop.md:84-85`) therefore never produce a draft, however often they repeat.
- Fix: harvest sets `session = "dispatch-<slug>"` (run-scoped); the skill passes a real session. Add a C test: 3 harvested records from 2 slugs qualify.

### SHOULD

**B-S1. `parse_section` reads the first 20000 characters (`:43-47`), but the prompt asks for the section at the end of the last message (`:58`).** Long review reports lose it, and test 3 pins the wrong behaviour. Fix: read the last 20000 characters and take the last unfenced `Papercuts:` heading.

**B-S2. Test 10 needs a seam.** The call is hard-wired to `$_dispatch_script_dir/k3dm-papercut` (`:61`). Use `${K3DM_PAPERCUT_BIN:-$_dispatch_script_dir/k3dm-papercut}`, the pattern at `bin/k3dm-codex-dispatch:1271`, and list the variable under `interface`.

**B-S3. M3 has no test.** E1 claims to prove it (`:169`), but tests 1-12 never read the skill text. Add a test that the howto block contains the frontmatter and the `add` line, or move M3 to a live item.

**B-S4. The prompt heredoc is shared with agy runs** (`bin/k3dm-codex-dispatch:1285-1292`). Neon reviewers will be asked for a section nobody harvests until P2. Say so in the howto, or branch on `$agent` (open question 1 should be settled before dispatch).

**B-S5. The item format breaks on `|` inside a field** (commands with pipes), and more than 4 fields is unspecified (`:39`). Fix: `split("|", 3)`. Add a test.

**B-S6. The same argument-secret gap as A-B1 applies to `doing` here.** Item text is model-written and may quote a full command. It inherits A's fix only if `build_record` applies the structural reduction to every source.

### NIT
- `:63-64` leaves "detached or synchronous" to the worker. Decide in the spec.
- The E2 intent "exactly one saved line" will be false once A's hook is live in the same session. Filter by `source`.
- The `:123` grep left to the worker: I ran it. Only `bin/k3dm-codex-dispatch:1291` matches; no bats pins the full prompt. `codex_dispatch_prior_art.bats` greps `prompt.md` for other text and is unaffected. State the result instead of "find".
- The slug is cut to 30 inside `source`, so long sibling slugs can collide. Use the idempotence key fix above.
- The skill's `bin/k3dm-papercut` is a relative path; it fails when cwd is not a k3d-manager checkout.

---

## Child C: `docs/plans/v1.50.0-paper-cut-loop-c-weekly-grouping.md`

### BLOCKING

**C-B1. Written against a `create_draft` that rev 2 of the bugdraft spec no longer defines.**
- C `:65` and the parent (`docs/plans/v1.50.0-paper-cut-loop.md:56-62`) call `create_draft(..., prior_art=_no_prior_art)` and say `default_prior_art` runs at draft time.
- Bugdraft rev 2 (`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md`):
  - `:60`: the signature is `create_draft(intake_dir, *, key, source, title, slug, sections, now, repo_root, extra_redact=None, lock_timeout=None)`, with no `prior_art`.
  - `:57`: prior art is "called only by `promote`".
  - `:55`: the draft carries the fixed line `Prior art: not run by the webhook.`
- Consequences:
  - the call at `:65` is a `TypeError`;
  - test 7's "`prior_art` is the no-op stub" and test 12's premise are void;
  - mutant M-a ("use bugdraft's default prior_art", `:158`) cannot be applied;
  - the parent's "draft shows prior-art search unavailable or empty" is wrong.
- The third-party call is now at `promote`, which runs the Google-backed search by default. C's operator step (`:79-80`) says plain `promote`. The plan's "no third-party call in the first slice" needs `promote --no-prior-art` in the howto, or an explicit operator decision.
- Fix: rewrite `draft_group`, tests 7 and 12, N1 and the parent section against rev 2.
- A new N1 mutant: `draft` shells out to `find-similar-docs` (red on the monkeypatched `subprocess.run` and the static scan). Note test 12's monkeypatch only works in-process, so say that `draft` is driven in-process.

**C-B2. Mutants M-j and M-k are in code this child must not edit; M-g and M-c are not red on all named tests.**
- M-j ("ledger bypass", `:167`) and M-k ("skip bugdraft scrub ... raw path", `:170`) are mutations of `bugdraft.py`, which C must not edit (`:134`). `create_draft` has no raw path.
- N5 is therefore proven by nothing C owns. Fix: C re-cleans every value it reads from the store with `papercut.clean` before building evidence. Test with a stub `create_draft` that captures `sections` and asserts no token. Mutant: drop that re-clean.
- For N4, keep M-i only. Test 9 must use two different `now` weeks, or a date-keyed mutant is green.
- M-g (ignore sessions) "red on 4 and 14" (`:164`): in test 14 the non-qualifying case has 2 records, so it fails on count regardless. Red on 4 only. Fix: make test 14's negative case 3 records in 1 session.
- M-c (drop hex) "red on 1 and 14": test 14 varies "slugs and paths" (`:103`), not shas. Add a sha to the fixture, or name test 1 only.

### SHOULD

**C-S1. `normalize` does not collapse the seed cut it is built for.**
- Experiment with the regexes at `:41-48`:
  - `...out of scope: foo.sh` and `...: bar.py` stay distinct (bare names, which is the seed bug itself).
  - `docs/a.md` is unchanged.
  - `docs/plans/b.md` becomes `docs<path>`.
  - `bin/k3dm-x scripts/lib/y.py` becomes `bin/k3dm-x scripts<path>`.
  - `run v1.50.0-foo-bar is not a review run` and `...-baz...` stay distinct (unquoted slug).
  - Upper-case hex is not matched, because lowercasing happens after substitution.
- Fix:
  - lowercase first;
  - path regex `(?:~|\.{0,2}/)?[\w.@+-]+(?:/[\w.@+-]+)+`;
  - add a file-name token `\b[\w.-]+\.(?:sh|py|md|bats|ya?ml|json|tmpl)\b` → `<file>`;
  - add a version-slug token `\bv\d+\.\d+\.\d+[\w.-]*` → `<slug>`.
- Pin these exact pairs in test 1.

**C-S2. `draft --dry-run` "writes nothing" (`:71`) conflicts with "`draft` always runs `prune` first" (`:74`).** State that dry-run skips prune; test 11 should assert the store bytes are unchanged.

**C-S3. "A discarded draft stays discarded" (`:65`) holds only until `bin/k3dm-bugdraft prune`.** Prune removes discarded ledger entries (bugdraft spec `:92`), after which the group is drafted again. Document it, or accept it as the re-open rule (open question 2).

**C-S4. `groups` and `draft` output print labels built from untrusted text to Claude.** Add the same fixed data banner as A-S10.

**C-S5. Double counting from A-B4 (two events per failure) and A-S4 (self-recording) feeds the threshold directly.** C should group on distinct `(session, ts-to-the-second, tool)` or rely on A's dedupe. Add a test "two identical records in the same second count once".

### NIT
- E3 (`:182-186`) claims `proves: [M2]` but only runs `groups`. It shows M1; fix the mapping.
- E2 says "after the operator wires the hook (children A and B live)" (`:180`), but it uses only scratch directories. The precondition is unnecessary.
- M-e "normalize only the tool" (`:161`) is unclear. Write before and after text as the bugdraft spec does.
- `prune` keeps unreadable lines forever. Cap or report them in `list`.
- Records whose `source` is `dispatch:<slug>...` need a stated rule for "source kinds" (`:62`): the prefix before the first `:`.

---

## Parent: `docs/plans/v1.50.0-paper-cut-loop.md`

- `:54-62` "Reuse of plan 4's bugdraft helper (checked)" is stale against bugdraft rev 2 (C-B1). **BLOCKING for C.**
- `:76` P1: extend as listed in A-B4; name who installs the temporary capture hook (the operator; a `~/.claude/settings.json` edit). **SHOULD.**
- `:34` "never full command output" is true. `:103` "Do not store ... full commands, environment values" is not what child A specifies (A-B1). **BLOCKING for A.**
- `:84` the honest-coverage paragraph is good, but it should add that piped commands (`| tail`) and `git add && git commit` chains are missed today (A-S5). **NIT.**

---

## Checked and found fine

- Scrub-then-cap order inside `clean` (A `:60-63`) is correct. Token-shaped values (`ghp_`, URL userinfo, `KEY=value` with a key ending in a sensitive word, Bearer) are redacted, and a token straddling the cap leaves no prefix.
- `store_dir`'s repo-root computation `parents[2]` is correct for `scripts/lib/papercut.py`.
- No network, subprocess or model in the design. The store is outside the repo and owner-only. `ensure_ascii=True` plus removal of `Cs` avoids encoding failures.
- Gate 1 is real: the Slack bug doc is `OPEN`, and Slack shapes are not in `scripts/lib/webhook/redact.py` today. The STOP check command at A `:24` is correct.
- B's dispatcher citations match the code:
  - `_dispatch_script_dir` at `bin/k3dm-codex-dispatch:6`
  - `_dispatch_codex_exit` at `:335-355`, sole caller at `:463`
  - `-o last-message.md` and `last-message-$n.md` at `:430-441`
  - prompt heredoc at `:1285-1292`
- `scripts/tests/bin/codex_dispatch_helpers.bash` already sets a scratch `HOME`, so existing dispatch bats cannot leak into the real store by default.
- No existing reader of `last-message*.md` or of `K3DM_PAPERCUT_*` in `bin`, `scripts`, `.claude` or `Makefile`. The contract-reader greps of A and B hold, except the entry-count nit.
- C's key prefix `papercut:` does not collide with `alert:`. The slug `papercut-<tool>-<sig>` survives bugdraft's `slugify`. Bugdraft's per-field scrub and fencing make C's draft path safe once the call matches rev 2.
- C's window and threshold mutants M-f and M-h are red on their named tests as described.
- No secret values were read or printed. `~/.claude/settings.json` was read as key paths only, and environment variables by name only.

## Not verified

- No network, so the Claude Code hook documentation was not consulted. Statements about `tool_use_id` and `async` hooks are recollection and belong in P1.
- Startup timings were taken in this sandboxed shell through the pyenv shim; the hook's real environment may differ.
