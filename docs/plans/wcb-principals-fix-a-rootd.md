# wcb-capture principals fix — child A: rootd profiles (Terra)

**Status:** spec, 2026-11-28 — parent `docs/bugs/2026-11-28-wcb-capture-browser-login-principal-mismatch.md`
**Intent approved:** pending
**Repo / branch:** k3d-manager, `k3d-manager-v1.47.0`

Read the parent first: Causes 1, Fix A, Contract readers, What NOT to do, Acceptance (P-M1..3, P-N1, P-N2, P-E1).
Parent contract inlined (the worker may not see it): Cloudflare's short-lived certificate principal is the user's
email prefix (Cloudflare docs, read 2026-11-28); the login is `cliang`, so profiles without a principals command
refuse every browser login.

## Change

In `scripts/lib/wcb_capture/rootd.py` `_config` and `_readback`: profiles `c5`, `c5-exit`, `c5-notty`,
`c15-a`, `c15-b`, `c8`, `c9-hold` get, and the read-back requires,
`AuthorizedPrincipalsCommand <root>/principals-any <login> %u %t %k` and `AuthorizedPrincipalsCommandUser <login>`
(exactly the c4-login1 lines minus `ExposeAuthInfo yes`). `c5`/`c5-notty` keep their `PermitTTY` line.
`c4-login1`, `c4-login2`, `c7`, `c13-ca1`, `c13-ca2` unchanged. Signatures unchanged.

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/rootd.py` | edit `_config`, `_readback` only |
| `scripts/tests/bin/test_wcb_capture_root.py` | add tests for P-E1; extend `test_rootd_readback_profile_tables` |

## Tests (P-E1)

- Parametrized over the seven: `_config(p)` has both lines, no `ExposeAuthInfo`; read-back of a matching fixture passes;
  removing either line, or changing the command, fails.
- c4-login1 config and read-back unchanged.
- c4-login2, c7, c13-ca1, c13-ca2: `_config` has no `AuthorizedPrincipalsCommand`/`ExposeAuthInfo`; read-back still rejects `authorizedprincipalscommand evil`.
- Must be red on pre-fix rootd.py. Run: `python3 -m pytest scripts/tests/bin/test_wcb_capture_root.py -q` and `ruff check` on both files.

## What NOT to do

Parent list, plus: touch no other file; no comments in code; do not change `principals-any`, `AllowUsers`, the plist.
