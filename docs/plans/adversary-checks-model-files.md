# adversary-checks: model files that carry malware or a poisoned chat template (rev 1)

**Status:** SPEC rev 1 — 2026-12-20 (Claude); blind review next, then the operator's answer to MQ1 and the intents; the stub of 2026-12-18 is in git at `33aceae0`
**Priority:** security track (high; no release slot or groom needed)
**Project:** OOB, private repository `wilddog64/adversary-checks`, new branch `v0.1.0` from `main` `00e1b44`
**Approval:** operator, 2026-12-18: "if we are going to test local LLM, we have to pay attension. probably can check gguf-radar open source tool to build a wrapper around it. good for advisory-check?"; "this is important regarding to security that has a high priority"; 2026-12-20: "can we get this going  Agent config files and AI model files. after complete it then release it?"
**Intent approved:** pending
**Intent approval words:** pending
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
- `gguf-radar` (`Root0ne/gguf-radar`, MIT, created 2026-11-27, release v0.2.7 of 2026-12-19) reads the same two places.

## Open question

**MQ1 (operator).** The first version uses only our own reader; `gguf-radar` is not used yet. Recommended: yes. It is
three weeks old, changes almost daily, and looks for the same two hiding places. A second opinion can be added later as
its own step, pinned by hash and without network.

## Change

1. **`adversary_checks/gguf.py`** (new): the reader from `check-model.py`, moved without its command line, plus:
   - every key equal to `tokenizer.chat_template` or starting with `tokenizer.chat_template.` is returned as a template;
     a duplicate metadata key or a template that is not a string is refused;
   - tensors sorted by offset must not overlap, and each gap must be shorter than the alignment and all zero bytes;
   - the file ends at the last tensor's end, or with zero padding shorter than the alignment; at most 1 MiB of a tail is
     read, its full length is reported;
   - a limit on the header: 256 MiB read in total, then refused. Every refusal is a `Refused` with a fixed text: no file
     content in an error.
2. **`adversary_checks/checks/model_files.py`** (new), `run(entry, *, home, approved, only=None) -> CheckResult`:
   - roots under the home folder, fixed in the code: `.cache/huggingface`, `.cache/llama.cpp`, `Library/Caches/llama.cpp`,
     `.ollama/models/blobs`, `.lmstudio/models`, `models`. A root that is missing is reported as `absent`;
   - a candidate is a regular file whose first four bytes are `GGUF` or whose name ends in `.gguf` (any case). Symbolic
     links are not followed; each file is checked once by device and inode; opened with `O_NOFOLLOW`, and the size, inode
     and modification time must be the same before and after, else `unknown`;
   - per file, all must hold: the header reads; no hidden bytes (change 1); no template matches the four rules `shell`,
     `download`, `url`, `encoded` of `check-model.py`, unless that template's sha256 is approved for this model; the
     file's sha256 is in the approved list;
   - a file that fails is `fail`, a file or folder that cannot be read is `unknown`. Outcome: `findings` if any `fail`,
     else `error` if any `unknown`, else `pass`. No model at all is `pass` with the item `models: 0`.
3. **`approved-models.toml`** (new): `[[model]]` with exactly `sha256`, `source` (`org/name`), `template_sha256` (list, may
   be empty) and `approved` (date). Parsed as strictly as `targets.toml`; any error stops the run with exit 2. It starts
   with no row: the model on m2 is added after the operator's first run shows its hash.
4. **Command line:** `run model-files` checks all roots; `run model-files --file <path>` checks one file before its first
   load, and the path may be outside the roots. Both need an allowlisted Mac, like `host-posture`. Exit codes: 0 pass,
   1 finding, 2 could not be read, 3 refused. `--file` with another check, or `--target`/`--all` with this one, is an error.
5. **Output and result file:** per file the path with the home folder as `~`, control characters replaced, the sha256, the
   size, the template's sha256 and length, and the failed rules. The template's text is never printed or stored; the
   README says how the operator reads it safely (`--show-template`, only with `--file`, printed with control characters
   replaced and between two marker lines, never stored).
6. **`README.md`, `DEFENSES.md`:** how to run it, how to approve a model, the limits below; a support table with each break.

## Limits

- A backdoor in the weights is invisible: such a file has no hidden bytes and a clean template. The approved sha256 proves
  it is the file the publisher uploaded, not that the upload is clean.
