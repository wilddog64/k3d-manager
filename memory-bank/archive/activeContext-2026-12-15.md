# activeContext archive — 2026-12-15


## Handoff — 2026-12-15 PST — v1.51.0 specs folded, all questions answered — START HERE

- **Focus (operator, 2026-12-15):** v1.51.0 and tw-stock only; adversary-checks and t-rex PAUSED. Claude and Codex both ~70% weekly: spec reviews are Neon only until the Claude reset (Fable on request). Remind the operator when Codex reaches 95% (reset credit expires 2026-12-25).
- **Spec review process** is now written down: `docs/process/verification-and-review.md#spec-review-loop-from-draft-to-dispatch` (reviews start unasked; only questions and intents go to the operator).
- **Hub promote done:** `deploy/hub` at `6fbb5f5d` (operator, 2026-12-15 13:48Z). Pushes to the branch are allowed again.

1. **Agent page** (`v1.51.0-agent-page-stays-current.md` rev 3): Luna `agent-page-luna` run 1 NOT landable: tests 18-28 only grep the tool source (mutant N5a survives, 41/41 green); 12, 16, 17, 19, 20 partial. Claude restored the footer stamp and signature footnote the worker changed out of scope. RESUMED (correction, run 2) 2026-12-15 with prompt for real bare-repo + local HTTP tests and a publish (e) env fix. Next: verify run 2 outside the sandbox (loopback), full mutant set N1-N5.
2. **Promote 3a** (rev 4, parent + children a, b): Neon re-review of rev 3 READY WITH FIXES (B1 `git log -z`, S2 poll expiry before `show`, S3 next-tick removal, N4 header), all folded in rev 4 (`3cc30ffc`); `-z` behaviour verified on m4 git 2.56.1. Intents A-E1, A-E2, B-E1, B-E2, E-P1 APPROVED 2026-12-15 ("approved"). Dispatch go "Yes" 2026-12-15: child a DISPATCHED to Luna `promote-3a-a-luna`. Next: /verify-dispatch on exit, then child b.
2b. **Hub-promote hint fix** (P3): Neon rev 1 review NOT READY (4 blocking, all verified in code); rev 2 (`37ccafe2`) maps 4 more cluster steps (prometheus-rules, alertmanager-config, observability, ldap rotator→platform-ops) and hub-host notes, fails closed on a missing/bad marker, copies the table in the fixture, bash 3.2 gate `--filter '^hint:'`, tests H-7..H-11. E1/E2 re-confirmed for rev 2 2026-12-15 ("approved"). Neon `review-hub-promote-hint-rev2-neon` RUNNING. Next: fold, then dispatch `hub-promote-hint-luna`.
3. **M2 runner** (rev 2, parent + children A, B): Q3 (a) client refuses under land (`K3DM_LAND=1`), Q4 (a) dedicated clone `~/.k3dm/remote-test-src`. 6 intents SENT 2026-12-15 (E1-E4, A-E1, B-E1), awaiting answer; captures C1-C8 (C2 needs the operator's go).
4. **CVE re-scan** (rev 2, parent + A, B, built on the daily full Trivy scan, 01:00 Pacific, Trivy 0.63.0): Q6 drop the report as evidence, Q7 72 h database age, Q8 defaults as written. Next: CAP-4 (operator runs the scan), CAP-5 (Claude reads Trivy v0.63.0 source), one Neon re-review, then intents.
5. **Web console B:** the c8 fix already shipped (`bca42756`, v1.47.0); waits on an operator capture sitting (Access app and tunnel rebuilt first).
6. **tw-stock:** post-close fix `960e1d5c` deployed on kgi-vm; PC-E2 live check after 13:37 Taipei on 2026-12-16, then mark live_verified. Repo is PRIVATE: VM deploys need a read-only deploy key (next tw-stock release, ArgoCD plan stub offered, not approved).
7. **claude-settings:** PR #9 open for the operator to merge; then ask before moving the live `~/.claude` checkout off the #5 branch.
8. **Bugs to capture:** dispatch-prune (proposed P2), CVE GC sorts by random name (Fable nit). Captured 12-15: retro recall below floor (P3).
9. **Reminder:** Thu 2026-12-17 13:52 PST macOS 26.7.4 upgrade, m4 then m5 (session cron 3a3c82c0, re-created 2026-12-15; re-create if the session restarts).

