**Verdict:** **NOT READY**

Three blocking gaps (two in `publish`/`rollback` git ref handling, one in silent-pass / missing test coverage for N2 and N4) plus several concrete buildability ambiguities need to be fixed before dispatch. No files were modified (read-only review; `git status --short` is clean).

---

## Findings

### BLOCKING

1. **`publish` checks local tags after `git fetch --tags origin`, so a local-only or fork tag can publish before `origin` has the release tag (violates N4)**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L121-L124) (`publish --tag vX.Y.Z --approved HASH: refuses unless (a) the tag exists after git fetch --tags origin; (b) it is the highest v* release tag; ...`).
   - **How to show it:** Create a local tag `v1.51.0` on an unmerged commit (or fetch a tag from a fork) whose two pages match the operator-approved `HASH`, while `origin` still stops at `v1.50.0`. `git fetch --tags origin` exits 0 without deleting local tags; local `git tag -l 'v*'` includes `v1.51.0`, so (a), (b), and (c) all pass and `publish` pushes to `gh-pages` before the release tag exists on `origin`. Also, `git show TAG:...` is ambiguous if a branch shares the name `TAG`.
   - **Fix:** Query `origin` directly via `git ls-remote --tags origin`, filter to `refs/tags/v(\d+)\.(\d+)\.(\d+)$` (peeling annotated tags `^{}`), and require: (a) `refs/tags/<TAG>` exists on `origin`; (b) `<TAG>` is the highest semver tuple `(major, minor, patch)` on `origin`; (c) fetch `refs/tags/<TAG>` into `FETCH_HEAD` (or verify local `refs/tags/<TAG>` equals `origin`'s OID) and read the two pages and create the temporary worktree from that exact fetched OID rather than a bare `TAG` name. Add a test in `test 14` (or a dedicated test) for a local-only tag that does not exist on `origin`.

2. **`publish` and `rollback` check out `origin/gh-pages` without ever fetching `origin gh-pages`**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L121-L130). `publish` only runs `git fetch --tags origin`, which does not update `refs/remotes/origin/gh-pages`; `rollback` specifies no fetch at all.
   - **How to show it:** In a clone that has not fetched `gh-pages` (or where another commit landed on `origin/gh-pages` since the last fetch), `git worktree add ... origin/gh-pages` either fails (`invalid reference: origin/gh-pages`) or commits on a stale parent and fails non-fast-forward on `git push origin HEAD:refs/heads/gh-pages`.
   - **Fix:** Specify `git fetch --no-tags origin gh-pages` before creating the `origin/gh-pages` temporary worktree in both `publish` and `rollback`.

3. **Silent-pass gaps against N2 and an untested refusal gate against N4**
   - **Evidence:**
     - [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L106), [L115-L118](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L115-L118), [L256-L257](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L256-L257): `check` does not state that an empty `facts.json` (`{"facts": []}`), an unknown `--only FACT_ID`, 0 sections in `const F={}`, 0 `<section>` elements outside `<script>`, or a missing per-section field (`loops:`, `seq:`, `rules:`, `roles:`, `br:`, or 0 station lines) in both pages is an error. If any of these default to empty/`0`/`None`, both pages compare equal and `check` passes silently (N2). None has a named test.
     - [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L123) vs [L222-L230](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L222-L230): `publish` requirement (d) ("`check --release` passes in a temporary worktree of `TAG`") has **no named test** in tests 1–21. Removing gate (d) from `publish` leaves all 21 tests green.
   - **Fix:**
     - Require `check` to error on: empty `facts` list, unknown `--only FACT_ID`, 0 `const F={}` sections, 0 `<section>` elements outside `<script>`, and any section missing a `roles:`, `loops:`, `seq:`, `rules:`, `br:` line or having 0 station lines. Add test cases to tests 8 and 11 (or a new test) covering empty `facts.json`, unknown `--only`, and a missing per-section field in both pages.
     - Add a named test for `publish` gate (d): a tagged commit whose pages match `--approved HASH` but fail `check --release` (e.g. stale version stamp or broken fact) is refused and nothing is pushed.

---

### SHOULD

