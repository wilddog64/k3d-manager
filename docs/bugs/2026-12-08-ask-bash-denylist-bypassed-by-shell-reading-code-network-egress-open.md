# /ask wrapper: an encoded command piped into bash bypasses the denylist, and the macOS sandbox allows network egress

**Status:** LANDED — 5ba0937b, deny-by-default /ask sandbox (offline_tested 2026-12-08); live check after the next promote. Was: OPEN — captured 2026-12-08 by Claude from Neon round 2 finding 2 on the /ask audit spec
**Priority:** P1 (security; an injected /ask can run any denied command and reach the network)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Waiting on:** live check — since 2026-12-08 (egress E2/E3 after the next promote)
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
