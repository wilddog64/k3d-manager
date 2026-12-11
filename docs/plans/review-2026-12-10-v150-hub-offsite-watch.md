# Blind review brief — hub off-host watch (v1.50.0, reliability track; power-loss layers 2-3)

**Status:** review brief, 2026-12-10
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.50.0`, read only
**Intent approved:** operator, 2026-12-10
**Intent approval words:** "please write a power-loss bug and have fable/neon reviewed. after that send me intents"
**Reviewer role:** blind, read-only; do not read other reviewers' output; change no files

## What to review

The parent `docs/plans/v1.50.0-hub-offsite-watch.md` and its children
`docs/plans/v1.50.0-hub-offsite-watch-a-hostinger.md` and
`docs/plans/v1.50.0-hub-offsite-watch-b-dangling-agent-guard.md`, against the code and files they name.

Check especially:
- Child a: whether the alert design actually catches the 2026-12-10 incident (hub dark 4.5 h; Hostinger secret store
  not ready from 15:26Z) and stays quiet for a short m5 restart or one flaky endpoint; PromQL correctness (`max(...) ==
  0`, `absent(...)`, `for` values); Alertmanager routing against `scripts/etc/prometheus/alertmanager.yaml.tmpl` (does
  the critical really reach `sms-critical`, can anything swallow it, is `cluster: hub` safe given Hostinger's external
  label `cluster: ubuntu-hostinger`); prometheus-operator Probe and PodMonitor field names and selectors; the
  blackbox chart values and pins; whether `bin/k3dm-hub-watch` can only ever touch the `ubuntu-hostinger` context;
  overlap or conflict with `docs/plans/v1.55.0-hostinger-offsite-hub-watch.md`; whether an ACG sandbox could ever pick
  this up.
- Child b: the checker's semantics (glob, `Program` vs `ProgramArguments`, executable check), the repo-sync metric (does
  it run only on the hub, does a checker failure stay harmless, does the Pushgateway PUT replace stale values), the
  machine-check change on Linux, and whether the rule fires within the claimed time.
- Both: whether each `must_not` is red on pre-fix code and on its named mutant, and every named test can fail; missing
  positive controls; tests that could touch the real machine, kubeconfig, Helm repo or `~/Library/LaunchAgents`;
  gaps in Files, Regression tests, Contract readers and What NOT to Do; anything the worker cannot do from the child
  spec alone; whether the evidence intents are honest and plain.
- The proof table in the parent: is any claimed external behaviour not actually proven by the capture shown?

## Output

Verdict per spec: READY / READY WITH FIXES / NEEDS REWORK, then numbered findings (BLOCKING / SHOULD / NIT) with
file:line evidence.

## Files

Read only: `docs/plans/v1.50.0-hub-offsite-watch.md`, `docs/plans/v1.50.0-hub-offsite-watch-a-hostinger.md`,
`docs/plans/v1.50.0-hub-offsite-watch-b-dangling-agent-guard.md`, the bug docs and incident note they link, and the files
they name.
