# Blind review — paper-cut loop rev 2

**Overall verdict: NOT READY.** All three children have blocking specification defects. The most serious are cross-project capture, incomplete secret protection, and the possibility of sending record-derived text to Google during promotion.

The dispatched spec explicitly requires a read-only review. I made no implementation changes.

| Child | Verdict | Main blocker |
|---|---|---|
| A — Capture hook | **NOT READY** | Secret leakage, repository isolation, store safety and incomplete hook proof |
| B — Harvest and skill | **NOT READY** | Cross-project harvesting, incomplete deduplication and unreliable acceptance tests |
| C — Weekly grouping | **NOT READY** | Record-derived titles, incompatible bugdraft expectations and incomplete read-only guarantees |

References below use **Parent**, **A**, **B**, and **C** for the corresponding `docs/plans/v1.50.0-paper-cut-loop*.md` files.

## Child A — Capture hook

### BLOCKING

**A1. Structural command reduction still exposes arguments and message bodies.**

A:63–73, 180–183, 207, 282.

Splitting on shell separators without respecting quoting defeats the message-body exclusion. For example, `git commit -m "a; privateword here"` creates a second segment whose apparent tool name is `privateword`. The permitted tool-name pattern accepts it.

The first non-flag token rule also cannot distinguish a subcommand from an opaque positional credential. Prose reduction does not reliably cover quoted assignments containing spaces.

**Fix:** Retain only explicitly recognized tool names, subcommands and flags. Withhold ambiguous segments entirely. Add adversarial fixtures for quoted separators, quoted assignments, positional credentials, attached flag values and command substitutions.

**A2. The absolute no-secret guarantee exceeds the scrubber's capabilities.**

A:56–62, 80–92, 138–140, 340. `scripts/lib/webhook/redact.py:11–31,49–81`. Slack scrub bug:260–262.

The current scrubber recognizes specific credential patterns. An ordinary-looking opaque secret on an error line passes unchanged. Reapplying the same scrubber cannot detect a shape it missed initially.

The proposed Slack fix explicitly leaves line-wrapped secrets unresolved. Cutting input at 4,000 characters can also leave incomplete credential material.

Additionally, `session` and `call` are excluded from the final credential check despite permitting token-shaped strings.

**Fix:** For the stated guarantee, store allowlisted diagnostic categories and structural metadata. Withhold arbitrary output where its safety cannot be established. Validate or hash identifiers before storage. Add split-secret, truncation-boundary, opaque-value and identifier canaries.

**A3. The repository gate admits other projects.**

A:132–133, 209. `bin/k3dm-codex-dispatch:1085–1097,1236,1243–1248,1254–1267`.

The dispatcher creates foreign-repository worktrees under the same worktree root as k3d-manager. Checking whether `cwd` falls anywhere beneath that root admits those projects and their `.run` directories.

The current positive fixture actually endorses this behavior.

**Fix:** Validate the resolved checkout against trusted repository identity and dispatch metadata. Reject unknown roots, foreign projects and run-state directories. Test a legitimate and a foreign worktree beneath the same scratch root.

**A4. Filesystem safety is incomplete, and a FIFO can block the hook.**

A:93–106, 188–194, 277–279.

Opening a FIFO with `O_WRONLY` can block before `fstat` executes. Nonblocking `flock` does not protect that operation.

Other gaps include:

- Hard-linked regular files pass the proposed owner and file-type checks.
- Rotation happens before the existing data file is validated.
- `read_records` has no specified link or ownership protections.
- An existing loose lock file has no explicit tightening requirement.
- A single `os.write` is assumed to write the complete record.

**Fix:** Specify nonblocking, no-follow opens, descriptor-based validation, single-link checks, owner and mode checks for both generations and the lock, and explicit short-write handling. Add scratch FIFO, hard-link, rotated-link and short-write tests.

**A5. The performance and silence contracts contradict the proposed implementation.**

Parent:83–86,108. A:44,50,124–125,159–169,214–215,340–345.

The stated 40 ms budget is shorter than the permitted 50 ms lock wait. Plain success also incurs the measured shell and grep cost.

`in=$(cat)` buffers the entire input before Python's size limit. The prefilter examines the entire JSON document, including the command itself. A successful command mentioning a refusal marker can therefore start Python.

The wrapper's trailing `exit 0` does not suppress interpreter startup diagnostics or shell errors.

