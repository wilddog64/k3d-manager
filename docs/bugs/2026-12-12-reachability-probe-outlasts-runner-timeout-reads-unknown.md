# Hermes reachability reads "unknown" instead of degraded when every public host times out

**Status:** OPEN — fix spec rev 1 DRAFT, 2026-12-12 (Claude); blind reviews Fable and Astra pending
**Priority:** P2 (proposed; Neon classifies)
**Introduced by:** pre-existing
**Should have been caught by:** review
**Introducing change reviewed:** unknown
**Triage:** into v1.50.0 (operator, 2026-12-12: "yes, please write the fix spec, review by Fable/Astra then send me intents")
**Branch:** `k3d-manager-v1.50.0`
**Worker:** Luna (`gpt-6-luna`) via `bin/k3dm-codex-dispatch`
**Risk:** low (one read-only probe script; same output shape, same exit codes)
**Intent approval words:** pending
**Intent approved:** pending
**Waiting on:** operator decision — since 2026-12-12
**Prior art:** `docs/bugs/2026-09-20-hermes-correlator-never-re-pages-after-incident-latches.md` (grep match on `public-endpoint-probe`) — read, different root cause (401 treated as unhealthy); `make find-similar-docs` not run

## What happened

Found by the plan 5 rev 2 spec writer on 2026-12-12 and confirmed by Claude by reading the code on m4 at `9e8bf003`
(no live run).

- `bin/public-endpoint-probe` probes every `hostname:` in `scripts/etc/cloudflared/config.yml`: 9 today. It takes 5
  samples per host (`:43`), one at a time, each `curl --max-time 3` (`:142`), and sleeps 2 s between rounds
  (`:153-154`).
- Worst case, when every request hangs to its time limit: 9 × 5 × 3 s + 4 × 2 s = **143 s**.
- Hermes runs it through `_probe_run` with `timeout=60` (`bin/k3dm-hermes:132-135`). `subprocess.TimeoutExpired` is
  caught by the sensor's `except Exception` (`scripts/lib/hermes/sensors.py:556-557`), which records
  `reachability: unknown — public probe source unavailable`.
- So the outage the sensor exists to catch (edge or uplink black-holed, requests hang rather than fail fast) reads
  `unknown`, not `degraded`. Repairs R2/R3 and the planned incident capture (plan 5 child A), which key on
  reachability, never fire. A fast failure (DNS error, connection refused) stays under 60 s and is reported correctly.

Reproduced through the real sensor on m4, 2026-12-12 (see Proof below): nine addresses that never answer give
`unknown` after 60.0 s. Still unproven: which failure shape a real uplink loss on the hub produces (hang or fast fail) is unproven.

## Fix options (for triage)

1. Probe hosts in parallel within a round, so the worst case is 5 × 3 s + 4 × 2 s = 23 s.
2. Raise `_probe_run`'s timeout above the probe's worst case, computed from the host count.
3. Treat `TimeoutExpired` from this probe as `edge-down` rather than `unknown`. This is the smallest change, but a
   hung probe for another reason would then raise a false outage.

Option 1 is chosen. Option 2 would hold up the whole Hermes cycle for over two minutes in an outage, and option 3 would
call an outage on any hang of the probe itself.

## Fix spec (rev 1)

### Before You Start

Read `CLAUDE.md`, `bin/public-endpoint-probe` (whole file), `scripts/tests/bin/public_endpoint_probe_hosts.bats`,
`bin/k3dm-hermes:132-135`, `scripts/lib/hermes/sensors.py:535-557`. Stay on `k3d-manager-v1.50.0`.

### Change 1: `bin/public-endpoint-probe`, the sampling loop (lines 138-156) and nothing else in the script

Replace exactly this:

```bash
for ((_pep_s = 1; _pep_s <= _pep_samples; _pep_s++)); do
  _pep_h_idx=0
  for _pep_host in "${_pep_hosts[@]}"; do
    _pep_url="https://${_pep_host}/"
    _pep_code="$(curl -s --max-time 3 -o /dev/null -w '%{http_code}' -- "${_pep_url}" 2>/dev/null || echo 000)"
    case "${_pep_code}" in
      2??|3??|401|403) _pep_host_ok[_pep_h_idx]=$((_pep_host_ok[_pep_h_idx] + 1)) ;;
    esac
    if [[ -z "${_pep_host_codes[_pep_h_idx]}" ]]; then
      _pep_host_codes[_pep_h_idx]="${_pep_code}"
    else
      _pep_host_codes[_pep_h_idx]="${_pep_host_codes[_pep_h_idx]},${_pep_code}"
    fi
    _pep_h_idx=$((_pep_h_idx + 1))
  done
  if [[ "${_pep_s}" -lt "${_pep_samples}" ]]; then
    sleep "${_pep_interval}"
  fi
done
```

