# Blind review — node-tunnel fault drill, rev 1

| Spec | Verdict |
|---|---|
| Parent plan | **NOT READY** |
| Child A — script and tests | **NOT READY** |
| Child B — documentation | **READY WITH FIXES**, contingent on A |

The principal blocker is that the proposed guard does not cover the watchdog's own Docker operations. Several specified mutation tests also cannot detect their named regressions.

Line references below use **Parent**, **A**, and **B** for the three reviewed plan files.

## Child A — blocking findings

### 1. BLOCKING — The watchdog bypasses the container ownership guard

**Evidence:** A:91–97, 124–136, 259–260; `bin/k3dm-node-health-watch:12,63–72`.

The drill guards its own Docker calls. The independently running watchdog performs an unguarded `docker inspect` and subsequently executes `docker restart` or `docker start` by container name.

A container replaced between the drill's ownership check and the watchdog's recovery operation could receive the restart without passing the guard. The watchdog also prepends its own directories to `PATH`, so simply installing a Docker shim first on the caller's `PATH` would be insufficient.

Test 2 examines the drill's calls while replacing the watchdog with a stub. It cannot detect this gap.

**Fix:** Establish an enforceable ownership boundary for the watchdog's operations. Capture and verify immutable container identity, guard the recovery command through a trusted wrapper, and test replacement of the target after injection. If this requires changing the watchdog, resolve the conflict with A:209 and Parent:81–82 before dispatch.

### 2. BLOCKING — The regex mutation test contradicts the specified implementation

**Evidence:** A:107–111, 190, 263.

The extractor searches for the literal prefix `grep -Eq 'proxy error`. Test 27 replaces that prefix with `ZZZ-no-match-.*`.

I reproduced the specified extraction locally. The replacement fails pre-flight instead of reaching the fidelity gate.

Consequently, the prescribed implementation cannot satisfy test 27.

**Fix:** Use a replacement expression retaining the required prefix, such as `proxy error ZZZ-no-match-.*`, or specify an extractor that identifies the classifier independently of the expression's contents.

### 3. BLOCKING — Several named mutants survive their designated tests

**Evidence:** A:161, 166–167, 180–185, 263–266.

| Mutant | Named test | Problem |
|---|---:|---|
| M-m | 18 | The early-restart fixture lacks the remaining counts and recovery. Independent assertions still reject it. |
| M-o | 22 | The fixture omits the required successful recovery line. Ignoring `did not recover` still fails the positive recovery assertion. |
| M-r | 17 | The slow fixture lacks restart and recovery. Removing the forbidden-line check still produces FAIL. |
| M-v | 3 | The foreign-label scenario occurs after successful creation. Removing the `created` check does not change the expected deletion. |

**Fix:** Construct otherwise-passing fixtures with exactly one violation. For M-m, place the restart before count six while retaining all counts and recovery. For M-o, include both recovery messages. For M-r, insert the advisory into a complete passing sequence. Remove test 3 from M-v's mapping and add a failed-create scenario.

The claimed pre-fix result also needs correction. Before implementation, the new test file is absent. Specify installation of the tests alone into a pre-fix scratch tree before claiming 31 red tests.

### 4. BLOCKING — The healthy negative control can pass without a functioning watchdog

**Evidence:** A:103, 127–133, 155–161, 188; `bin/k3dm-node-health-watch:90–130`.

An empty or missing log does not establish that the watchdog started, remained alive, or performed three successful ticks. A child that immediately exits satisfies the specified silence condition.

The no-op sleep stub also permits the parent to inspect the log or kill the background process before the stub has initialized. The `double` scenario has a related race if the parent sees `recovered` before the second restart is written.

**Fix:** Require positive evidence of startup and healthy probes, check child liveness, synchronize the test fixture deterministically, and stop and reap the child before validating the final event sequence. Add an immediately exiting watchdog mutant and a delayed second-restart scenario.

### 5. BLOCKING — Cleanup and stale-cluster checks do not establish ownership or successful deletion

**Evidence:** A:61–63, 87–97, 101, 187, 256, 265–266.

The stale check does not distinguish a confirmed absent cluster from a failed listing or malformed response. The cleanup contract then relies on a Boolean indicating that creation previously succeeded. It does not establish that the currently named cluster is still the one created by this run.

Deletion failure, partial creation, concurrent invocations and interruption during creation have no defined outcomes. A recorded delete call alone cannot prove M3.

