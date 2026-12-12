# Blind review — v1.50.0 paper-cut loop, rev 1

**Overall verdict: NOT READY.** All three children need revisions before dispatch. The most serious issue is that the proposed hook can persist command-line secrets even after the pending Slack redaction fix lands.

| Child | Verdict | Main blocker |
|---|---|---|
| A — Capture hook | **NOT READY** | Secret leakage, blocking writes, incomplete hook proof |
| B — Harvest and skill | **NOT READY** | Invalid Acceptance YAML, unreliable deduplication and dispatch tests |
| C — Weekly grouping | **NOT READY** | Incompatible bugdraft API, invalid Acceptance YAML, contradictory write guarantees |

The review brief explicitly requires read-only work. I performed the review without implementing the proposed children.

## Child A — Capture hook

### BLOCKING

**A1. Ordinary argument secrets survive both scrubbing passes.**

`docs/plans/v1.50.0-paper-cut-loop-a-capture-hook.md:60-75,101-102,155,223-224`  
`scripts/lib/webhook/redact.py:11-15,49-81,84-112`

The shared scrubber recognizes credential-shaped values and sensitive assignments with `:` or `=` delimiters. It does not generally recognize space-separated sensitive arguments. `mask_env_values` specifically handles Kubernetes `Environment:` blocks.

A synthetic `k3dm-demo --token FICTITIOUS` survived cleaning and the serialized-line check. The proposed Slack fix adds token patterns without addressing this case.

The child also retains entire short commands and potentially entire single-line outputs, contradicting the parent at `docs/plans/v1.50.0-paper-cut-loop.md:103`.

**Fix:** Prefer an allowlisted command summary containing tool, operation and safe target. Exclude arbitrary arguments, assignments and command bodies. Define an equally conservative output policy. Add independent canaries for ordinary argument values, quoted values, environment assignments, multiline input and complete short output.

**A2. The serialized-line check can discard correctly scrubbed records.**

`...-a-capture-hook.md:69-75`  
`scripts/lib/webhook/redact.py:11-14,53-65`

The shared key/value regex can consume JSON punctuation after an already-redacted bare assignment. My synthetic `token=FICTITIOUS` probe was scrubbed correctly, but its serialized record changed on the second pass.

This violates the promise that watched failures produce exactly one record.

**Fix:** Define an idempotent verification procedure over decoded fields, with explicit handling of residual credential shapes. Test correctly scrubbed assignments as a positive control alongside deliberate scrub bypasses.

**A3. The hook can block a tool call.**

`...-a-capture-hook.md:78-82,104-117,132,158,226-227`

`flock(LOCK_EX)` can wait indefinitely. A five-second hook timeout and a median runtime test cannot establish the advertised nonblocking guarantee. Imports occurring before `main()` also escape its exception handler.

**Fix:** Use nonblocking lock acquisition or a strictly bounded deadline, with silent record loss on contention. Cover startup/import failures, held locks, special files and slow storage. Specify a measurable latency budget and acknowledge the availability tradeoff in E1.

**A4. Store confinement and rotation are incomplete.**

`...-a-capture-hook.md:76-84,146-148`

The repository check covers only the checkout containing the module. A user-level hook invoked from another worktree can accept a store inside that worktree. Checking the directory alone also permits symlinked data or lock files. Tightening an arbitrary existing directory selected by configuration risks changing unrelated permissions.

Opening the data file before acquiring the lock and rotating it can leave the writer holding a descriptor to the rotated generation.

**Fix:** Validate both execution and installation roots, reject unsafe directories and linked files, and verify ownership and regular-file type. Acquire the lock before opening the active file, rotate before opening its replacement, and account for the incoming encoded line when enforcing the size limit. Test concurrent rotation, linked files and alternate worktrees.

**A5. P1 cannot establish all the facts required by the implementation.**

Parent `:72-77`; child A `:28-39,88-91,139-140,151,243`.

The proposed `jq` expression returns scalar paths without types. It cannot establish that the first line of an error contains a parseable exit code. Additionally, P1's three commands do not produce the dispatch refusal fixture required by test 10.

