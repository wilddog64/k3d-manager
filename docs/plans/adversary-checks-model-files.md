# adversary-checks: model files that carry malware or a poisoned chat template (rev 3)

**Status:** LIVE-VERIFIED 2026-12-20 (MF-E2: the operator's runs on m4 and m2; the one real model was refused, approved by its hash, then passed; evidence stays in the private repository) — adversary-checks@f74710d on `v0.1.0` (Claude: 129 tests, 45 mutants); spec rev 3 (Claude); Neon reviewed rev 1 (NOT READY, 6 blocking; `docs/reviews/2026-12-20-adc-model-files-neon.md`) and rev 2 (READY WITH FIXES, 4 blocking; `docs/reviews/2026-12-20-adc-model-files-r2-neon.md`), every finding is folded in; intents approved 2026-12-20, with Luna; MQ1 answered 2026-12-20; the stub of 2026-12-18 is in git at `33aceae0`
**Priority:** security track (high; no release slot or groom needed)
**Project:** OOB, private repository `wilddog64/adversary-checks`, new branch `v0.1.0` from `main` `00e1b44`
**Approval:** operator, 2026-12-18: "if we are going to test local LLM, we have to pay attension. probably can check gguf-radar open source tool to build a wrapper around it. good for advisory-check?"; "this is important regarding to security that has a high priority"; 2026-12-20: "can we get this going  Agent config files and AI model files. after complete it then release it?"
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "approved" (2026-12-20), to: "Do you approve E1 and E2 for the AI model file check, so Luna can start building it?" (MF-E1 and MF-E2, both intents shown in full)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project adversary-checks --branch v0.1.0`; **Verifier:** Claude
**Risk:** medium: it reads files an attacker may have written, so the reader must never run or trust them
**Order:** first of the two children of v0.1.0; `adversary-checks-agent-config-files.md` follows on the same branch (both change `cli.py`)

## Why

Malspark scanned 3,273,389 public Hugging Face model repositories on 2026-11-26 and found 5 malicious GGUF models with
2,428 downloads from 2 actors (seen as screenshots, 2026-12-18). Real malware uses two hiding places:

1. **The chat template.** It tells the user, or an agent with a shell, to run a command.
2. **Bytes after the tensor data.** The model works normally; the payload sits at the end of the file.

Operator, 2026-12-18 ("yes for both"): the check covers every local model load on every Mac.

## Facts

- `tax-returns/scripts/phase0/check-model.py` (`fec8d4a`, private, same owner) already reads a GGUF header with the
  standard library only, and its sizes come from llama.cpp tag `v1.2.0` `gguf-py/gguf/constants.py`. It passed
  `ggml-org/Qwen3-4B-GGUF` on m2 on 2026-12-18. It becomes the base of this check.
- It has three gaps this check closes: it reads only `tokenizer.chat_template`, not the named variants
  `tokenizer.chat_template.<name>`; it ignores bytes between two tensors; it trusts the organisation, not the exact file.
- m4, 2026-12-20: `ollama` is installed with no model; the Hugging Face cache holds no file over 10 MB. m2 holds one model.
- llama.cpp refuses a file whose tensors are not packed exactly (`ggml/src/gguf.cpp`, `master`, read 2026-12-20): the first
  tensor has offset 0, and each next offset is the sum of the sizes before it, each rounded up to the alignment
  (`ti.offset != ctx->size`). So a gap or another order never has a good reason, and our reader can demand the same.
- `gguf-radar` (`Root0ne/gguf-radar`, MIT, created 2026-11-27, release v0.2.7 of 2026-12-19) reads the same two places.

## Operator answer

**MQ1: yes** (2026-12-20: "yes", to "Is it OK to build the first version of the model check with only our own reader, without
`gguf-radar`?"). `gguf-radar` is three weeks old, changes almost daily and looks in the same two places. It can be added later
as a second opinion, pinned by hash and without network.

## Change

1. **`adversary_checks/gguf.py`** (new), `read(fd, size) -> Layout`: the format knowledge of `check-model.py` (type sizes,
   versions 2 and 3), written new where this list differs:
   - **Memory:** only `general.alignment`, `split.count` and the chat templates are kept. Every other value is skipped in
     pieces of at most 64 KiB, without building a list; an array of numbers by its total length, checked against the limit
     first. An array inside an array is refused. All header bytes count towards a limit of 256 MiB.
   - **Templates:** every key equal to `tokenizer.chat_template` or starting with `tokenizer.chat_template.`. Kept as raw
     bytes; not a string, over 1 MiB, or not valid UTF-8 is refused. A duplicate metadata key is refused.
   - **Alignment:** an unsigned integer, not a boolean, a power of two from 8 to 65,536; 32 when absent. **`split.count`**, when present: an unsigned
     integer, not a boolean, at least 1; otherwise refused.
   - **Layout:** offsets in file order are exactly 0 and then the running sum of the rounded sizes, as llama.cpp demands.
     Anything else is refused. The bytes between the header and the first tensor, and the rounding bytes after each
     tensor, must be zero. The file ends exactly at the last tensor's end or at its rounded end. A file that is too short is
     refused. Non-zero padding or any other end sets `hidden_bytes` in the returned `Layout`; that is not a refusal, so the
     template and approval rules still run. Without tensors the file ends at the header's end or its rounded end.
   - **Errors:** `Refused(code)` with a code from a fixed list. No name, key or other file content is ever in an error.
     `check-model.py:118`, `:121` and `:127` put tensor names into the text: do not copy them.
2. **`adversary_checks/checks/model_files.py`** (new), `run(entry, *, home, approved, only=None, templates_out=None) -> CheckResult`.
   `home` comes from `pwd.getpwuid(os.getuid()).pw_dir`, not from `$HOME`. `templates_out` is a list that `cli.py` passes only for
   `--show-template`; it receives key and text from the same read and is never attached to a result or item:
   - **Roots** under the home folder, fixed in the code: `.cache/huggingface`, `.cache/llama.cpp`, `.cache/lm-studio/models`,
     `Library/Caches/llama.cpp`, `.ollama/models/blobs`, `.lmstudio/models`, `models`. A missing root is `absent`. Each root is
     opened part by part from the home folder with `O_DIRECTORY | O_NOFOLLOW`, as in `host_posture.py`; a link at any part is
     `unknown`. Folders below are walked by descriptor; one that cannot be listed, or changed into a link, is `unknown`.
   - **Links** inside a root are skipped without a remark: the Hugging Face cache uses them, and the real file is in a root.
   - **Opening:** each regular file once, with `O_RDONLY | O_NOFOLLOW | O_NONBLOCK`, then `fstat` must say regular file.
     Reading the first four bytes, the layout and the sha256 all use this one descriptor. Device, inode, size, and the
     modification and change times in nanoseconds must be equal before, after, and by path without following links after;
     the number of hashed bytes equals the size. Otherwise `unknown`.
   - **Candidate:** the first four bytes are `GGUF`, or the name ends in `.gguf` in any case. A file whose first bytes cannot
     be read is `unknown`, whatever its name. A candidate is checked once by device and inode; other files are not counted.
   - **Rules per candidate**, each with its code: `header-refused`, `hidden-bytes`, `template-shell`, `template-download`,
     `template-url`, `template-encoded`, `not-approved`. The four template rules are those of `check-model.py` and apply to
     every template; a template whose sha256 is approved for this model is exempt.
   - **Split models:** with `--file`, `split.count` above 1 is `unknown` with the code `split-model`: one part says nothing
     about the others. A scan of the roots checks every part as its own file.
   - **Outcome:** `findings` if any file fails, else `error` if anything is `unknown`, else `pass`.
3. **`approved-models.toml`** (new), read only for `model-files`, after the Mac was accepted, by a loader in `model_files.py`
   that opens it as `scope.py` opens `targets.toml` (compare with the resolved root folder, or tests in `/var/folders` fail). An empty file is valid. Only `[[model]]` with exactly: `sha256` (64
   lower-case hex, no duplicate), `source` (`org/name`, each `[A-Za-z0-9._-]+`, no `..`), `template_sha256` (list of such
   hashes, may be empty, no duplicate), `approved` (a TOML date, not a date with time: `type(v) is date`). Anything else: exit 2, no model folder opened, no result file. It starts with a comment and no row.
4. **Command line:** `run model-files` checks all roots. `run model-files --file <path>` checks one file before its first
   load; the path may be outside the roots, and a link there is `unknown`. `--show-template` only with `--file`. Both need an
   allowlisted Mac, by the same identity check as `host-posture`. Exit: 0 pass, 1 finding, 2 could not be read, 3 refused.
5. **Output and result file.** `model.py` stays as it is: each file is a `HostItem` with `id` `model`, `severity` `high`,
   `status` `pass`, `fail` or `unknown`, and one `detail` entry with `path`, `sha256`, `size`, `codes`, and `templates`
   (a list of `key`, `sha256`, `length`). Roots are items `root` with `path` and `state`; the number of models is the item
   `models`. File name and other fields as for `host-posture`, with `check` `model-files`.
   Paths (home as `~`) and template keys are cut to 300 characters and every character below 0x20 and from 0x7f to 0x9f
   becomes `?`; a part that matches the token patterns of `host_posture.py` becomes `<token>`. `~` is set by comparing path parts,
   not text. Template text is in no result, item or error. `--show-template` prints after the result was written: per template
   its cleaned key, then the text split with `splitlines()`, each line starting with `| `, with the same replacement and also
   `?` for every Unicode format character (category `Cf`); `(none)` without a template. The last line of every run is
   `model-files <Mac or refused> <outcome>`; `tool_version` is `builtin`.
6. **`README.md`:** how to run it, how to approve a model, the limits below. (`DEFENSES.md` exists only on `slice-3`; its table
   for this check is added when that branch is merged.)

## Limits

- A backdoor in the weights is invisible: such a file has no hidden bytes and a clean template. The approved sha256 proves
  it is the file the publisher uploaded, not that the upload is clean.
- The template rules are a word list. A command put together from pieces, or run with a program the list does not name,
  passes them. The approved hash is the real gate: a person looked at the template before approving.
- Ollama can use chat text from its own files (`TEMPLATE`, `SYSTEM`) instead of the model's. They are not checked yet.
- Other metadata may hold up to 256 MiB of any bytes; this is not reported, but the file still needs its approved hash.
- Folders outside the list (`~/Downloads`, or set by `OLLAMA_MODELS` or `HF_HOME`) are only checked with `--file`.
- Only GGUF files. Nothing on the Mac forces a program to ask first; tax-returns and later projects call `--file` themselves.

## Tests (new file `tests/test_model_files.py`, `unittest`, files built by the test in a scratch home)

| # | Test | Asserts |
|---|---|---|
| 1 | clean approved model | pass, exit 0, the hash in the result |
| 2 | same file, not approved | finding `not-approved`, exit 1 |
| 3 | one byte, and 2 MiB, after the last tensor's rounded end | `hidden-bytes` |
| 4 | file ends at the last tensor's end; at its rounded end; one zero byte later; between the two; one byte too short; no tensor | pass; pass; `hidden-bytes` twice; `header-refused`; pass |
| 4b | hidden bytes and a poisoned template in one file | both codes |
| 5 | non-zero byte: after the header, after a middle tensor, after the last one; first offset not 0; a gap; swapped order | `hidden-bytes` three times; `header-refused` three times |
| 6 | each of the four template rules, one case each | that rule named |
| 7 | the poison only in `tokenizer.chat_template.tool_use` | finding |
| 8 | poisoned template approved by its hash; one letter changed, the new file's hash approved, the template's old hash kept | pass; the template code, and not `not-approved` |
| 9 | cut-off header, wrong version, unknown type, 2^60 strings, duplicate key, alignment `true`, 3 and 2^20, `split.count` as text, `true` and 0, 10,000 arrays inside each other, template not UTF-8, array of 2^24 small numbers, header over the limit (sparse file) | `header-refused`, except the array: pass; each under 5 s and 512 MiB |
| 10 | link to a model outside the roots; the same model twice by hard link; hard link first seen under another name | not followed; once; still checked |
| 11 | name `.GGUF`; `GGUF` content without the ending; `.gguf` name with other content | all are candidates; the last is `header-refused` |
| 12 | unreadable: model, file without the ending, folder below a root; a root that is a link; `.cache` itself a link; a pipe named `x.gguf`; a file changed during the read with size and second kept | `unknown`, exit 2, no hang; never pass |
| 13 | no roots at all; empty roots | pass with `models: 0`, roots listed |
| 14 | escape sequences (also 0x9b) and a token-shaped text in template, template key, tensor name and file name | no escape and no token shape in output or result; template text and tensor name nowhere |
| 15 | approved list: empty; unknown field or table, short hash, duplicate, date as text, link, missing | valid; exit 2 and no model folder opened |
| 16 | Mac not on the allowlist | exit 3 before any model folder is opened (audit hook on `open`) |
| 17 | `--file` or `--show-template` with each other check; `--target` or `--all` with this one; `--show-template` without `--file` | argument error, seven cases |
| 18 | `secret-exposure` and `host-posture` without an approved list in the folder | unchanged; existing tests green unmodified |
| 19 | audit hook for processes and sockets during a whole run | only the two identity probes and `git rev-parse`; no socket |
| 20 | `--show-template` with a line that imitates the end of the output | with two templates, none, U+2028 and U+202E: every template line starts with `| `, both replaced, `(none)`; nothing in the result file |
| 21 | `--file` on one part of a split model; the same part in a root scan | `unknown`, exit 2; checked as a file |

## Files

| File | Change |
|---|---|
| `adversary_checks/gguf.py` | 1, new |
| `adversary_checks/checks/model_files.py` | 2, new |
| `adversary_checks/cli.py` | 4, 5 |
| `approved-models.toml` | 3, new, no rows |
| `tests/test_model_files.py` | new |
| `README.md` | 6 |

## Contract readers

- `cli.py` `main` and `_host_posture`: the identity check moves into one helper used by both; it reads
  `host_posture.BINS` when called and runs through `host_posture._run` with `host_posture.ENV`, because
  `tests/test_host_posture.py:143`, `:167` and `:929` patch or read `subprocess.run`, `BINS` and `ENV` there. These tests
  stay green unmodified.
- `cli._write_host_result` is called with nine positional arguments in `tests/test_cli.py:94` and `:100`: that form stays valid.
- `results/*.json` is read by nothing but the operator and `outside-in` (branch `slice-3`, its own files only).
- `tax-returns/scripts/phase0/check-model.py` stays as it is; moving it to this check is a later change there.

## Rules

1. Standard library only; Python as the repository already needs. No network, no child process except the identity probe.
2. Run `python3 -I -m unittest discover -s tests -t .` and report the numbers. Leave the changes uncommitted.

## What NOT to do

- Do not load, run or convert a model. Do not read the real home folder in a test: the home is always a scratch folder.
- Do not print template text, except `--show-template`. Do not weaken an existing test.
- No pull request, no `--no-verify`, no change outside the files above.

## Acceptance

```yaml
must:
  - id: M1
    text: Every GGUF file in the known model folders of an allowlisted Mac is checked, and only an approved, clean file passes.
  - id: M2
    text: One model can be checked before its first load, with exit 0 only when it passes.
must_not:
  - id: N1
    text: A file with hidden bytes, a command in any chat template, an unknown hash or an unreadable header passes.
    red_on_prefix: tests 2 to 9, 11 and 21; the check does not exist before; mutants for each rule
  - id: N2
    text: Something that could not be read counts as pass.
    red_on_prefix: tests 12 and 15; mutant unknown treated as pass
  - id: N3
    text: The check runs the model, follows a link out of the folders, or shows template text that was not asked for.
    red_on_prefix: tests 10, 14, 19 and 20; mutants for the link rule, a started process, an opened socket and the output
evidence:
  - id: MF-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "22 tests on made-up files, every rule broken on purpose in a copy, by Claude"
    intent: "A made-up model with hidden data or a command in its chat text is refused, a clean approved one passes, and nothing that could not be read counts as fine."
  - id: MF-E2
    proves: [M1, M2]
    kind: live
    how: "operator runs the check on m4 and m2; the real model from Phase 0 is first refused as not approved, then approved by its hash and passes"
    intent: "On your own Macs the check finds the one model you have, refuses it until you approve it, and then lets it through."
interface:
  - "python3 -I bin/adversary-checks run model-files [--file PATH [--show-template]] -> exit 0 pass, 1 finding, 2 unreadable, 3 refused"
```
