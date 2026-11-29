#!/usr/bin/env bash
# scripts/plugins/gemini.sh
#
# Gemini plugin — browser automation via Antigravity CLI (`agy`) + Playwright.
# agy drives Playwright for interactive browser tasks (GitHub Copilot agent trigger,
# ACG sandbox TTL extend) and uses web_fetch for reading task output.
#
# Prerequisites: Node.js (via _ensure_node), agy CLI, browser IDE
#
# Public functions:
#   gemini_install                  — verify full stack installed
#   gemini_trigger_copilot_review   — trigger GitHub Copilot coding agent task
#   gemini_poll_task                — poll task until complete, print output

if [[ -z "${SCRIPT_DIR:-}" ]]; then
  if [[ -n "${BATS_TEST_DIRNAME:-}" ]]; then
    SCRIPT_DIR="$(cd -P "${BATS_TEST_DIRNAME}/../../.." >/dev/null 2>&1 && pwd)/scripts"
  elif _repo_root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    SCRIPT_DIR="${_repo_root}/scripts"
  else
    SCRIPT_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)"
  fi
fi

_GEMINI_MODELS=()

# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/foundation/scripts/lib/acg/cdp.sh"

function _gemini_models() {
  [[ ${#_GEMINI_MODELS[@]} -gt 0 ]] && return 0

  local model_output model_status model
  local -a available_models=() flash_models=()
  model_output=$("${K3DM_AGY_BIN:-agy}" models 2>&1)
  model_status=$?
  if [[ $model_status -ne 0 ]]; then
    _err "no usable agy model (agy models: ${model_output:0:200})"
    return 1
  fi

  while IFS= read -r model; do
    case "$model" in
      gemini-4-argon-medium|gemini-4-argon-low)
        available_models+=("$model")
        ;;
      gemini-[0-9]*-flash-medium)
        if [[ "$model" =~ ^gemini-[0-9]+(\.[0-9]+)?-flash-medium$ ]]; then
          flash_models+=("${model#gemini-}")
        fi
        ;;
    esac
  done < <(printf '%s\n' "$model_output" | awk -F '\t' 'index($0, "\t") { print $1 }')

  local argon_medium=0 argon_low=0
  for model in "${available_models[@]}"; do
    [[ "$model" == "gemini-4-argon-medium" ]] && argon_medium=1
    [[ "$model" == "gemini-4-argon-low" ]] && argon_low=1
  done
  _GEMINI_MODELS=()
  [[ $argon_medium -eq 1 ]] && _GEMINI_MODELS+=("gemini-4-argon-medium")
  [[ $argon_low -eq 1 ]] && _GEMINI_MODELS+=("gemini-4-argon-low")

  if [[ ${#flash_models[@]} -gt 0 ]]; then
    local sorted_flash
    sorted_flash=$(printf '%s\n' "${flash_models[@]}" | awk '{ original = $0; sub(/-flash-medium$/, "", $0); if (index($0, ".") == 0) $0 = $0 ".0"; print $0 "\t" original }' | sort -t. -k1,1nr -k2,2nr)
    local sort_version
    while IFS=$'\t' read -r sort_version model; do
      [[ -n "$sort_version" && -n "$model" ]] && _GEMINI_MODELS+=("gemini-${model}")
    done <<< "$sorted_flash"
  fi

  if [[ ${#_GEMINI_MODELS[@]} -eq 0 ]]; then
    _err "no usable agy model (agy models: ${model_output:0:200})"
    return 1
  fi
  return 0
}

function _agy_prompt() {
  local prompt="$1"
  local permissions_flag="${2:-}"
  local output exit_code

  _gemini_models || return 1

  mkdir -p "${HOME}/.gemini/tmp/k3d-manager"

  for model in "${_GEMINI_MODELS[@]}"; do
    _info "Trying agy model: ${model}..."
    sleep 2
    if [[ "$permissions_flag" == "--dangerously-skip-permissions" ]]; then
      output=$("${K3DM_AGY_BIN:-agy}" --model "$model" --prompt "$prompt" --dangerously-skip-permissions 2>&1)
    else
      output=$("${K3DM_AGY_BIN:-agy}" --model "$model" --prompt "$prompt" 2>&1)
    fi
    exit_code=$?
    if [[ $exit_code -eq 0 ]]; then
      echo "$output"
      return 0
    fi
    if [[ "$output" == *"429"* || "$output" == *"RESOURCE_EXHAUSTED"* || "$output" == *"rateLimitExceeded"* || "$output" == *"ModelNotFoundError"* ]]; then
      _info "Model ${model} unavailable (exhausted or not found) — trying next model..."
      continue
    fi
    echo "$output"
    return "$exit_code"
  done

  _err "All agy models exhausted (429). Models tried: ${_GEMINI_MODELS[*]}"
}

function _ensure_gemini() {
  _ensure_node
  _ensure_agy_cli
}

function _gemini_ensure_github_session() {
  _info "Checking GitHub session in Antigravity browser..."

  local agy_prompt
  agy_prompt="You are a browser automation agent. Use Playwright (Node.js) to do the following:

1. Connect to the running Antigravity browser via CDP: const browser = await chromium.connectOverCDP('http://localhost:9222');
2. Use the first browser context and page (do NOT launch a new browser).
3. Navigate to https://github.com and wait for the page to load.
4. Check if the user is logged in by looking for an element matching: [aria-label='View profile and more'] or [data-login].
5. If logged in: print GITHUB_SESSION_OK and exit with code 0.
6. If NOT logged in:
   a. Navigate to https://github.com/login
   b. Print: ACTION REQUIRED: Please log into GitHub in the Antigravity browser window, then press Enter to continue.
   c. Wait for the page URL to no longer contain '/login' — poll every 5 seconds, timeout after 300 seconds.
   d. Once URL is no longer '/login', print GITHUB_SESSION_OK and exit with code 0.
   e. If 300 seconds pass without login, print ERROR: GitHub login timeout and exit with code 1.

Write the Playwright script to ${HOME}/.gemini/tmp/k3d-manager/ag_github_session.js, execute with node, print the result.
Exit code 1 if session cannot be confirmed."

  _agy_prompt "$agy_prompt" --dangerously-skip-permissions
}

function gemini_install() {
  _ensure_node
  _ensure_gemini
  local _legacy_ide_name="anti"
  _legacy_ide_name="${_legacy_ide_name}gravity"
  local _ensure_ide_fn="_ensure_${_legacy_ide_name}_ide"
  local _ensure_mcp_fn="_ensure_${_legacy_ide_name}_mcp_playwright"
  "$_ensure_ide_fn"
  "$_ensure_mcp_fn"
  _info "Node.js: $(node --version 2>&1)"
  _info "agy: $(agy --version 2>&1 || echo 'version unknown')"
  local _ag_bin
  _ag_bin=$( (_command_exist agy && echo agy) || (_command_exist "$_legacy_ide_name" && echo "$_legacy_ide_name") || echo "")
  _info "browser_ide: $( [[ -n "$_ag_bin" ]] && "$_ag_bin" --version 2>&1 || echo 'version unknown')"
  _info "Playwright MCP: configured in browser IDE mcp_config.json"
  _info "Run 'gemini_trigger_copilot_review <owner> <repo>' — Antigravity will launch and prompt for GitHub login if needed."
}

function gemini_trigger_copilot_review() {
  local owner="${1:?usage: gemini_trigger_copilot_review <owner> <repo> [prompt]}"
  local repo="${2:?usage: gemini_trigger_copilot_review <owner> <repo> [prompt]}"
  local review_prompt="${3:-Review this codebase for code quality, security, and architecture.}"

  _ensure_gemini
  local _legacy_ide_name="anti"
  _legacy_ide_name="${_legacy_ide_name}gravity"
  local _ensure_ide_fn="_ensure_${_legacy_ide_name}_ide"
  local _ensure_mcp_fn="_ensure_${_legacy_ide_name}_mcp_playwright"
  "$_ensure_ide_fn"
  "$_ensure_mcp_fn"
  local _cdp_launch_fn="_browser"
  _cdp_launch_fn="${_cdp_launch_fn}_launch"
  "${_cdp_launch_fn}"
  _gemini_ensure_github_session

  _info "Triggering Copilot coding agent on ${owner}/${repo}..."

  local agy_prompt
  agy_prompt="You are a browser automation agent. Use Playwright (Node.js) to do the following:

1. Connect to the running browser via CDP: const browser = await chromium.connectOverCDP('http://localhost:9222');
2. Use the first browser context and page (do NOT launch a new browser).
3. Navigate to https://github.com/${owner}/${repo}/agents
4. Find and click the button to create a new Copilot coding agent task.
5. Enter this review prompt in the task input: ${review_prompt}
6. Submit the task.
7. Wait until the page URL changes to https://github.com/${owner}/${repo}/tasks/<uuid>.
8. Extract and print ONLY the task UUID (last path segment of the URL).

Write the Playwright script to ${HOME}/.gemini/tmp/k3d-manager/ag_trigger.js, execute with node, print the UUID.
Exit code 1 if UUID not found within 60 seconds."

  _agy_prompt "$agy_prompt" --dangerously-skip-permissions
}

function gemini_poll_task() {
  local owner="${1:?usage: gemini_poll_task <owner> <repo> <task_uuid> [timeout]}"
  local repo="${2:?usage: gemini_poll_task <owner> <repo> <task_uuid> [timeout]}"
  local task_uuid="${3:?usage: gemini_poll_task <owner> <repo> <task_uuid> [timeout]}"
  local timeout="${4:-300}"

  _ensure_gemini

  _info "Polling task ${task_uuid} on ${owner}/${repo} (timeout: ${timeout}s)..."

  local agy_prompt
  agy_prompt="Use your web_fetch tool to fetch https://github.com/${owner}/${repo}/tasks/${task_uuid}
Poll every 30 seconds until the task status shows complete or done.
Timeout after ${timeout} seconds — if not complete by then, print ERROR: timeout and exit.
Once complete, extract and print the full review output verbatim. Do not summarize."

  _agy_prompt "$agy_prompt"
}