- Only GGUF files. Nothing on the Mac forces a program to ask first; tax-returns and later projects call `--file` themselves.

## Tests (new file `tests/test_model_files.py`, `unittest`, files built by the test in a scratch home)

| # | Test | Asserts |
|---|---|---|
| 1 | clean approved model | pass, exit 0, the hash in the result |
| 2 | same file, not approved | finding `not-approved`, exit 1 |
| 3 | one byte, and 2 MiB, after the last tensor | finding `hidden-bytes` with the full length |
| 4 | zero padding: shorter than the alignment; equal to it | pass; finding |
| 5 | non-zero bytes between two tensors; overlapping tensors | finding; refused |
| 6 | each of the four template rules, one case each | that rule named |
| 7 | the poison only in `tokenizer.chat_template.tool_use` | finding |
| 8 | poisoned template approved by its hash; the same with one letter changed | pass; finding |
| 9 | cut-off header, wrong version, unknown type, 2^60 strings, duplicate key, header over the limit | `fail` with a fixed text, under 5 s and 512 MiB |
| 10 | link to a model outside the roots; the same file twice by hard link | link not followed; checked once |
| 11 | name `.GGUF`; `GGUF` content without the ending; `.gguf` name with other content | all three are candidates; the last fails |
| 12 | file without read permission; file that grows during the read | `unknown`, exit 2; never pass |
| 13 | no roots at all; empty roots | pass with `models: 0`, roots listed |
| 14 | template with an escape sequence and a token-shaped text | neither appears in output or result file |
| 15 | approved list: unknown field, short hash, duplicate, link, missing | exit 2, no file is checked |
| 16 | Mac not on the allowlist | exit 3 before any model folder is opened (audit hook on `open`) |
| 17 | the six wrong combinations of `--file`, `--target`, `--all`, `--show-template` | argument error |
| 18 | `secret-exposure` and `host-posture` | unchanged; existing tests green unmodified |

## Files

| File | Change |
|---|---|
| `adversary_checks/gguf.py` | 1, new |
| `adversary_checks/checks/model_files.py` | 2, new |
| `adversary_checks/cli.py` | 4, 5 |
| `adversary_checks/model.py` | only if a field is needed for the items |
| `approved-models.toml` | 3, new, no rows |
| `tests/test_model_files.py` | new |
| `README.md` | 6 |
| `DEFENSES.md` | 6 |

## Contract readers

- `cli.py` `main` and `_host_posture`: the identity check moves into one helper used by both; `tests/test_cli.py` and
  `tests/test_host_posture.py` patch `host_posture._run` and must stay green unmodified.
- `results/*.json` is read by nothing but the operator and `outside-in` (branch `slice-3`, its own files only).
- `tax-returns/scripts/phase0/check-model.py` stays as it is; moving it to this check is a later change there.

## Rules

1. Standard library only; Python as the repository already needs. No network, no child process except the identity probe.
2. Run `python3 -I -m unittest discover -s tests` and report the numbers. Leave the changes uncommitted.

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
    red_on_prefix: tests 2 to 9 and 11; the check does not exist before; mutants for each rule
  - id: N2
    text: Something that could not be read counts as pass.
    red_on_prefix: tests 12 and 15; mutant unknown treated as pass
  - id: N3
    text: The check runs the model, follows a link out of the folders, or shows template text that was not asked for.
    red_on_prefix: tests 10 and 14; mutants for the link rule and the output
evidence:
  - id: MF-E1
    proves: [M1, M2, N1, N2, N3]
    kind: offline
    how: "18 tests on made-up files, every rule broken on purpose in a copy, by Claude"
    intent: "A made-up model with hidden data or a command in its chat text is refused, a clean approved one passes, and nothing that could not be read counts as fine."
  - id: MF-E2
    proves: [M1, M2]
    kind: live
    how: "operator runs the check on m4 and m2; the real model from Phase 0 is first refused as not approved, then approved by its hash and passes"
    intent: "On your own Macs the check finds the one model you have, refuses it until you approve it, and then lets it through."
interface:
  - "python3 -I bin/adversary-checks run model-files [--file PATH [--show-template]] -> exit 0 pass, 1 finding, 2 unreadable, 3 refused"
```