No matching P1 proof artifact was present.

**Fix:** Record event identity, paths, types and safe derived assertions about known synthetic exit codes. Include a successful command printing a refusal and a failing watched command. Define behavior for missing exit codes, duplicate events, interrupted commands and input exceeding 1 MiB. Keep raw event values out of the proof.

### SHOULD

- `...-a-capture-hook.md:93-100,153,156` — Specify parsing of `git -C`, options with operands, quoted paths and `make` options. Test a watched test runner such as `make test`, since the current pytest and bats examples are independently unwatched.
- `...-a-capture-hook.md:83-84,124-125` — Validate record field types and timestamps before consumption. A JSON object with only `v: 1` currently qualifies. Define safe JSON output and prevent embedded newlines from forging terminal records.
- `...-a-capture-hook.md:188` — Correct the shared scrubber caller count. Repository grep found **16** direct non-test call sites, consistent with the Slack bug document at lines 25–26.

## Child B — Harvest and skill

### BLOCKING

**B1. Acceptance YAML is invalid.**

`docs/plans/v1.50.0-paper-cut-loop-b-harvest-and-skill.md:153`

The unquoted scalar containing `"Papercuts: none"` fails YAML parsing. The internal double quotes do not quote the entire scalar.

**Fix:** Quote the complete `text` value and validate the extracted Acceptance block before dispatch.

**B2. The record identity and session contracts are underspecified.**

`...-b-harvest-and-skill.md:47-50,60-64,96,102,151`  
`bin/k3dm-codex-dispatch:335-338`

The specification never defines the input to `sha16`. A report-level digest would duplicate previously harvested items after an unrelated report edit. The `(source, tool, doing)` comparison can also merge distinct outcomes. Concurrent harvesters can both pass the existence check.

The dispatcher already extracts a session ID, but the proposed harvest invocation never supplies it. This undermines child C's distinct-session threshold.

**Fix:** Define a stable per-item identity over canonical scrubbed fields, explicitly pass the dispatch session identifier, and perform deduplication and append under one lock. Test changed reports, identical attempts with different outcomes, concurrent harvests and resumed sessions.

**B3. The end-of-report convention conflicts with the input cap.**

`...-b-harvest-and-skill.md:38-50,58,94,164-165`

Workers must put the section last, while the parser examines only the first 20,000 characters. Reports containing substantial gate output will silently lose their paper cuts. A parser-level string slice also does not prove bounded file reads.

**Fix:** Specify a bounded file-reading strategy compatible with an end-of-report section, including fence handling and truncated items. Test an actual long file with a valid final section and instrument the read size.

**B4. The dispatch failure mutants do not demonstrate the claimed isolation.**

`...-b-harvest-and-skill.md:60-64,103,158-159`  
`bin/k3dm-codex-dispatch:354,421,455-468`

The worker executes with `set +e`, calls `_dispatch_codex_exit` inside `if !`, and ultimately returns the previously captured exit code. Removing `|| true` need not affect the result. Moving a failing, tolerated harvest before the ledger write need not change the final ledger either.

Test 10 also lacks a required output comparison or an assertion that harvest actually ran.

**Fix:** Use a scratch recorder that verifies the ledger event exists when harvest starts. Assert invocation count, captured output, ledger contents, status and bounded completion for successful, failing and stalled harvests. Replace equivalent mutants with observable mutations.

**B5. The proposed test replacement can affect the real checkout.**

`...-b-harvest-and-skill.md:103,107-118`  
`scripts/tests/bin/codex_dispatch_helpers.bash:60-68,110`

The existing helper invokes the repository's dispatcher directly, and its Codex stub writes a fixed final message. Replacing the adjacent `bin/k3dm-papercut` as instructed risks editing production code during tests.

**Fix:** Run a scratch dispatcher installation with an asserted fixture path, or provide an isolated injection seam. Specify how the stub supplies distinct start and resume reports. Add any modified helper to Files.

### SHOULD

