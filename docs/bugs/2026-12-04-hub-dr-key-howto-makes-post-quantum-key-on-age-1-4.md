# The hub DR drill how-to makes a key the DR restore refuses, on age 1.4 and newer

**Status:** LANDED — `7d401bbd`, `docs/plans/v1.51.2-batch-7-9a-drill-and-monitoring.md`, checked offline by Claude 2026-12-26; was: OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon 2026-12-05; was: P3 (proposed; Neon classifies))
**Triage:** carry → v1.51.1 — operator, groom 2026-12-20 (debt release: "cleanup all our debt than move on to next") (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing (the how-to predates age 1.4.0; it became wrong when age 1.4.0 made post-quantum keys the default)
**Should have been caught by:** none
**Introducing change reviewed:** unknown
**Prior art:** `docs/bugs/2026-12-04-password-bundle-rejects-age-1-4-post-quantum-keys.md` (same day, by name) — read, same upstream change (age 1.4.0 `-pq` default) but a different key and code path; that fix leaves the DR drill alone. `make find-similar-docs` not run (no embeddings credential this session).
**Classified:** P2 by gemini-4-neon-medium (blind, doc only), 2026-12-04 — a new or rotated DR key made per the how-to on age 1.4+ is refused by the restore; current key works and `-pq=false` is a workaround. Claude proposed P3; higher stands until the operator decides. Waits for triage (not a release blocker).
**Detected by:** Neon spec review `pb-age-pq-spec-neon` (finding 8), 2026-12-04; Claude checked the lines

## What happened

`docs/howto/hub-dr-drill.md:38` tells the operator to create the DR key with `age-keygen -o ~/k3dm-hub-data.age`, then
store the `AGE-SECRET-KEY-1...` line (`:42`, `:50`). With age 1.4.0 (Homebrew, m4-air.local, 2026-12-04), plain
`age-keygen` makes a post-quantum identity starting `AGE-SECRET-KEY-PQ-1` (age v1.4.0 `pq.go:179`, `keygen.go:70`
`-pq` default true). The DR code accepts only classic identities:
- `bin/dr-drill:191`: `[[ "$identity" == AGE-SECRET-KEY-1* ]]`
- `scripts/plugins/hub_data.sh:1207-1208`: refuses with `the age identity must start with AGE-SECRET-KEY-1`

So following the how-to with current age gives a key the restore refuses. The key in use today (made before age 1.4)
is classic, so nothing is broken now. It breaks the next time the DR key is created or rotated on a machine with
age 1.4.

## Fix options (for triage)

- Change the how-to to `age-keygen -pq=false -o ~/k3dm-hub-data.age` (proof: `-pq=false` gives a classic key on age
  1.4.0 and 1.3.2, live 2026-12-04), with a note for age before 1.3, which has no `-pq` flag.
- Or accept post-quantum identities in `bin/dr-drill` and `hub_data.sh`. The hub has age 1.3.2, which supports them.
