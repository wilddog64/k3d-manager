# Failed CI logs through `gh` (2026-12-19)

Claude, m4, `gh` 2.107.0, read only, 10 failed jobs of 8 runs of this public repo (2026-12-11 to 2026-12-17). The three files hold the lines around the failure only, after `scrub_credentials`; line ends and colour codes are as received. The byte order mark at the start of each file was removed, because the repo's hidden-text check refuses it; tests put it back at run time.

- `gh api repos/{owner}/{repo}/actions/jobs/<id>/logs` works with the check-run id: for GitHub Actions the job id **is** the check-run id (153968681028).
- **`gh` refuses the answer when it holds terminal escape sequences** ("pass --allow-escape-sequences to output it anyway"). Every log of ours does. With the flag it works.
- 50 to 207 KB and 536 to 2,234 lines per log; 0.9 to 1.2 s to fetch; scrubbing the whole text 0.01 to 0.04 s.
- Each line starts with a time stamp (`2026-12-17T01:43:10.1234567Z `); the first line has a byte order mark.
- Exactly one `##[error]` line per log, always `Process completed with exit code N`. It never names the cause.
- What names it:

| Kind | Jobs | Lines |
|---|---|---|
| bats | 6 | `not ok N <name>`, then `# (in test file …, line N)` and `#   `<command>' failed` |
| pytest | 2 | `E   <assertion>` and, in the summary, `FAILED <file>::<test> - <reason>` |
| before the tests | 2 | neither; the lines right before `##[error]` (here `E: Failed to fetch https://packages.microsoft.com/… 403`) |

- The annotations of a check run only repeat `Process completed with exit code N`.
