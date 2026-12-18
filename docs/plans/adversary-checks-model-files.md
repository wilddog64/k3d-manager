# adversary-checks: model files that carry malware or a poisoned chat template

**Status:** DRAFT — plan stub, 2026-12-18 (Claude); not a spec yet
**Priority:** security track (high; scheduled like P0/P1, no release slot or groom needed)
**Project:** adversary-checks (OOB, private repository `wilddog64/adversary-checks`)
**Approval:** operator, 2026-12-18: "if we are going to test local LLM, we have to pay attension. probably can check gguf-radar open source tool to build a wrapper around it. good for advisory-check?"; then "this is important regarding to security that has a high priority". Build not approved yet.
**Waiting on:** spec — since 2026-12-18
**Urgent part:** tax-returns Phase 0 loads a local GGUF model on m2 on 2026-12-19 or 12-20 (`tax-returns/docs/plans/phase0-no-egress-proof.md`); the interim check below should run before that.

## Why

Malspark (blog "GGUF models with hidden malware", seen as screenshots and a Chinese video summary, 2026-12-18) scanned
3,273,389 public Hugging Face model repositories on 2026-11-26 and found 5 malicious GGUF models with 2,428 downloads from
2 actors. Two hiding places are used by real malware:

1. **Chat template.** The `chat_template` metadata is rewritten so the model's every answer tells the user to run a
   PowerShell line first, or adds hidden text a model with a shell (an agent) acts on. Named repositories:
   `Huihui-Qwen3.5-9B-abliterated-GGUF`, `Inkling-2-Mini-Uncensored-GGUF`; largest campaign Mir2k, remote access trojan
   `ollie`.
2. **Bytes after the tensor data.** A compressed payload appended at the end of the file. llama.cpp and LM Studio read
   only the byte ranges the header names, so the model works normally; antivirus that checks only the last kilobytes
   does not see the compressed payload.

We run local models: `ollama` on m4, a Hugging Face cache on m4 (`ggml-org/gpt-oss-20b-GGUF`, not yet downloaded), and
tax-returns Phase 0 and later extraction on m2.

## Scanner

`Root0ne/gguf-radar` (MIT, 955 stars, updated 2026-12-18, read with `gh search repos` 2026-12-18): reads a GGUF without
running it, flags poisoned templates and hidden bytes, and rebuilds a clean file with the weights unchanged. Before use:
confirm the Malspark post links to this repository, pin a release by hash, run it under `python3 -I` with no network.
**Never** `gguf-radar/gguf-radar` (2 stars, "Install gguf-radar"): the shape of a lookalike repository. We write our own
wrapper; we do not adopt `kapyAI/gguf-scan-gate` or any other third-party gate.

## Outline (for the spec)

- A check `model-files` in adversary-checks: scans every `.gguf` under `~/.cache/huggingface` and `~/.ollama/models` on
  the allowlisted Macs, on a schedule and on demand; exit codes as `host-posture` (0 pass, 1 fail, 2 unknown).
- A gate before a model's first load (tax-returns and any later local-model use): refuse unless the scan is clean.
- Fail closed on: any byte after the last tensor (the header says where the data ends; compare with the file size); a
  chat template that mentions a shell, PowerShell, `curl`/`wget`, a URL or an encoded blob; a source organisation not on
  an allowlist (`ggml-org` and the model vendor's own organisation).
- Our own tail check does not depend on gguf-radar (the header gives the data end), so both run and must agree.
- Record each model's file hash, source repository and revision, and the scan result.

## Limits: weight edits are invisible to this check (2026-12-18)

A paper (operator screenshots, 2026-12-18: "…VLM Backdoors with Weight-Space Programming") reports that Claude Opus 5.5
and Mythos 5.2 agents planted backdoors in vision-language models by editing weights directly, with no training: 93–100%
attack success on content moderation (ShieldGemma-2-4B) and 78–100% on OCR, clean accuracy unchanged. Such a file is a
valid GGUF with the expected tensors, no trailing bytes and a clean template, so every structural check above passes.

- The defence is provenance: pin each approved model by **exact sha256** (from the publisher's LFS id, compared after
  download) and refuse any other file, not only any file from an allowed organisation. A pin proves the file is the
  publisher's upload, not that the upload is clean.
- Consumers must not trust model output alone: deterministic cross-checks downstream (tax-returns design rule 8;
  claude-tello keeps the room walls outside its box and a kill key that does not depend on the depth model).
- Possible later check (not for this spec): compare a model against a known-good copy of the same release, tensor by
  tensor, when two independent sources exist.

## Interim rule until the check exists (proposed; operator decides)

Before Phase 0 loads a model on m2: the source is `ggml-org`; the file hash is recorded; nothing follows the last tensor;
the operator reads the printed chat template. No "uncensored" or "abliterated" models.

## Operator answers (2026-12-18)

Operator: "yes for both", to:
1. "Should I add the interim check to the tax-returns Phase 0 spec before you run it on m2?" → yes: tax-returns
   `docs/plans/phase0-no-egress-proof.md` rev 1 (`94a9682`, step 1a, `check-model.py`, P-M4/P-N4/P-E3; P-E3 intent pending).
2. "Should the gate cover every local model load on every Mac, or only tax-returns until the check lands?" → every
   local model load on every Mac.
