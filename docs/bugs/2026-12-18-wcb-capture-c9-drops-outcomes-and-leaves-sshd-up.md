# wcb-capture: c9 drops what the operator types, and ends with the scratch sshd still running

**Status:** OPEN — 2026-12-18: found while preparing and running c9 live on m4; the sitting was completed with a hand-given card
**Priority:** P3 (proposed; workaround: the card and manual notes)
**Classified:** P3 by Neon (gemini-4-neon-medium, blind, doc only), 2026-12-20 — agrees: "Capture-kit usability and cleanup hygiene; sitting already completed using manual notes and commands."
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-18
**Prior art:** none by slug (`ls docs/bugs | grep -iE 'wcb.*c9|c9'`); find-similar-docs unavailable (no embeddings credential in the session)

All in `main_c9`, `scripts/lib/wcb_capture/c8c9.py`:

1. "Record the observed outcome, then press Return:" discards the typed text; `c9-step-N.txt` holds only the time and prompt.
2. c9 never submits `down` or `c9-stop` at the end, so the scratch sshd stays up after step 6 (and after an interrupt).
   `root-checks` then depends on its own `down`.
3. Step texts are wrong or incomplete: step 1 says GitHub (the app is One-time PIN only); step 2 does not say to restore
   the policy; step 5 does not say to have a session open before deleting the app, or that the hostname is open to anyone
   until step 6; step 6 asks for the hostname without saying to remove the route first.
4. Steps do not wait for the root driver's `up c9-hold` or `down` line, so a refused request would go unnoticed.
5. The step 6 DNS check uses this Mac's cache (`dscacheutil`): it still listed the addresses after the zone name server
   answered NXDOMAIN. Ask the zone name server, as c8 does.

6. `down` (`collect.py`, `main_down`) submits `quit` and starts `--teardown` without waiting for the driver to exit. On m4
   15:49:43 it ended `down: teardown failed`; the driver had logged `exit quit` in the same minute, and the same command
   worked later. Likely cause (not captured: `down` hides the driver's message): the driver still held `rootd.lock`.

7. The End cleanup is a manual dashboard checklist that deletes the token without first using it to confirm that the apps,
   policies, tunnel and DNS are gone. Check through the API first, delete the token last. The wider fix is the ideas row
   "Cloudflare as code" (2026-12-18).

Related how-to fixes (`docs/howto/web-console-b-captures*.md`): after turning browser sessions back on, the protocol box
starts at **Disabled** and must be set to SSH; the current dashboard has no per-app "Revoke existing sessions", use
Users > user > ⋯ > Revoke.
