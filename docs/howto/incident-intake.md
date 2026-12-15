# Incident alert intake

When a qualifying firing alert reaches the analyze webhook, it can create one private bug draft on the hub and append a draft link to the Slack analysis. The draft is evidence for operator review; the model diagnosis is unverified, and all copied alert content is untrusted data.

Alerts qualify after `K3DM_INTAKE_MIN_FIRING_MINUTES` (default 30), or after `K3DM_INTAKE_REPEAT_EPISODES` distinct starts in seven days (default 3, allowed 2–20). Set `K3DM_INTAKE_DISABLED=1` to disable intake. Draft state defaults to `~/.local/share/k3d-manager/intake`; `K3DM_BUGDRAFT_DIR` selects another path, and `K3DM_REPO_ROOT` selects the checkout used during promotion. `remediation: none` and a missing remediation label are eligible; a remediation value other than empty or `none`, upstream tier, resolved alerts, Watchdog, InfoInhibitor and severity `none` or `info` are excluded. One alert identity creates one draft until its ledger entry is removed with `bin/k3dm-bugdraft prune --days N`. The 200 waiting draft cap applies.

The draft is written before Slack delivery. If the first post fails, the draft remains without a Slack note; use `bin/k3dm-bugdraft list` on the hub. The ArgoCD application description is not copied into drafts. Diagnostics and the model's unverified answer are scrubbed and stored only as fenced data.

Read a draft on the hub:

```sh
ssh <hub> 'cd <hub-checkout> && bin/k3dm-bugdraft show <id>'
```

Carry the raw draft to the laptop with the documented pipe, then discard a rejected copy on the hub:

```sh
ssh <hub> 'cd <hub-checkout> && bin/k3dm-bugdraft show <id> --raw' | bin/k3dm-bugdraft promote -
ssh <hub> 'cd <hub-checkout> && bin/k3dm-bugdraft discard <id>'
```

See [Bug drafts](bug-drafts.md) for promotion review and metadata requirements.

Activation requires `make hub-promote-status`, followed by the operator running `make hub-deploy REF=<commit>`. If deployment exits with `agents pending`, run `make restart-webhook`. A change to `scripts/lib/bugdraft.py` alone also needs `make restart-webhook`, because hub-deploy does not watch that file.
