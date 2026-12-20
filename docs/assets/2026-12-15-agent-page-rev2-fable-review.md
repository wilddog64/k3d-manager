## Verdict: READY WITH FIXES

Blind review of `docs/plans/v1.51.0-agent-page-stays-current.md` rev 2 against `k3d-manager-v1.51.0`. The design holds: approving a content hash and publishing from the tag does survive a squash merge. Three blocking gaps need closing before dispatch, plus a set of smaller fixes. No test suite was run; I replayed the spec's parsing rules and patterns in throwaway Python and did three plain GETs of the public page.

### BLOCKING

**B1. The new `test-pytest` dependency breaks an existing test that is not in Files.**
- `scripts/tests/bin/makefile_test_all.bats:1214` runs `make -C "$FAKE_REPO" test-python` with the real Makefile symlinked in (`:31`).
- The fake repo only has a fake `bin/k3dm-check-agent-docs` (`:52-57`), so `./bin/k3dm-agent-page check` will not exist there and the test ("Item 11: drift pin…", `:1191`) goes red.
- The file is absent from the Files table and from the "must stay green" list (spec `:187-190`), so the land gate would refuse the fix.
- The dependency also does not reach `make test-all`: that recipe calls `./bin/k3dm-check-agent-docs` inline at `Makefile:2030` and `:2308`, not through `test-pytest`.
- Fix, either:
  - drop the Makefile dependency and rely on test 1 (`test_the_real_pages_match_the_real_repository`), which runs under pytest on push, in `test-all` and on the hub; or
  - add `makefile_test_all.bats` to Files (fake `bin/k3dm-agent-page` in setup) and say whether `Makefile:2030`/`:2308` also get the call.

**B2. N5 can be bypassed by rerunning `publish` after a timeout.**
- Spec `:124-128`: "if nothing changed says so and pushes nothing. Otherwise it commits … It then fetches both pages". On the natural reading the no-change path skips the served-bytes wait.
- Sequence: publish pushes, times out, exits 1; rerun finds `gh-pages` already equal and exits 0 without looking at the site.
- `origin/gh-pages` is also never fetched (only `git fetch --tags origin`, `:121`), so "nothing changed" can be judged against a stale ref.
- Fix: `git fetch origin gh-pages` first; always run the served comparison, including on the no-change path; make test 18 assert exit 1 when the server still serves old bytes; say a rejected non-fast-forward push exits 1.

**B3. `check` can pass without looking (N2), and no named test covers these cases.**
- `{"facts": []}` or a missing `facts` key passes every fact check.
- `--only UNKNOWN_ID` checks zero facts and passes.
- A fact with no entry for one page, or `says: []`, is unchecked in that language (N3). Test 3 covers a sentence missing from the page, not a key missing from the facts file.
- A `zh_only_sections` name that matches no section passes silently.
- Fix: require at least one fact, both page keys and a non-empty `says` per page; unknown `--only` id is an error; each `zh_only_sections` entry must match exactly one section in `zh-tw.html` and none in `index.html`. Add a named test for each.

### SHOULD

**S1. A local-only tag satisfies refusal (a), so a page can go out before its release tag.**
- `:121` only requires the tag to exist locally after `git fetch --tags origin`. A tag made on the release-branch tip before the merge passes (a) to (d).
- Git 2.56 also refuses to clobber a differing local tag on fetch, and `git show TAG:` would then read the local one.
- The hash check still binds the bytes, so this is "before its release tag" in N4, not unapproved bytes.
- Fix: require `git ls-remote --tags origin refs/tags/TAG` (peeled) to equal the local tag commit, require that commit to be an ancestor of `origin/main`, and treat fetch failure as a refusal. Add a test; test 14 only covers a missing or older tag.

**S2. "Highest `v*` release tag" is undefined.**
- State the pattern `^v\d+\.\d+\.\d+$`, numeric tuple order, taken from origin's tags.
- The repo has a second remote (`lib-foundation`) and non-release tags (`acg-pr-*`, `archive/*`, `0.5.0`).

**S3. The facts are specified in a Markdown table, which corrupts the regexes.**
- Spec `:66-67`: `\|` inside a table cell is a Markdown escape, and `([^|]+?)` has a bare pipe that splits the cell when rendered.
- JSON escaping (`\\n`, `\\w`, `\\|`) is left to the worker, and the placement of `structure` (`:69`) is not shown.
- Fix: give the whole `facts.json` (four facts plus `structure`) as one code block.

**S4. Section 2 must say the old rows are replaced.**
- Today `^\| Implementation \| (\w+) ` matches once with value `Codex` (`verification-and-review.md:54`), and the reviewers pattern matches zero times.
- If the new rows are added beside the old ones, the worker pattern matches twice. I checked: both patterns match once with the right value when the section 2 rows replace `:54-55`.
- Spec `:60` ("each matches once") is only true of the two cronjob patterns today; reword it.

**S5. N3 is only partly tested.**
- Tests 6 and 7 cover stations, tabs and list items. No named test or mutant covers a difference in `seq`, `loops`, `rules` count, `roles` keys, `br.at`, or section order.
- `loops` is compared by count only, so a loop pointing at different stations passes. `start:N` is not compared.
- The `M` and `T` arrays for the run band (`index.html:308-319`) are outside `F` and not compared at all.
- The `<li` count is zero in every common section today, so that check is vacuous on the real pages.
- Fix: compare loop `(from,to)` values and `start`, compare `M`/`T` entry counts or state them as a limit, and add one parametrised test per compared item.

