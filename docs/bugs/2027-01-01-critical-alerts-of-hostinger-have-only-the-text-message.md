# A critical alert of Hostinger still has only one way, the text message

**Status:** LIVE-VERIFIED — 2027-01-01: a marked critical alert of Hostinger reached the operator's mailbox (`d721ffcd`, HC-E1 and HC-E2); found by the live check DH-E2
**Priority:** P2 (proposed)
**Introduced by:** ffdd8239 (the second way was added for all clusters, but only the hub got it)
**Should have been caught by:** deploy step
**Introducing change reviewed:** unknown
**Fix commit:** d721ffcd6094be4b665f6961a8231952c619e930
**Live evidence:** 2027-01-01 · run hostinger-critical-mail-e2-20270101 · env ubuntu-hostinger · scenario critical-alert-reaches-the-mailbox · commit d721ffcd6094be4b665f6961a8231952c619e930 · proves fix
**Evidence file:** [`docs/assets/2027-01-01-hostinger-critical-mail-live-e2.txt`](../assets/2027-01-01-hostinger-critical-mail-live-e2.txt)
**Branch:** `k3d-manager-v1.52.1`
**Triage:** patch → v1.52.1 — operator, 2027-01-01 ("yes")
**Intent approval words:** "approved" to "Do you approve these two checks, HC-E1 and HC-E2, so that Luna can build the repair for the alarms of Hostinger (checks-a1efad5ad0)?" (checks-a1efad5ad0)
**Intent approved:** operator, 2027-01-01
**Prior art:** `docs/bugs/2026-12-30-critical-alerts-depend-on-a-text-message-that-can-be-hours-late.md` (by hand) — the same fault, repaired on the hub only

## What happened

DH-E2, 2027-01-01: the operator stopped the sign of life of the hub for 44 minutes.

| Step | Minutes after the last sign | Seen |
|---|---|---|
| warning, e-mail | 20 | in the mailbox |
| critical, text message | 35 | sent by Hostinger, accepted by Gmail, in its "Sent" folder; not on the phone 10 minutes later, no error mail |
| end of the alert, after the sign was back | 1 to 2 minutes after the start | no alert left in Alertmanager |

So the watch works, and the last part of the way, the e-mail gateway of the phone company, failed or is late, as on 2026-12-30 (then Gmail wrote "temporary problem delivering").

## Cause

- The running configuration of Alertmanager on Hostinger has one address in `sms-critical`: the gateway. `scripts/etc/prometheus/alertmanager.yaml.tmpl` has two since ffdd8239, the gateway and the mailbox.
- `make alertmanager-config` is fixed to the hub (`scripts/plugins/observability.sh:253-255`). For Hostinger there is only `deploy_observability_acg` (`:799`, `:837`), the whole monitoring. So nobody brought the change there, and no step said so.

## Change

1. **`scripts/plugins/observability.sh`:** `observability_alertmanager_config [CONTEXT]`. No argument, an empty one or `k3d-k3d-cluster`: the hub, exactly as today. `ubuntu-hostinger`: `_observability_apply_alertmanager_config "ubuntu-hostinger" " on Hostinger"`. Anything else, or a second argument: an error that names the two allowed values, before Vault or a cluster is asked.
2. **`Makefile`:** `alertmanager-config` hands `CONTEXT` over as one quoted argument through the environment, and only when it is set. Help line: `make alertmanager-config [CONTEXT=ubuntu-hostinger]`.
3. **`bin/k3dm-hub-promote`:** the hint for a changed `alertmanager.yaml.tmpl` names both commands, the hub and Hostinger. This is the step that was missing.
4. **`docs/guides/alerting.md`, `docs/guides/alert-delivery.md`, `docs/howto/hub-offsite-watch.md`, `docs/api/functions.md`:** both commands; the text message can be hours late, the mail is the way to trust.

No change of the template, the routes, the waiting times, Vault, or `deploy_observability_acg`. The command runs on the hub, as the operator: there are Vault and both contexts.

## Contract readers

| What | Readers and writers | Change |
|---|---|---|
| secret `alertmanager-smtp-secret` in `monitoring` on Hostinger | writers: `deploy_observability_acg` (`scripts/plugins/observability.sh:837`), now also this command, by the same function; reader: Alertmanager there | same content from the same template |
| `make alertmanager-config` | `bin/k3dm-hub-promote:96,115`, `scripts/etc/machine/deploy-paths.tsv:8`, `scripts/tests/plugins/alertmanager_config_secret.bats:270`, `scripts/tests/bin/hub_promote.bats:1956`, the guides | without `CONTEXT` as today |
| the Slack address | `observability.sh:215`, only for the context `k3d-k3d-cluster` | no change |

