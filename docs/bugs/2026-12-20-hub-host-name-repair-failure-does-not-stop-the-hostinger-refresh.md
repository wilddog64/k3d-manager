# The Hostinger refresh goes on when the hub's name for the Mac could not be repaired

**Status:** OPEN — 2026-12-20 (Claude), found by Copilot on PR #174
**Priority:** P3 (proposed; Neon to classify)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Diagnostic clarity hygiene; intentionally non-fatal so transient repair failures do not block working refreshes."
**Severity:** Low
**Introduced by:** `19e08d75`
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Waiting on:** operator decision — since 2026-12-20
**Prior art:** none by file name (`coredns`, `nodehosts`, `host-ip`); find-similar-docs unavailable (no Keychain in this shell)

## What happens

`_hub_ensure_host_k3d_internal` (`scripts/lib/hub_host_ip.sh:12-41`) makes `host.k3d.internal` in the hub point to the Mac.
When the address is not found, or the CoreDNS change or restart fails, it warns and returns 0. The refresh then goes on, and
the next steps that use `https://host.k3d.internal:6443` inside the hub fail later with a less clear message.

## Why it was not changed in the pull request

This is how the approved spec has it (`docs/plans/v1.50.0-security-public-exposure-c2-api-via-ssh-tunnel.md`, step 4:
"Failures warn and return 0"), and a test pins it (`hub_host_ip.bats`, "warns but succeeds"). In most failures the name is
already right from an earlier run, so stopping could block a refresh that would work.

## Possible fix

After a failed repair, look once whether the hub already resolves the name to the right address. Go on if it does; stop with
the DNS message if it does not.