with exactly this:

```bash
function _public_endpoint_probe_sample() {
  local code
  code="$(curl -s --max-time 3 -o /dev/null -w '%{http_code}' -- "https://$2/" 2>/dev/null || true)"
  [[ "${code}" =~ ^[0-9]{3}$ ]] || code=000
  printf '%s %s\n' "$1" "${code}"
}

function _public_endpoint_probe_round() {
  local idx=0 host
  for host in "${_pep_hosts[@]}"; do
    _public_endpoint_probe_sample "${idx}" "${host}" &
    idx=$((idx + 1))
  done
  wait
}

for ((_pep_s = 1; _pep_s <= _pep_samples; _pep_s++)); do
  while read -r _pep_h_idx _pep_code; do
    case "${_pep_code}" in
      2??|3??|401|403) _pep_host_ok[_pep_h_idx]=$((_pep_host_ok[_pep_h_idx] + 1)) ;;
    esac
    _pep_host_codes[_pep_h_idx]="${_pep_host_codes[_pep_h_idx]:+${_pep_host_codes[_pep_h_idx]},}${_pep_code}"
  done < <(_public_endpoint_probe_round)
  if [[ "${_pep_s}" -lt "${_pep_samples}" ]]; then
    sleep "${_pep_interval}"
  fi
done
```

How it works:

- Each round starts one background `curl` per host and the next round starts only when all have answered or timed out.
  The reading loop also ends only when every background job has closed the pipe, so `wait` states the intent and is not
  what enforces it.
- Each line carries the host's index, so answers that arrive out of order still land on the right host. A line is a few
  bytes, well under the pipe's atomic write size, so lines cannot mix.
- `curl` prints `000` itself on failure and the old `|| echo 000` added a second one, giving `000000`. Anything that is not
  exactly three digits now becomes `000`.
- Defaults, the verdict rules, the JSON shape, the host order and the exit codes do not change. `_probe_run`'s 60 s limit does not change:
  it stays the guard against a hung probe, and a probe that hits it still reads `unknown`.
- Worst case with the defaults: 5 rounds x 3 s + 4 pauses x 2 s = 23 s for any number of hosts (was 143 s for 9).

### Change 2: `scripts/tests/bin/public_endpoint_probe_hosts.bats` (existing test, two lines)

The test compares the order of `curl` calls with the order in the config. Calls now start together, so that order is no
longer fixed. Compare sorted lists in both places; the test still proves one call per distinct host:

- `[ "$(cat "$PEP_CALLS")" = "$(printf 'https://a.example/\nhttps://b.example/')" ]` becomes
  `[ "$(sort "$PEP_CALLS")" = "$(printf 'https://a.example/\nhttps://b.example/')" ]`
- `[ "$(cat "$PEP_CALLS")" = "$expected" ]` becomes `[ "$(sort "$PEP_CALLS")" = "$(sort <<<"$expected")" ]`

### Change 3: new `scripts/tests/bin/public_endpoint_probe_parallel.bats`, exactly this file