## Tests

In `alertmanager_config_secret.bats`, with the stand-ins for `_kubectl` and `curl` of that file: each row of point 1, with the context that `_kubectl` gets for the apply; the rendered secret for Hostinger has the gateway and the mailbox in `sms-critical` and no Slack block, although Vault has a Slack address; positive control: the same run for the hub has the Slack block; a wrong context calls neither `curl` nor `_kubectl`; `make -n` with and without `CONTEXT`, and with `CONTEXT='x; touch marker'` really run against a stand-in: no marker. In `hub_promote.bats`: the hint names both commands.

## Acceptance

```yaml
must:
  - one command brings the alert settings of the repository to Hostinger, and a critical alert there goes to the text message and the operator's mailbox
  - without a context the command does exactly what it does today, for the hub
  - after a change of the alert settings the promote hint names the command for Hostinger too
must_not:
  - the Slack address reaches Hostinger
  - another context than the hub or Hostinger gets the mail password, or Vault is asked for it
  - an address, a password or a token stands in the output or in an argument
evidence:
  - id: HC-E1
    kind: offline
    proves: all must and must_not with stand-ins for Vault and the clusters; each must_not red with a planted mistake
    intent: The new command sends the alert settings only to the hub or to Hostinger, and your Slack address never goes to Hostinger.
  - id: HC-E2
    kind: live
    proves: must 1; the operator runs the command on the hub and then one marked critical test alert is sent on Hostinger
    intent: One marked test alert of Hostinger arrives in your mailbox, even when the text message is late.
interface:
  - make alertmanager-config [CONTEXT=ubuntu-hostinger]
```

## Files

`scripts/plugins/observability.sh`, `Makefile`, `bin/k3dm-hub-promote`, `scripts/tests/plugins/alertmanager_config_secret.bats`, `scripts/tests/bin/hub_promote.bats`, `docs/guides/alerting.md`, `docs/guides/alert-delivery.md`, `docs/howto/hub-offsite-watch.md`, `docs/api/functions.md`

## What not to do

- No call of a real cluster, Vault or mail server in a test.
- No free context name: this command carries the mail password.

Not solved by this: a fast way to the phone that does not use the gateway. That is a choice of the operator, after the release.

## Result of HC-E1, 2027-01-01

Built by Luna, checked by Claude. 20 tests of the alert settings under bash 5 and 3.2 (2 skipped, no amtool), 94 of the promote command under bash 5. Red on the code before the change: 4 tests. Planted mistakes, all red: any context, a second argument, Hostinger sent to the hub, an unquoted value, Slack for all, password in the output, password in an argument, an address in the output, no mailbox in `sms-critical`.

Changed after the first round: a test started the real program behind the allowlist, now a stand-in; the test for the mailbox looked at the whole file and was green with no mailbox in `sms-critical`, now it looks at that block. Known and not changed: `make` expands `$(...)` in its own arguments before any recipe.

Blind review by Fable, 2027-01-01: READY WITH FIXES, no fault in the program. Three wrong builds passed the tests and are red now: a list that accepts every `ubuntu-*`, an apply that goes to the hub, and the Slack address read for Hostinger. The guides say now that both commands run on the hub, also after a change of the mail password. Kept as it is: a `CONTEXT` in the environment counts like one on the command line; a wrong one is refused.

## Result of HC-E2, 2027-01-01

The mail of a marked critical alert came from Hostinger to the mailbox after the five minutes of waiting; Slack stayed at 0. The first try went to the hub by mistake: the port 19093 there belongs to the permanent connection to the hub's own Alertmanager. For a check on another cluster take a free port and compare both ends before sending. The text messages of the test, two starts and one end, were seen on the phone later the same day (screenshot of the operator, 2027-01-01). Times read by the operator on the phone and in the mailbox: the start messages came almost two hours after their mail, so the gateway was late; the end message came in the same minute as its mail, so there it was not. The mail of the end itself left two hours after the first mail, because of our own `group_interval` (`docs/bugs/2027-01-01-the-end-of-a-critical-alert-is-told-up-to-two-hours-late.md`).
