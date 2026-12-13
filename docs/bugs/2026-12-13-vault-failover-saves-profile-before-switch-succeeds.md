# The Vault failover saves the new profile before the switch has worked

**Status:** OPEN — found 2026-12-13 by Astra's review of the app-cluster Vault login plan; by reading, not reproduced
**Priority:** P2 (proposed)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-13
**Branch:** unassigned
**Prior art:** exact-slug pass only, no match; similarity search not run (not available on this Mac)

`vault_failover_hub_into_context` (`scripts/plugins/vault.sh`) writes the new profile to the state file and only then repoints the app cluster. If repointing fails it returns 1, but the
saved profile already names the new side. The next run probes that side, finds it healthy and reports "no failover needed", while the app cluster still points at the old one.

**Fix idea:** save the profile after the switch has worked, or put the old value back on failure. **Test:** a failing repoint leaves the state file unchanged, and the next run tries again.
