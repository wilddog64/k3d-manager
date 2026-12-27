# Blind review by Neon: v1.51.2 spec for the secrets transfer, rev 1

Reviewer: `gemini-4-neon-medium`, read only, 2026-12-26, at `a48f6a3f`. Links are written as paths; the text is unchanged.

1. **blocking** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L40`: `must` says `a file made by the old version is still imported`. In `bin/k3dm-machine-secrets:L209-L219` and `scripts/tests/bin/machine_secrets.bats:L457-L476` (tests `N3`, `N6`), pre-v2 files (headerless or `# k3dm-machine-secrets v1`) are intentionally refused, while v2 files from v1.51.1 are accepted. Because line 17 uses "the old script" for v1.51.1, "the old version" is ambiguous and could cause a worker to re-accept pre-v2 files and weaken file-mode integrity.
   **Fix:** Change line 40 to: `a v2 transfer file made before this change is still imported (headerless and v1 files remain refused)`.

2. **blocking** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L42-L44`: Two `must_not` checks are not red on HEAD as phrased:
   - Line 42 (`or to nothing calls security with a write`): on HEAD (`bin/k3dm-machine-secrets:L202`, `bin/k3dm-machine-secrets:L222-L239`), an empty stream already makes no `security` write and exits 1 (`no records received`), so that sub-case passes on HEAD unless it asserts the new incomplete-transfer message.
   - Line 44 (`a changed record with the old digest is accepted`): on HEAD (`bin/k3dm-machine-secrets:L222-L240`), a framed stream with a tampered record and old digest already exits 1 because the `# k3dm-machine-secrets v2` and `# sha256 ...` lines fail the `service` regex (`rejected (bad name)` -> `fail`), while still writing the tampered record to `security -i`. A test that only checks non-zero exit status will be green on HEAD instead of red.
   **Fix:** For line 42, separate empty-stream handling (asserting the new incomplete-transfer message as the red-on-HEAD delta) from the three mid-stream cuts that currently write to `security -i`. For line 44, require that `import --in -` rejects the tampered framed stream **without calling `security` with a write** and with the incomplete-transfer message (not `rejected (bad name)`).

3. **should fix** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L45`: `must_not` (`a value, a part of one or the digest is in the output or in an argument that was not there before`) is an invariant on HEAD (cannot be shown red on pre-fix code because HEAD does not leak values into `import`/`pull` output or child argv and does not compute a stream digest), and "in the output" is overly broad because `export --stream` intentionally writes the hex values and `# sha256 <digest>` to stdout.
   **Fix:** Scope "output" to `pull` output, `import --in -` stdout/stderr, and `export --stream` stderr (plus child argv for `security`, `openssl`, `ssh`), and mark it as an invariant rather than a red-on-HEAD `must_not`.

4. **should fix** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L14`, `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L54`: `make machine-secrets-pull` does not exist in `Makefile:L2643-L2664`. Stream pull is invoked via `make machine-setup ROLE=<role> FROM=<host>` (`bin/k3dm-machine-setup:L471`) or `bin/k3dm-machine-secrets pull`.
   **Fix:** Replace `make machine-secrets-pull` with `make machine-setup ROLE=<role> FROM=<host>` / `bin/k3dm-machine-secrets pull` on lines 14 and 54.

5. **should fix** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L21`: Change item 1 shares digest computation between file and stream modes, but does not define the error path when `openssl dgst -sha256` fails in `--stream` mode. Reusing `bin/k3dm-machine-secrets:L184` and `bin/k3dm-machine-secrets:L192` verbatim would emit `could not encrypt` for a stream and run `rm -f "$file"`.
   **Fix:** State that on digest failure in `--stream` mode, `export --stream` exits non-zero, writes no records to stdout, and does not touch `$file` (while file mode keeps `could not encrypt` for existing test `N7` at `scripts/tests/bin/machine_secrets.bats:L535-L547`).

6. **minor** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L14-L16`: Line citations in `Facts` are off: `:192` is inside `export` (stream `import --in -` is at `bin/k3dm-machine-secrets:L202`), and `:194-206` starts inside `export` (file-form verification is at `bin/k3dm-machine-secrets:L203-L220`).
   **Fix:** Update `:192` to `:202` and `:194-206` to `:203-220`.

7. **minor** — `docs/plans/v1.51.2-batch-8c-secrets-stream.md:L34`: `Contract readers` omits `scripts/tests/host/machine_secrets_real_keychain.bats:L92` (pipes `export --stream` into `import --in -`) and `bin/k3dm-machine-setup:L471` (calls `pull`). Neither needs changes.
   **Fix:** Note both callers under `Contract readers` as unchanged.

Changed files: none (read-only review).

VERDICT: READY WITH FIXES
