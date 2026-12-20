# Duet (Fable-level) blind review — combined /ask guard fix rev 2 (2026-12-16)

Self-contained prompt pasted by the operator into Claude Duet (promo credit); result relayed to Claude Code as "From Duet:". Claude verified each finding on m4 (bash 3.2.57 and 5.3.20) before folding.

Duet: prototype of Q+R (bash 5.2) accepted 2.1.347, 2.1.348, `-l`, quoted inner; refused one-G change, block twice, home with space. Verdict **ready after fixes**.

| # | Sev | Finding | Claude's check | Folded |
|---|---|---|---|---|
| 1 | should-fix | unquoted `${p/x/$b}` builders: bash 5.2+ patsub_replacement turns `&` into the match, corrupting `&&` | confirmed in 5.3.20 (`evaleval`); also affected Claude's own prototype t12-t14; clean builders still refused in both shells | R6 builder rule + block-count/`evaleval` asserts |
| 2 | should-fix | "inner cannot contain a bare `'`" false after Part Q; head text can be inside eval | raw prelude cannot contain the head (char after `unsetenv'` is `"`); decoded text can; decodes exactly | step 1 reworded; R7 |
| 3 | should-fix | `printenv PATH` allowlisted? | yes: A7 runs `printenv LC_ALL` through the wrapper | R5 note |
| 4 | should-fix | pin the bash line, single-quoted | agreed | step 2 |
| 5 | nit | G shape fails closed for spaces / other config dir; accepts `..` | agreed (hub has none) | step 2 note |
| 6 | nit | mutant r7: strip anywhere | agreed | E1 |
| 7 | nit | dropping Claude Code's rm-guard | wrapper refuses `rm` in every mode (`bin/k3dm-ask-bash:136`) | step 5 note |
| 8 | nit | next prelude drift refuses all again; distinct log tag | agreed; belongs to the pin/canary child spec | bug doc pin section |
