# tw-stock-demo security — demo site login sessions (stub)

**Status:** OPEN — stub, 2026-12-17 (Claude); all 3 policy questions answered (Google sign-in, 1 h sessions, Grafana trusts Access); next: prove Cloudflare/Grafana behaviour, then the spec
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

## Policy questions

1. Sign-in method for the friend: passkey via Google/GitHub account, or keep the emailed code?
   **Answer (operator, 2026-12-17, as security owner; the friend need not be asked):** "which one is more secure? Google or GitHub? Google is more common, Github is more for dev". Claude: equally secure when each account is protected the same way; Google recommended (the friend has one; Advanced Protection available); emailed code removed, not kept as fallback; GitHub optional as a second method for the operator. **Decision (operator, 2026-12-17):** "let's do Google" — Cloudflare Access sign-in by Google only; the emailed one-time code is removed. Friend confirmed he has a Google account (2026-12-17 05:51, "有").
2. How long a sign-in lasts before asking again (for example 8 h, 24 h, 7 days)?
   **Answer (operator, 2026-12-17):** "we should not keep login session too long. I would said default 1 hour but configurable". Spec: Access session 1 h by default from one setting; Grafana login lifetime no longer than the Access session. To prove before the spec: Cloudflare Access accepts a 1 h session duration (API value), host/date/version recorded.
3. Keep Grafana's own login behind Access, or rely on Access alone?
   Explained to the operator 2026-12-17 (they asked what "Access" is): A = keep Grafana's password login after Google; B (recommended) = Grafana verifies Cloudflare Access's signed identity token, one Google login, read-only per user. **Decision (operator, 2026-12-17):** "Let's do B" — Grafana's own password login is removed; Grafana verifies the Cloudflare Access signed token (JWT) and gives each verified user read-only access.
