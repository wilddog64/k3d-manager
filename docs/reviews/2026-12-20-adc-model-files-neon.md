# Neon review (blind, 2026-12-20)

**Verdict: NOT READY**

Several concrete bypasses exist in the specified GGUF layout checks and file-reading rules, `must_not` `N3` has no test covering model execution, and `DEFENSES.md` does not exist on the target base commit `main` (`00e1b44`).

---

### Blocking

1. **Pre-tensor padding (`header_end .. data_start` and `data_start .. first_tensor.offset`) is unchecked, and `general.alignment` is unbounded (Q1)**
   - **Where:** [adversary-checks-model-files.md], [check-model.py]
   - **Problem:** Change 1 checks only gaps *between* tensors and the tail after the last tensor. It does not check:
     - bytes in `[header_end, data_start)` (alignment padding after the header), or
     - bytes in `[data_start, data_start + first_tensor.offset)` when `first_tensor.offset > 0`.
     In addition, `check-model.py:130-131` accepts `bool` (`isinstance(True, int)` is `True`) and imposes no upper bound on `general.alignment`. An attacker can set `general.alignment = 1048576` (or set `first_tensor.offset = 65536`) and hide an arbitrary payload before the first tensor; `llama.cpp` loads the model normally and the check passes.
   - **Fix:**
     - Reject `isinstance(alignment, bool)` and cap `general.alignment` (e.g., power of two in `[1, 4096]` or `[1, 65536]`, refusing anything larger).
     - Require `[header_end, data_start)` to be all zero bytes (`< alignment` by construction), and require `first_tensor.offset == 0` or `[data_start, data_start + first_tensor.offset)` to be shorter than `alignment` and all zero bytes (streaming in bounded chunks, not one giant allocation).
     - Add a test case to Test 4/5 covering non-zero bytes in `[header_end, data_start)` and `first_tensor.offset > 0`.

2. **TOCTOU window and FIFO hang risk in single-file reading and change detection (Q2)**
   - **Where:** [adversary-checks-model-files.md], [check-model.py]
   - **Problem:**
     - `check-model.py` opens the file twice (`parse()` then `sha256()`). If copied that way, a file swapped or overwritten between parse and hash can pass.
     - Comparing only `st_size`, `st_ino`, and integer-second `st_mtime` misses same-second in-place overwrites; and comparing `fstat(fd)` before and after can never detect an `st_ino` change on the same `fd`.
     - Opening with `O_NOFOLLOW` alone (without `O_NONBLOCK` + `S_ISREG(fstat(fd).st_mode)`) hangs forever if an attacker places a FIFO named `evil.gguf` in a model folder (compare `host_posture.py:67`).
   - **Fix:** Specify that each candidate is opened **once** with `os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK`, immediately checked with `stat.S_ISREG(os.fstat(fd).st_mode)`, and that **both** GGUF parsing/gap checks and SHA-256 hashing run over that single `fd` (verifying total hashed bytes == `st_size`). Require `(st_dev, st_ino, st_size, st_mtime_ns, st_ctime_ns)` from `fstat(fd)` before reading, `fstat(fd)` after reading, and `stat(path, follow_symlinks=False)` (or `dir_fd`) after reading to match—otherwise `unknown` (exit 2).

3. **Unreadable subdirectories and unreadable non-`.gguf` files can silently end as `pass` (Q2, Q4)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Problem:**
     - `os.walk` silently swallows `OSError` unless an `onerror` handler records `unknown`.
     - Files without a `.gguf` suffix (such as Ollama blobs in `.ollama/models/blobs` or HF blobs in `.cache/huggingface`) must be opened to sniff the first 4 bytes for `GGUF`. If opening/reading 4 bytes fails with `OSError`, skipping the file lets an unreadable GGUF blob end as `pass`.
     - Symlink handling is ambiguous: Hugging Face caches store real blobs in `blobs/<hash>` and symlinks in `snapshots/<rev>/*.gguf`. The spec does not state whether a symlink encountered inside a root is silently skipped (so HF caches can still `pass`) vs `unknown`, nor what happens when a root directory itself (or `--file <path>`) is a symlink.
   - **Fix:** Explicitly specify:
     - Walk roots with `O_NOFOLLOW | O_DIRECTORY` (or `os.walk(..., followlinks=False, onerror=...)`); any unreadable root, symlinked root, unreadable subdirectory, or unreadable regular file during magic-byte sniffing records `unknown` (outcome `error`, exit 2).
     - Symlinks to files/dirs *inside* a root are not followed and skipped (not `unknown`) so HF snapshot symlinks do not break `pass`, while a symlink passed to `--file` is `unknown` (exit 2) via `O_NOFOLLOW`.
     - Extend Test 12 to include an unreadable subdirectory and an unreadable non-`.gguf` file.