4. **`roles:` key parsing is unspecified and breaks with a naive `\w+:` regex on English pages**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L101) vs [index.html](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/artifacts/agent-line/index.html#L125) (`roles:{g:'Operator (a person)',r:'Claude: specs, verifies, lands',b:'Worker: Luna',a:'Blind reviewers: Fable, Neon, Astra, Copilot'}`) and [zh-tw.html](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/artifacts/agent-line/zh-tw.html#L168).
   - **How to show it:** Because English role strings contain ASCII colons (`Claude:`, `Worker:`, `reviewers:`, `GitHub:`, `Anthropic:`, `OpenAI:`, `Google:`) while Chinese uses fullwidth `：`, `re.findall(r'(\w+):', ...)` extracts 5–7 keys on `index.html` vs `['a','b','g','r']` on `zh-tw.html`.
   - **Fix:** Specify the exact extraction rule for `roles:` keys, e.g. matching keys only after `{` or `,` (`(?:[{,])\s*([a-z]):['"]`) or parsing the top-level keys of the `roles:{...}` line.

5. **`verification-and-review.md` Model tiering table column count contradiction**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L78-L82) vs [verification-and-review.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/process/verification-and-review.md#L52-L57). The current table has 3 columns (`| Role | Default | Escalate to |`). Section 2 says the table "gets a Vendor column", gives 4-column rows for `Implementation` and `Blind review` (where column 3 actually holds runner/model details rather than just a vendor), and then says "Independent verifier and Live check rows unchanged" — those rows only have 3 columns.
   - **Fix:** Print the exact 4-column header and all 4 rows (including the 4th cell for `Independent verifier` and `Live check`).

6. **`publish` "nothing changed" branch vs live-site polling and per-request HTTP timeout**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L124-L128).
   - **Problem:** (a) It is ambiguous whether "It then fetches both pages..." runs when `gh-pages` already matches the tag (e.g., retrying `publish` after a 900 s timeout) or returns early; `test 18` depends on that choice. (b) No per-request socket timeout (e.g. 15 s) is specified on the HTTP GET, so a stalled connection can hang past `K3DM_AGENT_PAGE_WAIT`. (c) On timeout, the message should distinguish a stale hash from a fetch/HTTP error and name which page(s) did not match.
   - **Fix:** State explicitly whether the unchanged-pages path skips polling (exiting 0 immediately) or still polls; specify a per-request timeout (e.g. 15 s) and that timeout output names the mismatched/failed page(s) while confirming the push landed.

7. **`rollback --yes` target commit and missing-`--yes` refusal are underspecified**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L129-L130) and `origin/gh-pages` history (early commits `98054cb8` and `33ba75ac` lack `zh-tw.html`).
   - **Problem:** "the previous `gh-pages` commit that changed them" is ambiguous if `HEAD` of `origin/gh-pages` only touched `.nojekyll` (restoring from `log[0]` would be a no-op; you want `log[1]`, the second commit in `git log --format=%H origin/gh-pages -- index.html zh-tw.html`), and does not specify refusing when fewer than two such commits exist, when either page is absent in that commit, or when `--yes` is omitted.
   - **Fix:** Define the target commit as the second entry of `git log --format=%H origin/gh-pages -- index.html zh-tw.html` (or parent of the latest page-changing commit), refuse if missing or incomplete, and specify that `rollback` without `--yes` exits 1 without pushing.

8. **`zh_only_sections` scope and `<li>` count check on current pages**
   - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L69-L71), [L104-L105](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L104-L105), [index.html](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/artifacts/agent-line/index.html#L79-L118), [zh-tw.html](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/artifacts/agent-line/zh-tw.html#L88-L161).
   - **Problem:** (a) Spec does not state that `zh_only_sections` is stripped from `zh-tw.html` only (not `index.html`) or whether an unmatched `zh_only_sections` entry is an error. (b) On today's pages, all 4 shared `<section>` elements outside `<script>` contain **0 static `<li>` elements** (the only 6 static `<li>`s are in `zh-tw.html`'s excluded `band intro`; timeline and panel `<li>`s are JS-generated). So `test 7` must add a static `<li>` to a shared section in its fixture rather than deleting one from the copied real page.
   - **Fix:** Clarify that `zh_only_sections` applies only to `zh-tw.html` and every listed entry must match at least once; note in `test 7` to test an added/mismatched `<li>` in a shared section.