**Fix:** Fail closed on listing or parsing errors, serialize drill runs, retain creation identity, verify ownership before deletion, and define a cleanup failure result that prevents PASS. Add tests for failed listing, failed creation, failed deletion and replacement before cleanup.

### 6. BLOCKING — The fixture records the entire inherited environment

**Evidence:** A:161, 169–170, 238; proof:1–3.

The watchdog stub dumps `env` into `watch.env`. That can persist unrelated credentials inherited from the worker environment. The spec correctly prohibits raw Docker and k3d inventories because of their secret content, but leaves this separate disclosure path open.

The retained drill directory also contains a generated kubeconfig, including credentials, even when the operator only needs diagnostic logs.

**Fix:** Record only the named environment variables and presence indicators required by tests 6–8. Remove the generated kubeconfig during normal cleanup, preserve it only when explicitly justified for a kept cluster, and specify restrictive permissions.

### 7. BLOCKING — IPv4 validation does not satisfy N4

**Evidence:** A:104, 174, 268–269.

The proposed expression accepts `999.999.999.999`. I confirmed that behavior locally. The existing malicious-string and empty-string cases do not cover invalid octets.

**Fix:** Validate four decimal octets individually in the range 0–255 before invoking Docker. Add out-of-range and malformed-address cases, with a valid-address positive control.

## Child A — additional findings

### SHOULD — Resolve the external-command rule before dispatch

**Evidence:** Parent:29–31, 69; A:44, 227; `bin/dr-drill:34,83`; `scripts/lib/providers/k3d.sh:27,35`.

The repository instructions require external commands through `_run_command`. The parent leaves this open while A explicitly prohibits that implementation approach. The existing DR drill sources `system.sh` and wraps its kubectl operations.

**Fix:** Resolve the command-routing decision in the approved spec. A dispatched worker should not have to decide which instruction to violate.

### SHOULD — Environment isolation and evidence claims are broader than the tests

**Evidence:** A:57–59, 127–136, 169–171, 278–288.

The child inherits Docker endpoint and configuration selection, among other environment settings. Test 6 exercises selected watchdog and Kubernetes variables only. E3 compares current-context names, which cannot establish that the complete kubeconfig remained unchanged.

**Fix:** Define the supported Docker endpoint explicitly, verify it consistently, document the inherited variables, and compare kubeconfig integrity without displaying its contents. Limit E3's claim to the observations actually collected.

### SHOULD — Make error paths and timing explicit

**Evidence:** A:77–80, 101–121, 158–161, 175.

The timeout covers counted sleeps only. Some node queries have no specified request timeout, and phase 7 has no explicit remaining-budget behavior. Several command failures can terminate a strict-mode script without the promised final result. Test 12 also requires a baseline failure mode that the fixture contract does not define.

**Fix:** Specify bounded requests, phase-7 behavior, failure handling for creation, kubeconfig retrieval and inspection, and an explicit baseline-failure stub mode. Require successful nonempty `StartedAt` captures on both sides of recovery.

### SHOULD — Reconcile the proof inventory and remaining external assumptions

**Evidence:** A:24–38, 207; `docs/assets/2026-12-12-node-tunnel-drill-proof.txt:1–32`; `docs/process/rules.md:23–30`.

P1–P3 are already filed. The draft still describes them as entirely outstanding.

The capture establishes flag availability, JSON structure, image identity, labels and container naming. It does not demonstrate:

- P4, availability of the required iptables operation.
- P5, the deployed agent's actual kubelet dialing path.
- P6, disappearance of the injected rule on restart.
- Successful creation with the complete proposed argument combination and isolated kubeconfig behavior.

E2 also claims to reproduce the way a sleeping laptop breaks its connection. Matching an error signature establishes observational similarity, without establishing identical causation.

**Fix:** Update the proof statuses, resolve the outstanding dependencies under the repository's external-proof rule, and narrow E2's intent to the observed failure signature and recovery sequence.

### NIT — Correct source references and reader inventory

**Evidence:** A:15, 37, 158, 161, 215–220.

- The captured 502 is at `scripts/tests/bin/node_health_watch.bats:38`, not line 28.
- `_log` is at `bin/k3dm-node-health-watch:28`, not line 23.
- The cluster template reader is `scripts/lib/providers/k3d.sh:132`.
- The launchd installation path is `Makefile:840–852`.
- `KEEP_LOCAL` exists at `Makefile:35`; I found no existing standalone `KEEP` target variable.

