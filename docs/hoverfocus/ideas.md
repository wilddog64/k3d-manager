# HoverFocus ideas

HoverFocus is an out-of-band (OOB) project, tracked separately from k3d-manager (operator, 2026-11-29): its ideas live here and its bugs in `docs/hoverfocus/bugs/`, never in `docs/ideas.md` or `docs/bugs/`, and its work never enters a k3d-manager release or grooming queue.

| Date | Idea | Source | Status |
|---|---|---|---|
| 2026-11-24 | HoverFocus config/controller errors are visible: the status line is a grey disabled menu item, so `Error: config …` is easy to miss. Show error states in red (attributed title on the status item; maybe a warning badge on the menu bar icon) and post one short Notification Center message on each transition into an error state (config invalid, event tap failed, Accessibility lost), not on every reload. Needs: `UNUserNotificationCenter` permission prompt and proof it works for the ad-hoc signed bundle; no repeat spam while the error persists. | operator, 2026-11-24 (L1 live check on m2) | inbox (moved from `docs/ideas.md` 2026-11-29: HoverFocus is OOB; groom 2026-11-29 had Fable say drop) |
| 2026-11-27 | HoverFocus: "Restart HoverFocus" menu item (relaunch the app bundle, e.g. `open -n` the bundle then terminate) for recovering a stuck tap or state without Finder. Does not fix the idle-CPU loop (a relaunch reproduces it at once). | operator 2026-11-27 ("can we add a restart HoverFocus from the menu bar app?") | inbox (moved from `docs/ideas.md` 2026-11-29; candidate for v0.0.4 permission onboarding) |
