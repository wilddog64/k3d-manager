# Blind reviews of tw-stock-demo v0.0.21 child L (rev 1) and child M (rev 1)

**Reviewers:** Fable (both), Neon (L: run `review-tw-child-l-neon`; M: run `review-tw-child-m-neon`, pending at writing)
**Fold-in:** into L rev 2 and M rev 2 (Claude). L also needs the operator's answer on dashboard panels 3 and 5.

## Child L — Fable: not ready; Neon: not ready

| # | Sev | Finding (Fable unless noted; "both" = Neon independently) |
|---|---|---|
| B1 | blocker (both) | `parse.py:6-12` `roc_date` rejects two-digit ROC years: a live 1999-01 capture (`" 88/01/05"`, 21 rows) fails with "all 21 rows unreadable"; job stops at 2010-12 and retries 3 months nightly |
| B2 | blocker (both) | existing `tw-stock-taiex.json` panels 3 (:110) and 5 (:411) compute over all rows: 80 → 2510 cases, n=236 → 7291; panel 5 2.1 s on m4 at 7,292 rows vs 500m CPU and 30 s `grafana_ro` timeout. Operator/friend decision |
| B3 | blocker (both) | container handoff undefined: init-then-loader layout loses progress on deadline/failure |
| S1 | should (Neon: blocker) | `fetch.get_json` retries after 1 s (`fetch.py:7,17`), breaks the 3 s pace |
| S2 | should (Neon: blocker) | Job limits and hardening missing (`backoffLimit: 0`, restartPolicy Never, timeZone, securityContext, AppArmor patch, no collector label) |
| S3 | should (both) | failure/refusal/odd undefined; bad months block older ones |
| S4 | should (both) | fail closed on missing/malformed `have.csv`; row count unused; Taipei "last month" (Neon blocker) |
| S5 | should | partial months never repaired vs IH-1 |
| S6 | should (Neon: blocker) | restore must suspend/refuse/resume the new CronJob (`deploy.sh:132-152`) |
| S7 | should | overlap with backfill on the same IP; schedule |
| S8 | should | loader enforces file names and a typed bounded insert; `DO UPDATE` mutant |
| S9 | should (both) | evidence gaps: demo-host tests, lint, shellcheck; IH-E2 runnable with expected values |
| S10 | should (both) | name the overlay-only ConfigMap and its files; `test_demo_host.py:69-70` |
| nits | | month count, Taipei clock, rollback pruning, egress note, What NOT to do, data-model doc, `tests/sql/` does not exist (Neon) |

## Child M — Fable: ready after fixes (Neon pending)

| # | Sev | Finding |
|---|---|---|
| B1 | blocker | rollback after the old key's DELETE leaves no working key: alias proof is the commit point; after it, cleanup failures only report |
| B2 | blocker | config block not first-match: `Host *` above it wins (`ssh -G` experiment); write at top, add `GlobalKnownHostsFile /dev/null`, `UpdateHostKeys no`, `IdentityAgent none`, assert with `ssh -G` |
| S1 | should | "prove the new key" must use `-F /dev/null -i … IdentitiesOnly=yes IdentityAgent=none`; `-a` on m4→VM ssh |
| S2 | should | host/action validation, `--`, quote()+`bash -s`; `-f` vs `-F` in `gh api`; exact validators; send only type+body |
| S3 | should | test 10 behavioural: canary in private files, real ssh-keygen in scratch HOME, fake scp/sftp/rsync fail |
| S4 | should | no `kgi-vm` literal (`test_demo_host_install_remote.py:346-351` scan) |
| S5 | should | preflight: refuse leftover `.new`/`.old`; current key works and matches one GitHub key; one-command swap; trap |
| S6 | should | old `.pub` is two lines: body = field 2 of line 1; `--paginate`; zero matches after commit = warning |
| S7 | should | bootstrap on a rebuilt VM; setup without checkout |
| S8 | should | read-only proof must match the exact message; another-failure test and mutant |
| S9 | should | atomic config write, umask 077, symlink and marker checks |
| S10 | should | exact URL compare, not regex (`…demoXgit` near-miss accepted by a dotted regex) |
| S11 | should | alias check inside `run_checkout`, not a new ssh call (call-count tests) |
| S12 | should | default-URL test (Rig always sets the variable) |
| S13 | should | URL tests live in `tests/test_demo_host_install_remote.py`; shellcheck; bash 3.2 |
| S14-S18 | should | observable test 11; make-target test and `.PHONY`; contract line numbers and `:51` origin reader; N5 green pre-fix (regression guard); fake endpoint sources |
| nits | | BSD date, exact known_hosts line, POST title/unknown outcome, intents and Q1 gate dispatch |
