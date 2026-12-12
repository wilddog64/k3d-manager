# Blind review: plan 3 node-tunnel fault drill, rev 1 (parent + children A, B)

Reviewer: Fable. Read-only; no files edited, no network, no cluster, no Keychain. Local experiments only (bash 3.2 and 5.3 on the regex extraction).

## Verdicts

- **Child A (script, Makefile, tests): NOT READY.** Four blocking items, all spec edits; the design itself is sound.
- **Child B (docs): READY WITH FIXES.**
- **Parent:** not dispatched; open questions 1-4 are still unanswered, and question 2 (which machine) feeds A's E3 and proof P1.

## Child A

### BLOCKING

**A-B1. Three named mutants survive their named test, because the stub scenarios are incomplete and tests 17, 18 and 22 assert only `exit 1`.**
- Evidence: scenarios at `child-a-script.md:161`, tests at `:180`, `:181`, `:185`, mutant claims at `:263`.
- `early` is "three counts then `restarting`", with no `recovered` line. The drill then times out and FAILs whether or not the six-count check exists, so M-m is not red on 18.
- `slow` is "six counts then slow/unreachable", with no `restarting` line. The assertion "no slow line between first count and restarting" (`:119`) is never exercised, so M-r is not red on 17.
- `norecover` is ambiguous on whether `did not recover` replaces `recovered`. If it replaces it, M-o still exits 1 through the timeout, so it is not red on 22.
- Fix: make each scenario a full pass log (touching `restarted`) with exactly one defect:
  - `early`: counts 1-3, `restarting`, `recovered`.
  - `slow`: counts 1-6 with one slow/unreachable line inside, then `restarting`, `recovered`.
  - `norecover`: the full pass log plus one `did not recover within 100s` line.
- Also make tests 17-20, 22 and 23 assert the `DRILL FAIL: <reason>` text, with one fixed reason string per assertion listed in the spec.

**A-B2. Test 5 breaks on CI and lets real Docker calls past the tripwire.**
- Evidence: `child-a-script.md:168` builds PATH as "stub dir without docker plus `/usr/bin:/bin`".
- CI runs the bats suites on `ubuntu-24.04` (`.github/workflows/ci.yml:157,209`, `make test-shard`), where `docker` is `/usr/bin/docker`.
- `command -v docker` therefore succeeds, the drill is not refused, and the tripwire shim dir is no longer on PATH (`scripts/tests/tripwire.sh:98`).
- Fix: build the test PATH from a private directory of symlinks to only the tools the drill needs (`bash`, `env`, `grep`, `mktemp`, `rm`, `cat`, `tail`, `date`, `jq`, stub `sleep`), never `/usr/bin`. Assert `! command -v docker` in the fixture first.

**A-B3. Proof P5 (the fault theory) should block dispatch; from memory, the rule as written probably misses the dial.**
- Evidence: `child-a-script.md:34` marks P5 "OWED, does not block"; the rule is at `:104` and parent `:55-58`.
- My recollection of upstream k3s `pkg/daemons/control/tunnel.go` (`dialBackend`), not verified here because the network is off: for the kubelet port with a tunnel session, the server asks the agent to dial `127.0.0.1:<port>`, not the InternalIP. The apiserver's error still quotes the InternalIP.
- If that holds at `v1.32.0+k3s1`, `-d <InternalIP> --dport 10250` on OUTPUT never matches and every live run ends INCONCLUSIVE.
- I also recall a direct-dial fallback from the server to `<InternalIP>:10250` when the tunnel is absent or fails. That path crosses the agent's INPUT chain, so an OUTPUT-only rule would leave healthz `ok`.
- The fidelity gate keeps a wrong theory safe, but the only live evidence (E2) would be wasted on the operator's time.
- Fix: capture `dialBackend` and the agent's `authorized` function at the tag before dispatch, then set the rule(s) from it. The likely shape is REJECT on OUTPUT to both `127.0.0.1` and the InternalIP on 10250, plus INPUT on 10250 from the server if the fallback exists. Update tests 1 and 2 to match.

**A-B4. The spec is out of step with the filed proof.**
- Evidence: `child-a-script.md:3`, `:24`, `:30-32` and `:207` still say "nothing is captured yet", P1-P3 "OWED, blocks dispatch", and "path written when filed". `docs/assets/2026-12-12-node-tunnel-drill-proof.txt:1-32` exists with P1-P3.
- A worker told "must not guess their shapes" and "OWED" has contradictory instructions.
- Fix: mark P1-P3 FILED with host, date and version (m5-air.local, 2026-12-12, k3d v5.9.0, docker 29.8.2) and update the Status line.
- P1 was captured on the hub, while `:30` says "the machine that will run the drill". Parent open question 2 is unanswered; re-capture `k3d version` on the chosen machine if it is not m5.
- P3 does not show the literal `-f '{{ index .Config.Labels "k3d.cluster" }}'` output, only `label.k3d.cluster=k3d-cluster`. State in the spec that the stub prints the bare value.

