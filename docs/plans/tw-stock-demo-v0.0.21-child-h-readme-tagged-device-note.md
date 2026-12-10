# tw-stock-demo v0.0.21 child H — README: tagged devices do not match the Grafana tailnet grant

**Status:** LANDED — tw-stock-demo@e96847c7 (auto: land 2026-12-10; verify pending); rev 2, 2026-12-10 (Claude); Fable + Neon blind reviews folded in; intents approved
**Parent:** `docs/plans/tw-stock-demo-v0.0.21-realtime-intraday-demo.md`; follows child F (tailnet HTTPS) and child G (Cloudflare link)
**Bug:** `docs/bugs/2026-12-10-tw-stock-demo-readme-grafana-grant-excludes-tagged-operator-devices.md` (P3)
**Approval:** operator 2026-12-10: "can you have Fable/Neon review and send me the intents for approval", choosing "Tagged-Mac README note"
**Intent approval words:** "regarding to tw-stock-demo that looks good" (operator, 2026-12-10, replying to the E1 intent as sent)
**Intent approved:** operator, 2026-12-10
**Repo / branch:** `tw-stock-demo`, `v0.0.21` (base `a6c04fd`)
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch --project tw-stock-demo`
**Risk:** low (README sentence and one doc test; no code path)

## Goal

The README tells the operator to grant `group:operator` access to `tag:kgi` on TCP 30300 and 443. A Tailscale device
that carries a tag acts as that tag, not as its user, so it does not match a `group:` grant. On 2026-12-10 the
operator's Mac (tagged) timed out on 443 and 30300 while SSH (port 22, granted to the tag) worked; the user-owned iPad
loaded the dashboard. Say this in the README so the next reader does not mistake it for a slow or broken install.

This spec deliberately overrides the bug doc's fix direction on one point: the README names no tag of the operator's
own machines (it says "a tagged device"), because those tags belong to the operator's private setup.

## Change

### 1. `deploy/demo-host/README.md` step 2 (currently `:29`)

Old:
```
2. In the Tailscale admin console, grant `group:operator` access to `tag:kgi` on TCP 30300 and 443. Keep public access closed.
```
New:
```
2. In the Tailscale admin console, grant `group:operator` access to `tag:kgi` on TCP 30300 and 443. Keep public access closed. The grant matches user-owned devices only: a tagged device acts as its tag, not as its user, so it cannot open Grafana through this grant. Browse from a user-owned device, or use the Cloudflare link below.
```

### 2. `tests/test_demo_host_https.py` — new test `test_readme_tagged_devices_note`

Reads `deploy/demo-host/README.md`. The README has two lines that start with `2. ` (`:29`, and the Cloudflare
section's `:55`), so the test selects the lines that start with `2. ` **and** contain ``grant `group:operator` ``,
asserts there is exactly one, and asserts that this one line contains the full added sentence from Change 1 (from
`The grant matches user-owned devices only:` to `or use the Cloudflare link below.`). It also asserts
`set(re.findall(r'\btag:[A-Za-z0-9_-]+', readme)) == {'tag:kgi'}`, so no other tag (such as one of the operator's
machines) enters the README.

## Files

| File | Change |
|---|---|
| `deploy/demo-host/README.md` | step 2 sentence (Change 1) |
| `tests/test_demo_host_https.py` | `test_readme_tagged_devices_note` |

Existing tests that read the README and must stay green unchanged: `tests/test_demo_host_install_remote.py:346-351`
(`test_no_host_identifiers`: no IPv4, no tailnet DNS suffix, no host alias), `tests/test_demo_host_edge.py:101-106`
(`test_no_identifiers_or_open_policy_text`: Access application before route; no `bypass`/`everyone`, no email, no
access domain, no 40+ char token), and `tests/test_demo_host.py:953-963`
(`test_demo_host_files_have_no_host_identifiers`: every file under `deploy/demo-host/`, IP allow-list and hostname
regex). The new sentence contains none of those (checked by both reviewers against the regexes).

## Contract readers

None: README prose only; no ref, port, env var or path changes.

## Rules

- No tailnet DNS suffix, IP address, host alias, tag name of the operator's own machines, or email in the README.
- Python tests follow the repo's inline style; pyflakes clean. LF only. Minimal patch.

## What NOT to Do

- Do NOT name the operator's machines or their tags; say "a tagged device".
- Do NOT change any other README step or section.
- Do NOT update `memory-bank/`, create a PR, or skip hooks.

## Definition of Done

- [ ] README step 2 reads as in Change 1; `test_readme_tagged_devices_note` present.
- [ ] `python3 -m pytest -q tests/` green (clean env; the shell-driven tests also under `/bin/bash` 3.2); `make lint`
      (pyflakes over `tests`) clean.
- [ ] Commit `docs(demo-host): tagged devices do not match the Grafana tailnet grant (v0.0.21 child H)`; report the SHA.

## Acceptance

```yaml
must:
  - id: M1
    text: README step 2 says the Grafana grant matches user-owned devices only, that tagged devices cannot use it, and points to the Cloudflare link
must_not:
  - id: N1
    text: the note is missing from step 2 or reworded so its meaning changes, or the README gains a host identifier, another tag, email or open-policy wording
    red_on_prefix: test_readme_tagged_devices_note red on a6c04fd; mutants M-a (move the sentence to step 3), M-b (change "cannot open" to "can open"), M-c (add a second tag to the sentence) each red; identifier scans are invariants (green before and after)
evidence:
  - id: E1
    kind: offline
    proves: [M1, N1]
    command: by Claude - env -i python3 -m pytest -q tests/ on m4 (shell-driven tests also under /bin/bash 3.2), make lint; pre-fix red; mutants M-a, M-b, M-c applied (count==1) and each red; README diff is the one sentence
    intent: "A laptop test shows the setup guide now explains that a Mac or other device tagged in Tailscale cannot open the dashboard over the private network, and tells you to use a personal device or the Cloudflare link instead; the guide still names no private address or account."
interface:
  - README step 2 wording only
```

No live evidence: documentation only; the behaviour it describes was observed live on 2026-12-10 (evidence
`docs/assets/2026-12-10-tsd-v0021f-live-e2.txt`).

## Review history

- rev 1 (Claude, 2026-12-10).
- rev 2 (Claude, 2026-12-10): Fable READY WITH FIXES, Neon READY WITH FIXES (Neon: 2 blocking). Folded in: step 2
  selected as the one `2. ` line containing the grant (the README has two `2. ` lines); full sentence asserted (M-b);
  tag set pinned to `{'tag:kgi'}` (M-c); third README scan `test_demo_host.py:953-963` listed; edge test line range
  `:101-106`; override of the bug doc's fix direction stated; DoD names `make lint`.
