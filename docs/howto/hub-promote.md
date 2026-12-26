# Promoting changes to the live hub

The hub reads the `deploy/hub` branch. Release and feature branches do not
reach the running hub until an operator promotes a commit.

## First promote (bootstrap)

Before switching the ApplicationSets to `deploy/hub`, run `make appsets-check`
on the currently deployed release branch. The pre-change check identifies the
release ref the hub reads. Promote that branch's current head so the new
`deploy/hub` ref points to the same content:

```sh
make hub-promote REF=<currently-deployed-release-branch>
make appsets-reapply
make appsets-check
make platform-ops
```

The content the hub reads must not change during this ref switch. The first
check confirms the old release ref; after reapplying, the second check confirms
`deploy/hub`.

## Everyday promote

For a normal release, run the end-to-end hub deployment on the hub:

```sh
make hub-deploy REF=<commit-ish>
```

It keeps the typed `promote` confirmation, reapplies ApplicationSets only when
their manifests changed, checks their values branch, applies platform resources,
and waits for the vulnerability exporter rollout. After `platform-ops`, changed
launchd agents installed on this host with a wired installer are reinstalled from
a checkout locked at the promoted commit; a pending reinstall is retried by the
next `bin/k3dm-hub-deploy <ref>` run, including a rerun of the same ref. A changed
template without a wired installer is listed as `unwired` in the summary and must
be reinstalled with its own setup command. If a step fails, fix it and rerun the
same command; an already-current `deploy/hub` ref continues with the remaining
steps. The command fetches the promoted ref as part of promotion, fast-forwards
the local hub checkout under repo-sync's lock when it is clean and behind, then
re-executes the promoted copy before applying anything. If the checkout is dirty,
diverged, or cannot catch up before its wait expires, nothing is applied; fix the
checkout or let repo-sync resolve it, then rerun the same command.

On macOS, hub-deploy checks that the login Keychain is unlocked before changing state or promoting; unlock it with `security unlock-keychain` and restart if the check fails.

Hub-deploy also records `agents <sha>` in its state file after checking the
webhook and cloud-bridge code. When those paths change, it restarts the webhook
and confirms both processes and the unauthenticated health endpoint. If a
queued or running webhook job is active, agent loading is disabled, or the
checkout is not ready, deployment completes with exit 3 and `agents pending`;
rerun the same `make hub-deploy REF=<ref>` after the reason clears (or run
`make restart-webhook`). After `make hub-rollback`, run `make restart-webhook`
to ensure the running webhook matches the rollback. If Ctrl-C lands between
launchd bootout and bootstrap, the webhook can remain unloaded; run
`make restart-webhook` to restore it. A rollback to code predating the
`agents` state field treats that state as unreadable and performs a full
reconcile, which is safe.

The first promote that delivers this handoff still runs the old copy; it is the
last one that requires a second `make hub-deploy REF=<sha>`. `k3dm-require-role`
and `k3dm-hub-promote` also run from the pre-promote checkout, so changes to
those scripts take effect one promote later. Stage 1 writes state before
promotion, so stage 2's missing-state path is reachable only when called
directly with its handoff environment variable. A `deploy/hub` move between
promotion and `platform-ops` remains guarded by the existing pin check.

The individual commands remain available as a manual fallback:

```sh
make hub-promote REF=<commit-ish>
make appsets-reapply  # only when ApplicationSet manifests changed
make appsets-check
make platform-ops
kubectl -n platform-ops rollout status deploy/vulnerability-inventory-exporter --timeout=180s
```

### Approved promote

A cloud-session `promote-request` posts a Slack card showing the evaluated commit and branch. The
operator must approve it, use a fresh TOTP code, and run `bin/k3dm-hub-deploy <sha> --approval <id>`
on the hub; the request alone never moves the promoted ref.

Request an approval from the promote authority. The reply shows the approval id and four-character check value. Approve it with the TOTP code and check value shown on the card, then run:

```sh
bin/k3dm-hub-deploy <ref> --approval <id>
```