9. **`Makefile` `test-pytest:` two-line contract with `test_test_tripwire.py`**
   - **Evidence:** [Makefile](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/Makefile#L1790-L1791) and [test_test_tripwire.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/tests/bin/test_test_tripwire.py#L21-L24).
   - **Problem:** `test_test_tripwire.py:23` finds the `test-pytest` recipe using `lines.index("test-pytest:")`. If the worker folds `check-agent-page` onto line 1791 (`test-pytest: check-agent-docs check-agent-page` with the recipe beneath it) instead of keeping line 1790 as the prerequisite-only line and line 1791 as bare `test-pytest:`, `test_test_tripwire.py` will fail. Also, `check-agent-page` should be added to `.PHONY` alongside `check-agent-docs` (`Makefile:208`).
   - **Fix:** Add `check-agent-page` to `.PHONY` in section 4, and add `scripts/tests/bin/test_test_tripwire.py` to the "Existing tests that read a changed file" list with a one-line note to keep the two-line `test-pytest:` split.

---

### NIT

10. **`CLAUDE.md` rule summary vs `docs/process/rules.md`**
    - **Evidence:** [rules.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/process/rules.md#L5-L6) ("`CLAUDE.md` remains the authoritative list; when a rule changes, update both") and [CLAUDE.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/CLAUDE.md#L16) (`PR merge gate` bullet). `CLAUDE.md` is not in the Files table.
    - **Fix:** Either add a short clause in `CLAUDE.md:16` (and add `CLAUDE.md` to Files) or note in section 6 that `CLAUDE.md` intentionally stays unchanged because it is over budget.

11. **`rules:` quote assumption**
    - **Evidence:** [v1.51.0-agent-page-stays-current.md](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/docs/plans/v1.51.0-agent-page-stays-current.md#L100-L101) counts `rules:` entries with `\['`. That matches all 21 rules today (3 per section in both files), though a future rule title containing an apostrophe would use `["` (as `seq:` already does on `index.html:239`). Using `\[['"]` avoids a fragile failure.

---

## Checked and found fine

- **Four fact patterns and page sentences (Q3):** Verified directly with Python against `scripts/etc/argocd/platform-ops/app-cve-scan-cronjob.yaml`, the proposed `Model tiering` rows, `docs/artifacts/agent-line/index.html`, and `docs/artifacts/agent-line/zh-tw.html`:
  - `cve-signature-check` matches once (`'1'`); `cve-nightly-schedule` matches once (`'0 1 * * *'`); `worker` matches once (`'Luna'`); `reviewers` matches once (`'Fable (Anthropic), Neon (Google), Astra (OpenAI), Copilot (GitHub)'`).
  - All 10 declared `says` sentences are present verbatim in their respective pages after `html.unescape` and `\' -> '`, and the `not` sentence (`"Job signature check is off"`) is absent from today's `index.html` and present in `9ed8ced0:docs/artifacts/agent-line/index.html:179` (so E1's stale-page check works).
- **Squash-merge survival & working-tree isolation (Q2):** Hashing `b"index.html\0" + index_bytes + b"\0zh-tw.html\0" + zh_bytes` from the tag tree survives squash merges because blob contents are unchanged, and `publish` ignores working-tree edits (tested by `test 15`). Non-force push (`git push origin HEAD:refs/heads/gh-pages`) safely rejects a concurrent `gh-pages` commit made between check and push.
- **Line-based `const F={...};` layout, tabs, and stamps (Q1):** `const F={` (`index.html:123`, `zh-tw.html:166`) through `};` (`index.html:263`, `zh-tw.html:306`), the 7 section orderings, station counts (`11,10,8,9,10,11,10`), `loops:` counts (`2,1,1,1,1,2,2`), `seq:` station index sequences, `rules:` counts (`3` each), `br:{at:N}` indices, `<nav class="tabs">` `data-f` lists, and both footer stamp patterns (`as of YYYY-MM-DD (vX.Y.Z)` and `截至 YYYY-MM-DD（vX.Y.Z）`) all match across both pages today.
- **CI, Dependabot PRs, and hub safety (Q5):**
  - Existing CI tests ([test_ci_supply_chain.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/tests/bin/test_ci_supply_chain.py#L217-L229), [test_test_shard.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/tests/bin/test_test_shard.py#L94-L121), [ci_workflow_no_stage2.bats](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/tests/lib/ci_workflow_no_stage2.bats), [commit_email_allowlist.bats](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/tests/lib/commit_email_allowlist.bats#L89-L104)) will all stay green with the new step in `test-python`.
  - Dependabot PRs into `main` (configured in [.github/dependabot.yml](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/.github/dependabot.yml)) will pass once `v1.51.0` merges to `main`, because both `CHANGELOG.md` and the page stamps on `main` will carry `v1.51.0` and Dependabot does not bump `CHANGELOG.md`.
  - `make test-pytest` remains safe on the hub ([make_targets.py](file:///Users/cliang/.local/share/k3d-manager/worktrees/v1.51.0/review-agent-page-rev2-neon/scripts/lib/webhook/make_targets.py#L35)): `bin/k3dm-agent-page check` is pure Python stdlib, read-only, offline, and needs no `node`.
- **900 s wait rationale (Q6):** `cache-control: max-age=600` plus 300 s margin for GitHub Pages build/deploy (`pages-build-deployment`) and Fastly propagation is a reasonable default, and exiting 1 while stating the push landed is honest (with the minor refinements in Finding 6).
- **Contract readers (Q7):** Repo-wide grep confirms no code other than the page's own JS reads `docs/artifacts/agent-line/`, `origin/gh-pages` contains only `.nojekyll`, `index.html`, and `zh-tw.html`, and `Model tiering` has no other programmatic reader.
- **Intents of E1 and E2 & Open questions Q1/Q2 (Q8):** Both E1 and E2 intents accurately describe what their evidence proves without overclaiming. On Q1, note that `zh-tw.html:305` carries the Chinese counterpart of `index.html:262` ("坦白說的缺口：...").

---

**Files changed:** none (read-only review).
