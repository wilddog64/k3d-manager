#!/usr/bin/env bats
bats_require_minimum_version 1.5.0

setup() {
  _command_exist() { return 0; }
  _is_mac() { return 0; }
  sleep() { :; }
  export -f _command_exist _is_mac sleep
  source "scripts/plugins/gemini.sh"
  export AGY_RECORD="${BATS_TEST_TMPDIR}/agy-record"
  : > "$AGY_RECORD"
  export AGY_FIXTURE="$PWD/scripts/tests/fixtures/agy-models-1.5.21.txt"
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; return 0; fi; }
  export -f agy
  [ "$(type -t agy)" = function ]
  [ "$(type -t agy)" = function ]
}

@test "_gemini_ensure_github_session: returns 0 when gemini succeeds" {
  _ensure_gemini() { return 0; }; _info() { :; }
  agy() { [[ "$1" == models ]] && { echo "models" >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; return; }; echo "prompt $*" >> "$AGY_RECORD"; return 0; }
  export -f _ensure_gemini _info agy
  [ "$(type -t agy)" = function ]
  run _gemini_ensure_github_session
  [ "$(type -t agy)" = function ]
  [ "$status" -eq 0 ]
}

@test "_gemini_ensure_github_session: returns 1 when gemini fails" {
  _ensure_gemini() { return 0; }; _info() { :; }
  agy() { [[ "$1" == models ]] && { echo "models" >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; return; }; echo "prompt $*" >> "$AGY_RECORD"; return 1; }
  export -f _ensure_gemini _info agy
  [ "$(type -t agy)" = function ]
  run _gemini_ensure_github_session
  [ "$(type -t agy)" = function ]
  [ "$status" -eq 1 ]
}

@test "_agy_prompt: succeeds on first fixture model" {
  _info() { :; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; [[ "$2" == gemini-4-neon-medium ]] && echo ok && return 0; return 1; fi; }
  export -f _info agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt "test prompt"
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [[ "$output" == *ok* ]]
  grep -q 'model gemini-4-neon-medium' "$AGY_RECORD"
}

@test "_agy_prompt: falls back to next fixture model on 429" {
  _info() { :; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; [[ "$2" == gemini-4-neon-medium ]] && { echo '429 RESOURCE_EXHAUSTED rateLimitExceeded'; return 1; }; [[ "$2" == gemini-4-neon-low ]] && echo ok && return 0; return 1; fi; }
  export -f _info agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt "test prompt"
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [[ "$output" == *ok* ]]
}

@test "_agy_prompt: fails when all models exhausted" {
  _info() { :; }; _err() { echo "$*"; exit 1; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; echo '429 RESOURCE_EXHAUSTED rateLimitExceeded'; return 1; fi; }
  export -f _info _err agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt "test prompt"
  [ "$(type -t agy)" = function ]; [ "$status" -ne 0 ]; [[ "$output" == *'All agy models exhausted'* ]]
}

@test "_agy_prompt: passes --dangerously-skip-permissions when requested" {
  _info() { :; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2 $*" >> "$AGY_RECORD"; [[ " $* " == *' --dangerously-skip-permissions '* ]] || return 1; echo ok; fi; }
  export -f _info agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt "test prompt" --dangerously-skip-permissions
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [[ "$output" == *ok* ]]
}

@test "_agy_prompt: creates workspace temp dir" {
  _info() { :; }; HOME="${BATS_TEST_TMPDIR}"
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo ok; fi; }
  export -f _info agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt "test prompt"
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [ -d "${BATS_TEST_TMPDIR}/.gemini/tmp/k3d-manager" ]
}

@test "models follow fixture priority and exclude unapproved IDs" {
  _info() { :; }; _err() { echo "$*"; exit 1; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; echo ModelNotFoundError; return 1; fi; }
  export -f _info _err agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt x
  [ "$(type -t agy)" = function ]; [ "$status" -ne 0 ]; [[ "$output" == *'All agy models exhausted'* ]]
  [ "$(awk '/^model / {print $2}' "$AGY_RECORD" | tr '\n' ' ' | sed 's/ $//')" = "gemini-4-neon-medium gemini-4-neon-low gemini-4-hydrogen-medium" ]
  run ! grep -E '^model (gemini-4-neon-high|gemini-4-neon-xhigh|gemini-4-carbon-|gemini-pro-orchestrator|gemini-4-hydrogen-(low|high|xhigh)|claude-)' "$AGY_RECORD"
}

@test "Flash sorts after Hydrogen" {
  _info() { :; }; _err() { echo "$*"; exit 1; }
  agy() { if [[ "$1" == models ]]; then cat "$AGY_FIXTURE"; printf 'gemini-3.8-flash-medium\tx\n'; else echo "model $2" >> "$AGY_RECORD"; echo ModelNotFoundError; return 1; fi; }
  export -f _info _err agy
  run _agy_prompt x
  [ "$status" -ne 0 ]
  [ "$(awk '/^model / {print $2}' "$AGY_RECORD" | tr '\n' ' ' | sed 's/ $//')" = "gemini-4-neon-medium gemini-4-neon-low gemini-4-hydrogen-medium gemini-3.8-flash-medium" ]
}

