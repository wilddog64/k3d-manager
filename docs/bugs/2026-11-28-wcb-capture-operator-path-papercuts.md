# wcb-capture: operator-path papercuts found in sitting 2/3 (P3 batch)

**Status:** LANDED — Luna items `5b1f731e`, Flash items `adc7bafa` (2026-11-28); live check at the next sitting
**Priority:** P3
**Introduced by:** `7d51ca09` (capture kit a1)
**Should have been caught by:** review
**Introducing change reviewed:** yes (both)
**Waiting on:** live check — since 2026-11-28
**Fix commit:** adc7bafa
**Prior art:** `make find-similar-docs` (n/a: vector store unavailable; exact-slug glob none) — none above threshold

1. **Silent skip** — `supervisor.py:184-188` skips any round with a `result-*`/`done-*` file without printing; two
   timeout `not run` markers hid c5/c5-exit. Print `skipping <round> (<result>)`.
2. **Result accepted before any login** — `supervisor.py:55-66` takes `result …` for the current round even when no
   connection reached sshd (operator's line meant for the previous round closed c4-login2 with an empty slice). Refuse
   or confirm when the round's sshd slice has no `Connection from`.
3. **Control-key window 10 s** — `recorder.py:183`; missed on the iPad. Longer window or "press now" wording.
4. **c14 `ok appeared` check** — `bin/k3dm-wcb-capture:73-77` looks for `ok` in stdout, but the command writes to
   `/dev/tty`; always `no`. Ask the operator, or capture the tty another way.
5. **Previous-session label** — `recorder.py:156-158` labels the previous round by fixed order, so after a skipped round
   it names the wrong one (`prev c4-login2` after c4-login1).
6. **Login chooser** — app offers GitHub + One-time PIN; picking GitHub leads to a refused login. Card/how-to should
   say "One-time PIN, `<login>@<domain>`, Private tab" (or drop GitHub from the app).
7. **c13 after swap runs recorder as `c13-ca1`** — second session under the same name collides with `done-c13-ca1`;
   name per CA state.