The approval travels as a signed envelope: the Worker signs the id, nonce, approver, check value, code and time with a key also held by the daemon; the daemon verifies the signature first. A `signature` refusal (for example, a missing signature after relay key rotation) or `envelope_stale` refusal leaves the record pending, so enter a fresh code. Exit 75 means the authority could not decide; inspect it with `bin/k3dm-promote-client show --id <id>` and rerun the same command. Reruns are safe. A superseded approval exits 1 and has nothing more to deploy. See [promote authority](promote-authority.md).


## Promote (manual sequence)

Promote a commit that is reachable from an `origin` branch and has completed
successfully in GitHub Actions:

```sh
make hub-promote REF=k3d-manager-v1.43.15
```

The command prints the old and new hub revisions and up to 30 intervening
commit subjects. Type `promote` at its terminal prompt to update the branch and
record an annotated `hub-promote/<UTC timestamp>` tag. The promote prints the
exact cluster steps this change needs as `next:` lines and hub-host steps as
`note:` lines; if it cannot compare, it prints the full sequence. If this
machine has no `deployed-platform-ops` marker, the hint names `make platform-ops`
because the hub's applied state is unknown. The hint runs from the pre-promote
copy of `bin/k3dm-hub-promote`, so the new hint appears after the promote that
delivers it.

`make hub-promote` verifies that `deploy/hub` does not contain commits missing
from the target ref (such as image-pin commits written to `deploy/hub` by the CVE
promoter). If any uncontained commits exist, the promote refuses, lists each
dropped commit subject, and prints the command to carry them over. Squash-merged releases are recognised by merged PR head ancestry; this requires `gh` access to `GH_REPO`.

```sh
git cherry-pick -x <commit-sha>
```

Cherry-pick the commits onto the release branch, push to `origin`, wait for CI
checks to pass, and re-run `make hub-promote`. The hub checkout follows the
promoted `deploy/hub` ref automatically, including when a carried commit has a
new SHA after cherry-picking.

To intentionally discard uncontained commits, `BREAK_GLASS=1` skips only the
containment refusal. Green checks (every run completed, none failed, at least
one succeeded), origin reachability, typed confirmation and
the promotion record still apply. During a GitHub outage use `SKIP_CHECK_RUNS=1`
and a one-line `SKIP_CHECK_RUNS_REASON`; the tag records the reason. An outage
with uncontained commits needs both flags. Pass the reason in the environment
(e.g. `SKIP_CHECK_RUNS_REASON='outage' make hub-promote REF=... SKIP_CHECK_RUNS=1`)
or avoid `$` in a make variable, because make expands it:

```sh
make hub-promote REF=<commit-ish> BREAK_GLASS=1
```

## Roll back and inspect

`make hub-rollback` returns `deploy/hub` to the state recorded in the latest
promotion tag's `old:` field. This keeps commits that were already live before
that promotion, including CVE image pins committed directly to `deploy/hub`.
The confirmation lists every commit that will be removed and, when applicable,
commits that will be added. After promoting A, B and C without intervening
commits, successive rollbacks move to B and then A. When you want to move
forward again, promote that commit explicitly with
`make hub-promote REF=<commit-ish>`.
The hub checkout follows the rollback on its next repo-sync run. A clean
non-fast-forward checkout is reset to `deploy/hub` after a create-only backup
ref is recorded; dirty checkouts are left in place and reported for attention.
If `deploy/hub` holds commits added after the last promotion (not in the
promotion stack top), `make hub-rollback` refuses and lists them unless
overridden with `BREAK_GLASS=1`:

```sh
make hub-rollback BREAK_GLASS=1
```

A break-glass rollback records and replays the actual pre-rollback SHA, even
when it includes uncontained commits. A commit kept by one rollback, such as a
CVE pin that was live before the latest promotion, can be removed by the next
rollback; that confirmation lists it with the other commits being removed.

`make hub-promote-status` prints the current hub SHA, the last three promotion
tags, the current release branch's ahead count, and any uncontained commits on
`deploy/hub` not yet in the release branch. It does not change refs.

`make appsets-reapply` pins both ApplicationSet stages to `deploy/hub`, even
when run from a feature or release checkout. Use `APPSETS_STAGE=hub` to apply
only the hub stage.

`make platform-ops` fetches `origin/deploy/hub`, extracts that commit into a
temporary directory, and runs the platform-ops deploy from the extracted tree.
The temporary tree is removed after success or failure.