**Fix:** Define separate measurable budgets for ordinary success, uncontended capture and contention. Bound the settings-command input path, suppress wrapper diagnostics, and measure the complete settings command. Require proven asynchronous behavior before promising no blocking.

**A6. P1 still cannot establish every fact required by the implementation.**

Parent:80. A:127–140,217–219,344.

The proposed structure-only probe cannot establish cross-event identifier equality from types and lengths alone. It also lacks explicit experiments for timeout behavior, early stdin closure and actual asynchronous completion.

There is an additional contradiction. Step 4 rejects `exit_code=None`, while test 41 expects a record containing a null exit code when parsing fails.

E2 calls for timing captured stdin, although P1 prohibits retaining raw values.

**Fix:** Specify independent boolean observations for each behavior, including cross-event correlation without persisting identifiers. Add timeout and early-close experiments, define the missing-exit behavior, and generate synthetic replay fixtures from the proven structure. Keep rev 3 mandatory.

### SHOULD

**A7. The store's deduplication window is too narrow for the promises made downstream.**

A:98–102,193,217.

Deduplication searches only the active file's last 262,144 bytes after rotation. A matching record can already be in `.1`, including one moved there by the current append.

**Fix:** Define a bounded deduplication guarantee explicitly, or search both generations under the same lock before rotation. Test rollover and records beyond the tail window.

**A8. The hook's code trust boundary is unresolved.**

A:120–122,163–171.

The user-level hook executes whichever version of the script and imported modules is in the main checkout. It receives Bash input from every project before its repository gate executes.

**Fix:** Install a reviewed, versioned hook bundle outside mutable checkouts, or document and obtain approval for that trust boundary. Test missing and invalid installed bundles.

## Child B — Harvest and skill

### BLOCKING

**B1. Harvest accepts foreign-project reports and labels them k3d-manager.**

B:51–54,62–68. `bin/k3dm-codex-dispatch:418,1085–1097,1254–1267`.

The proposed condition only distinguishes Codex from agy. The dispatcher also supports foreign repositories. Their reports would be harvested with `repo="k3d-manager"`.

**Fix:** Apply the same trusted repository-identity check to both prompt insertion and harvesting. Add cross-repository start and resume controls using the existing dispatcher fixtures.

**B2. Idempotence and the harvested count cannot be implemented as specified.**

B:48–54,101–102,161,177. A:98–102.

The proposed `append` returns `True` both when it writes a record and when it skips a duplicate. `harvest_report` consequently cannot determine how many records were actually stored from that result alone.

The active-tail limitation in A also permits duplicates after rotation or sufficiently large intervening writes.

**Fix:** Return a distinct written, duplicate or failed result from the shared append API. Define the deduplication horizon and test repeated harvest counts across rotation, resume and concurrent writers.

**B3. Tail-only parsing cannot reliably reject fenced sections.**

B:41–51,96–99,177–190.

A fenced block can begin before the retained byte or character window. An apparent `Papercuts:` section inside that block then appears unfenced to the parser. The second character truncation can also introduce a partial first line.

`Papercuts: none` following an earlier populated section has no explicit precedence rule.

**Fix:** Use a uniquely delimited terminal report format with explicit completion and rejection rules. Test an opening fence outside each truncation boundary, truncated headings, multiple sections and a final `none`.

**B4. The skill's shell-safety test does not establish safe substitution.**

B:81–85,104.

Single quotes protect the existing synthetic command-substitution fixture. They do not protect a field containing an embedded single quote. The instruction prohibiting quotes is insufficient when composing a command from untrusted text.

**Fix:** Define a data-only input mechanism or a precise encoding and rejection contract. Test apostrophes, multiline fields and mixed shell punctuation, with a positive control proving that the side-effect detector works.

### SHOULD

**B5. Detached execution makes the proposed ordering mutant nondeterministic.**

B:106–113,175. `bin/k3dm-codex-dispatch:455–468`.

Moving a detached launch before `_dispatch_codex_exit` does not guarantee that its child observes the ledger before the event is written. Scheduling can make M-e pass.

**Fix:** Add a synchronization barrier or deterministic launch-order instrumentation. Explicitly wait for recorder completion before testing counts, output and absence.

**B6. Session truncation merges distinct dispatches.**

B:52–54. `bin/k3dm-codex-dispatch:1176–1179`.

