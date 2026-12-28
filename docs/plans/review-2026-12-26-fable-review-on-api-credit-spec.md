# Blind review brief: one command for a Fable review, paid by the API credit (v1.52.0)

**Status:** REVIEW BRIEF, 2026-12-26 (spec rev 6, last look), reviewers: Neon medium and Fable (each blind to the other)
**Repo / branch:** k3d-manager `k3d-manager-v1.52.0`, read only
**Intent approved:** standing approval, 2026-12-26
**Intent approval words:** a review reads only; no live system; no choice about access, secrets, money or data
**Role:** review: change no files, make no network request, read no Keychain item; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/plans/v1.52.0-fable-review-on-api-credit.md` (under review); `bin/k3dm-dispatch-stall-diagnose`; `scripts/tests/fixtures/claude-print/README.md`; `scripts/etc/machine/secrets.worker.list`; `scripts/etc/machine/not-installed.list`; `bin/k3dm-hub-deploy`; `scripts/tests/bin/hub_deploy.bats`; `scripts/etc/launchd/com.k3d-manager.hub-data-export.plist.tmpl`; `Makefile`; `docs/howto/makefile.md` | read only |

## Questions

1. The service: a start by launchd when a file appears, one review at a time, orders that wait. Can an order be lost, run twice, or stay without a state after a crash, a restart or a locked Keychain?
2. The money: can two reviews, a crash or a change of the day make the service pass $10 by more than one turn? Is the cost of a review that crashed counted?
3. The copy: can a left-out file, or a part of it, reach the reviewer (files, list of files, diff, link, submodule, file name)?
4. The proof for each version (Change 10): can a review run with another program than the proven one? Can the check pass although the wall is open?
5. The key: does any path of the design write it or show it to the model or to another process?
6. Can every `must_not` be tested offline with a stand-in, and be red on a wrong build? Which one cannot?
7. Is a file that must change missing in `## Files`, or a reader missing in `## Contract readers`? Are the cited names right?
8. Is something bigger than the problem needs?
9. The findings of the first round are in `docs/assets/2026-12-26-fable-credit-*-review.md` (rev 3) and `…-review-2.md` (rev 5). Read them after your own look: is one of them not solved, or solved in a way that makes a new fault?

Report only what makes the build wrong or impossible as blocking.

## Output

Numbered findings: severity (blocking, should fix, minor), file:line, problem, concrete fix. No praise. Last line exactly one of: `VERDICT: READY` or `VERDICT: NOT READY`.
