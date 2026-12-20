# adversary-checks: `model-files --file` says `pass` for a file that is cut off or is no model

**Status:** LIVE-VERIFIED — 2026-12-20, on m4
**Priority:** P1 (a wrong `pass`; blocks the release v0.1.0, nothing released has it)
**Severity:** High
**Introduced by:** `f74710d` (branch `v0.1.0`, never released)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Fix commit:** 60387ad87bc249cb11221b328a95913436d69de7
**Live evidence:** 2026-12-20 · run adc-named-model-m4-20261220T182616Z · env m4 · scenario three-named-files-that-are-no-model-give-findings · commit 60387ad87bc249cb11221b328a95913436d69de7 · proves fix
**Live evidence detail:** a file with `GG`, an empty one and one with `hello world`, named with `--file`: each `findings`, code 1 (before: `pass`, code 0). The folder scan gives the same result before and after. 179 tests; every deliberate break noticed except one without effect (the next line refuses the same files).
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Approve" (operator, 2026-12-20, tapped on a question card that held NF-E1 in full: "Do you approve this statement, so Luna can fix the errors in adversary-checks before the release?")
**Repo:** `wilddog64/adversary-checks` (private), branch `v0.1.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks --branch v0.1.0`; **Verifier:** Claude
**Found by:** Neon, blind review of PR #6 (`docs/reviews/2026-12-20-adversary-checks-pr6-neon.md`), five findings, all in this fix
**Prior art:** exact slug and list of slugs read, no match (find-similar-docs has no credential on m4)

## Facts

Reproduced by Claude on m4, 2026-12-20, at `eb92a00`: `run model-files --file` on a file holding `GG`, on an empty file and on one holding `hello world`,
none named `.gguf`: each printed `pass`, code 0. In a folder scan skipping such files is right (lock files, notes); a file named by hand must be judged.

`_clean_display` in `cli.py` shows a template text with a token shape in it unchanged. `_clean` in `model_files.py`, used for results, replaces it.

## Fix

1. `model_files.py`, `_check_at`: the two early `return None` (short file, no `GGUF` at the start) apply only when `only` is false. With `--file` such a file is
   read and judged like a file named `.gguf`: `header-refused`, outcome `findings`, code 1.
2. `cli.py`, `_clean_display`: before cutting, every match of these rules of `host_posture._PATTERNS` becomes `<token>`: `github-token`, `github-pat`,
   `aws-key-id`, `slack-token`, `stripe-live`, `private-key-block`. **Not** `gh-plaintext-token`, `kube-embedded-cred` and `docker-auth`: they match ordinary text
   by its surroundings, and a template could use them to hide a line from the person who reviews it. Keys are shown with `format_chars=True` too.
   Replace on the text after control and format characters became `?`, so the output holds no token shape. A byte that is not UTF-8 cannot occur here (`str` in, `str` out).
3. `agent_files.py`, `_read_local_file`: inside the loop, as soon as `total > before.st_size`, `raise OSError("changed")`, before the block is kept.
4. `gguf.py`: `check_zero_padding(position, min(size, data_start))`. A file without tensors that ends right after its header has no hidden bytes.
   A file with tensors that ends before `data_start` stays `header-refused`.
5. `README.md`: in the paragraph of `agent-files`, say that checkouts are looked for up to five levels below `~/src/gitrepo`, and that deeper ones are not read and not
   reported. In the paragraph of `model-files`, say that a file given with `--file` is always judged, whatever its name.

## Files

- `adversary_checks/checks/model_files.py`
- `adversary_checks/cli.py`
- `adversary_checks/checks/agent_files.py`
- `adversary_checks/gguf.py`
- `README.md`
- `tests/test_model_files.py`
- `tests/test_agent_files.py`

## Tests

| # | Name | Asserts |
|---|---|---|
| 1 | `test_22_named_file_is_always_judged` | through the command line, files `a`, `b`, `c` holding `GG`, nothing and `hello world`: code 1, the line ends with `findings`, the item has `header-refused`. The same three in `~/models` without `--file`: `pass`, no model item, count 0 (control). An approved good model without the ending `.gguf`, with `--file`: `pass`, count 1 |
| 2 | `test_23_show_template_hides_token_shapes` | a template line and a template key each holding one run-time built example of every one of the six rules: no example is in the output, `<token>` is, the rest of the line is there. A line `token: abc`, a line `"auth": "curl x"` and a line `oauth_token: abc` are shown unchanged. A key with U+202E shows `?` |
| 3 | `test_24_header_only_model` | zero tensors, zero keys, 24 bytes: no `hidden-bytes`; the same with one nonzero byte behind it, with 8 zero bytes (allowed) and with 9 zero bytes (`hidden-bytes`); one tensor and the file cut before `data_start`: `header-refused` |
| 4 | `test_local_file_that_grows_is_not_kept` (in `test_agent_files.py`) | a file of 10 bytes; `os.read` is replaced so that it returns 65,536 bytes for ever: `OSError` after at most two reads. Control: unpatched, the file gives its id and content |

Build token examples at run time from parts, as the existing tests do; no full example stands in a file.

## Mutants (Claude runs them; each must turn a test red)

`only` left out of either early return; folder scan judges every file; patterns not applied; applied after cutting only; the three context rules applied too; keys without
`format_chars`; the growth check removed; `min(size, ...)` removed; `min` also for files with tensors cut short.

## Rules

- Only the files above. No new dependency. Tests never read the real home folder and never call GitHub.
- Existing tests stay as they are, unless one pins the old behaviour; then name it in the answer and say why.
- Run `python3 -I -m unittest discover -s tests -t .`. Leave everything uncommitted. Answer the five fixes and the four tests one by one, with line numbers.

## Contract readers

The exit codes of `model-files` (0, 1, 2, 3) keep their meaning. `_clean_display` is called only in `cli.py` (two places). No other program calls `model-files` yet.

## Acceptance

```yaml
must:
  - id: M1
    text: "A file named with --file is always judged."
  - id: M2
    text: "Harmless files in the scanned folders are still skipped."
must_not:
  - id: N1
    text: "A cut off, empty or foreign file named with --file gives pass (red on eb92a00)."
  - id: N2
    text: "--show-template prints a token shape (red on eb92a00)."
  - id: N3
    text: "A file that grows while it is read fills the memory (red on eb92a00)."
  - id: N4
    text: "Replacing token shapes hides ordinary template text (mutant: context rules applied)."
evidence:
  - id: NF-E1
    kind: offline
    proves: [M1, M2, N1, N2, N3, N4]
    intent: "A model file that you name yourself only passes if it was really read and approved, and showing a template never prints a password-like string."
interface:
  - "python3 -I bin/adversary-checks run model-files --file PATH [--show-template]"
```
