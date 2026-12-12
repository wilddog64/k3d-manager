# Claude verification of c1 (Luna run 1) — written 2026-12-12T03:10:26Z, before reading any Astra output
Diff: tunnel.sh +36/-?, vars.sh, launchd-daemons.md, tunnel.bats +129. Gates: bats 32/32 bash 5 and 3.2; shellcheck ok.
Defect 1 (blocking): _tunnel_bind_differs pipes `pgrep -f` (prints PIDs only; real m4 capture: "373", "396") into
grep for "-L <bind>:<port>:" — never matches, so it always reports "differs": every tunnel_start stops and restarts a
healthy loopback tunnel; the idempotence path is dead. Tests pass only because pgrep stubs print full command lines
(tunnel.bats ~359-385 style), not real output. Fix: pgrep -lf (macOS prints "<pid> <cmdline>"), stubs from a real
capture, plus one stub-free test with a real process.
Otherwise matches spec: defaults both places, validation in tunnel_start and _tunnel_write_plist, stop before rewrite.
