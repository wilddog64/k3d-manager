# A failed read can make the hub DNS repair drop other names; a place name can be read as an ssh option

**Status:** VERIFIED (offline, 2026-12-20; a failed read is not provoked on the live hub)
**Fix commit:** `f47915d9b39f569dcd166f88f534368e107f930d`
**Priority:** P2 (no failure seen; found in review of PR #174, fixed before its merge)
**Severity:** Medium
**Introduced by:** `19e08d75` (DNS repair), t-rex page child B1 (place names); both unreleased (v1.51.0)
**Should have been caught by:** review
**Introducing change reviewed:** yes (Neon)
**Intent approved:** operator, 2026-12-20
**Intent approval words:** "Approve" (operator, 2026-12-20, tapped on a question card that held CP-E1 in full: "Do you approve this check, so Luna can fix the two small errors before v1.51.0 is merged?")
**Repo / branch:** `k3d-manager`, `k3d-manager-v1.51.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`; **Verifier:** Claude
**Found by:** Copilot, PR #174, threads 4993701974 and 4992967077
**Prior art:** list of slugs read; `docs/bugs/2026-12-20-hub-host-name-repair-failure-does-not-stop-the-hostinger-refresh.md` is another fault of the same function (return value) and is not changed here

## Facts (read in the code, 2026-12-20)

1. `scripts/lib/hub_host_ip.sh:19` reads `NodeHosts` with `2>/dev/null || true`. When that read fails and the following patch works, line 27 writes only
   `<ip> host.k3d.internal`: every other name in `NodeHosts` is gone. An empty value that was really read is a legitimate case.
2. `scripts/lib/trex_projects.py:364` puts the second field of `scripts/etc/project-places.list` before the remote command of `ssh`. `_places` (line 183) does not check
   it. A field that starts with `-` would be an ssh option. The file is in the repository, so only a bad commit or a wrong `K3DM_PROJECT_PLACES_LIST` can do this.

Proof of outside behaviour (m4, 2026-12-20, kubectl client v1.37.4): `kubectl create configmap x --dry-run=client -o jsonpath='{.data.NodeHosts}'` prints nothing and ends with
code 0, so a missing key is not an error; a read that fails ends with another code.

Neon's blind review (READY WITH FIXES, `docs/reviews/2026-12-20-hub-dns-read-and-place-names-neon.md`) is folded in: the `\r` case proved nothing, and the ssh case now runs through `collect`.
Three other writers of `NodeHosts` ignore a failed read in the same way: `bin/cluster-refresh:249`, `bin/cluster-up:360` and `:1459` (pre-existing, not in this fix; captured as
`docs/bugs/2026-12-20-cluster-up-and-refresh-drop-dns-names-after-a-failed-read.md`).

## Change

1. `_hub_ensure_host_k3d_internal`: take the read's exit code. When it is not 0: `_warn "[hub-host-ip] Could not read CoreDNS NodeHosts — patch skipped"` and `return 0`
   (the return value stays as pinned by the existing tests). No patch and no restart then. Exit code 0 with an empty value goes on as today. It must work under `set -e`.
2. `_places`: the second field must match `[A-Za-z0-9][A-Za-z0-9._-]*` completely (`re.fullmatch`), else `ValueError`, as for every other malformed row: no places, `places_ok` false, no ssh call.
   The ssh command itself does not change.

## Files

- `scripts/lib/hub_host_ip.sh`
- `scripts/lib/trex_projects.py`
- `scripts/tests/lib/hub_host_ip.bats`
- `scripts/tests/bin/test_trex_projects.py`

## Tests

1. `hub_host_ip.bats`, "host NodeHosts is not patched when it cannot be read": `get` returns 1, `patch` and `rollout` return 0. Code 0, the warning is shown, the log holds no `patch` and no `rollout restart`.
   The same function in a shell with `set -e` runs on after the call.
2. `hub_host_ip.bats`, "host NodeHosts that is empty is still patched": `get` returns 0 with nothing; one patch whose value is exactly `203.0.113.10 host.k3d.internal`.
3. The existing test "host NodeHosts warns but succeeds without address or after patch failure" returns 1 for every kubectl call. Its second half must let `get` succeed, so that it still tests the failed patch.
4. `test_trex_projects.py`, `test_place_names_are_checked`: `_places` with `-oProxyCommand=x`, `-v`, an empty field, `a b`, `a;b`, `user@host`, `host\t`, `host\x1b` (as real characters) gives
   `({}, False)`; `kgi-vm`, `hub`, `m4.local` are kept. Not `\r` or `\n`: `splitlines()` cuts the row there before the check.
5. `test_trex_projects.py`, `test_a_place_name_with_a_hyphen_never_reaches_ssh`: through `collect` (as the test at line 207), `places="demo|-oProxyCommand=x|demo-host\n"`: no `ssh` call, the promote state
   of `demo` is `unknown`. The same with `kgi-vm`: exactly one `ssh` call.

Deliberate breaks, each must turn a test red: read failure ignored again; empty value treated as a failed read; the name check removed; `fullmatch` replaced by `match` without an end.

## Rules

- `shellcheck -S warning scripts/lib/hub_host_ip.sh`; `bats scripts/tests/lib/hub_host_ip.bats` with bash 5 and `/bin/bash` 3.2; `python3 -m pytest -q scripts/tests/bin/test_trex_projects.py`.
- LF line endings, no refactors, no `--no-verify`. Leave everything uncommitted.

## Contract readers

`_hub_ensure_host_k3d_internal`: one caller, `scripts/lib/providers/k3s-hostinger.sh:136` (return value unchanged). `project-places.list`: one reader, `scripts/lib/trex_projects.py:517`; both present rows (`hub`, `kgi-vm`) pass the check.

## Acceptance

```yaml
must:
  - "A failed read of NodeHosts leaves CoreDNS unchanged, warns and returns 0"
  - "An empty NodeHosts that was read is patched as before"
  - "A place name that is not a plain host name makes the list invalid; no ssh call is made"
must_not:
  - "A failed read is followed by a patch"
  - "A place name starting with a hyphen reaches ssh"
evidence:
  - id: CP-E1
    proves: [must, must_not]
    kind: offline
    intent: "Claude shows with tests that the DNS repair leaves everything alone when it cannot read the current names, and that a place name which is not a plain host name never reaches ssh."
interface: "no change of commands, output format or return values"
```

## What NOT to do

- Do NOT change the return value of the DNS repair, the ssh command, `scripts/etc/project-places.list` or any other file.
- Do NOT update `memory-bank/`, create a PR or commit.
- Do NOT contact the hub, `kgi-vm` or any cluster: tests use stubs only.
