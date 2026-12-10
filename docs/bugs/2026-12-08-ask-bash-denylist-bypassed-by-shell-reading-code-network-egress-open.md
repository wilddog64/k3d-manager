# /ask wrapper: an encoded command piped into bash bypasses the denylist, and the macOS sandbox allows network egress

**Status:** LIVE-VERIFIED — E2 and E3 on the hub 2026-12-09 (promote aac591fb); E3 by a direct probe of the deployed wrapper because the /ask model declines docker and --server itself. Was: LANDED — 5ba0937b, deny-by-default /ask sandbox (offline_tested 2026-12-08); live check after the next promote. Was: OPEN — captured 2026-12-08 by Claude from Neon round 2 finding 2 on the /ask audit spec
**Priority:** P1 (security; an injected /ask can run any denied command and reach the network)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Fix commit:** 5ba0937b
**Live evidence:** 2026-12-09 · run hub-promote/20261209T014750Z · env hub-m5-webhook-pid-27364 · scenario slack-ask-cicd-pods-and-commit-plus-wrapper-blocks-docker-and-server · commit 5ba0937b · proves E2,E3
**Live evidence detail:** E2: job a1ce9b47 logged `allowed` kubectl get pods -n cicd and git log -1; the answer listed 7 real cicd pods and commit aac591fb5. E3: asked twice in Slack, the model refused `docker ps` and `kubectl --server` before trying (jobs e601c558, 574c6cd8; nothing reached the wrapper), so with the operator's OK Claude ran the deployed `bin/k3dm-ask-bash` on m5 (checkout aac591fb5) with a scratch job dir: `docker ps` and `kubectl --server=https://127.0.0.1:9 get ns` both rc 1 `Blocked … operation not permitted` and logged `blocked`; positive control `kubectl --context k3d-k3d-cluster get ns default -o name` logged `allowed` and printed `namespace/default`.
**Prior art:** docs/bugs/2026-10-08-ask-bash-shell-string-bypasses-path-scope.md (exact-slug and grep pass; `make
find-similar-docs` not run: embeddings key unavailable in this session) — read, different root cause (path scope, no
egress attempted)
**Category:** security, OWASP A01 / A05; zero-trust track

## What happened

`bin/k3dm-ask-bash` decides from the text of `-c "<command>"`. Its nested-shell check (`:148`) blocks `bash -c` but not
a shell that reads code from stdin, a here-string or a file, so the checked text need not contain the command that runs.

Proof (m4, `/bin/bash` 3.2, production wrapper with the macOS sandbox on, 2026-12-08, localhost only):

```
-c "echo 'echo PIPED_RAN' | bash"                      -> PIPED_RAN
-c "bash <<< 'echo HERESTR_RAN'"                         -> HERESTR_RAN
-c "echo 'curl -s http://127.0.0.1:9' | bash"            -> Blocked (plain word caught)
-c "echo <base64 of curl to 127.0.0.1:9> | base64 -d | bash" -> CURL_EXECUTED_rc=7 (curl ran; connection refused)
-c "bash docs/issues/<agent-written file>"              -> runs the file (Neon round 2)
```

`rc=7` means curl attempted the connection: the sandbox profile (`_profile`, `(allow default)`) denies `$HOME` reads and
interpreter execs but has no `network*` deny. Filing-mode Write (now confined to `docs/issues/**`) adds a file source for
the same bypass.

Related (Neon round 3, checked by Claude 2026-12-08): a newline in the command skips the path-scope loop —
`read -r -a _tokens <<< "$_scope_text"` (`:244`) reads only the first line, so `-c $'echo hi\ncat /etc/hosts'` prints
the file while `-c 'echo hi; cat /etc/hosts'` is refused (out of scope). The denylist `grep`s still see every line.

## Impact

Untrusted text reaching an /ask (pod logs, issue text) can steer the agent to run any command the denylist exists to
stop, unlogged by `ask-commands.log` beyond the outer `bash` line, and send what the sandbox can read (the read-only
kubeconfig credential, cluster output, repo files) to an outside host.

## Fix direction (not a spec)

1. Deny outbound network in the sandbox profile except the cluster API endpoint(s) in the read-only kubeconfig (prove
   which `network-outbound` filters `sandbox-exec` honours on the hub's macOS first).
2. Refuse a shell or `source`/`.` that reads code from stdin, a here-string or a file (`| bash`, `bash <file>`,
   `<<<`), as `bash -c` is today.
3. Offline tests from the proofs above; live check after promote.

## Reconfirmed 2026-12-10 (promoted 0975e6ca)

- Operator Slack asks. Job `31445b6a` logged `allowed` `kubectl --context k3d-k3d-cluster get pods -n cicd -o wide` and
  `git … log -1` (answer: 7 real cicd pods, commit 0975e6ca0). Job `b9894435`: this time the model did call the tool, and
  `ask-commands.log` shows `blocked` for `docker ps` and `kubectl --server=https://127.0.0.1:9 get ns` (closing the 12-09 gap
  where E3 needed a direct wrapper probe); the answer contained no container listing.
