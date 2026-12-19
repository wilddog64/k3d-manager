artifact: bin/k3dm-trex-projects at 6fee068b (run from 17663b63)
environment: m4, operator account, 2026-12-18 20:15 and 20:41 PST
command: tool output compared with git ls-remote and gh check-runs for each clone's origin
rc: 0
---

# B1 live comparison, m4: bin/k3dm-trex-projects against git ls-remote and gh

```
== live comparison, tool against git and gh, Fri Dec 18 20:15:57 PST 2026
k3d-manager DIFFERENT v1.51.0 6fee068b 0/7 none tool v1.51.0 6fee068b 0/0
dirused MATCH v0.0.28 748a01d0 17/17 passed 
hoverfocus MATCH v0.0.4 617529e2 1/1 passed 
tw-stock-demo MATCH v0.0.21 8d447de4 1/1 passed 
adversary-checks MATCH None 00e1b444 0/0 none 
t-rex MATCH v0.0.2 05324821 2/2 passed 
== live comparison after CI, Fri Dec 18 20:41:14 PST 2026
k3d-manager MATCH v1.51.0 17663b63 7/7 passed 
dirused MATCH v0.0.28 748a01d0 17/17 passed 
hoverfocus MATCH v0.0.4 617529e2 1/1 passed 
tw-stock-demo MATCH v0.0.21 8d447de4 1/1 passed 
adversary-checks MATCH None 00e1b444 0/0 none 
t-rex MATCH v0.0.2 05324821 2/2 passed 
```

The first k3d-manager line was taken seconds after a push, before GitHub had created the checks. The kgi-vm commit `8d447de4` is
the value of the deploy record read by hand at 19:32 PST (ConfigMap `demo-host-deploys`, key `current`).
