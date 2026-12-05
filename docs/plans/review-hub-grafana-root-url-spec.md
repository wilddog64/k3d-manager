# Blind spec review brief — hub Grafana share links use localhost (root_url fix)

**Status:** REVIEW BRIEF — 2026-12-04 · reviewer: Neon (blind; low risk, Neon alone)
**Repo / branch:** k3d-manager, `k3d-manager-v1.48.0`, read only
**Intent approved:** operator, 2026-12-04
**Intent approval words:** "I do think we need to fix localhost issue" (the fix and its review; the spec's E1/E2 intents go to the operator after this review)
**Role:** review — change no files, make no network request; your last message is the review.

## Files

| File | Change |
|---|---|
| `docs/bugs/2026-12-04-hub-grafana-share-links-use-localhost.md`, `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, `scripts/etc/helm/observability/kube-prometheus-stack-acg-values.yaml`, `scripts/tests/plugins/observability_grafana_persistence.bats` | read only |

## What to review

The fix spec in `docs/bugs/2026-12-04-hub-grafana-share-links-use-localhost.md` (sections "Fix spec" and "Acceptance"),
against `scripts/etc/helm/observability/kube-prometheus-stack-values.yaml`, `kube-prometheus-stack-acg-values.yaml`,
`scripts/etc/argocd/applicationsets/observability.yaml` and `observability-acg.yaml`, and
`scripts/tests/plugins/observability_grafana_persistence.bats`.

## Questions

1. Does the change fix the symptom? Use the proof the spec quotes (Grafana v12.4.15 source and the live probe).
2. Could `domain` or `root_url` break anything that works today? Consider:
   - login redirects through the Cloudflare tunnel (Grafana serves plain HTTP inside);
   - access by port-forward or localhost;
   - the webhook smoke `POST /login`;
   - the acceptance runner;
   - the credential rotator;
   - cookies.
3. Is the Helm values path right for kube-prometheus-stack 67.9.0's Grafana subchart (`grafana."grafana.ini".server`)?
   Does it merge with, or replace, the chart's default `grafana.ini`?
4. Acceptance:
   - Does N1 go red on pre-fix code?
   - Is M3 honestly an invariant?
   - Is a must or must_not missing?
   - Are the Files and Contract readers complete? Find any reader the spec missed (grep).

## Output

A verdict (APPROVE / APPROVE WITH NITS / NEEDS FIXES / REJECT), then numbered findings: severity, file:line, the
problem and a concrete fix. No praise.