- `...-b-harvest-and-skill.md:123-127` — Include `bin/k3dm-dispatch-stall-diagnose:464-467` as a prompt reader and `bin/k3dm-codex-dispatch:185,1969` as prompt modification/resume paths. Resume currently copies a separate prompt.
- `...-b-harvest-and-skill.md:175` — The live evidence's one-line spec will fail the dispatch Files requirement at `bin/k3dm-codex-dispatch:1175`. Provide a valid throwaway spec. Use `list --json` for source verification because A's plain listing omits source.
- `...-b-harvest-and-skill.md:81,98,155,161-171` — Specify safe argument quoting for the skill and test its actual documented invocation. Test 7 explicitly preserves instruction-like text, so E1 should promise inert treatment and downstream fencing, without claiming instructions cannot enter the store.

## Child C — Weekly grouping

### BLOCKING

**C1. The proposed bugdraft invocation is incompatible with its dependency.**

Parent `:56-62`; `docs/plans/v1.50.0-paper-cut-loop-c-weekly-grouping.md:30,65,96,101,158`  
`docs/plans/v1.50.0-alert-intake-draft-bugs-child-a-bugdraft-helper.md:60-66,72-78,129`

The current helper specification defines `create_draft` without a `prior_art` keyword. Search belongs to `promote`. Passing `_no_prior_art` to `create_draft` would raise `TypeError`.

The helper implementation and CLI are also absent from this checkout.

**Fix:** Update the parent and child to the rev 2 helper contract. Remove the unsupported keyword and its mutant. Test actual draft creation with process creation and network access trapped. Use `promote --no-prior-art` for the positive control in test 8.

**C2. Acceptance YAML is invalid.**

`...-c-weekly-grouping.md:167`

`ledger bypass: always write a new file` introduces an unquoted YAML mapping delimiter.

**Fix:** Quote the complete `red_on_prefix` scalar and parse the full block.

**C3. Dry-run can modify or delete records.**

`...-c-weekly-grouping.md:64,71-74,100`

The requirement that draft always prune first contradicts the requirement that dry-run write nothing. Test 11 checks only intake-directory absence, leaving store mutations undetected.

**Fix:** Explicitly bypass pruning and all writes during dry-run. Verify contents, modes and timestamps of both generations and the ledger, with an expired record as a positive control for ordinary drafting.

**C4. Discarded groups can return after ledger pruning.**

`...-c-weekly-grouping.md:65,98,166-167`  
Bugdraft helper `:63,92,139`

The proposed permanent suppression relies on a ledger entry that the helper explicitly allows pruning. Once removed, the same signature can create another draft.

**Fix:** Specify durable suppression or narrow N4 to the lifetime of the retained ledger entry with operator approval. Add a discard–prune–draft regression test. Also account for the helper's 50-entry repeat cap and 1,000-entry total ledger cap.

**C5. Untrusted data is transformed before it is scrubbed again.**

`...-c-weekly-grouping.md:50-65,69-72,99`

Normalization lowercases and truncates hand-edited store values before title construction. This can destroy the shape recognized by the credential scrubber while retaining sensitive fragments. The plain `groups` output also exposes labels without a specified cleaning step.

**Fix:** Validate and scrub every input field before normalization, hashing, truncation, rendering or slug construction. Use a safe fixed title derived from the tool and signature, keeping untrusted descriptions inside fenced evidence. Scan stdout, JSON, draft names, draft contents and ledger bytes with canaries.

### SHOULD

- `...-c-weekly-grouping.md:41-59,90-93` — The normalization expression misses uppercase SHAs and single-component absolute paths. It can also collapse distinct quoted failure reasons and distinguish messages solely through an arbitrary 120-character cutoff. Add representative positive and negative grouping fixtures.
- `...-c-weekly-grouping.md:62-65` — Group examples contain `doing` and `happened`, while draft construction also requires `instead`. The group schema likewise lacks an explicit `tool` for slug construction. Define both.
- `...-c-weekly-grouping.md:180-186` — E3 runs `groups`, which does not create drafts, so it cannot prove M2. Require an actual draft/list observation or narrow its claim. The parent's Definition of Done at lines 110–111 has the same mismatch.

