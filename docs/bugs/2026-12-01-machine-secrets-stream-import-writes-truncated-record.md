# machine-secrets pull: a dropped ssh stream can write a truncated secret to the Keychain

**Status:** LANDED — `d4e880d5` on `k3d-manager-v1.51.2`, 2026-12-26 (Luna; SS-E1 passed in bash 5 and 3.2, 7 of 7 deliberate faults found)
**Priority:** P2 (Neon 2026-12-05; was: P3 (proposed; needs an ssh drop mid-stream at a line position that leaves an even hex length))
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Classified:** P2 by Fable (blind, doc only), 2026-12-01 — the live `pull` path can write a truncated secret when ssh drops mid-record: a real integrity defect, rare and not reproduced; re-running `pull` is the workaround. Higher priority (P2) stands until the operator decides
**Introduced by:** pre-existing (`bin/k3dm-machine-secrets` `pull` / `import --in -`)
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-11-25-machine-secrets-wrong-passphrase-decrypts-1-in-256.md` (exact grep) — read, same component, different path (file mode; its fix leaves stream mode unchanged on purpose and cites this doc); `make find-similar-docs` not run
**Found by:** Fable blind review of the machine-secrets fix spec (rev 1), 2026-12-01; Claude confirmed in code

## What happened

`pull` pipes `ssh … export --stream` into `import --in -` (`bin/k3dm-machine-secrets:98-103`). Stream mode reads plain
records with no header, trailer or count (`:183`: `plaintext="$(cat)"`), then validates each line only by name and hex
patterns (`:189-194`). If the ssh connection drops mid-record, the last line can end at an even number of hex digits; it
passes `^([[:xdigit:]]{2})+$` and is written to the Keychain as a shortened secret. The ssh failure is seen only after
the import ran (`result=$?` at `:103`). Found by reading the code (m4-air, 2026-12-01); not reproduced.

## Fix options (for triage)

Frame the stream like the file format: a header line and a trailer with the record count and SHA-256, checked before any
record reaches `security`; no encryption is needed on the ssh stream. Test: a stream cut mid-record is refused and the
Keychain stub sees no write.