```bash
#!/usr/bin/env bats

setup() {
  ROOT="$(cd "${BATS_TEST_DIRNAME}/../../.." && pwd)"
  PROBE="${PEP_PROBE:-$ROOT/bin/public-endpoint-probe}"
  BASH_UNDER_TEST="${BASH_UNDER_TEST:-bash}"
  SHIM="$BATS_TEST_TMPDIR/shim"; LOG="$BATS_TEST_TMPDIR/log"; CFG="$BATS_TEST_TMPDIR/config.yml"
  mkdir -p "$SHIM" "$LOG"
  export LOG PATH="$SHIM:$PATH"
  printf '#!/bin/sh\necho "$@" >> "$LOG/sleeps"\n' > "$SHIM/sleep"
  cat > "$SHIM/curl" <<'STUB'
#!/bin/sh
for a in "$@"; do url="$a"; done
h="${url#https://}"; h="${h%/}"
echo "$*" >> "$LOG/args"
n=$(( $(cat "$LOG/n.$h" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$LOG/n.$h"
. "$LOG/behave"
STUB
  chmod +x "$SHIM/sleep" "$SHIM/curl"
}

_hosts() {
  echo "ingress:" > "$CFG"
  local h
  for h in "$@"; do printf '  - hostname: %s\n    service: x\n' "$h" >> "$CFG"; done
}

_probe() { run "$BASH_UNDER_TEST" "$PROBE" --config "$CFG" "$@"; }

@test "all hosts of a round are requested at the same time" {
  _hosts h1.test h2.test h3.test h4.test h5.test h6.test h7.test h8.test h9.test
  cat > "$LOG/behave" <<'B'
: > "$LOG/up.$n.$h"; i=0
while [ "$(ls "$LOG" | grep -c "^up\.$n\.")" -lt 9 ]; do
  i=$((i + 1)); [ "$i" -le 60 ] || { printf 000; exit 28; }; /bin/sleep 0.05
done
printf 200
B
  _probe --samples 1 --min-ok 1 --json
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$LOG/args" | tr -d ' ')" = 9 ]
}

@test "default time budget is five rounds of three seconds plus four pauses of two" {
  _hosts h1.test h2.test
  echo 'printf 200' > "$LOG/behave"
  _probe --json
  [ "$status" -eq 0 ]
  [ "$(cat "$LOG/n.h1.test")" = 5 ]
  [ "$(grep -c -- '--max-time 3 ' "$LOG/args")" = 10 ]
  [ "$(wc -l < "$LOG/args" | tr -d ' ')" = 10 ]
  [ "$(tr '\n' ' ' < "$LOG/sleeps")" = "2 2 2 2 " ]
}

@test "each result stays with its host when answers arrive in reverse order" {
  _hosts h1.test h2.test h3.test
  cat > "$LOG/behave" <<'B'
case "$h" in h1.test) /bin/sleep 0.6; printf 200;; h2.test) /bin/sleep 0.3; printf 502;; *) printf 403;; esac
B
  _probe --samples 2 --min-ok 2 --json
  [ "$status" -eq 1 ]
  [ "$output" = '{"verdict":"single-service","samples":2,"min_ok":2,"hosts":[{"host":"h1.test","ok":2,"total":2,"codes":["200","200"],"healthy":true},{"host":"h2.test","ok":0,"total":2,"codes":["502","502"],"healthy":false},{"host":"h3.test","ok":2,"total":2,"codes":["403","403"],"healthy":true}]}' ]
}

@test "a failed or silent curl is one 000 and all hosts failing is edge-down" {
  _hosts h1.test h2.test
  cat > "$LOG/behave" <<'B'
[ "$h" = h1.test ] && { printf 000; exit 28; }
exit 6
B
  _probe --samples 2 --min-ok 1 --json
  [ "$status" -eq 2 ]
  [ "$output" = '{"verdict":"edge-down","samples":2,"min_ok":1,"hosts":[{"host":"h1.test","ok":0,"total":2,"codes":["000","000"],"healthy":false},{"host":"h2.test","ok":0,"total":2,"codes":["000","000"],"healthy":false}]}' ]
}

@test "three good answers out of five are healthy and two are not" {
  _hosts h1.test h2.test
  cat > "$LOG/behave" <<'B'
case "$h.$n" in h1.test.[135]|h2.test.[24]) printf 302;; *) printf 503;; esac
B
  _probe --json
  [ "$status" -eq 1 ]
  [[ "$output" == *'"host":"h1.test","ok":3,"total":5,"codes":["302","503","302","503","302"],"healthy":true'* ]] || false
  [[ "$output" == *'"host":"h2.test","ok":2,"total":5,"codes":["503","302","503","302","503"],"healthy":false'* ]] || false
}
```

### Change 4: docs

- `docs/guides/hermes.md`, the `reachability` item: add "All hosts are asked at the same time, so a full outage is reported within about 23 seconds instead of running into the 60-second limit and reading `unknown`."
- `CHANGELOG.md`, `[Unreleased] — v1.50.0`, `### Fixed`: "**Hermes reports a full public outage as an outage.** The public check asked each address in turn and ran out of time when none answered, so it read `unknown`; it now asks all of them at once."

## Files

| File | Change |
|---|---|
| `bin/public-endpoint-probe` | change 1 |
| `scripts/tests/bin/public_endpoint_probe_hosts.bats` | change 2 |
| `scripts/tests/bin/public_endpoint_probe_parallel.bats` | new, change 3 |
| `docs/guides/hermes.md` | change 4 |
| `CHANGELOG.md` | change 4 |

## Contract readers

By grep of `public-endpoint-probe` in `bin scripts Makefile docs .github`, 2026-12-12. The output format is unchanged, so no reader changes.

- `scripts/lib/hermes/sensors.py:537` runs it with `--json`; reads `verdict`, `hosts[].healthy`, `hosts[].host` and exit code 3. It does not read `codes`.
- `Makefile:437` passes `SAMPLES`, `INTERVAL`, `MIN_OK`, `JSON` through.
- `docs/howto/hub-rebuild-from-gitops-vault.md:257` expects `verdict: ok`.
- `scripts/tests/bin/public_endpoint_probe_hosts.bats:16,20`: change 2.
- Planned: plan 5 (`docs/plans/v1.50.0-autonomous-incident-investigation.md`) reads the same JSON and depends on this fix.
- Writers of the JSON: this script only.

