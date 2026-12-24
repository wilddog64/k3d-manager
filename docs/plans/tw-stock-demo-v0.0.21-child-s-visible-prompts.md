# tw-stock-demo v0.0.21 child S: access-login shows what you type

**Status:** LANDED — tw-stock-demo@15f07f81 (auto: land 2026-12-21; verify pending); rev 1, 2026-12-21 (Claude)
**Repo / branch:** `tw-stock-demo`, `v0.0.21`
**Intent approved:** operator, 2026-12-21
**Intent approval words:** "Approve both (Recommended)" (question card with VP-E1 and VP-E2, 2026-12-21)
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-child-r-one-login.md` (change 3)
**Why:** first live use, operator, 2026-12-21: "this just confuse me as I don't know why I can't enter. people don't assume non senstive field act like one"; then `FAIL: invalid team name` with no word about the right form; then "this need to be fixed". Neither value is a secret: the team name is in the address of the login page, the AUD tag only names the application.

## Change (`deploy/demo-host/bootstrap.sh`, `access_login`, set mode only)

1. Before the prompts, two lines on stderr, with neutral examples:
   - `Team name: the first part of the address of the page that asks for your email, for example my-team.`
   - `AUD tag: on the page of the Access application in Cloudflare, 64 characters, 0-9 and a-f.`
2. Both prompts use `read -r` without `-s`: the typed text is visible. The prompt texts stay as they are.
3. Clean the answer before the check. Both: remove spaces, tabs and carriage returns at the start and end, capitals to small letters (the script also runs under bash 3.2 in the tests: use `tr`). Team name also: remove `https://` or `http://` at the start, then everything from the first `/`, then everything from the first `.`. So a pasted full address works. Do not write the Cloudflare domain as a new literal in the script (test T1b).
4. After an answer that does not pass the present check, print why and ask the same question again, at most 3 times in total, then `fail` with the present text. Why: `Not a team name: use small letters, digits and "-", for example my-team.`, and `Not an AUD tag: it must have 64 characters, 0-9 and a-f; you gave <n>.` with the number of characters. Do not repeat the value. End of input (Ctrl-D): `fail` at once.
5. At the end of a good run, set mode: `Access login is on. Check it with: sudo bash deploy/demo-host/bootstrap.sh check`. After `--off`: `Access login is off.`
6. Unchanged: checks, key request, Secret, restart; neither value in arguments, in the environment of a child process, in a message of the script or in the repository. `tr` gets the value on stdin.
7. `deploy/demo-host/README.md` and `docs/friend-session-runbook.md`: "hidden prompts" becomes "prompts"; name the two places where the values are found.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/bootstrap.sh` | 1 to 5 |
| `deploy/demo-host/README.md` | 7 |
| `docs/friend-session-runbook.md` | 7 |
| `tests/test_demo_host_edge.py` | tests below; T2, T3 changed as named |

## Tests (`tests/test_demo_host_edge.py`)

- **S1** a good run: what the terminal shows after each prompt is the typed value (the echo of the terminal), exactly once; the last line of change 5 is there. The values are not on the script's own stdout and stderr: run it with stdin and stderr on the pseudo-terminal, `stty -echo` set before the start, and assert that neither value is in the output.
- **S2** team answers that all lead to `canaryteam` in the Secret: `https://canaryteam.cloudflareaccess.com/cdn-cgi/access/login/x?y=1`, `canaryteam.cloudflareaccess.com`, ` canaryteam `, `CanaryTeam`, `canaryteam` with a carriage return. AUD with capital letters and with spaces around it: the small, clean value is in the Secret.
- **S3** a wrong team name, then a good one: exit 0, one Secret write, the reason is shown once. The same for the AUD tag with 63 characters: the reason names 63.
- **S4** three wrong answers: exit 1, `invalid team name` or `invalid AUD tag`, no `curl` call, no Secret write, no restart. Ctrl-D at each prompt: exit 1 at once.
- **S5** `--off` prints `Access login is off.` and asks nothing.
- **Changed:** T2 and T3 no longer say that the typed values are absent from the terminal (S1 covers the script's own output); arguments and environment stay checked. T3 cases `capital-aud` moves to S2; `dotted-team` becomes `.b`; `hyphen-team`, `quoted-team`, `empty-team`, `short-aud` give the wrong answer three times.

Gates: the four `test_demo_host*.py` files, `python3 -m pyflakes stockdemo tests` (or `ruff check --select F stockdemo tests` when pyflakes is missing), `bash -n`, `shellcheck -S warning`.

## What NOT to do

- No change to `tunnel-token`, `kgi-login` or any other prompt: these values are real secrets and stay hidden.
- No real team name, hostname, email or AUD tag in code, tests or documents.

## Mutants (Claude, one at a time)

`-s` back (S1); no cleaning of the address (S2); no small letters (S2); no second question (S3); no limit of 3 (S4); value in the reason text (S1, S3).

## Acceptance

```yaml
must:
  - id: VP-1
    text: The operator sees what they type, and a pasted full address works.
  - id: VP-2
    text: After a wrong answer the command says what is wrong and asks again.
must_not:
  - id: VP-N1
    text: The script itself prints one of the two values, or gives it to another program as an argument or in the environment.   # S1, T2, T3
  - id: VP-N2
    text: A wrong answer is saved.   # S4, T3
evidence:
  - id: VP-E1
    proves: [VP-1, VP-2, VP-N1, VP-N2]
    kind: offline
    intent: "Claude runs the command with made-up values. The typed text is visible, and a pasted full address works. A wrong answer gives a clear reason and a new question. The command does not save a wrong answer."
  - id: VP-E2
    proves: [VP-1]
    kind: live
    intent: "After the demo server update, you run access-login. You see what you type, and the command says that the login is on."
```
