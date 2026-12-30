# Private monitoring overlay

The hub can load private Prometheus Operator resources from a separate folder in the
private repository it clones. The public repository contains only the loader and the
warning that tells us when the private part has not been loaded.

On the hub, `make private-overlay` reads `*.yaml` files directly from
`${K3DM_PRIVATE_OVERLAY_DIR:-$HOME/.local/share/k3d-manager/overlay}/monitoring`, in
name order. Every document must be a `Probe` or `PrometheusRule` in namespace
`monitoring`, carry `release: kube-prometheus-stack`, and have a name. A Probe's
`spec.jobName` must not contain `blackbox`; the public endpoint alerts watch job names
containing that word, so private checks must stay separate from them.

The private part has a recording rule `k3dm_private_overlay_loaded`. If this marker is
absent for 15 minutes, for example after the hub was built again,
`PrivateOverlayNotLoaded` says that nobody knows what the private part would report, and
asks the operator to run the command.

All files are checked before the first one is applied. One refused file stops all of
them. The command prints file names and results, never content.

Removing a resource file from the folder does not delete the object from the cluster.
Delete an object by hand when it should no longer exist.

A firewall of a provider that we do not manage is watched from outside, and an alert
comes when something that must be closed can be reached.
