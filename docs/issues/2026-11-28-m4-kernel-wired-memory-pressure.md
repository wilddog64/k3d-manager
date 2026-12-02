# M4 memory pressure — 2026-11-28 night (post-incident note)

**Status:** mitigated, not fixed — root cause is kernel-wired memory; the only reliable fix is a reboot, which is the operator's decision
**Host:** m4-air (24 GB), uptime 22 days 12 h at 20:04 PST
**Reported by:** operator ("our session become sluggish", `top` screenshot); handled by Claude while the operator slept, per "do your best to cleanup this memory issues without me" and "should be fine to restart m4 orbstack right?"

## Symptom

`top`: 23 GB used, **22 GB wired**, 60 MB free, compressor 611 MB, ~155 M swap-ins / 158 M swap-outs since boot,
29 % system CPU, 61 stuck processes. Everything on the machine felt slow, including this Claude session.

## Findings (read-only checks, 20:00–20:20 PST)

| Check | Result | Conclusion |
|---|---|---|
| `vm_stat` | 1,399,528 wired pages × 16 KB = **21.4 GB wired**; 3,991 free pages; swap 2.15 of 3 GB used | almost all RAM is wired, so macOS can only squeeze normal apps into the compressor and swap |
| Process RSS (top 12) | largest is this Claude session at 183 MB; everything else < 100 MB | no user process is holding the memory; apps are squeezed, not big |
| OrbStack | running, **0 containers, Kubernetes off, no Linux machines**, memory cap 8 GiB | idle; suspected first |
| **OrbStack stopped** (`orbctl stop`, operator OK'd a restart) | wired **21.4 GB before and after** | **OrbStack was not the cause** |
| Ollama | `ollama serve` up 22 days, `ollama ps` shows **no model loaded** | not the cause |
| GPU / Apple Intelligence | GPU "Alloc system memory" ≈ 0.58 GB; Apple on-device inference services idle | not the cause |
| kubectl context | `ubuntu-hostinger` (remote k3s) | nothing local; not touched |
| Third-party kernel/system extensions | none in `kmutil`; one system extension: **Tailscale network extension** | the only third-party code in the kernel's networking path; possible contributor, unproven |
| Leftover processes | two `pytest` processes stuck in uninterruptible state for **7 and 6 days** (PIDs 64281, 87980; an old session's scratch test and `test_web_console_totp.py`) | killed; small, but they were part of the "stuck" count |

**Root cause (best evidence, not proven):** ~21 GB of memory wired by the macOS kernel itself, grown over 22 days of
uptime. No user process, VM, container, GPU model or Ollama model accounts for it. Kernel memory cannot be inspected
further without `sudo` (`zprint`), which Claude does not use. Typical causes on a long-running Mac: a kernel-side leak
in a network or filesystem path (Tailscale's extension is the only third-party candidate), or heavy process churn
(this machine runs thousands of short test processes per dispatch land).

## What was done

1. **Stopped OrbStack** (`orbctl stop`). It was idle and freed no wired memory, so it was **left stopped** to give the
   rest of the machine its working pages back. Nothing on the M4 uses it today (no containers, no machines, no local
   cluster). Start it again any time: `orbctl start`.
2. **Killed the two week-old stuck `pytest` processes** (64281, 87980).
3. **Did not** restart Tailscale (it may carry remote access), stop Ollama (no model loaded, negligible), or reboot.

## What was not done, and why

- **Reboot** — the only reliable way to release kernel-wired memory. Not done because:
  - `/private/tmp/k3dm-captures-2026-11-28` (496 KB) holds the capture kit's sitting 2/3 results and the c8 scratch;
    `/private/tmp` is cleared on reboot. Collect or copy it first (the kit's `collect` step, or copy the folder).
  - The memory-bank rule from the capture sittings says not to reboot the M4 until the kit's scratch is collected.
  - A reboot is the operator's decision.

## Recommendation for the operator

1. Copy or collect `/private/tmp/k3dm-captures-2026-11-28`, then **reboot the M4**. Expect wired memory to drop to a
   few GB.
2. After the reboot, watch wired memory daily (`vm_stat`, or a Hermes sensor: wired > 12 GB → notice). If it climbs
   again by several GB per day, test the Tailscale hypothesis: quit Tailscale for a day (only if remote access does not
   depend on it) and compare the growth.
3. Keep OrbStack stopped unless a local container or cluster is needed.

## Later idea (not filed)

A Hermes sensor for host memory on the M4 and M5 (wired, free, swap used) with a status-channel notice, so this shows
up before the operator notices sluggishness.

## Post-reboot baseline

- 2026-11-29 04:27 PST (uptime 5 min): wired 1.6 GB (`vm_stat`, wired down × page size). Capture scratch restored to
  `/private/tmp/k3dm-captures-2026-11-28` from the backup (`diff -rq` identical).
- Next readings: once a day; compare the growth rate against ~1 GB/day (21.4 GB over 22 days before the reboot).
