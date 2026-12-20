# Duet (Fable-level) blind review — tw-stock child M rev 2 (2026-12-16)

Self-contained prompt pasted by the operator into Claude Duet; result relayed as "From Duet:". Duet tested on OpenSSH 9.6, bash 5.2. Verdict **ready after fixes**, 1 blocker. Folded into rev 3 after Claude's checks.

| # | Sev | Finding | Claude's check | Folded |
|---|---|---|---|---|
| B1 | blocker | IdentityFile accumulates over all matching Host blocks in any order; block-first still gets a later `Host *` key; test 4 impossible; alias proofs can pass on a fallback key | confirmed on m4, OpenSSH 10.2p1: `ssh -G` lists both identityfiles with the block first + `IdentitiesOnly yes`; a dedicated `-F` file lists one | dedicated `~/.ssh/tw_stock_deploy.ssh_config` + `ssh -F`, checkout `core.sshCommand`; `~/.ssh/config` never touched; F9 corrected; test 4 + positive control |
| S1 | should | scratch commit fails without git identity; proof = nonzero + stderr contains refusal | agreed | setup 6 |
| S2 | should | dropped rotate leaves leftovers / orphan key; preflight refuses forever | agreed | `ACTION=recover`, 3 cases, test 18 |
| S3 | should | N2 "kept": setup never checks GitHub; refuse any read_only:false key | agreed | setup 2, rotate 1 |
| S4 | should | `set -eu` in remote scripts | agreed | general rules |
| S5 | should | fake ssh on PATH hides real ssh; define fake GitHub transport | agreed | harness paragraph |
| S6 | should | failed swap-back / DELETE new_id undefined | agreed | rotate 6 |
| nits | | test 17 canary impossible for generated keys (match body lines); missing `-i` falls back to id_*; `gh --jq`; mktemp in ~/.ssh | agreed | test 17, rotate 4, general rules |