### SHOULD

**A-S1. A crash under `set -e` looks like a watchdog FAIL.**
- Evidence: `child-a-script.md:61-63`, `:101`.
- A failed `k3d cluster create`, `k3d kubeconfig get`, `wait` on the killed child (rc 143) or a non-zero `$(kubectl …)` exits with no result line and usually rc 1.
- Fix: have the EXIT trap print `DRILL INCONCLUSIVE: internal error (rc N)` and exit 3 when no result was printed. Specify the phase 1 failure results (`could not create the drill cluster`, `could not read kubeconfig`) and add a test for each.

**A-S2. The stub watchdog dumps the whole `env` to `watch.env`.**
- Evidence: `child-a-script.md:161`.
- On the operator's machine and in CI that file holds every exported token, and a failing grep assertion can print it into bats output and the verifier's context.
- Fix: dump only `env | grep -E '^(K3DM_|KUBECONFIG=|DOCKER_BIN=|CLUSTER=|NAME=|CONTEXT=)'`. Tests 6 and 7 need nothing else.

**A-S3. The throwaway cluster's API port is published on all interfaces.**
- Evidence: the create argv at `child-a-script.md:101` has no `--api-port`. The hub template pins `hostIP: "127.0.0.1"` (`scripts/etc/cluster.yaml.tmpl:9`).
- k3d's default is `0.0.0.0` on a random port, so the API is reachable from the LAN for the run, or indefinitely with `KEEP=1`.
- Fix: add `--api-port 127.0.0.1:<port>`, capture the flag's form in P1, and assert it in test 2.

**A-S4. "Started exactly once" cannot be read from a PID file that is overwritten.**
- Evidence: tests 13, 14 and 25 (`:176-177`, `:188`) against the stub contract at `:161`.
- Fix: the stub appends one line per start to `watch.starts`. Test 25 checks every PID, and teardown kills any leftover so a mutant run does not hang bats for 300 s on the inherited fd 3.

**A-S5. Undefined test knobs and one ambiguous default.**
- Test 12 (`:175`) needs a "healthz never ok before injection" knob that the kubectl stub contract (`:158`) does not define. Name one, for example `STUB_HEALTHZ_BEFORE=timeout`.
- `noisy` does not say what it writes after injection.
- Test 9 (`:172`) refuses an empty `K3DM_DRILL_TIMEOUT`, which requires `${K3DM_DRILL_TIMEOUT-600}`. I confirmed that `:-` turns an empty value into 600 on both bash versions. State that at `:58`.

**A-S6. Tests leak temp directories into the real `$TMPDIR`.**
- Evidence: "the temp dir is always kept" (`:75`) across 31 tests and the mutant runs.
- Fix: the fixture sets and asserts `TMPDIR="$BATS_TEST_TMPDIR/tmp"`, which `mktemp -d` honours. Test 8 then asserts "under `$TMPDIR` and not under `$HOME`".
- Also set `umask 077` before writing the kubeconfig: it holds a client key and survives with `KEEP=1`.

**A-S7. Two mutant claims are wrong on "exactly the named test".**
- Evidence: `child-a-script.md:266`.
- M-v (delete without the created flag) is not red on test 3, where the cluster was created and one delete is expected. It is red on 4, and on 5 and 9 ("no `k3d` call").
- M-s is also red on 16, not only 24.
- Fix: correct the list, or add an explicit "no `cluster delete`" assertion to test 28 and name it.

**A-S8. E2 and E3 claim more than they show.**
- Evidence: `child-a-script.md:279-288`.
- E2 `proves: [M1, M2, M3]`, but one live run shows one outcome. It cannot prove the INCONCLUSIVE paths (M2) or the stale-cluster clause of M3. Narrow it to M1 plus "deleted afterwards", and drop the INCONCLUSIVE sentence from the intent or reword it as "if".
- E3 is "read-only on the hub". If the drill runs on another machine, the kubeconfig and current-context check must be on the machine that ran it. Say so, pending open question 2.

**A-S9. Two false-FAIL paths blame the watchdog for correct behaviour.**
- Evidence: `child-a-script.md:103`, `:116-119`.
- One legitimate slow/unreachable tick in the streak (the watchdog correctly resets and recounts), or one advisory line in the negative control on a fresh cluster, gives `DRILL FAIL`. That contradicts M2.
- Fix: classify "streak interrupted, then a correct 1..6 and restart" and "advisory slow line during the negative control" as INCONCLUSIVE (fault or cluster unstable). Keep FAIL for a restart without six consecutive counts.

**A-S10. kubectl calls outside healthz have no `--request-timeout`.**
- Evidence: `child-a-script.md:102`, `:104`; the budget counts only sleep seconds (`:80`).
- A hung API call is unbounded. Add `--request-timeout=5s`, as the watchdog does at `bin/k3dm-node-health-watch:49`.
- Also specify what happens when the budget is exhausted in phase 7's final healthz loop.

