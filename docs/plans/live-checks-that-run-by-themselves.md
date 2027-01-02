# Live checks that only read run by themselves

**Status:** DRAFT — 2027-01-01; not for dispatch before the open questions are answered
**Priority:** gets its release at the groom of 2027-01-03
**Operator's words:** 2027-01-01, "how can we automate live verification, any objection on this?", then "yes" to a plan with the four limits and with the shop check after a refresh as the first one
**Idea row:** `docs/ideas.md`, 2027-01-01

## Why

On 2026-12-31 a refresh of Hostinger broke the shop at 01:16Z. The repair came at 12:48Z. The only sign was "health report is late". One question from outside, right after the refresh, shows this fault in minutes.

Today each live check is a command that Claude or the operator runs by hand, and the result is written by hand.

## The four limits (operator, 2027-01-01: "yes")

1. Only checks that read run by themselves. A check that changes, restarts or sends something stays a step of the operator.
2. No answer, or not run, is "not checked". It is never "passed".
3. Each check is shown red once on purpose, before it counts.
4. The builder of a change does not write its live check alone; somebody else reads it.

## Part 1: the runner and the shop check

- One list in the repository. Each line has a name, a place, a command from a fixed set of readers (an HTTPS status, one `kubectl get`), and the answer that is expected. No free shell text in the list.
- `make live-checks` runs the list and writes for each line: passed, failed or not checked; host, time, commit of the hub.
- First entry, the shop on Hostinger: the page gives 200, `/api/products` gives 200, `/api/orders` without a login gives 401. Every one of these was seen on 2026-12-31: 502 while broken, 200 and 401 after the repair.
- `refresh_cluster` for Hostinger runs the shop check as its last step and says in its own result when it fails. It repairs nothing by itself.

## Part 2: by itself

- On the hub: after each hub deploy, and once a day.
- A red result goes the way of the other warnings; two red in a row become an alert. "Not checked" for a day is an alert too.
- The result is a file that `release-ready` can read (`docs/plans/auto-merge-for-small-patch-releases.md`).

## Part 3: evidence of a plan

- An evidence item with `kind: live` may name an entry of the list. When it passes on a commit that holds the change, the mark `live_verified` is written with the result as its evidence.
- An item without an entry stays as today.

## Rights

The checks run as the hub's user, with a read-only account on each cluster: `get` and `list` on the named kinds, no secrets, no `exec`. What each account can do is proven by `kubectl auth can-i` in both directions. The security lead reads this part before the build.

## Open questions for the operator, asked one at a time

1. Where does a red result go first: only Slack, or also the mailbox? Recommendation: Slack at once, the mailbox when it is red twice in a row.
2. Part 1 with the shop check first, and parts 2 and 3 later? Recommendation: yes, part 1 is small and closes the hole of 2026-12-31.

## Security review (security lead, 2027-01-02): cleared for dispatch once these points are in

- **Rights, the deny side:** also no `port-forward`, no `proxy`, no sensitive ConfigMap, and no pod logs unless a check needs them. Per namespace where the check allows it.
- **"No free shell text" is enforced:** a validator reads each line of the list and refuses anything outside the fixed readers. `must_not`: a line with shell text runs.
- **The mark `live_verified` by a machine (part 3):** only when the check ran on the exact commit with the change, was shown red once, and the trusted runner wrote it. The mark says that a machine gave it. A second reader has read the check before; for a security check this is the security lead.
- **Question 2:** the security lead agrees, part 1 with the shop check first.
