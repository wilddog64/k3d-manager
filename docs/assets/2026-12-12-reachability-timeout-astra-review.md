## Verdict — NOT READY

The proposed parallel probe finishes within the timeout on both Bash versions, and all six specified mutants fail as expected. Two correctness issues remain.

### BLOCKING

**1. A failed transfer can count as healthy.**  
Fix spec lines 84–85, 278–280.

The proposed `|| true` discards curl’s exit status. A transfer that receives HTTP 200 and subsequently times out is counted as successful, violating N2.

I reproduced this with a stub that prints `200` and exits 28 on both shells.

```text
Pre-fix     edge-down  ok=0/5  codes=200000  rc=2
Proposed    ok         ok=5/5  codes=200     rc=0
Corrected   edge-down  ok=0/5  codes=000     rc=2
```

Move failure handling outside the command substitution.

```bash
code="$(curl -s --max-time 3 -o /dev/null -w '%{http_code}' -- "https://$2/" 2>/dev/null)" || code=000
[[ "${code}" =~ ^[0-9]{3}$ ]] || code=000
```

I verified this correction with successful and failed transfers on both shells. Add the partial-transfer case to test 4.

**2. Missing worker results can manufacture an outage.**  
Fix spec lines 89–104, 116–122.

The parent never verifies that every worker returned exactly one result. Process substitution hides producer failure from the reading loop.

Simulating a worker that never starts produced this result on both shells.

```json
{"verdict":"edge-down","samples":5,"min_ok":3,"hosts":[{"host":"a.test","ok":0,"total":5,"codes":[],"healthy":false}]}
```

Exit status was 2. No request occurred.

Validate one unique, in-range result per host per round. Reject incomplete rounds with exit 3 so Hermes records `unknown`. Add missing-worker and duplicate-index tests.

### SHOULD

**3. The timing and sensor guarantees overstate the evidence.**  
Fix spec lines 22–25, 122, 273, 287–288. `scripts/lib/hermes/sensors.py:395–398,535–555`.

- The checked-in configuration contains nine entries and seven distinct hosts. The current serial budget is approximately 113 seconds.
- The 23-second estimate excludes process startup and scheduling overhead. It cannot be guaranteed for arbitrary host counts.
- Hermes reports `healthy` on the first two consecutive failed observations and `degraded` on the third.

Scope M1 to the tested host count and distinguish the probe verdict from the debounced sensor status.

**4. The concurrency test misses serialization after round one.**  
Fix spec lines 165–187.

I introduced an additional mutant that parallelizes only the first round. All five tests passed on both shells. With nine hanging hosts, that implementation would take approximately 119 seconds.

Run the concurrency barrier across all five rounds. Use explicit synchronization for reverse-order delivery instead of relying solely on 0.3-second scheduling gaps.

**5. The proposed fixture lacks the required stub provenance and target assertion.**  
Fix spec lines 138–155.

Record the captured curl behavior beside the stub and assert that `curl` and `sleep` resolve to the scratch shims before invoking the probe.

## Gate output

All modifications and experiments were confined to the scratch copy under `$TMPDIR`.

### Fixed BATS suites

Bash 5.3.20 and `/bin/bash` 3.2.57 produced identical passing results.

```text
1..6
ok 1 public-endpoint-probe lists each hostname once
ok 2 all hosts of a round are requested at the same time
ok 3 default time budget is five rounds of three seconds plus four pauses of two
ok 4 each result stays with its host when answers arrive in reverse order
ok 5 a failed or silent curl is one 000 and all hosts failing is edge-down
ok 6 three good answers out of five are healthy and two are not
rc=0
```

Six passed per shell, zero skipped.

### Pre-fix and mutant results

Actual failure summary from the TAP logs, using the five new tests’ numbering.

```text
/bin/bash pre red=1 red=4 rc=1
/bin/bash M1 red=1 rc=1
/bin/bash public-endpoint-probe rc=0
/bin/bash M2 red=2 rc=1
/bin/bash M3 red=1 red=2 red=3 red=4 red=5 rc=1
/bin/bash M4 red=4 rc=1
/bin/bash M5 red=3 red=4 red=5 rc=1
/bin/bash M6 red=2 rc=1
/opt/homebrew/bin/bash pre red=1 red=4 rc=1
/opt/homebrew/bin/bash M1 red=1 rc=1
/opt/homebrew/bin/bash public-endpoint-probe rc=0
/opt/homebrew/bin/bash M2 red=2 rc=1
/opt/homebrew/bin/bash M3 red=1 red=2 red=3 red=4 red=5 rc=1
/opt/homebrew/bin/bash M4 red=4 rc=1
/opt/homebrew/bin/bash M5 red=3 red=4 red=5 rc=1
/opt/homebrew/bin/bash M6 red=2 rc=1
```

Every specified failure matched the spec. N3 remains green on the pre-fix implementation, as the spec states.

### Timed outage simulation

Stub curl waited three seconds and exited 28. The sleep shim preserved the actual two-second pauses. The final list shows the real sensor’s status when given the same result for three consecutive observations.

```text
/bin/bash 23.21 2 edge-down 7 True ['healthy', 'healthy', 'degraded']
bash 23.21 2 edge-down 7 True ['healthy', 'healthy', 'degraded']
/bin/bash 23.23 2 edge-down 9 True ['healthy', 'healthy', 'degraded']
bash 23.24 2 edge-down 9 True ['healthy', 'healthy', 'degraded']
```

`True` confirms every host recorded exactly five `000` codes.

### ShellCheck, LF and audit

```text
shellcheck=0
bats-shellcheck=0
bin/public-endpoint-probe LF True
scripts/tests/bin/public_endpoint_probe_hosts.bats LF True
scripts/tests/bin/public_endpoint_probe_parallel.bats LF True
audit=0
```

The audit examined the unchanged Git index.

### Focused pytest

The default Python lacked pytest.

```text
/opt/homebrew/opt/python@3.15/bin/python3.15: No module named pytest
```

Rerunning with the installed Python 3.13.6 environment succeeded.

```text
.......                                                                  [100%]Hermes hermetic guard hits: 0

7 passed, 485 deselected in 1.25s
```

### Broader gates

`make test` and `make test-pytest` were not run. Their fixture suites invoke the explicitly prohibited Git commands, including `scripts/tests/lib/fast_gate.bats:18–19` and `scripts/tests/bin/test_check_bug_status.py:43–44`.

No live or network checks were performed.

## Checked and found sound

- Normal background execution, process substitution, `set -e`, and result collection worked under both shells.
- Reverse-order responses retained their host association and configuration order.
- The dedicated hostname test correctly handles unordered calls after sorting.
- No additional consumer requiring invocation order or `000000` was identified.
- The simulated simultaneous timeouts completed comfortably inside the 60-second runner limit.

I would cut the unconditional “any number of hosts” guarantee and the implication that one failed probe immediately produces a degraded sensor. Concurrent-request behavior against the real edge remains unverified.

**Files changed in the working tree — none.** The dispatched review brief explicitly required read-only operation. `git status --short` was empty. No changes were staged, committed, or pushed.
