artifact: t-rex child B source proofs (no code changed)
environment: m4, operator account, 2026-12-18 17:58-18:10 PST; gh 2.107.0
command: read-only gh, git ls-remote, kubectl get over ssh, ledger reads
rc: 0 except where stated
---

# t-rex child B: which sources really answer

| Source | Result | Consequence |
|---|---|---|
| Failed CI lines: `gh run view <id> --log-failed` | PROVEN for k3d-manager 49952788761 (1036 lines, 2.4 s), tw-stock-demo 48380690485 (52 lines, 1.9 s), t-rex 48909206791 (365 lines, 1.0 s) | Usable. Fetch once per failed run and keep |
| Shape of those lines | `job<TAB>step<TAB>timestamp text`; the step can read `UNKNOWN STEP` (k3d-manager run) | Take the step name from `gh run view --json jobs`, never from the log |
| Lines that name the failure | pytest `FAILED ...`, `AssertionError`; cargo `... FAILED`, `panicked at`; always `##[error]Process completed with exit code N` | Choose the first kinds; the `##[error]` line alone says nothing |
| CI per repo: `repos/<r>/commits/<sha>/check-runs` | tw-stock-demo 1 success, t-rex 2 success, dirused 30 success, adversary-checks 0 checks | 0 checks is "no CI", never a pass |
| Which repository | hoverfocus: the clone's origin is a separate private repository; the public one in `projects.list` has only `main` and answers HTTP 422 for v0.0.4 and for its commit. Asked at the clone's origin: 1 checks: success | Version, commit and CI all come from the clone's own origin, not from the third field of `projects.list` |
| Version: `git ls-remote --heads --tags origin` | six repos, 0.4-1.0 s each | Usable |
| k3d-manager running commit | `deploy/hub` = 6a78b8db, 142 commits behind v1.51.0 | Usable; this is what was promoted, not proof that ArgoCD applied it |
| tw-stock-demo running commit | ConfigMap `demo-host-deploys` in `stock-demo` on kgi-vm, over ssh with the deployer identity: current 8d447de4, equal to the branch head; previous 1f736840 | Usable; written by the deploy itself |
| Codex tokens (`codex_usage`) | CUMULATIVE per session: 244 of 244 sessions with several rounds never go down | Count the difference to the round before; adding rounds counts twice |
| Luna today | added up: 0.87 million new input; by difference: 0.41 million, plus 0.13 million output | The plan's 74.6 million (with cache) was added up and is too high |
| agy answers | no `last-message.md`; the answer is the JSON key `response` in `agy.log` | Read it there |
| Limits | `five_hour` 16%, `seven_day` 10% in the status line cache | Usable |
| ArgoCD on the hub | NOT PROVEN. Hermes reads it with `argocd app list` through argocd.3ai-talk.org and a get-only account (`scripts/lib/hermes/sensors.py:464`). The Keychain item `k3dm-hermes-argocd-token` exists on m4 (presence check only); this shell has no Keychain access. ssh to m5 stopped at host key verification and was not forced | Deploy shows "unknown" until proven |

## Sources for the eight steps (B2), m4, 2026-12-18 about 20:50 PST, ledger of the last 14 days

| Step | Result | Consequence |
|---|---|---|
| All | `gate-status --json` needs `--slug`; 0.08 s per task | Choose the task from the ledger first, then one call; or read the ledger directly as B1 does |
| Plan, Approve | 187 build starts, 187 with a spec that can be read and has a Status line; 178 with `**Intent approved:**`, 9 with neither that nor `**Approval:**` | Usable; for the 9 Approve reads "no record", never done |
| Review | 146 review starts, all with a parent, but only 75 parents are exactly a build's slug (`trex-waiting-page-b1` against `trex-waiting-page-b1-luna`) | Match also `slug` = parent plus `-<suffix>`; otherwise "no record" |
| Code | 143 lands, all with a commit, all with the `offline_tested` mark | Usable |
| Deploy, Live | 20 of 143 landed tasks have a `deployed` mark, 69 `live_verified` | A missing mark means "not recorded", not failed |
| Trap | B1 itself: `independently_verified` is `pending` and `next_action` is `verify` although it is `live_verified`; a `verify` event is rarely written | Do not use `next_action` or that field |
| Before a dispatch | No ledger entry exists while a plan is only being written | Operator, 2026-12-19: a task appears when its first review or build starts |

## Rules checked on the real ledger (B2), m4, 2026-12-19 about 03:30 PST, last 30 days (read-only)

| Question | Result | Consequence |
|---|---|---|
| Where is a build's plan? | 422 of 422 builds, all six projects: in the k3d-manager repo, none in the project's own | Read it from the k3d-manager root |
| Is `spec` of a review the plan? | No, it is the review brief. 209 of 229 briefs name an existing plan; 20 name none that exists | Take the first plan named in the brief |
| Brief or `parent`, when they differ? | 97 reviews can be compared: 74 agree, 23 differ. In the 14 differing ones listed, the brief names the plan the review is about and `parent` an older or neighbouring build | The brief wins, `parent` is only the fallback |
| Is the landed commit in the project's clone? | Yes for the newest task of all six repos. Of 548 landed builds of 45 days 56 are not, mostly before `project` was recorded | A missing commit is `unknown` |
| Does `**Approval:**` mean approved to build? | No: many lines approve only writing or filing the plan | Only `**Intent approved:**` with a date counts |
| Time | 0.1 s to read the ledger and the briefs | No cache needed |
