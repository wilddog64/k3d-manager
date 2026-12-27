# The repo's Tailscale policy file lacks the live `tag:kgi` rules; pasting it back would cut kgi-vm off

**Status:** OPEN — captured; triaged 2026-12-20 (carry → v1.52.0)
**Priority:** P2 (Neon classified P2 on 2026-12-20, higher than the P3 proposed; the higher stands until the operator decides)
**Classified:** P2 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — differs from P3: "Following the break-glass howto would cut off kgi-vm access; workaround is merging live rules manually."
**Triage:** carry → v1.51.1 — Neon classified P2 and the higher priority stands until the operator decides (groom 2026-12-20, debt release) (was v1.52.0; bug batches go in a patch release, operator, 2026-12-23)
**Branch:** `k3d-manager-v1.51.1`
**Introduced by:** pre-existing (`tag:kgi` rules added in the admin console for tw-stock-demo v0.0.21 child A, 2026-12-09; `docs/howto/tailscale/policy.hujson` from v1.46.0 plan 7a, `77d4e814`, never updated)
**Should have been caught by:** unknown
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-15
**Prior art:** docs/plans/tw-stock-demo-v0.0.21-child-h-readme-tagged-device-note.md (0.759) and docs/bugs/2026-12-10-tw-stock-demo-readme-grafana-grant-excludes-tagged-operator-devices.md (0.736) — read, different root cause (the tw-stock README grant wording, not this file)

## What happened

`docs/howto/tailscale/policy.hujson` (pinned exactly by `scripts/tests/bin/test_tailscale_policy.py`) defines only
`tag:k3dm-mac`: grants operator → Macs `tcp:22, tcp:5900` and Mac → Mac `tcp:22`. The live tailnet also has `tag:kgi`
(kgi-vm), with at least:

- `tagOwners` for `tag:kgi`;
- `tag:k3dm-mac` → `tag:kgi` `tcp:22` (m4's `ssh kgi-vm`, used by the PC-E2 check; m2's direct `kgi-vm` entry);
- tw-stock child A D6: `group:operator` → `tag:kgi` `tcp:30300`, with tests denying `tag:kgi` → `tag:k3dm-mac`.

Evidence (Claude, m4 and m2, 2026-12-15): `tailscale status --json` on m4 shows `kgi-vm` tagged `tag:kgi` and the three
Macs `tag:k3dm-mac`. From m2, `nc -z <kgi-vm tailnet address> 22` succeeded and `tailscale ping` answered via DERP(hkg). The
2026-12-10 bug doc records the live `tag:k3dm-mac` → `tag:kgi` grant as `tcp:22` only. The live policy itself cannot be
read from the CLI; its exact text was not seen.

Effect: the break-glass howto (`docs/howto/tailscale-break-glass.md:27`) says to paste the repo file into the policy
editor. Doing that now would drop `tag:kgi` (the tag would no longer be valid) and every kgi-vm grant, which would
silently cut m4/m2 SSH and the operator's Grafana access to kgi-vm.

## Fix options (for triage)

1. The operator copies the live policy from the admin console. The repo file gains the `tag:kgi` rules (placeholder
   login kept), and `test_tailscale_policy.py` pins them. Needs a spec (the test pins the grants exactly).
2. Add a warning to the howto that the repo file is a partial policy and must be merged, not pasted. Docs only.

**Update 2026-12-25:** the live policy gained one more grant and two tests: `tcp:7350` from `group:operator` and `tag:k3dm-mac` to `tag:k3dm-mac` (the page of our own CI), and a deny test for `tag:kgi`. The live policy also has `tag:ha` (Home Assistant, `tcp:443`, operator only). The file has none of them: do not paste it over the live policy before it is fixed.