The dispatcher accepts slugs longer than 31 characters. Distinct slugs sharing that prefix receive the same session even when their sources differ. This can suppress qualification in C.

**Fix:** Derive a stable bounded session identifier from the complete dispatch identity, including repository, version and slug. Preserve it over resumes.

**B7. Evidence overstates what the tests demonstrate.**

B:103,199–208.

Test 8 deliberately stores hostile instructional prose as data. E1 claims instructions cannot enter the store. E2 checks the resulting record without independently checking prompt contents or comparing run timing and status.

**Fix:** State that hostile text remains inert and fenced. Add direct prompt and run-outcome observations, or narrow E2's claims.

## Child C — Weekly grouping

### BLOCKING

**C1. The proposed title can disclose report text during promotion.**

Parent:61–65. C:31–32,64–70,84,99,109–110. Bugdraft helper:51,57,62,78.

`tool` is a record field supplied by a report, skill or hand-edited store. Replacing punctuation with hyphens does not establish that it is an approved tool name. An opaque private string consisting entirely of letters survives unchanged.

Promotion therefore sends potentially record-derived content to the embedding service.

The helper also applies `safe_token` to titles. Its character set excludes spaces and colons, so the documented literal `Paper cut: <tool> <sig6>` is not the actual stored title.

**Fix:** Use a fixed allowlisted category or a hash-only title. Verify the rendered draft and the exact promotion query through the real helper with an injected offline search recorder. Update the operator-facing disclosure to match.

**C2. Read-only guarantees conflict with the shared store API.**

C:75–78,104,109,198–201. A:93–97.

A's directory accessor creates directories and tightens existing permissions. C promises that `groups` and dry-run leave files, modes, timestamps and directories unchanged.

The current tests do not cover a missing directory or an existing loose directory across every read-only command.

**Fix:** Separate read-only path resolution from directory creation and permission repair. Exercise `list`, `groups`, and `draft --dry-run` against absent, loose and populated scratch stores.

**C3. Recleaning does not cover the complete stored record.**

C:64–70,99,193–196. A:104–106.

The specification says every string is cleaned, but defines cleaning for only five fields. `session`, `repo`, optional `call` and arbitrary additional JSON keys lack a complete validation or output projection contract.

The group signature also uses delimiter-separated fields where a user-supplied tool can contain the delimiter.

**Fix:** Require strict schema projection, validated source and repository enums, canonical timestamps, bounded identifiers and an unambiguous signature encoding. Test hostile metadata and additional fields in JSON output as well as draft evidence.

**C4. The required mutation evidence would execute a prohibited external operation.**

C:105,134–140,167.

M-a introduces a real `find-similar-docs` subprocess into `draft_group`. Only test 13 explicitly patches subprocess and socket access. Running the full mutant suite can reach that command from other draft tests.

The bugdraft helper's own proof at line 38 identifies network, Keychain, git and cluster dependencies in that search path.

**Fix:** Prohibit external operations suite-wide before exercising any mutant. Replace the mutant's external command with an injected, observable offline sentinel.

### SHOULD

**C5. The normalization patterns do not implement all stated examples of equivalence.**

C:43–60,93,107,155,171.

A read-only probe confirmed that home-relative and absolute paths normalize differently, and a valid all-letter hexadecimal SHA remains unchanged.

**Fix:** Correct the home-relative path prefix. Define how to distinguish all-letter SHA values from ordinary words and add explicit positive and negative fixtures.

**C6. Reopening and collision behavior needs a realistic helper integration test.**

C:69–71,103,125. Bugdraft helper:52,63,71,92.

Bugdraft prunes discarded entries only when their creation age exceeds the requested retention. Its slug cap can also remove the signature suffix from long tool names. Numeric collision suffixes may exceed the helper's stated ID-length validation.

**Fix:** Reserve space for the signature and collision suffix. Pin the prune age and injected clock in test 11. Exercise a long tool value and two genuinely colliding slugs through the real helper.

**C7. E2 and E3 should describe their actual observations.**

C:208–217.

E2's clean `git status` does not prove a dry run left the store and intake directory unchanged. E3 observes grouping, while the documented weekly step runs `draft` automatically.

**Fix:** Snapshot the scratch stores before and after dry-run. Clarify whether the operator chooses groups before drafting or only chooses which drafts to promote.

