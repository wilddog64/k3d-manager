# Neon's blind review: adversary-checks PR #6, v0.1.0

**Date:** 2026-12-20, `gemini-4-neon-medium`, dispatch `review-adc-pr6-neon`, at `eb92a00`
**Outcome:** both blockers reproduced by Claude; all five findings in `docs/bugs/2026-12-20-adversary-checks-model-files-passes-a-named-file-that-is-no-model.md`

**Verdict:** READY WITH FIXES

### Findings

1. **[BLOCKING] `model-files --file` returns `pass` (exit 0) for truncated or non-GGUF files without a `.gguf` suffix** — `model_files.py#L135-L138`
   - **Failing input:** `adversary-checks run model-files --file <path>` where `<path>` has no `.gguf` extension (e.g. an Ollama blob `sha256-deadbeef` or a renamed download) and contains `b"GG"` (cut off), `b""`, or non-GGUF bytes. `_check_at` returns `None`, so `run()` records `models: 0` and exits `0` (`pass`).
   - **Smallest fix:** Gate the non-candidate skip on `not only`: replace lines 135–138 with:
     ```python
     if not only and not has_gguf_name and first_bytes != b"GGUF":
         return None
     ```

2. **[BLOCKING] `--show-template` does not redact token-shaped strings (or `Cf` format chars in keys)** — `cli.py#L192-L205`
   - **Failing input:** A GGUF model whose template key is `tokenizer.chat_template.ghp_<36 letters>` (or contains `\u202e`) or whose template body contains `ghp_<36 letters>` (or any pattern in `host_posture._PATTERNS`), run with `run model-files --file <path> --show-template`. `_clean_display` only replaces `[\x00-\x1f\x7f-\x9f]` (and `Cf` when `format_chars=True`), so the raw token-shaped string is printed to stdout.
   - **Smallest fix:** In `_clean_display`, apply `host_posture._PATTERNS` substitution to `<token>` (as `model_files._clean` does) before slicing `[:300]`, and pass `format_chars=True` for `key` as well.

3. **[NON-BLOCKING] Unbounded memory growth if a local workflow or `settings.local.json` grows while being read** — `agent_files.py#L345-L353`
   - **Failing input:** A `.github/workflows/ci.yml` or `.claude/settings.local.json` that starts at `0` bytes (`before.st_size <= _MAX_WORKFLOW`) and has gigabytes appended while `_read_local_file` is reading. Unlike `_read_link_target` (`agent_files.py#L306`), `_read_local_file` does not abort inside the loop when `total > before.st_size`, so `content.extend(block)` grows until EOF.
   - **Smallest fix:** Add `if total > before.st_size: raise OSError("changed")` inside the `while True` loop in `_read_local_file`.

4. **[NON-BLOCKING] Unpadded zero-tensor GGUF files falsely set `hidden_bytes=True`** — `gguf.py#L206`
   - **Failing input:** A 24-byte GGUF v3 file with `tensor_count = 0` and `metadata_count = 0` (`position = 24`, `data_start = 32`, `size = 24`). Line 206 calls `check_zero_padding(24, 32)`, `os.pread` returns `b""` at EOF, and `if not chunk` sets `hidden_bytes = True` despite lines 222–226 allowing `size == position` when `tensor_layout` is empty.
   - **Smallest fix:** Change line 206 to `check_zero_padding(position, min(size, data_start))` (non-empty `tensor_layout` with `size < data_start` is already refused at line 214).

5. **[NON-BLOCKING] README omits the 5-level depth limit for local checkouts** — `README.md#L25` and `README.md#L40`
   - **Failing input:** A checkout 6 levels below `~/src/gitrepo` (e.g. `~/src/gitrepo/a/b/c/d/e/repo`) is skipped by `_discover_checkouts` (`agent_files.py#L420`), while the README states "every own GitHub repository and local checkout under `~/src/gitrepo`" and lists only "checkouts outside that folder" under limits.
   - **Smallest fix:** Mention the 5-level depth limit under `~/src/gitrepo` in `README.md#L25` or `README.md#L40`.

### Answers to Review Questions

1. **False `pass`:** Yes — Finding 1 (`model-files --file` on a truncated or non-`.gguf` file). `host-posture` (`nettop` / `auto-login` on macOS 27) and `agent-files` fail closed on empty, truncated, malformed, or unreadable inputs.
2. **Code execution / writes outside `results/` / hang / memory:** No code execution (`git` only runs on the tool's own repo; `gh` runs in `/`; no `eval`/shell). Result paths use only hardcoded check names, validated `HOST_RE` targets, and `O_DIRECTORY | O_NOFOLLOW` on `results/`. Minor memory growth on concurrent append in `_read_local_file` (Finding 3).
3. **Secret / token / link target / hardware ID leakage:** Yes — Finding 2 (`--show-template` does not redact `_PATTERNS`). Link targets are hashed before output/results; `approved-models.toml` and `known-agent-files.toml` parse cleanly and contain no `_PATTERNS` matches; `host-posture` drops program names and addresses.
4. **GitHub read restriction:** Yes — `github_read.py#L15-L65` enforces `re.fullmatch(..., re.ASCII)` with `\Z` across the 5 fixed GET paths, rejects `.`/`..`, passes `--`, runs in `/`, strips env to 5 fixed keys with `HOME` from `pwd.getpwuid`, and discards stderr.
5. **README accuracy:** Mostly accurate; one over-claim on local checkout coverage depth (Finding 5).
