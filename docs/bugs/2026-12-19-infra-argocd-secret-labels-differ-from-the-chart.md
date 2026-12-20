# shopping-cart-infra: External Secrets gives `argocd-secret` two labels that differ from the Argo CD chart

**Status:** LIVE-VERIFIED — 2026-12-20: both labels on the hub, next upgrade without conflict; `d2a7740` in shopping-cart-infra `main` (PR #117, merged by the operator 2026-12-20)
**Priority:** P2 (proposed; blocks the next Argo CD update on the hub)
**Severity:** Medium
**Parent:** `docs/bugs/2026-12-19-argocd-upgrade-stops-on-field-conflicts-after-applying.md`, part A step 3 (part B landed `f3b5db96`)
**Track:** security (those repositories are frozen except for security work; this change lets Argo CD security patches finish)
**Introduced by:** pre-existing
**Should have been caught by:** spec
**Introducing change reviewed:** unknown
**Fix commit:** `d2a7740` (shopping-cart-infra)
**Live evidence:** 2026-12-20 · run operator-argocd-repair-0943-pst · env hub-m5 · scenario argocd-secret-labels-and-upgrade · commit d2a7740 · proves fix
**Live evidence detail:** `docs/captures/2026-12-20-argocd-live-repair/README.md`
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "yes" (2026-12-20), to the question: "Do you approve Luna changing these two labels in `shopping-cart-infra`, so that both programs write the same labels and nothing about the secret's content changes?" (SL-E1)
**Repo:** `wilddog64/shopping-cart-infra` (public, default branch `main`), branch `fix/argocd-secret-labels` from `origin/main` `421be49`, made and pushed by Claude before the dispatch
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch start --repo … --branch fix/argocd-secret-labels`; **Verifier:** Claude
**Prior art:** the parent; its capture `docs/captures/2026-12-19-argocd-field-conflict-trial/README.md`

## Facts

- `argocd/config/argocd-secret.yaml`, `spec.target.template.metadata.labels`: `app.kubernetes.io/instance: argocd-secret`, `app.kubernetes.io/component: argocd-credentials`.
- The Argo CD chart 10.10.5 sets `argocd` and `server` on the same Secret. Two writers, two values: Helm stops with a conflict on both fields.
- Throwaway cluster, m4, 2026-12-19: with the chart's two values written by External Secrets' field manager, the conflict is gone, the failed release is repaired, and the Secret keeps all four keys.
- Nothing selects the old values: no match for `argocd-credentials` outside this file in both repositories (checked 2026-12-19).

## Change

1. `argocd/config/argocd-secret.yaml`: in the **template** labels only, `app.kubernetes.io/instance: argocd` and `app.kubernetes.io/component: server`. Nothing else in the file changes, also not the ExternalSecret's own labels.
2. New test `scripts/tests/bin/test_argocd_secret_labels.py` (`unittest`, like `test_no_public_exposure.py`): reads the file and compares (a) the four template labels with exactly `argocd-secret`, `argocd`, `server`, `argocd`; (b) name, namespace, `creationPolicy: Merge`, `refreshInterval` and the one data entry with their present values.
3. `CHANGELOG.md`, `[Unreleased]`, `### Fixed`: one line.

`argocd-rbac-cm.yaml` stays for now: scripts on the hub still read it until the next hub update.

## Files

| File | Change |
|---|---|
| `argocd/config/argocd-secret.yaml` | 1 |
| `scripts/tests/bin/test_argocd_secret_labels.py` | 2, new |
| `CHANGELOG.md` | 3 |

## Contract readers

- `scripts/plugins/hub_recovery.sh:172` and `bin/hub-new:57` in k3d-manager apply or look for the file; `bin/hub-new:144` reads the ExternalSecret by name. None reads the labels.
- Argo CD itself finds the Secret by name and needs `part-of: argocd`, which stays.

## Rules

1. Change only the files above. LF line endings. Leave the changes uncommitted.
2. Run `python3 scripts/tests/bin/test_argocd_secret_labels.py` and `python3 scripts/tests/bin/test_no_public_exposure.py`.

## What NOT to do

- Do not touch `data`, `secretStoreRef` or any other manifest. Do not run `kubectl` against a cluster.
- No `--no-verify`, no pull request, no change in `memory-bank/`.

## Acceptance

```yaml
must:
  - id: M1
    text: External Secrets writes the same four labels on argocd-secret as the Argo CD chart.
must_not:
  - id: N1
    text: The old values stay, or the secret's data entry, store or merge policy changes.
    red_on_prefix: the new test on the old file; breaks for one changed label, creationPolicy Owner, and a changed data key
evidence:
  - id: SL-E1
    proves: [M1, N1]
    kind: offline
    how: "new test red on the old file and on the breaks, green after; the chart's labels rendered with helm template and compared, by Claude"
    intent: "The Argo CD secret gets the same labels from both programs that write it, and nothing about the secret's content changes."
interface: []
```

## After the merge

The operator merges the pull request after green checks. The live step (apply the file on the hub) is step 1 of the parent's live repair and is asked separately.
