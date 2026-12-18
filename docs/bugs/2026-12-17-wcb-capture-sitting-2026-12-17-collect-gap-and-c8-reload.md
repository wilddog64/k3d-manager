# wcb-capture: collect skips browser results, and c8 never sees a dashboard save made before its prompt

**Status:** OPEN — captured, not triaged
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** unknown
**Should have been caught by:** live check
**Introducing change reviewed:** unknown
**Waiting on:** operator decision — since 2026-12-18
**Prior art:** docs/bugs/2026-11-28-wcb-capture-operator-path-papercuts.md (exact-slug and `wcb-capture` grep) — read, different items (that batch is LANDED); find-similar-docs not run

## What happened

Capture sitting 2, m4-air, 2026-12-17 16:22–17:32 PST, kit at `8b519a33`. All seven browser rounds (c5, c5-exit,
c5-notty, c4-login1, c4-login2, c15-a, c15-b) completed. c8 was stopped after three runs.

1. **`collect` leaves out every browser result.** It wrote only the eight API captures (`app-1.json` … `tunnel-1.json`)
   into `docs/captures/2026-12-16-web-console-b/`. The 44 files in `<scratch>/browser/` (done/result markers, sshd
   slices, the c8 a/b/b2/c/d files and summary) were not offered. `down` then left both scratch directories in place.
   The browser files were backed up by hand to `~/.local/share/k3d-manager/captures-backup/2026-12-17-browser/`
   (mode 700; JWT scan clean).
2. **c8 reload wait starts at its own prompt.** `reload_prompt` (`scripts/lib/wcb_capture/c8c9.py:207-210`) records the
   connector log size when it prints the prompt and waits 120 s for `Updated to new configuration` after that offset.
   - Run 1: the operator pressed Return before saving; the save landed at 17:12:30, after the 120 s window. (c) void,
     (d) not run, and (a) void because its pass needs b, b2 and c reached.
   - Runs 2 and 3: the route was already in the wanted state or the dashboard save produced no new tunnel version, so
     every step was `config not updated`. The connector received only versions 1 (16:16), 2 (17:02, H2 protect ON)
     and 3 (17:12, protect OFF) all evening; four later "Route updated successfully" saves produced no version 4.
     The connector also re-registered at 17:15 after a datagram timeout. Cause of the missing versions not known.
3. **`cloudflared access login` prints the token.** Step (b) has the operator run it in a plain window; it printed the
   app JWT on screen and it reached a screenshot. Redirecting stdout (`> /dev/null`) avoids it; the howto does not say so.
4. **Setup papercuts** (each cost time tonight):
   - the sitting helper's rootd line lacks `--expect`, so rootd refuses to start;
   - rootd ignores requests queued before it started (`rootd.py:144`), so `browser-up` must start after rootd;
   - the `capture` CNAME still pointed at an old tunnel id; fixed in the dashboard at 00:32 UTC.

Results that did land: (a) a no-JWT request to H2 got 403 from `AccessJWTValidator` at the connector with nothing at
sshd; (b) and (b2) reached sshd with the H1 token.

## Fix options (for triage)

- `collect` gathers `<scratch>/browser/*` through the same filter-and-approve path.
- c8 checks the route's current state before each prompt (or accepts a version newer than the run's start), and says
  "change, save, then Return" in the prompt text.
- Howto: `> /dev/null` on the access login; rootd before browser-up; check the CNAME target in preflight.

## Sitting 2026-12-18 (04:10–04:40 PST, kit at `946965c1`)

c8 failed a third time, again before (a) produced a result: `a: void: config not updated`, b–d not run.

1. **The connector was not running when the route was saved.** A Ctrl-C meant for the `browser-up` window reached
   window 3 at 12:26:50Z (`Initiating graceful shutdown due to signal interrupt`); the operator saw the old precheck
   table and could not tell it had exited. c8 never checks that `cloudflared` is running and connected.
2. **A leftover H2 route from 12-17 (`capture2`, Protect ON) was still in tunnel config version 4.** Step (a) "add H2"
   would have been a no-op save (the 12-17 runs 2–3 cause). Claude caught it in the connector log and the operator
   deleted the route first (version 5). c8 never checks the route's current state.
3. **Reboot side effects:** the `/private/tmp` operator scratch and `browser/` markers were gone (stage refused:
   "operator scratch is missing"); `browser-up` started before the markers were restored and sat in round c5. The
   saved rootd line is not kept anywhere; Claude rebuilt it from the blob IDs.
4. **Timing rule, read from the code:** `reload_prompt` records the log offset when it prints the request, so the
   right order is "save in the dashboard, then press Return"; Claude first told the operator the reverse.

Operator, 2026-12-18: "it just not easy to stable it by hand." Every step that depends on hand-kept state failed at
least once.

## Fix direction (2026-12-18)

- c8 pre-checks before each request: `cloudflared` running and registered, current config version, and the route's
  state (read-only API: Cloudflare Tunnel Read is in the capture token); refuse with a plain message instead of voiding.
- Optional, policy question to the operator: let c8 make the route changes itself through the API (capture token
  gains Cloudflare Tunnel Edit and DNS Edit for the one zone; it is deleted at the end of the sittings anyway).
- `stage` writes the rootd line to the operator scratch; `collect` gathers `browser/*`; prompt text says
  "save in the dashboard, then press Return".