## Proof of external behaviour (m4, 2026-12-12; hub versions read over ssh the same day)

- The hub and m4 both run `/usr/bin/curl` 8.7.1; no other `curl` is on the Hermes launchd `PATH` on the hub. Hub bash: 5.3.20 (Homebrew), `/bin/bash` 3.2.57.
- `curl --max-time 3` to one address that never answers (TEST-NET, 192.0.2.1): prints `000`, 3.01 s.
- `--max-time` also bounds slow name lookup: a name whose lookup takes 5.0 s in the system resolver ends at 1.01 s with `--max-time 1`.
- Nine such addresses, default options: 23.2 s under bash 3.2 and 5.3; nine such names: 23.2 s under bash 3.2. Verdict `edge-down`.
- Through the real `sensors.reachability` with a 60 s limit: today's script `unknown` after 60.0 s; the new one `degraded`, `edge-down 9/9 hosts failing`, after 23.2 s.

## Rules

`shellcheck -S warning bin/public-endpoint-probe`; both bats files under Homebrew bash and again with `BASH_UNDER_TEST=/bin/bash` (the new file) ; `python3 -m pytest -q scripts/tests/hermes -k reachab`; LF endings; bash 3.2 compatible.

## Definition of Done

- [ ] Changes 1-4 made exactly; the two bats files pass under both shells.
- [ ] The new file run against the pre-fix script (`PEP_PROBE=<copy of the old script in a scratch bin/ beside scripts/>`): tests 1 and 4 fail, 2, 3 and 5 pass.
- [ ] Each mutant below applied once, red as listed, then restored.
- [ ] Report the output. Do not commit, push, open a PR, edit `memory-bank/`, skip hooks, or touch any file not listed.

## Acceptance

```yaml
must:
  - id: M1
    text: With the default options, a probe of any number of hosts that never answer ends within about 23 seconds with the verdict edge-down, so the Hermes sensor reports degraded and not unknown.
  - id: M2
    text: Every answer is counted for the host it came from, hosts stay in config order, and the JSON shape, verdict rules and exit codes are unchanged.
must_not:
  - id: N1
    text: The hosts of a round are asked one after another.   # red on pre-fix: test 1
  - id: N2
    text: A failed request is recorded as anything other than one 000.   # red on pre-fix: test 4
  - id: N3
    text: The per-request limit, the number of rounds or the pause grows past the 60 second runner limit unnoticed.   # green on pre-fix (invariant); mutants M2, M6
evidence:
  - id: E1
    kind: offline
    proves: [M1, M2, N1, N2, N3]
    command: by Claude on m4 - both bats files under bash 5 and 3.2, pre-fix red, all mutants, and the real sensor against nine addresses that never answer, before and after
    intent: "On my Mac, Claude points the check at nine addresses that never answer. Before the fix Hermes gives up after 60 seconds and says unknown. After the fix it says all nine are down in about 23 seconds. Tests also show that answers are never credited to the wrong address. This uses made-up addresses, not a real outage."
  - id: E2
    kind: live
    proves: [M2]
    command: by the operator's hub promote, then Claude read-only on m5 - time bin/public-endpoint-probe --json once, and read the next Hermes cycle's reachability record
    intent: "After the next hub update, the check on the hub still says all the real addresses are fine, finishes well inside 60 seconds, and Hermes shows them healthy. Nobody causes an outage for this, so it does not show how a real one looks."
interface:
  - bin/public-endpoint-probe (same options, JSON and exit codes; requests of a round run in parallel)
```

### Mutants (run 2026-12-12 in a scratch copy, each applied once, same result under bash 5.3 and 3.2)

| Id | Before -> after in `bin/public-endpoint-probe` | Red tests |
|---|---|---|
| M1 | `"${idx}" "${host}" &` -> no `&` | 1 |
| M2 | `--max-time 3 ` -> `--max-time 30 ` | 2 |
| M3 | first `printf` argument `"$1"` -> `"0"` | 1, 2, 3, 4, 5 |
| M4 | `\|\| code=000` -> `\|\| true` | 4 |
| M5 | drop the `${_pep_host_codes[...]:+...,}` prefix | 3, 4, 5 |
| M6 | `sleep "${_pep_interval}"` -> `:` | 2 |

Pre-fix script: tests 1 and 4 red.

## Known limits

- Still not shown: what a real loss of the hub's uplink looks like. Fast failures already worked; hanging ones now do.
- Hermes pages only after the sensor has been bad three cycles in a row (`threshold=2`), as before.
- `--samples` or `--interval` set by hand through `make` can still take longer than 60 s; only Hermes has the limit and it uses the defaults.
