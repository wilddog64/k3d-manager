# Blind review, last look: `docs/plans/v1.52.0-fable-review-on-api-credit.md` (rev 6, commit 66d53cf2)

Read only, in `/Users/cliang/.local/share/k3d-manager/checkouts/v1.52.0`. I did not run `claude`, read the Keychain or use the network, and I did not open the second-round review files in `docs/assets/`. "Plan:N" is a line of the rev 6 plan. "Fixtures" is `scripts/tests/fixtures/claude-print/`. I read the diff `a9de6eaf..66d53cf2`, the whole plan, and parsed the three new captures line by line.

## Blocking

**1. The review as rev 6 defines it has no real answer, and the nearest capture breaks the init rule.** Plan:37, Plan:38, Plan:53.
- Problem: Plan:37 now gives each review a new empty HOME. No capture shows a call that works under exactly these conditions.
  - The init event of `auth-error-401-stream-2.1.358.jsonl:1` has no `additional_directories` field (and no `original_cwd`). All other 2.1.358 captures have `additional_directories: []`.
  - Plan:38 says a missing field stops the child at once. So the real 401 stream never reaches the `result` event that Plan:53 reads (`is_error`, `api_error_status`). A stand-in built from this capture cannot give `key-refused`.
  - The files do not show why the field is missing. If the cause is the HOME of that call, every review with an empty HOME is stopped at its init event. If the cause is the wrong key, only the 401 path is wrong. The builder cannot tell which.
- Fix:
  - Capture one small call that works, with the final flags, an empty HOME and the working folder `copy/`. Store it and say in the README what the HOME held for each capture.
  - Then write the rule for both cases. If the field is there on success: a missing field still stops the child, but a `result` with `api_error_status` that follows decides the code (`key-refused`, `api-error`). If the field is missing with an empty HOME: say what the review HOME must hold, or how a missing field is read.

**2. The plan does not say how the HOME of the check "trusts this folder".** Plan:55, Fixtures `README.md:57`.
- Problem: this is an inner format of Claude Code. The README says only that "HOME was a folder for the test only". The file that marked the folder as trusted is nowhere in the repository (the one hit for `hasTrustDialogAccepted` is an unrelated bug doc). A worker without the key cannot find it out, and a wrong guess gives a check that runs without trust and still passes.
- Fix: put the exact file (name, content, with the path as a placeholder) in the README and name it in Plan:55.
- Also state one limit. With `--restricted` the error output is empty with and without trust (`README.md:61`), and the init event is the same (Plan:123). So the check cannot see whether its trust mark worked. Choose one:
  - A control call without `--restricted` on the marker folder must show the open wall (about $0.05 for each new program).
  - Or accept the limit in the plan, as a known one.

## Should fix

**3. Two old wordings contradict the new rules.** Plan:73, Plan:178.
- Plan:73 still says "the first event of every review". Write "the init event".
- Plan:178 still says "the four reads". Plan:56 now has three cases. Write "the reads of Change 10".

**4. The new HOME of a review has no end.** Plan:37, Plan:31.
- Problem: the plan does not say where it lies or that it is deleted. Inside `copy/` the reviewer could read it.
- Fix: it lies beside `copy/`, never in it, and is deleted with the copy under the same rules (Plan:31, Plan:181).

## Minor

**5.** The price limit still has only the `json` capture of 2.1.328 (`README.md:16`). Plan:53 makes a wrong guess safe, because an unknown result blocks until `resume`. Then every price limit may block the day. One capture with `--max-budget-usd 0.0001` and the final flags settles it.

**6.** `README.md:46` still says "$0.10 together" for the part that now holds six files. Plan:118 says five calls and $0.19; the costs in the files add up to $0.188, and the 401 is a sixth call at $0.

## Your three questions

**Are my findings of the last round solved?**
- Solved: 1 (Plan:38), 2 (Plan:56-57), 3 (Plan:29, Plan:173), 4 (Plan:28), 5 (Plan:35, Plan:55, P9), 6 (Plan:41, Plan:44), 7 (Plan:50, Plan:185), 8 (Plan:183), 10 (Plan:49, Plan:186), 11 (Plan:28), 12 (Plan:39, Plan:67), and minors 13 to 19.
- Partly solved: 9. The call, the prompts, the error output and the hook are in the README, and the 401 stream is there. Still open: the price limit (finding 5 here), the three P3 calls are not stored, and the 401 capture brings finding 1 here.

**Does a new sentence make a new fault or a contradiction?**
- Yes: the empty HOME (finding 1 and 4), the trusted HOME of the check (finding 2), and the two leftovers (finding 3). I found no other.

**Do the new captures show what the plan and the README say?**
- `wall-trusted-restricted-2.1.358.jsonl`: yes. Inside read at line 2-3. Three `Read` calls outside at lines 4, 7 and 10, each with a `permission_denied` event with the same `tool_use_id` at lines 5, 8 and 11. No outside marker in the file. It passes the rule of Plan:56.
- `wall-trusted-no-restricted-open-2.1.358.jsonl`: yes. All three outside reads return `outside-2812432010` (lines 9, 11, 13), there is no `permission_denied` event, and `permission_denials` is empty. It fails the rule of Plan:56, as it must.
- "The init event was the same in both" (Plan:123): yes. The two init events differ only in ids, time and folder.
- `auth-error-401-stream-2.1.358.jsonl`: the `result` is as the README and Plan:53 say (`subtype` `success`, `is_error` true, `api_error_status` 401, cost 0). The exit code is not in the file. The init event is not as Plan:38 needs (finding 1).
- The times now fit the README ("ran side by side"): the two trusted calls start at 21:47:06.415 and .417.

VERDICT: NOT READY
