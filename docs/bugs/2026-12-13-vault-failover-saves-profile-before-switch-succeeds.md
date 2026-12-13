# The Vault failover saves the new profile before the switch has worked

**Status:** OPEN — found 2026-12-13 by Astra's review of the app-cluster Vault login plan; reproduced by Astra in a stubbed prototype the same day
**Priority:** P2 (proposed)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** fix now → v1.50.0 — operator, groom 2026-12-13 ("go with your suggestion")
**Waiting on:** fix running — since 2026-12-13
**Branch:** `k3d-manager-v1.50.0`, fixed by `docs/plans/v1.50.0-security-app-cluster-vault-login-a.md` change 6
**Prior art:** exact-slug pass only, no match; similarity search not run (not available on this Mac)

`vault_failover_hub_into_context` (`scripts/plugins/vault.sh`) writes the new profile to the state file and only then repoints the app cluster. If repointing fails it returns 1, but the
saved profile already names the new side. The next run probes that side, finds it healthy and reports "no failover needed", while the app cluster still points at the old one.

**Fix idea:** save the profile after the switch has worked, or put the old value back on failure. **Test:** a failing repoint leaves the state file unchanged, and the next run tries again.