4. **`must_not` `N3` ("The check runs the model") has no test covering it (Q4)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Problem:** Test 16 only checks an `open` audit hook on an unlisted Mac. None of tests 1–18 guard `subprocess.run` / `os.exec*` or network audit events during an allowlisted `model-files` run (unlike `tests/test_host_posture.py:131-145, 391-395`). A mutant that spawns a child process or opens a socket inside `model_files.run` would still pass all 18 tests.
   - **Fix:** Add a subprocess/exec + network audit guard to `tests/test_model_files.py` (asserting no child process other than the two identity probes + `git rev-parse`, and no `socket.*` events) and list it in `N3`'s `red_on_prefix`.

5. **`DEFENSES.md` is in Change 6 and the Files table, but does not exist on `main` (`00e1b44`) (Q6)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Problem:** `git ls-tree 00e1b44` has no `DEFENSES.md` (it only exists on unmerged `slice-3` `e2e341e`). A worker branching `v0.1.0` from `00e1b44` will not find `DEFENSES.md` and will have to guess its format or fail.
   - **Fix:** Either mark `DEFENSES.md` as `new` in the Files table and specify its structure, or drop `DEFENSES.md` from this spec until it exists on `main`.

6. **Materializing GGUF arrays in `check-model.py` violates Test 9's 512 MiB memory cap (Q1, Q4)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [check-model.py]
   - **Problem:** `check-model.py:103` builds `[self.value(inner) for _ in range(count)]` for every metadata array up to `MAX_COUNT = 1 << 24`. A single 16 MiB `UINT8` array (or several totalling < 256 MiB) allocates > 600 MiB–2 GiB of Python objects, blowing past the 512 MiB / 5 s limit even when total header bytes are under 256 MiB.
   - **Fix:** Require `gguf.py` to retain only `general.alignment` and `tokenizer.chat_template` / `tokenizer.chat_template.*` values, and skip/stream all other metadata values without allocating Python lists/strings (still charging their byte length against the 256 MiB header budget).

---

### Should

1. **Contract readers misstates the `host_posture` patch point (Q5)**
   - **Where:** [adversary-checks-model-files.md], `tests/test_host_posture.py:143,167,929` (at `00e1b44`)
   - **Problem:** Neither `tests/test_cli.py` nor `tests/test_host_posture.py` patches `host_posture._run`. Instead, `tests/test_host_posture.py:167` patches `host_posture.BINS`, `tests/test_host_posture.py:143` patches `subprocess.run` (asserting `command[0]` is in `self.bins.values()`), and `tests/test_host_posture.py:929` checks `host_posture.ENV`. Moving the identity check into a helper in `cli.py` will not break existing tests **only if** the helper reads `host_posture.BINS` at call time and runs commands through `host_posture._run` (with `host_posture.ENV`).
   - **Fix:** Update Contract readers to cite `host_posture.BINS` (`tests/test_host_posture.py:167`) and `subprocess.run` (`tests/test_host_posture.py:143`) so the worker does not copy `BINS` to `cli.py`.

2. **Loading `approved-models.toml` globally in `cli.main()` would break `tests/test_entry_point.py`, `test_cli.py`, and `test_host_posture.py` (Q6)**
   - **Where:** [adversary-checks-model-files.md], `tests/test_entry_point.py:22-24` (at `00e1b44`)
   - **Problem:** Existing test harnesses copy/create only `targets.toml` in their scratch roots, not `approved-models.toml`.
   - **Fix:** State in Change 3/4 that `approved-models.toml` is loaded only for `model-files` (and clarify whether the Mac allowlist gate runs before or after loading `approved-models.toml`, and whether a malformed `approved-models.toml` writes a result file or exits 2 without one, matching `targets.toml`).

