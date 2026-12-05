# component-inventory fixtures

Captured read-only on m5-air.local (the hub) on 2026-12-05 by Claude over ssh, operator-approved. Every `.txt` and
`.jsonl` file names its command in a `#` header. `helm-list.json` is the raw `helm --kube-context k3d-k3d-cluster list
-A -o json` array (JSON cannot carry a header). The `.jsonl` files are `jq` projections of `kubectl -o json`; the
spec's "JSON paths" section says which full-object path each projected key came from, and tests rebuild the minimal
`{"items": [...]}` envelopes from them. Do not edit these files; derive synthetic variants in the test file.
