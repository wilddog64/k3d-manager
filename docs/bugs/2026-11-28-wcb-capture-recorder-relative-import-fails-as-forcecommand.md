# wcb-capture: recorder.py crashes as sshd ForceCommand (relative import under `python3 -IS`)

**Status:** LIVE-VERIFIED 2026-11-28 — `a2873bcc` (Flash); R-E3 live: recorder ran as ForceCommand through every sitting-2 round (c5 to done, c4-login1/2, c15-a/b, c13)
**Fix commit:** a2873bcc
**Live evidence:** 2026-11-28 · run sitting2-c5-to-c15b-1548-1623PST · env m4-air+iPad-Safari · scenario recorder-as-forcecommand · commit de37f116 · proves fix
**Priority:** P1 (every browser round runs the recorder; sitting 2 cannot proceed; no workaround — the root copy is hash-checked)
**Introduced by:** `7d51ca09` (capture kit a1)
**Should have been caught by:** offline test (tests import `wcb_capture.recorder` as a package; none runs the file as a script the way sshd does)
**Introducing change reviewed:** yes (both)
**Prior art:** `ls docs/bugs/*recorder*` none; find-similar-docs not run (vector store unavailable)
**Approval:** operator 2026-11-28 (P1; dispatch to Flash per "otherwise, just deploy to flash"); intents pending

## What happened

iPad Safari, logged in via One-time PIN as `cliang@3ai-talk.org` (the fix for the principal bug); sshd accepted the
login and ran `ForceCommand /private/var/db/k3dm-capture-2026-11-28/recorder.py c5`, which printed:

```
File "/private/var/db/k3dm-capture-2026-11-28/recorder.py", line 14, in <module>
    from . import isolation
ImportError: attempted relative import with no known parent package
```

Reproduced offline by Claude (m4-air, 2026-11-28): copy `recorder.py` and `isolation.py` into an empty directory and run
`/Library/Developer/CommandLineTools/usr/bin/python3 -IS <dir>/recorder.py c5` → the same ImportError. `-I` removes the
script's directory from `sys.path` (and there is no package), so neither form of import finds the sibling.

## Fix (child C, Flash)

`scripts/lib/wcb_capture/recorder.py` only: keep `from . import isolation` when imported as the package module; when
run as a script (`__package__` empty), load `isolation` from the file next to the script —
`Path(__file__).resolve().parent / 'isolation.py'` — with `importlib.util.spec_from_file_location` and
`module_from_spec`, registering it as `sys.modules['isolation']`. No `sys.path` change. The directory is the root
scratch `(2)`, root-owned `0755`, and `isolation.py` there is hash-checked by `rootd --expect` before any profile runs, so
the sibling file is the reviewed one.

Test: run the real file as a subprocess, as sshd does —
`/Library/Developer/CommandLineTools/usr/bin/python3 -IS <tmp>/recorder.py zz` after copying `recorder.py` and
`isolation.py` into `<tmp>` → exit 2 and stderr `recorder refused: unknown profile` (or the exact refusal text
`main` prints), and no `ImportError`. Use `sys.executable -I -S` if the CLT interpreter is absent. Red on pre-fix.
Must not create or write anything under `/private/tmp/k3dm-captures-*` (the `zz` profile is refused before any scratch
access; assert by running with `HOME` and `TMPDIR` pointed at the test's tmp dir and checking no `k3dm-captures-*` is
created there).

## Operator rerun after landing

No `down`. Ctrl-C windows 3, 2, 1 → `git pull` → `bin/k3dm-wcb-capture stage` (`yes`, no token paste) → window 1 with the
new line → window 2 `browser-up` → window 3 connector → iPad Private tab → One-time PIN → `cliang@3ai-talk.org`.

## Acceptance

```yaml
must:
  - id: R-M1
    text: "running recorder.py as a script with python3 -IS from a directory holding only recorder.py and isolation.py imports isolation and reaches main (an unknown profile is refused with exit 2), no ImportError"
  - id: R-M2
    text: "importing wcb_capture.recorder as a package module still works and uses the package isolation (existing tests pass unchanged)"
must_not:
  - id: R-N1
    text: "recorder modifies sys.path, imports isolation from any directory other than its own file's directory, or loads any module other than isolation that way"
evidence:
  - id: R-E1
    proves: [R-M1, R-N1]
    kind: offline
    intent: "Shows the recorder actually starts when sshd runs it on its own, the way your iPad login does, instead of crashing on its first line."
    how: "new subprocess test in scripts/tests/bin/test_wcb_capture_browser.py (red on pre-fix code); R-N1 by mutants Claude runs at verification (sys.path.insert of the dir; loading from cwd)"
  - id: R-E2
    proves: [R-M2]
    kind: offline
    intent: "Shows the existing recorder tests still pass, so nothing else about the recorder changed."
    how: "python3 -m pytest scripts/tests/bin/test_wcb_capture_browser.py scripts/tests/bin/test_wcb_capture_e2e.py -q"
  - id: R-E3
    proves: [R-M1]
    kind: live
    intent: "You log in from the iPad and see the kit's 'press Return within 120 seconds' prompt instead of a Python error."
    how: "operator sitting 2 round c5 after the rerun"
interface:
  - "recorder.main(argv) and Recorder signatures unchanged; the file's shebang unchanged"
```

## Files

| File | Change |
|---|---|
| `scripts/lib/wcb_capture/recorder.py` | import fallback only |
| `scripts/tests/bin/test_wcb_capture_browser.py` | add R-E1 test |

**Intent approved:** operator, 2026-11-28
