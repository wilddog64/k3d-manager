# tw-stock-demo security — demo site login sessions (stub)

**Status:** OPEN — stub, 2026-12-17 (Claude); policy questions before the spec
**Track:** security (zero-trust step 2; no release slot) · **Target:** tw-stock-demo v0.0.21 if ready, else v0.0.22
**Requested:** operator, 2026-12-17: "need to cover tw-stock-demo site too" (after the stolen-login-cookie video)
**Sibling:** `docs/ideas.md` row 2026-12-17 "Agents cannot read browser sessions or token files"

## Why

A stolen session cookie is a login that skips the password and two-factor. The demo site has two:

| Layer | Today (fact) | Source |
|---|---|---|
| Cloudflare Access | emailed one-time PIN, exactly two allowed emails; session length not set by us (Cloudflare default) | child G spec `docs/plans/tw-stock-demo-v0.0.21-child-g-demo-host-cloudflare-tunnel-access.md:16,118,196` |
| Grafana | its own login behind Access; anonymous off (`deploy/demo-host/app/grafana.yaml:43`); cookie flags and login lifetimes are Grafana defaults (not set in the manifest) | tw-stock-demo `deploy/demo-host` grep, 2026-12-17 |

An emailed code can be relayed by a look-alike login page, and anyone in either mailbox can sign in.

## Candidate changes (to settle in the spec)

1. Access login by a passkey-capable identity provider (for example Google or GitHub sign-in with passkeys) instead
   of the emailed code.
2. A short Access session length, and re-sign-in on each new device.
3. Grafana: secure, SameSite cookies; shorter maximum and idle login lifetimes; decide whether the second login stays.
4. A read-only check that the Access app and its session length are as set (today it is dashboard state with no
   probe, README `:72`).

## Open policy questions (operator; 1 and 2 also need the friend)

1. Sign-in method for the friend: passkey via Google/GitHub account, or keep the emailed code?
2. How long a sign-in lasts before asking again (for example 8 h, 24 h, 7 days)?
3. Keep Grafana's own login behind Access, or rely on Access alone?
