# Neon review of rev 2 (blind, 2026-12-20)

**Verdict:** READY WITH FIXES

The rev 2 spec closes the major GGUF layout, TOCTOU, and allowlist gaps cleanly, and moving the host identity check out of `_host_posture` does not break `tests/test_host_posture.py:143`, `:167`, or `:929` as long as `host_posture.BINS` and `host_posture.ENV` are read at call time. Four blocking issues remain before dispatch: nested-array/`split.count` validation in `gguf.py`, intermediate-component symlinks and unreadable subdirectories in root traversal, the missing data path for `--show-template` without breaking `model.py` or single-open, and the contradiction around token-shaped text in Test 14 vs Change 5.

---

### Blocking

1. **Nested arrays and unvalidated `split.count` in `gguf.py` can crash a root scan or bypass split detection**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:**
     - Change 1 says "Every other value is skipped in pieces of at most 64 KiB, arrays too, without building a list", without stating whether nested arrays (`inner == ARRAY`, type 9) are refused (as in `check-model.py:91`) or depth-bounded. A recursive skipper with no depth cap lets a ~120 KiB crafted GGUF trigger `RecursionError` (not `Refused`), aborting the entire root scan with `outcome="error"` and `items=[]` instead of `header-refused`.
     - Change 1 keeps `split.count` and Change 2 compares `split.count > 1`, but unlike `general.alignment` (`:49`), Change 1 specifies no type or range check for `split.count`. A crafted `split.count` of type string, array, float, bool (`true`), or `0` will either raise `TypeError` (aborting the scan) or bypass `split-model`.
   - **Fix:** Specify in Change 1 that (a) nested arrays (`inner == ARRAY`) are refused with `header-refused` (or bounded to a small explicit depth like 4, refusing deeper nesting as `header-refused`), and (b) `split.count`, when present, must be an unsigned GGUF integer (not `BOOL`, type in `{0, 2, 4, 10}`) `>= 1`, otherwise `header-refused` (and `split.no > 0` without `split.count > 1` is also `header-refused`).

2. **Multi-component roots can follow an intermediate symlink out of `$HOME`, and `os.walk` silently skips unreadable subdirectories**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:**
     - Six of the seven roots have intermediate directories (e.g. `.cache/huggingface`, `.ollama/models/blobs`, `Library/Caches/llama.cpp`). Checking only the leaf for a symlink misses `~/.cache -> /outside` and silently traverses outside `$HOME`, violating `N3`.
     - Python's `os.walk()` ignores `OSError` by default unless `onerror` is passed; an unreadable subdirectory inside a root can be silently skipped and end as `pass`, violating `N2`.
   - **Fix:** Specify that each root is opened component-by-component from `home` with `O_RDONLY | O_DIRECTORY | O_NOFOLLOW` (as in `host_posture.py:55-68`), treating a symlink at any component as `unknown`, and that subdirectory traversal uses `dir_fd` with `O_NOFOLLOW` (or `os.walk(..., followlinks=False, onerror=...)`) so any unreadable subdirectory or directory-to-symlink swap records `unknown`.

3. **`--show-template` has no valid data path without violating `model.py` immutability, single-open, or "in no item"**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:** `model.py:45-53` (`00e1b44`) defines `CheckResult(outcome, findings, tool_version, error, items, os_version)` with no template field, Change 2 specifies `run(entry, *, home, approved, only=None) -> CheckResult` and requires reading each file via one opened descriptor, and Change 5 says "`model.py` stays as it is" and "Template text is in no result, item or error". A worker has no way to return template text to `cli.py` for `--show-template` without either re-opening the file in `cli.py` (TOCTOU + breaks single-open), putting template text in `HostItem.detail` (breaks "in no item"), or editing `model.py` (out of scope).
   - **Fix:** Add an explicit out-of-band parameter to `model_files.run`, e.g. `run(entry, *, home, approved, only=None, templates_out=None) -> CheckResult` (where `templates_out`, when a list is passed by `cli.py` for `--show-template`, receives `(sanitized_key, raw_text)` tuples from the same opened descriptor and is never attached to `CheckResult` or `HostItem`).

4. **Token-shaped text in template key and file name leaks into the result file, contradicting Test 14's setup**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md] -> [adversary-checks-model-files.md]
   - **Issue:** Change 5 only truncates `path` and `templates[].key` to 300 chars and replaces `< 0x20` and `0x7f..0x9f` with `?`; it does not redact token-shaped strings. Test 14 places "a token-shaped text in template, template key, tensor name and file name" but only asserts "no escape in output or result; template text and tensor name nowhere" — so a literal token in `templates[].key` or `path` is written verbatim to `results/*.json`.
   - **Fix:** Either (a) add token-pattern redaction (e.g. replacing matches of `host_posture._PATTERNS` with `<redacted>` in sanitized `path` and `templates[].key`) in Change 5 and assert in Test 14 that no token-shaped text appears in output or result, or (b) if filenames and keys are intentionally not token-redacted, state that explicitly in Change 5 and limit Test 14's token-shaped text to the template and tensor name (asserting its absence).

