#!/usr/bin/env bats
# shellcheck disable=SC2016,SC2086 # Literal shell syntax and deliberate word splitting are test inputs.

MAKEFILE="${BATS_TEST_DIRNAME}/../../../Makefile"
setup() {
  WORK="${BATS_TEST_TMPDIR}/work"
  LOG="${BATS_TEST_TMPDIR}/calls"
  [[ "${WORK}" == "${BATS_TEST_TMPDIR}/"* ]] || false
  mkdir -p "${WORK}/bin"
  cp "${MAKEFILE}" "${WORK}/Makefile"
  export LOG
  cat > "${WORK}/bin/k3dm-flag" <<'STUB'
#!/bin/bash
printf 'arg=%s\n' "$@" >> "$LOG"
STUB
  chmod +x "${WORK}/bin/k3dm-flag"
}

@test "flag-set is declared phony" {
  run grep '^\.PHONY:.*flag-set' "${MAKEFILE}"
  [ "$status" -eq 0 ]
}

@test "flag-set passes literal arguments" {
  run make --no-print-directory -C "$WORK" flag-set FLAG=basket-cart-summary VARIANT=on 'REASON=fix "x" `y`; z'
  [ "$status" -eq 0 ]
  expected='arg=set
arg=--reason=fix "x" `y`; z
arg=--
arg=basket-cart-summary
arg=on'
  [ "$(cat "$LOG")" = "$expected" ]
  [ ! -e "$WORK/y" ]
}

@test "environment preserves dollar paren" {
  run env 'REASON=fix $(touch BOOM) y' FLAG=basket-cart-summary VARIANT=on make --no-print-directory -C "$WORK" flag-set
  [ "$status" -eq 0 ]
  grep -F 'arg=--reason=fix $(touch BOOM) y' "$LOG"
  [ ! -e "$WORK/BOOM" ]
}

@test "command-line reason is expanded by make" {
  run make --no-print-directory -C "$WORK" flag-set FLAG=basket-cart-summary VARIANT=on 'REASON=a $(touch BOOM) b'
  [ "$status" -eq 0 ]
  grep -F 'arg=--reason=a  b' "$LOG"
  [ ! -e "$WORK/BOOM" ]
}

@test "flag-set refuses missing variables" {
  for args in 'VARIANT=on REASON=x' 'FLAG=x REASON=x' 'FLAG=x VARIANT=on'; do
    run env -u FLAG -u VARIANT -u REASON make --no-print-directory -C "$WORK" flag-set $args
    [ "$status" -ne 0 ]
    [[ "$output" == *'usage: make flag-set'* ]] || false
    [ ! -s "$LOG" ]
  done
}

@test "help lists flag-set" {
  run make --no-print-directory -C "$WORK" help
  [ "$status" -eq 0 ]
  [[ "$output" == *'make flag-set'* ]] || false
}