**S6. Section matching outside the script must be guessed.**
- Real tags carry more attributes: `<section class="band" id="runband" style=…>` (`index.html:101`). Give the regex, for example `<section class="([^"]*)"`.
- Say "class or first `<h2>`" means exact equality. The glossary's class is plain `band` (`zh-tw.html:141`), so only its `<h2>` identifies it, and a substring match on "band" would exempt everything.
- Also give the `roles:` key regex and an exact entry-count rule for `rules:`. A plain `\['` count happens to give 3 everywhere today.

**S7. Other untested paths.**
- N1: say test 12 covers a stale stamp in only one language.
- N2: no named test for "tabs cannot be found" or "section line not found". Test 8 is the data block only.
- N4: no test that `publish` refuses when `check --release` fails at the tag (d), or for a `gh-pages` commit made between checkout and push.
- N5: test 19 does not cover the rollback wait.

**S8. E1's intent and `proves` overstate.**
- `publish` refuses a page whose hash differs from the `--approved` argument. Nothing ties that argument to the operator's words; that is procedure (section 6). Suggested wording: "…a page whose fingerprint differs from the one you approved…".
- E1 claims M3 ("runs on the hub") from a Mac run with `node` off `PATH`. Either narrow M3's proof or add a hub run of `make test-pytest` as live evidence.
- E1 claims M2 ("the public site") from a local bare repo and local HTTP server. Only E2 shows the public site.
- E2's intent is honest. It can only run after the v1.51.0 tag.

**S9. `rollback` is under-defined.**
- "The previous `gh-pages` commit that changed them" (`:129`): define as the pages at the parent of the latest `gh-pages` commit that touched either page.
- Have it print the source commit and content hash before pushing.
- A second rollback re-publishes what was just withdrawn; state that.

### NIT

- Spec `:147` "release PRs only" is inaccurate. Dependabot PRs into `main` (`.github/dependabot.yml`, same-repo head, so `ci.yml:198-200` lets them run) also execute the step. They pass as long as `main`'s stamp matches its first CHANGELOG heading, which holds after each release.
- `publish` (d): also require the CHANGELOG version at the tag to equal `TAG`, and say which copy of the tool runs in the tag worktree.
- `preview` hashes the working tree; have it refuse or warn when the pages differ from `HEAD`.
- The Chinese `not` list is empty. The v1.49.0 Chinese page had its own stale sentence ("工作裡的簽章檢查是關的；Kyverno 會在入口強制檢查"); add it for symmetry.
- A first CHANGELOG heading with no version should be an error; say so.
- The 900 s wait: my probe agrees with the spec (`cache-control: max-age=600`; an unused query string returned `x-cache: HIT`, `age: 423`). The response also has `vary: Accept-Encoding`, so a browser's gzip copy can stay stale up to 600 s after the tool succeeds; one line in the howto covers it. The timeout message is honest.
- Publish tests need a loopback HTTP server and `git push` to a bare repo. Note they may not run inside the worker sandbox.
- Q1 and Q2: no code fact argues against the recommendations. The cited sentences exist at `index.html:172`, `:262` and `zh-tw.html:215`.

### Checked and found fine

- **Squash-merge design.** `7aac195d` is not an ancestor of `v1.49.0`. The English page hashes to `e0c980f25525380b` at `v1.50.0`, on `origin/gh-pages`, at `HEAD` and as served today; the Chinese page hashes to `48560f6b03188a7d` in all four places.
- **Unapproved bytes.** A working-tree edit, a retag or a fork tag cannot publish bytes that differ from the approved hash, given refusal (c). A non-force push rejects a concurrent `gh-pages` commit.
- **`gh-pages`.** 7 commits, last `e7fb7cd5`; files `.nojekyll`, `index.html`, `zh-tw.html`. No `.gitattributes`, so blob bytes equal working-tree bytes.
- **Cronjob patterns.** The signature pattern matches once (`:129-130`, value `1`). The anchored schedule pattern matches once (`0 1 * * *`); the unanchored one matches twice (`:41`, `:224`), as test 5 expects.
- **Page sentences.** Every sentence in the table is present in its page today. "Job signature check is off" is absent now and present at `9ed8ced0` (= `v1.49.0`), where the new `says` sentence is absent, so E1's old-page run fails on that fact.
- **Stamps.** Each appears exactly once (`index.html:118`, `zh-tw.html:161`). CHANGELOG heading forms are at `:3` and `:5`.
- **Line-based parse.** Block `index.html:123-263`, `zh-tw.html:166-306`. Seven sections in the same order; stations, loops, seq, rules (3 each), roles keys and `br.at` are equal across the pages; tabs equal the section order.
- **CI.** The four tests that read `ci.yml` do not constrain an added step in `test-python` (`test_test_shard.py:95-121` checks job-level `if`, no `continue-on-error`, specific commands). No new action, so pin tests are unaffected.
- **Hub.** `make test-pytest` there (`make_targets.py:35`, 600 s) only needs `python3`.
- **Line references.** All verified: `ci.yml:5-11`, `:197`, `:234-238`; `Makefile:208`, `:1787-1790`; `rules.md:18`; `.githooks/pre-commit:59-75`; `platform-ops.yaml:30`; `verification-and-review.md:14`, `:15`, `:52-57`, `:59-62`; `index.html:301`.
- **Contract readers.** Grep for `agent-line`, `gh-pages` and `Model tiering` finds only docs. The test tripwire does not shim `git`.