## Child B — findings

### BLOCKING before publication — REFUSED and timeout descriptions are inaccurate

**Evidence:** B:29–32; A:77–80, 91–97, 104, 166.

B says REFUSED means nothing was created. Test 3 explicitly requires refusal after creation followed by deletion. With `KEEP=1`, the refused cluster may remain.

B also describes the timeout as bounding the run, although A counts only sleeps.

**Fix:** Distinguish pre-flight refusal from post-creation guard refusal. Explain the cleanup and KEEP consequences and describe the timeout as a sleep budget. Remove unconditional isolation guarantees until A's ownership gap is closed.

### SHOULD — Correct the no-live-result check and its positive control

**Evidence:** B:53, 99–101, 112–113.

The proposed expression does not match the standalone word `PASS`. I confirmed its positive control returns zero. The check also omits the changelog and misses ordinary claims such as “the drill ran successfully.”

**Fix:** Apply the check to additions in all three files. Use an example containing a prohibited phrase as its positive control, separately verify the permitted result label, and require review of the added prose.

### SHOULD — Strengthen the documentation contract checks

**Evidence:** B:38, 47–52, 93–107; `scripts/check-bug-status.py:49–55`.

The heading check does not establish that the required links exist. The header-diff expression checks bold lines only and can miss changes to related metadata or other existing content. The status hook specifically exempts an unchanged parsed Status value.

**Fix:** Verify the original bug document remains an exact prefix of the updated document, check both required link destinations explicitly, and retain the link checker for path and anchor validation.

## What checked out

- The production watchdog uses the stated tunnel regex, threshold of six, failure threshold of five, cooldown of 300 seconds and health timeout of 15 seconds.
- The existing watchdog suite contains 11 tests.
- The captured 502 matches the watchdog's classifier.
- The proposed image matches `scripts/etc/cluster.yaml.tmpl:7` and the filed Docker capture.
- P1 confirms all listed create flags. P2 confirms the cluster-name field. P3 confirms the label and naming convention.
- The proposed Makefile insertion locations exist, and the drill target and cluster name have no existing matches in the searched code.
- `make test-bin` runs the bin tests through the tripwire. `make test` does not cover those suites.
- Both child Acceptance YAML blocks parse successfully.
- The howto and changelog insertion points exist. The bug document retains its existing `IMPLEMENTED` status.
- The parent correctly identifies the watchdog's misleading restart threshold message at `bin/k3dm-node-health-watch:71`.

## Gate output

The review brief's **Rules** section specifies read-only restrictions and contains no executable gate commands. I ran the applicable read-only checks. I did not execute the implementation suites, mutation edits, cluster operations or repository-wide gates that would conflict with the blind review restrictions.

**Acceptance YAML parsing**

```text
docs/plans/v1.50.0-node-tunnel-fault-drill-child-a-script.md ['must', 'must_not', 'evidence', 'interface']
docs/plans/v1.50.0-node-tunnel-fault-drill-child-b-docs.md ['must', 'must_not', 'evidence', 'interface']
```

**Child B pre-fix checks**

```text
Proving the tunnel restart 0
make drill-node-tunnel 0
DRILL PASS 0
DRILL INCONCLUSIVE 0
DRILL REFUSED 0
DRILL FAIL 0
```

```text
0
0
```

The last two counts are the bug's `## Fault drill` heading and the changelog's `drill-node-tunnel` occurrence, respectively. All are red as expected before implementation.

**Targeted documentation and bug-status checks**

```text
check-doc-links: 3 file(s) OK
links rc=0
status rc=0
```

**Regex extraction reproduction**

```text
bin/k3dm-node-health-watch 0 proxy error from .* while dialing .*:10250, code 502
ZZZ-no-match-.* 2
```

**IPv4 validation reproduction**

```text
999.999.999.999 matches
```

**Child B check 7 proposed positive control**

```text
0
```

**Existing watchdog test count**

```text
11
```

**Existing drill-name search**

```text
No existing drill name or target
```

**`git diff --stat`**

```text
```

No diff output.

**Skipped under the review brief's read-only rules:** `make test`, `make test-pytest`, `_agent_audit`, repository-wide documentation checks, implementation mutation runs and live verification. No touched shell files required ShellCheck.

## Changed files

**None.** The requested spec is a blind, read-only review brief. No implementation files, documentation, Git metadata or memory-bank files were modified.