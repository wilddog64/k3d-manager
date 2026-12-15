# M2 runner captures C1 and C6

**Host:** m4-air.local · **Date:** 2026-12-15 14:14Z · **By:** Claude (read-only; no change, no connection to the M2)
**Versions:** Docker client 29.10.2 / server 29.8.2 (OrbStack), OpenSSH_10.2p1 (LibreSSL 3.3.6)
**Spec:** `docs/plans/v1.51.0-console-mac-test-runner.md` (Captures table)

## C1: the image pin is a multi-arch index with arm64 — PASS

`docker buildx imagetools inspect ubuntu@sha256:261d8cb462e9e7dba34577fd5e443220b1d9cc650157958bbab4523a5c5124e2`:

- MediaType `application/vnd.oci.image.index.v1+json` (an index, not a single-platform manifest)
- Platforms include `linux/arm64/v8` (also amd64, arm/v7, ppc64le, plus attestation manifests); created 2026-11-20
- The pinned digest is still served by the registry.

Note: the tag `ubuntu:24.04` now resolves to a different index, `sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391`
(arm64 manifest `sha256:0441d7a1…`). The spec pins by digest, so this changes nothing; a later pin review may move to it.

## C6: which identities `ssh` would offer to `m2jump` — PASS (no dedicated alias needed), one finding

Command (no connection; `hostname`/`user` redacted, paths only):
`ssh -G -i <key> -o IdentitiesOnly=yes -o IdentityAgent=none m2jump`

1. **Key file present** (a throwaway ed25519 key in the scratchpad, deleted afterwards): `identityfile` lists that key only.
   The `m2jump` entry (`~/.ssh/config.d/operator:7`) adds no `IdentityFile`, so Transport rule 3 passes with the
   existing alias; `REMOTE_TEST_HOST=m2jump` stays the default.
2. **Key file absent** (`~/.ssh/k3dm_remote_test` does not exist yet): ssh prints
   `Warning: Identity file … not accessible: No such file or directory.` on stderr, drops the `-i` key and lists the five
   defaults (`~/.ssh/id_rsa`, `id_ecdsa`, `id_ecdsa_sk`, `id_ed25519`, `id_ed25519_sk`).

**Finding for child B (Should):** with the key missing, `identity_ok` returns false and the run falls back to the M4
with `reason=ssh_identity`, which is safe, but the reason misleads (the config is fine; the key is missing). Child B should
check the key file first and use a distinct reason such as `no_key`, with a test. To be folded into child B before its dispatch.