## Mutation and evidence audit

The proposed red-test mappings cannot currently be accepted as verified.

| Child | Requirement | Defect in proposed evidence |
|---|---|---|
| A | N1 | Skipping field cleaning may trigger the final rejection check instead. Test 14 needs a positive assertion that a record exists. |
| A | N2 | Printing a record cannot fail garbage-input test 8 when no record exists. Write failures may already be absorbed by `append`. |
| A | N3 | Removing the test-runner exclusion leaves the existing pytest and bats examples unwatched. |
| A | N4 | Changing the creation mode can be neutralized by subsequent chmod or umask. |
| B | N1 | Removing `|| true` or reordering a tolerated failure can preserve every currently asserted result. |
| B | N2 | Test 7 expects plain instruction-like text to survive. Raw storage need not fail it. |
| B | N3 | A parser cap test cannot distinguish bounded reads from reading the entire file before slicing. |
| C | N1 | The default-prior-art mutant targets a nonexistent draft parameter. |
| C | N2 | Test 14 specifies different paths and slugs, without requiring different SHA values. |
| C | N3 | The proposed session mutant need not fail test 14 because its one-session example has only two records. |
| C | N4 | Test 9 must advance the injected date and cover ledger pruning. |
| C | N5 | The helper independently scrubs evidence. The proposed raw-path mutation lacks a defined executable mutation site. |

Each child should identify a concrete mutation site and observable assertion for every negative requirement. Missing-module failures alone establish no safety property.

## Checks that passed

- The dispatcher has one `_dispatch_codex_exit` caller at `bin/k3dm-codex-dispatch:463`.
- Start and resume use the documented separate final-message paths at lines 430–441.
- Both worker and review start prompts use the shared heredoc at lines 1285–1292.
- The proposed child Files tables use repository-relative paths compatible with `_dispatch_spec_files` at lines 940–942.
- The existing pre-commit hook uses the proposed refusal marker, including `.githooks/pre-commit:138`.
- `docs/ideas.md:192,259` supports the parent’s account of the superseded convention and requested capture paths.
- Deferring agy harvesting until P2 is established is appropriate.
- Local deterministic grouping, operator-controlled promotion and reuse of the bugdraft fencing mechanism are sound design choices once the contracts agree.

## Rules and gate output

The review brief specifies read-only restrictions and no executable test-suite gates. I ran local, non-writing inspections and synthetic probes. No live systems, network calls, Keychain, other reviews or memory-bank contents were accessed.

**Acceptance YAML parsing — actual output**

```text
v1.50.0-paper-cut-loop-a-capture-hook.md OK
v1.50.0-paper-cut-loop-b-harvest-and-skill.md 153 mapping values are not allowed here
v1.50.0-paper-cut-loop-c-weekly-grouping.md 167 mapping values are not allowed here
```

**Synthetic redaction probes — actual output**

```text
space flag changed: False passes final check: True
assignment changed: False passes final check: True
key=value changed: True passes final check: False
Slack shape changed: False passes final check: True
```

**Dependency check — actual output**

```text
ls: cannot access 'scripts/lib/bugdraft.py': No such file or directory
ls: cannot access 'bin/k3dm-bugdraft': No such file or directory
```

The P1 proof-file search returned no matches.

**Working-tree check**

```text
$ git status --short
```

No output.

| Gate | Result |
|---|---|
| Read-only review | PASS |
| Acceptance YAML | 1 passed, 2 failed |
| Synthetic redaction checks | Safety defects confirmed |
| `make test` | Not run — read-only review |
| `make test-pytest` | Not run — read-only review |
| ShellCheck | No touched shell files |
| `_agent_audit` | Not run — read-only review |
| Pre-fix and mutant suites | Not run — proposed implementations and tests are absent |
| Live evidence | Not run — prohibited by review Rules |

**Changed files: None.**