---

### Should

1. **`tests/test_cli.py:94,100` calls `cli._write_host_result` positionally (missing from Contract readers)**
   - **Where:** [adversary-checks-model-files.md]; `adversary-checks` `00e1b44:tests/test_cli.py:94,100`
   - **Issue:** `test_cli.py:94,100` calls `cli._write_host_result(self.root, "m2", "s", "e", "pass", [], None, "d", None)`. If the worker refactors `_write_host_result` to add a `check` argument before the end or without a default, those tests break.
   - **Fix:** Add `tests/test_cli.py:94,100` to Contract readers: keep `_write_host_result`'s 9-argument positional signature unchanged (e.g. trailing `check: str = "host-posture"` or a separate helper).

2. **`gguf.py` `hidden-bytes` vs `header-refused` boundary, `tensor_count == 0`, and partial tail**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:** If `gguf.read()` raises `Refused` for non-zero padding or trailing bytes, a worker may map all `Refused` errors to `header-refused` (breaking Test 5) or skip template checks on a file that has both hidden bytes and a poisoned template. Also, `tensor_count == 0` and `last_end < size < rounded_end` are unspecified.
   - **Fix:** Specify that `Layout` reports `hidden_bytes: bool` (so template and approval rules still run alongside `hidden-bytes`), that `last_end < size < rounded_end` sets `hidden_bytes = True` (`size < last_end` is `header-refused`), and that `tensor_count == 0` requires `size in (header_end, data_start)` with zero bytes in `[header_end:data_start]` (else `hidden-bytes` if `size > header_end`, `header-refused` if `size < header_end`).

3. **`--show-template` Unicode line/bidi characters, line-splitting order, and multiple templates**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:** Replacing `< 0x20` before splitting collapses `\n` into `?` (one giant line); splitting only on `\n` leaves `\u2028`/`\u2029` line separators and bidi overrides (`\u202a`-`\u202e`, `\u2066`-`\u2069`) intact; and the spec does not say how multiple templates (`tokenizer.chat_template` + `tokenizer.chat_template.<name>`) or zero templates are printed.
   - **Fix:** Split with `splitlines()` first, then replace `< 0x20`, `0x7f..0x9f`, and Unicode `Cf` (bidi/format) chars with `?`, prefix every line with `| `, and emit a sanitized header line per template key (or `(none)` when absent).

4. **`home` resolution and `approved-models.toml` loader edge cases**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Issue:**
     - Change 2 does not say how `cli.py` obtains `home`. Using `Path.home()` trusts `$HOME`; `host_posture.py:265` uses `pwd.getpwuid(os.getuid()).pw_dir`.
     - Copying `scope.py:94` (`os.path.realpath(path) != str(path)`) literally will fail in macOS `TemporaryDirectory()` tests (`/var/folders` -> `/private/var/folders`).
     - In Python `tomllib`, `datetime` is a subclass of `date`, so `isinstance(v, date)` accepts TOML datetimes; `source` has no explicit regex; and duplicate hashes in `template_sha256` are unmentioned.
   - **Fix:** Specify `pwd.getpwuid(os.getuid()).pw_dir` for `home`, compare `os.path.realpath(path) != str(root.resolve() / "approved-models.toml")` alongside `O_NOFOLLOW` + `S_ISREG`, require `type(approved) is date`, validate `source` against `^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$` without `..`, and reject duplicate entries in `template_sha256`.

5. **Test 8 can pass for the wrong reason (mutant masking)**
   - **Where:** [adversary-checks-model-files.md]
   - **Issue:** Changing one letter in a poisoned template also changes the file's `sha256`. Unless the test approves the modified file's new `sha256` while keeping the old `template_sha256`, the second case fails with `not-approved` even if a mutant disables template-hash checking.
   - **Fix:** State in Test 8 that the mutated file's own `sha256` is approved while `template_sha256` stays at the original hash, and assert the `template-*` code is reported (and `not-approved` is not).

---

### Nit

1. **Scalar array skip complexity (`adversary-checks-model-files.md:45-47,111`)**: Clarify that scalar arrays in `gguf.py` are skipped by total byte length (`count * item_size`, checked against the 256 MiB header cap before reading) in 64 KiB chunks rather than `count` single-element reads, so Test 9's `2^24` array stays well under 5 s.
2. **Stdout summary line and `tool_version` (`adversary-checks-model-files.md:80-86`)**: State the exact stdout summary line (`model-files <target or refused> <outcome>`) and `tool_version` value in the result JSON (`"macos-builtin"` or `"builtin"`).
3. **`~` path prefix (`adversary-checks-model-files.md:84`)**: Note to use `Path.relative_to(home)` (not `str.startswith`) so `/Users/alice2/...` does not become `~2/...`.
4. **Files table (`adversary-checks-model-files.md:128-137`)**: Complete — no missing files.

---

### Files changed

None (read-only review; no files edited, no tests or network commands run).