3. **Multiple templates, unsanitized template key names, C1/CSI escapes, and `--show-template` framing + testing (Q3, Q4)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [check-model.py], [check-model.py]
   - **Problem:**
     - Change 1 returns *all* `tokenizer.chat_template` and `tokenizer.chat_template.*` keys, but Change 5 refers to "the template's sha256 and length" (singular) and does not specify sanitizing template key names (a malicious key `tokenizer.chat_template.\x1b[31m...` could inject escapes or tokens).
     - `check-model.py:118,121,127` interpolate untrusted tensor `name` into `Refused` messages; workers copying `check-model.py` could leak raw file bytes into errors.
     - `check-model.py:94` uses `decode('utf-8', 'replace')`, silently normalizing invalid UTF-8 in keys/templates before hashing.
     - "control characters replaced" should cover C1 controls (`\x7f-\x9f`, including `\x9b` CSI) in addition to `\x00-\x1f`.
     - `--show-template` has no test in the 18-test table, and its marker lines can be spoofed by a template containing the end-marker line (prefixing lines or escaping newlines avoids this).
   - **Fix:** Record templates as a list of `{key, sha256, length}` with sanitized keys; reject invalid UTF-8 in metadata keys and templates (or hash raw bytes); strip `\x00-\x1f` and `\x7f-\x9f`; warn explicitly against copying `check-model.py:118,121,127` format strings; specify how `--show-template` obtains templates without placing them in `CheckResult`/JSON, and add a test for `--show-template`.

4. **Split GGUF files under `--file` and Ollama external `TEMPLATE` blobs (Q1)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Problem:**
     - `llama.cpp` auto-loads sibling shards (`-00002-of-0000N.gguf`) when given shard 1. Running `--file model-00001-of-00003.gguf` only checks shard 1 and can return exit 0 while shard 2 carries hidden bytes or is unapproved.
     - `.ollama/models/blobs` is scanned, but Ollama executes `TEMPLATE` and `SYSTEM` instructions from separate text/JSON blobs referenced by `~/.ollama/models/manifests/`, which override the GGUF `tokenizer.chat_template`.
     - Non-template metadata keys (up to 256 MiB) can also carry arbitrary hidden bytes, and Jinja2 expressions (`{{ 'cu' ~ 'rl' }}`) or non-shell commands (`python3 -c`, `osascript`) bypass the 4 regex rules.
   - **Fix:** For `--file`, if GGUF metadata contains `split.count > 1`, either refuse/fail unless all shards are checked or document the split-file rule explicitly. Document Ollama's separate `TEMPLATE`/`SYSTEM` blobs, non-template metadata payload space, regex heuristic limits, and out-of-root folders (e.g., `~/Downloads`, `.cache/lm-studio/models`, `OLLAMA_MODELS`/`HF_HOME`) in `Limits`.

5. **Result JSON schema, `approved-models.toml` empty/date rules, and hard-link dedup order are underspecified (Q2, Q6)**
   - **Where:** [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md], [adversary-checks-model-files.md]
   - **Problem:**
     - `approved-models.toml` starts with no rows, so `parsed.get("model")` is `None` (unlike `targets.toml`'s required `[[target]]`). The spec should state: empty/comment-only file is valid, unknown top-level keys are rejected, `approved` is either a `YYYY-MM-DD` string or TOML `datetime.date` (pick one), `sha256` / `template_sha256` are 64 lowercase hex chars with no duplicates, and the loader lives in `model_files.py` (since `scope.py` is not in the Files table).
     - Exact result JSON keys, filename pattern, `models: 0` item shape, and failure reason strings (for Tests 4, 5, 9, 11) are omitted, and `model.py:1` explicitly warns `Changing it needs a spec change` while the Files table says `only if a field is needed`.
     - Hard-link deduplication by `(st_dev, st_ino)` must apply only to **candidates**, not non-candidates (otherwise visiting `a.txt` before hard-linked `b.gguf` with non-GGUF content would skip `b.gguf`).
   - **Fix:** Pin the exact `approved-models.toml` types/top-level rules, the result JSON schema and failure codes, whether `model.py` is untouched (reusing `HostItem`), and candidate-only `(st_dev, st_ino)` deduplication.

---

### Nit

1. **Terminology collision in Test 5 (`refused`)** — [adversary-checks-model-files.md]: Test 5 says `overlapping tensors -> refused`, which means `gguf.Refused` (file status `fail`, CLI exit 1), not CLI `refused` (exit 3). Clarify as `fail (header refused, exit 1)` to match Test 9.
2. **Test 9's 256 MiB header-limit fixture** — [adversary-checks-model-files.md]: Note that a sparse/streamed >256 MiB scratch file (or a header that declares >256 MiB before reading it) avoids slow disk writes and stays well under the 5 s / 512 MiB budget.
3. **Test 17 counts "six wrong combinations"** — [adversary-checks-model-files.md]: Enumerate the exact combinations (there are 7 if `--show-template` is tested on both `secret-exposure` and `host-posture` as well as `model-files` without `--file`).

---

**Files changed:** none (read-only review).
