# The M2 tries planted faults for security-checks too

**Status:** DRAFT rev 2, 2027-01-02 (Claude), with the answer of the security lead of the same day. Not reviewed, no release yet: v1.53.0 is full (5 of 5)
**Belongs here:** it changes only the remote test runner of k3d-manager
**Asked by:** operator, 2027-01-02: "let's do first step and plan for 2. let's 4.8 know what he can do"
**Approval:** pending. The operator must say yes to one thing by name: the restricted key of the test runner may carry the code of a second, private project (asked for by the security lead)
**Intent approved:** pending
**Security review:** the security lead reads this plan and the change; it widens what a restricted key can start
**Second step:** [`worker-on-the-m2.md`](worker-on-the-m2.md)

## Today

`make remote-test` sends one commit of k3d-manager to the M2, which runs the named test files in a sealed container (`docs/howto/remote-test.md`). Three places know only this repository:

| Place | What is fixed |
|---|---|
| `scripts/lib/remote_test/client.py`, `REPO` | the repository whose commit is packed |
| `scripts/lib/remote_test/protocol.py`, `FILE_RE` and `BATS_RE` | test files lie below `scripts/tests/` |
| `scripts/etc/remote-test/entry.py`, `FILE_PATTERN`, `BATS_PATTERN`, versions 1 to 3 | the same, checked again in the container |

`serve.py` on the M2 knows no repository: it hands the bytes to the container. It does not change.

## Change

1. `make remote-test PROJECT=security-checks FAULTS=<file.json> FILES="tests/test_scope.py"`. For this project `FAULTS` is needed: the security lead tries each planted fault by hand today, and that takes the time; whole test runs need about 40 seconds in raptor and stay there. Without `PROJECT`: k3d-manager, as today.
2. A closed list in the code, `projects.py`: name, folder below the operator's personal repositories, form of a test file, languages. First entries: k3d-manager and security-checks (`tests/test_*.py`, Python only). A name that is not on it is an error. No path comes from the command line.
3. A job for another project has version 4 and carries the name. The container checks the files against the form of **that** project. Versions 1 to 3 stay as they are, so k3d-manager works before the image is built again.
4. **Only the verdict comes back** for a project other than k3d-manager: one fixed line for each fault, the control run, and the last line. Output of a test never leaves the container. Who wants to see why, runs that one fault on the M4 (`LOCAL=1`).
5. The fallback to the M4 stays, with the same guard. The list of files that run only on the M4 is kept for each project.
6. An old image on the M2 refuses version 4. The client says "build the image again there", as it does today for bats.

The commit must exist; what is not committed goes as `PATCH`, as today. The result never replaces the test run of raptor.

## The must points of the security lead, and where they stand

| Point | Today | In this plan |
|---|---|---|
| no network from the container | `--network none` in `serve.py` | stays, with a test |
| a credential that reads only this one repository | there is none: the M4 packs the commit and sends the bytes; the M2 fetches nothing and has no login | stays so; a test says that the M2 side calls neither git nor GitHub |
| a folder in memory, gone after the job | `--read-only`, `--tmpfs`, `--rm`, no log | stays, with a live look |
| nothing of the M2 in the container | no mount at all | stays, with a test that refuses every `-v` and `--mount` |
| only a bounded verdict comes back | the output of the tests comes back, at most 8 MiB | new, point 4 |

## To find out first

- Do the test files pass in this image, without the name and the hardware number of a Mac? The security lead expects that the offline tests replace both. Each file that does not pass goes on the list for the M4, with the reason.
- `ruff` and `gitleaks` are not in the image and are not needed: this is no gate. raptor stays the gate.
- A `--live` check never runs there: it needs the network, which is not there.

## Acceptance

```yaml
must:
  - planted faults of security-checks are tried on the M2; each is reported as caught or not, and the last line says where, which project and the result
  - a k3d-manager job works as before, also with the image of today
must_not:
  - a project that is not on the list, or a path outside of its test folder, is sent or run
  - a file of one project is accepted in a job of another
  - code of a private project stays on the M2 after the job, or reaches a network or a log
  - anything but fixed words, the names of the faults and numbers comes back for a private project
  - a folder of the M2 is visible in the container
  - the restricted key can start anything but this one program
evidence:
  - id: RP-E1
    kind: offline
    proves: all must and must_not with a stand-in for docker, each must_not red with a planted fault
    intent: The M2 accepts tests of the two named projects and of nothing else.
  - id: RP-E2
    kind: live
    proves: both must items with the real M2, and that no container and no file of the job is left there
    intent: Opus 4.8 tries planted faults of security-checks on the M2, and nothing of the code stays there.
interface:
  - make remote-test PROJECT=<name> FAULTS=<file.json> FILES="..."
  - job version 4
```

## For the operator

After the landing, on the M2: move the clone to the new commit and run `make remote-test-image`.