@test "Argon is never picked even when historical capture lists it" {
  _info() { :; }; _err() { echo "$*"; exit 1; }
  export AGY_FIXTURE="$PWD/scripts/tests/fixtures/agy-models-1.5.20.txt"
  agy() { if [[ "$1" == models ]]; then cat "$AGY_FIXTURE"; else echo "model $2" >> "$AGY_RECORD"; echo ModelNotFoundError; return 1; fi; }
  export -f _info _err agy
  run _agy_prompt x
  [ "$status" -ne 0 ]
  [ "$(awk '/^model / {print $2}' "$AGY_RECORD" | tr '\n' ' ' | sed 's/ $//')" = "gemini-3.8-flash-medium" ]
  run ! grep -q '^model gemini-4-argon-' "$AGY_RECORD"
}

@test "flash models sort numerically for either input order and two digit majors" {
  _info() { :; }
  agy() { if [[ "$1" == models ]]; then printf '3.8\tx\n3.10\tx\n' | while IFS= read -r l; do printf 'gemini-%s-flash-medium\tlabel\n' "${l%%$'\t'*}"; done; else echo "$2" >> "$AGY_RECORD"; return 1; fi; }
  export -f _info agy
  [ "$(type -t agy)" = function ]
  models_wrapper() { _gemini_models && printf '%s\n' "${_GEMINI_MODELS[@]}"; }
  export -f models_wrapper
  run models_wrapper; [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1)" = gemini-3.10-flash-medium ] || { echo "actual model order: $output"; false; }
  agy() { if [[ "$1" == models ]]; then printf '3.10\tx\n3.8\tx\n' | while IFS= read -r l; do printf 'gemini-%s-flash-medium\tlabel\n' "${l%%$'\t'*}"; done; else echo "$2" >> "$AGY_RECORD"; return 1; fi; }
  export -f agy
  [ "$(type -t agy)" = function ]
  run models_wrapper; [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1)" = gemini-3.10-flash-medium ]
  : > "$AGY_RECORD"
  agy() { if [[ "$1" == models ]]; then printf 'gemini-10-flash-medium\tx\ngemini-9.9-flash-medium\tx\n'; else echo "$2" >> "$AGY_RECORD"; return 1; fi; }
  export -f agy
  [ "$(type -t agy)" = function ]
  run models_wrapper; [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | head -n 1)" = gemini-10-flash-medium ] || { echo "actual model order: $output"; false; }
}

@test "agy models failure stops before any model call" {
  _err() { echo "$*"; exit 1; }
  agy() { [[ "$1" == models ]] && { echo models-failed >> "$AGY_RECORD"; echo 'not logged in'; return 1; }; echo "model $2" >> "$AGY_RECORD"; }
  export -f _err agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt x
  [ "$(type -t agy)" = function ]; [ "$status" -ne 0 ]; [[ "$output" == *'no usable agy model'* ]]
  run ! grep -q '^model ' "$AGY_RECORD"
}

@test "agy models preamble without usable IDs fails" {
  _err() { echo "$*"; exit 1; }
  agy() { [[ "$1" == models ]] && { echo 'Fetching available models...'; return 0; }; echo "model $2" >> "$AGY_RECORD"; }
  export -f _err agy
  [ "$(type -t agy)" = function ]
  run _agy_prompt x
  [ "$(type -t agy)" = function ]; [ "$status" -ne 0 ]; [[ "$output" == *'no usable agy model'* ]]
  run ! grep -q '^model ' "$AGY_RECORD"
}

@test "agy models are loaded once per shell" {
  _info() { :; }
  agy() { if [[ "$1" == models ]]; then echo models >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; else echo ok; fi; }
  wrapper() { _agy_prompt x >/dev/null; _agy_prompt y >/dev/null; }
  export -f _info agy wrapper
  [ "$(type -t agy)" = function ]
  run wrapper
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [ "$(grep -c '^models$' "$AGY_RECORD")" -eq 1 ]
}

@test "sourcing is side effect free and prompt use loads models" {
  agy() { echo called >> "$AGY_RECORD"; cat "$AGY_FIXTURE"; }
  export -f agy
  [ "$(type -t agy)" = function ]
  source "scripts/plugins/gemini.sh"
  [ "$(type -t agy)" = function ]; [ ! -s "$AGY_RECORD" ]
  _info() { :; }; export -f _info
  run _agy_prompt x
  [ "$(type -t agy)" = function ]; [ "$status" -eq 0 ]; [ -s "$AGY_RECORD" ]
}

@test "gemini.sh has no hardcoded versioned model IDs" {
  [ "$(grep -cE 'gemini-[0-9]+\.[0-9]+' scripts/plugins/gemini.sh || true)" -eq 0 ]
}
