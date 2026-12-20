# Neon blind review — t-rex page child B5, rev 1 (2026-12-19)

Reviewer: `gemini-4-neon-medium`, dispatch `review-trex-page-b5-neon`, read only. Verdict: NOT READY. Summary by Claude; every finding was taken in rev 2.

| # | Severity | Finding | Rev 2 |
|---|---|---|---|
| 1 | blocking | The shared parser gives nothing for closed bugs, so "resolved" needed copied rules | `parse_bug` |
| 2 | blocking | Unreadable ledger described in two ways | `events=None`; `resolved_read` |
| 3 | blocking | `open_build_tasks` does not know `close` | Own selection with the rules of `_read_ledger`; B5-j |
| 4 | blocking | Two tests copy a fixed list of files; wrong doc path | Files table |
| 5 | blocking | The test for "no new process" could not see one | `subprocess` blocked |
| 6-8 | should, nit | Edge cases of `resolved`, missing reader, Python 3.9 | In the text |

Confirmed: the ledger holds what is needed; `fix_states` is a safe change for the session start and Slack; reading about 1,500 bug files takes about 0.1 s.