## Acceptance and mutant audit

**BLOCKING across all three children.** The required exact-red contract is not currently reproducible.

A:252,283–334, B:143,169–197 and C:136,165–201 require each mutation to apply once and fail exactly the listed tests. Most `before` entries are behavioral descriptions, without literal source replacements or executable mutation definitions.

Specific mismatches include:

| Mutant | Expected red | Problem |
|---|---|---|
| A M-a | 1 | Selection order belongs to the hook orchestration. A direct helper-composition test can remain green. |
| A M-e | 5 | Test 30 also asserts that the commit-message body is absent. |
| A M-ab | 31 | `build_record` cleans the chosen field again. A single-line token can still be scrubbed. |
| A M-s | 20, 21 | Removing the wrapper also exposes the missing-import failure in test 22. |
| B M-e | 11 | Detached scheduling makes the observation nondeterministic. |
| B M-f | 5, 8 | Test 8 permits the hostile text as plain data, so bypassing cleaning can leave it green. |
| B M-m | 3 | A long single-line prefix can be discarded by `read_tail`, leaving too little text to distinguish first and last 20,000 characters. |
| C M-b | 9, 10 | Other real-helper draft invocations, including test 11, also reject the unsupported keyword. |
| C M-i | 4 | Test 15 also depends on qualification at exactly three records if it checks the stated threshold. |
| C M-m | 11 | Test 9 explicitly checks key stability across weeks. |
| C M-o | 12 | No mutant exercises writes by `groups` or other read-only commands. |

**Fix:** Supply exact source transformations against the implementation, require a count of one, then record the complete observed failure set in an isolated offline environment. Add mutants for presently uncovered negative guarantees. Collection errors do not establish behavioral red evidence.

## Checked and found sound

- The dispatcher's Codex start and resume output paths match B's proposed filenames (`bin/k3dm-codex-dispatch:430–441`).
- The proposed prompt insertion point and agent variable exist (`:1058,1285–1294`).
- The dispatcher preserves the original worker exit code after bookkeeping (`:443–468`).
- `bin/k3dm-dispatch-stall-diagnose:464–467` reads the prompt head without depending on its final line.
- The dispatcher and pre-commit refusal prefixes correspond to actual code (`bin/k3dm-codex-dispatch:486,1175,1616,2097`, `.githooks/pre-commit:138`).
- The shared scrubber has 16 direct non-test call sites. Its existing marker is stable under repeated scrubbing.
- C's proposed `create_draft` keyword signature matches bugdraft rev 2. Prior-art search belongs to promotion.
- Keeping agy harvesting behind P2 is appropriate.
- The draft-only workflow preserves operator control over filing bugs.
- The parent correctly identifies the superseded convention and original proposal in `docs/ideas.md:192,259`.

**NIT:** Parent:69–74 numbers dependency gates `1, 2, 3, 5, 4`. Restore sequential ordering. Update A's Contract readers to include the newly planned child D consumers.

## Rules and gate output

The review brief's Rules section specifies read-only constraints and contains no executable gate commands. I ran read-only source checks and synthetic probes with Python bytecode generation disabled.

Actual probe output:

```text
Slack canary masked: False
Opaque single line unchanged: True
Marker stable: True
Quoted body split: privateword
~/docs/a.md => ~<path>
/docs/a.md => <path>
fix abcdefa broke => fix abcdefa broke
fix abcdef1 broke => fix <hex> broke
a.sh => <file>
b.py => <file>
scripts/lib/papercut.py False
scripts/lib/bugdraft.py False
bin/k3dm-papercut False
bin/k3dm-bugdraft False
```

The Slack canary confirms the prerequisite fix is absent in this checkout.

| Gate | Result |
|---|---|
| Read-only source and caller inspection | Completed |
| Synthetic redaction and normalization probes | Completed, failures identified above |
| `make test` | Skipped — read-only review restriction |
| `make test-pytest` | Skipped — read-only review restriction |
| `_agent_audit` | Skipped — read-only review restriction |
| ShellCheck | Not applicable — no shell files changed |
| Pre-fix and mutant suites | Not run — implementations absent and edits prohibited |
| P1 and P2 live proofs | Not run — outside review authorization |

Final `git status --short` produced no output.

No network calls, Keychain access, live cluster operations, settings inspection or memory-bank reads were performed.

**Changed files: none.**