# wcb-capture: root driver refuses c8 on OpenSSH 10.6, and c8 runs on with no root driver

**Status:** LANDED — 2026-12-18 (items 1 and 2; Claude fix, operator exception; items 3 to 5 OPEN for triage)
**Priority:** P1 (item 1 blocks c8, c9 and sitting 3; items 2 P2, 3 and 4 P3)
**Introduced by:** item 1: macOS 27.3 update (OpenSSH_10.6p1), 2026-12-17; items 2 to 4: pre-existing
**Should have been caught by:** item 1: none (an OS change after the capture the tests stub from); item 2: offline test (fixtures start with an empty root log and an unset root counter)
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-18
**Prior art:** docs/bugs/2026-12-17-wcb-capture-sitting-2026-12-17-collect-gap-and-c8-reload.md (exact `wcb-capture` slug glob) — different items (that fix is LANDED, its CF-E2 is this sitting); find-similar-docs unavailable (no embeddings credential in this shell)
**Approval:** operator 2026-12-18 ~09:45 PST, to "Do you want me to make the fix myself now (step 1), as a one-off exception to the rule that Luna makes fixes, so we can try again today?": "yes, please". Reason: the capture token expires 2026-12-23 and Codex quota is 1% until 2026-12-24.

## What happened

c8 sitting, m4-air, 2026-12-18 09:07–09:35 PST, kit at `68b39c03` (the CF-E2 live check of the c8 API-routes fix).

1. **Readback refuses on OpenSSH 10.6.** The root driver wrote the c8 `sshd_config`, ran `sshd -T`, and stopped with
   `driver refused: readback mismatch` (`rootd.py:290-291`), logged `exit error` at 09:28:47. On this Mac
   (macOS 27.3, `OpenSSH_10.6p1`) `sshd -T` omits `AuthorizedKeysFile` when it is `none`; `_readback` expected the line
   `authorizedkeysfile none` (`rootd.py:209`). Read-only proof on m4, 2026-12-18, a copy of the config with a scratch host key:
   line removed (default) → `AuthorizedKeysFile .ssh/authorized_keys .ssh/authorized_keys2`; explicit path → printed;
   `none` → no line. So on 10.6 a missing line can only mean `none`. Sitting 2 (12-17, before the update) passed.
2. **c8 ran two void runs with no root driver.** c8 waits for `up c8` in `root-steps.log` (`c8c9.py:258`), but
   `_wait_line` searched the whole file (`c8c9.py:437`), which held three `up c8` lines from 12-17. And `requests.submit`
   numbered from the highest file in `req/` (`requests.py:29`): the reboot cleared `/private/tmp` (`req/` restarted at
   0001) but the root counter in `/private/var/db/.../seq` stayed at 29, so the root driver skipped requests 0001–0005
   (`rootd.py:349`). Run 1 (09:16) had no root driver at all; every result was `void` ("connection refused" on
   127.0.0.1:42723). Workaround used live: a placeholder `req/0029-down`.
3. **Cleanup reporting (P3).** "Cleanup complete." is printed (`c8c9.py:397`) before the `finally` cleanup runs; the
   route cleanup's error is swallowed (`except BaseException`, `c8c9.py:419`), so run 1 printed `Cleanup complete.` then
   `H2 route` with no reason. The H2 route stayed at v11 (Access required; DNS record removed). The next run's
   leftover removal (`put_config`, same path) worked (v12). Cause of the cleanup failure unknown.
4. **Inputs (P3).** A zone id equal to the account id (`terms[0]`) is accepted (the operator pasted the account id still
   on the clipboard; every DNS call then 403 / 10000); `tunnelapi._request` drops the HTTP status from its error
   (`tunnelapi.py:78-79`) although CF-N3 allows it.
5. **Unexplained (P3).** Item 3's end-of-run route removal failure.

## Fix (items 1 and 2)

- `rootd._readback`: when the expected `authorizedkeysfile` is `none` and `sshd -T` printed no such line, treat it as
  `none`. Any printed value still has to match; a profile that expects a path (c7) still fails on a missing line.
- `c8c9`: record `root-steps.log`'s size before `requests.submit('up-c8')`; `_wait_line(path, needle, start, timeout)`
  searches only bytes after `start`.
- `requests.submit`: number above both the highest `req/` file and the root driver's counter (`<root>/seq`, read with
  `O_NOFOLLOW`; missing → 0; anything but 1–4 digits → refuse).

Tests (all named; the first six fail on `68b39c03`):
`test_rootd_readback_accepts_openssh_10_6_omitting_authorizedkeysfile_none` (real 10.6 capture
`scripts/tests/fixtures/sshd-T-openssh-10.6p1-c8.txt`), `test_rootd_readback_still_rejects_an_authorizedkeysfile_that_is_not_none`,
`test_requests_continue_after_the_root_drivers_sequence`, `test_requests_refuse_an_unreadable_root_sequence`,
`test_wait_line_ignores_a_matching_line_written_before_its_start`,
`test_c8_waits_for_up_c8_only_after_the_size_before_its_request`; controls green before and after:
`test_rootd_readback_missing_authorizedkeysfile_fails_when_a_path_is_expected`, `test_requests_without_a_root_sequence_start_at_one`.
Mutants, each caught by one test: offset taken after submit; absence accepted for every profile; a bad counter read as 0.

## Acceptance

```yaml
must:
  - id: RB-1
    text: On OpenSSH 10.6 the root driver accepts a c8 config whose sshd -T output omits AuthorizedKeysFile because it is none, and starts sshd.
  - id: RB-2
    text: c8 counts only an up c8 line written after its own request, and its request is numbered above the root driver's counter.
must_not:
  - id: RB-N1
    text: The readback accepts an AuthorizedKeysFile other than none, or a missing line for a profile that expects a path.
  - id: RB-N2
    text: c8 goes on after an up-c8 request the root driver skipped or never answered.
evidence:
  - id: RB-E1
    kind: offline
    proves: [RB-1, RB-2, RB-N1, RB-N2]
    intent: "Tests built from today's real OpenSSH 10.6 output show the root driver accepts the c8 setup again but still refuses any real key file, and that c8 only trusts an answer written after its own request."
    command: python3 -m pytest -q scripts/tests/bin/test_wcb_capture_root.py scripts/tests/bin/test_wcb_capture_c8probe.py
  - id: RB-E2
    kind: live
    proves: [RB-1, RB-2]
    intent: "In the retried sitting the root driver logs 'up c8' for c8's own request and port 42723 is listening before the first login."
    command: operator re-stages and runs c8; Claude reads root-steps.log after the request offset and lsof on 42723
```
