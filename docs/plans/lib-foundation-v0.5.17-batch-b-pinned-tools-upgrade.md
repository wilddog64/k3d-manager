# lib-foundation v0.5.17 batch B: show newer versions, propose an upgrade

**Status:** SPEC — 2026-12-22 (Claude); dispatch brief for batch B; the contract is the parent spec
**Parent:** lib-foundation `docs/plans/v0.5.17-pinned-tool-install-and-upgrade.md` rev 2 with its "Settled choices" (in your worktree); batch A landed as `f8f07db`
**Repo / branch:** `lib-foundation`, `release/v0.5.17`
**Intent approved:** operator, 2026-12-22
**Intent approval words:** "yes to all" (PT-E1 with the line about an interrupted install; PT-E2 "approve both")
**Worker:** Luna (`gpt-6-luna`); **Verifier:** Claude

## Task

1. Build `_pinned_tools_outdated <pins>` and `_pinned_tool_propose <pins> <name> <version-or-revision> <out-file>` (items 3 and 4 of the parent) in the two files of batch A. Use the functions
   that exist: `load`, `validate`, `archive_extract`, the download flags. Move the `curl` call into one function that install, outdated and propose share.
2. Tests 16-21 of the parent, exact names.
3. Small correction in batch A: when `pinned_tools.py` is not beside `pinned_tools.sh`, all functions return 7 with one line, not 2 (Python itself exits 2 for a missing file).

## Settled choices

- **Addresses:** GitHub `https://api.github.com/repos/<repo>/releases/latest` and `/releases/tags/<tag>`; Hugging Face `https://huggingface.co/api/models/<repo>` (field `sha`) and
  `/api/models/<repo>/tree/<revision>?recursive=true`. The API address may contain `?` and `=`; the rule for `url` in the pins file does not change.
- **HTTP status:** `curl` without `--fail` for API calls, with `--write-out '\n%{http_code}'`; 403 and 429 mean "rate limit", 404 "not found", other values "HTTP <code>". An answer over 20 MB or not JSON is `unknown`.
- **The needed file:** the file name of the expanded `url`, expanded again with the new version, for each platform. A GitHub release without one of them: `unknown`, "release <tag> has no <file>".
  This is the case today for `llama.cpp` (newest release `v1.2.0` has 1 file; the pin has the tag form `{version}`).
- **Version from a tag:** remove the text before and after `{version}` in `tag`; when it does not fit, or the rest breaks the `version` rule: `unknown`, "other tag form". Compare for equality only; no order. A different version is `newer`.
- **Hugging Face:** the path is the part of `url` after `/resolve/<revision>/`. `newer` when `lfs.oid` at the newest revision differs; the printed version is the first 12 characters of the revision.
- **Texts from outside** (tags, names) are printed only after they pass the `version` or `target` rule; else the reason says "bad value".
- **Propose, publisher value:** GitHub `assets[].digest`: `sha256:<64 hex>`; `null` means none; another form is exit 5. Hugging Face `lfs.oid`, 64 hex. None: warning on stderr "publisher lists no checksum", exit 0.
- **Propose, strip:** the one top folder of the new archive; it must match the name rule. The archive checks and limits of install apply; the sum of the file sizes in an archive is at most 4 GB.
- **Propose, `brew`:** changes only `version`; no request.
- **Order:** propose writes the output file last, after all platforms are good. A failure leaves no output file and no temporary file. The temporary folder is made with `tempfile.mkdtemp`, not in the root of the consumer.
- **Output:** JSON with 2 spaces, the same key order as the input, one line break at the end.

## Rules

- No test uses the network. The `curl` stub answers by address from a table and logs each call; a test first proves that its stub ran. Fixtures copy the shape of the facts in the parent (`digest` null and present).
- Each refusal test asserts the exit code **and** its message. No placeholder: a test that cannot be written is reported with the line and the error.
- Tests 18 and 20 compare the sha256 of the pins file before and after.
- Prove it: for each line, change the code, run the test, see it red, restore, and list the results: keep `proof` (18); ignore a digest mismatch (19); open the output without `O_EXCL` (20); no archive checks in propose (21); treat 403 as `current` (17).
- Run and paste: `env -i HOME="$HOME" PATH="$PATH" bats scripts/tests/lib/pinned_tools.bats`; the same with `/bin` first on `PATH`; `shellcheck scripts/lib/pinned_tools.sh`.

## Files

| File | Change |
|---|---|
| `scripts/lib/pinned_tools.py` | two functions, one shared download function |
| `scripts/lib/pinned_tools.sh` | two functions, the missing helper |
| `scripts/tests/lib/pinned_tools.bats` | tests 16-21; one case for the missing helper in test 15 |
| `docs/api/functions.md` | the two functions |
| `CHANGE.md` | one line under Unreleased |

## Acceptance

```yaml
must:
  - id: PT-M1
    text: A consumer installs, verifies, lists newer versions of and proposes an upgrade for a tool with the same four functions.
must_not:
  - id: PT-N1
    text: A file or archive that differs from its pin is installed or passes verify.
    red_on_current: n/a (new function); mutants of tests 3, 4, 5 and 9 are red.
  - id: PT-N2
    text: An upgrade is installed, or a pins file in use is changed, without a reviewed change.
    red_on_current: n/a (new function); mutants of tests 18 and 20 are red.
  - id: PT-N3
    text: A failed or interrupted install loses the old working version.
    red_on_current: n/a (new function); mutants of tests 13 and 14 are red.
evidence:
  - id: PT-E1
    proves: [PT-M1, PT-N1, PT-N2, PT-N3]
    mode: offline
    intent: The computer uses made-up tools. It installs a tool only when the checksum is correct. If an installed file changes, the check finds it. If an install fails, the old version stays. If the computer stops during an install, the next install repairs the tool. The computer shows newer versions, but it does not install them. An upgrade makes a new list for review. It does not change the list in use.
    command: env -i HOME="$HOME" PATH="$PATH" bats scripts/tests/lib/pinned_tools.bats
  - id: PT-E2
    proves: [PT-M1, PT-N1]
    mode: live
    intent: I run the new functions on the m4 in a temporary folder. I install the real llama-server. I change one file, and the check must find it. Then I ask for newer versions. The list must show promtool 3.1.0 as old. Your installed tools do not change.
interface:
  - "GitHub releases API; Hugging Face tree API; Homebrew"
```