### NIT

- Contract readers cites `node_health_watch.bats:66,126,143,162` for the log lines (`child-a-script.md:215`). Lines 126 and 162 assert `recovery cooldown active` and `API server unreachable`, not the listed lines.
- A second `.PHONY` list also carries `dr-drill` (`Makefile:199`). The spec's choice of `:50` is fine; say "only :50" so the worker does not add both.
- Ctrl-C during `k3d cluster create` leaves a partial cluster with `created=0`. The stale-cluster refusal covers it on the next run; mention it in the header comment.
- P4 is a `docker exec` on a hub container. It is read-only in effect, but it is an exec on the live hub and needs the operator's OK.

### Checked and fine

- **Regex extraction** (`:107-111`): returns `proxy error from .* while dialing .*:10250, code 502` under `/bin/bash` 3.2.57 and bash 5.3, and matches the captured text at `node_health_watch.bats:28`. Exactly one matching line exists in the watchdog (`bin/k3dm-node-health-watch:35`).
- **Watchdog environment**: every variable it reads (`bin/k3dm-node-health-watch:14-24,72`) is either set or removed by the launch line (`:127-132`). `$!` is the watchdog itself, because `env` execs.
- **Watchdog line references**: log lines at :71, :75, :83, :99, :107, :117 and the loop at :125-130 match. The bats file has 11 tests.
- **Readers and writers**: the plist template sets only ENABLED and CONTEXT (`:14,16`) and logs at `:26,28`. No other reader of "kubelet tunnel dead" exists in `scripts` or `bin`.
- **Names**: `KEEP` is unused in the Makefile (only `KEEP_LOCAL`). `k3dm-drill` appears nowhere outside docs.
- **Image pin**: `scripts/etc/cluster.yaml.tmpl:7` matches.
- **Proof file**: prints no secret values; keys and names only.
- **P1 flags**: all present in the capture; both kubeconfig flags default to true and the spec passes `=false`.
- **P2**: the jq expression is right for the captured shape.
- **Guard and identity**: fixed names, no override. Mutants M-a to M-l, M-n, M-p, M-q, M-t, M-u, M-w to M-aa look red on their named tests as written.

## Child B

### SHOULD

**B-S1. The changelog line claims proof before any live run.**
- Evidence: `child-b-docs.md:42` suggests "a fault drill that **proves** the node watchdog restarts…". B is dispatched after A lands, not after E2, and the fault theory is unproven (A-B3).
- This is close to B's own N1, and check 7's grep (`:53`) does not catch "proves".
- Fix: word it "exercises" or "to prove", or hold B's landing until E2 passes. The same applies to "about three to four minutes" (`:30`): either mark it as an estimate or fill it from E2.

**B-S2. Checks 4, 5 and 7 are not runnable as written by the verifier.**
- Evidence: `child-b-docs.md:50-53`.
- Check 7's target is "<the added paragraph and section>". Make it a command: `git diff -U0 -- <3 files> | grep '^+' | grep -ciE '…'`.
- Checks 4 and 5 use a bare `git diff`, which is empty after the coordinator commits. State the base (`git diff <base>..`), or that they run before commit.

**B-S3. B depends on A's interface, which this review changes.**
- Evidence: `child-b-docs.md:31`, `:69`.
- A-S1 adds result reasons and A-S9 moves two outcomes to INCONCLUSIVE. Line 69 handles that ("the docs follow the script").
- Fix: re-check the meanings of FAIL and INCONCLUSIVE in item 1 after A is revised.

### NIT

- Check 4's pattern `^[-+]\*\*` also goes red if the new section's own text starts a line with bold. Tell the worker not to start a line with `**` in that section.

### Checked and fine

- `docs/howto/launchd-daemons.md:178-185` matches the cited section and its end.
- The bug doc's Status starts `IMPLEMENTED`, and `scripts/check-bug-status.py:52-55` skips an unchanged Status, so "do not touch the header" is the right rule.
- The bug doc's last heading is `## Reclassified 2026-10-15` (`:287`).
- `CHANGELOG.md:3,10` matches.
- `scripts/check-doc-links.py:153-155` accepts file arguments, and `make check-doc-links` is at `Makefile:1708`.
- Mutants M-a to M-d map to checks 7, 4, 4 and 6.

## Parent

- Lines 67-76 match the code. The cosmetic "after 5 consecutive kubelet-proxy failures" message on the tunnel path is real (`bin/k3dm-node-health-watch:71`).
- The fault paragraph (`:55-63`) should carry the A-B3 caveat once P5 is captured.
- Open question 2 should be answered before the intents go out, because E3 and P1 depend on it. Running on m5 also puts a second cluster on the hub's Docker VM.
