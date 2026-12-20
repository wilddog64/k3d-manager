# Hub Argo CD upgrade to v3.5.13, 2026-12-19

Operator ran the commands on m5; Claude read the terminal. Times PST. Page probe from m4 against the public address, every 2 to 3 s.

```
$ helm history argocd --max 3 (shortened)
4  deployed  argo-cd-10.10.5  Upgrade complete
5  failed    argo-cd-10.10.5  conflict occurred while applying object cicd/argocd-secret ...

$ kubectl -n cicd get deploy,sts -o wide | grep argocd (name, ready, image)
deployment.apps/argocd-applicationset-controller 1/1 quay.io/argoproj/argocd:v3.5.13
deployment.apps/argocd-image-updater 1/1 quay.io/argoprojlabs/argocd-image-updater:v0.15.0
deployment.apps/argocd-notifications-controller 1/1 quay.io/argoproj/argocd:v3.5.13
deployment.apps/argocd-redis 1/1 ecr-public.aws.com/docker/library/redis:8.6.4-alpine
deployment.apps/argocd-repo-server 1/1 quay.io/argoproj/argocd:v3.5.13
deployment.apps/argocd-server 1/1 quay.io/argoproj/argocd:v3.5.13
statefulset.apps/argocd-application-controller 1/1 quay.io/argoproj/argocd:v3.5.13

$ kubectl -n cicd get applications.argoproj.io | grep -v 'Synced.*Healthy'
NAME  SYNC STATUS  HEALTH STATUS      (header only: no other app)

# probe around the switch
16:59:22 {"Version":"v3.5.5"} 200
16:59:24 {"Version":"v3.5.5"} 200
16:59:26 error code: 502 502
16:59:29 error code: 502 502
16:59:31 error code: 502 502
16:59:33 error code: 502 502
16:59:35 {"Version":"v3.5.13"} 200
16:59:38 {"Version":"v3.5.13"} 200
16:59:40 {"Version":"v3.5.13"} 200
```

Apps were not compared by name with the snapshot taken before the upgrade. A login through Keycloak was not tried.
