#!/usr/bin/env bats

setup() {
  ROOT="$(cd "${BATS_TEST_FILENAME%/scripts/tests/bin/*}" && pwd)"
  TEST_ROOT="${BATS_TEST_TMPDIR}/wrangler"
  DIR="${TEST_ROOT}/project"
  BIN="${TEST_ROOT}/bin"
  mkdir -p "${DIR}" "${BIN}"
  cp "${ROOT}/workers/slack-relay/package.json" "${ROOT}/workers/slack-relay/package-lock.json" "${DIR}/"
  REAL_NODE="$(command -v node)"
  export REAL_NODE K3DM_WRANGLER_DIR="${DIR}" LOG="${TEST_ROOT}/log" NPM_STDIN="${TEST_ROOT}/npm.stdin" NODE_STDIN="${TEST_ROOT}/node.stdin"
  : >"${LOG}"
  cat >"${BIN}/npm" <<'STUB'
#!/usr/bin/env bash
printf 'npm <%s> token=%s key=%s\n' "$*" "${CLOUDFLARE_API_TOKEN-unset}" "${CLOUDFLARE_API_KEY-unset}" >>"${LOG}"
cat >"${NPM_STDIN}"
printf 'npm stdout marker\n'
printf 'npm stderr marker\n' >&2
[[ "${FAIL_INSTALL:-0}" != 1 ]] || exit 1
mkdir -p "${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin"
printf '#!/bin/sh\n' >"${K3DM_WRANGLER_DIR}/node_modules/wrangler/bin/wrangler.js"
STUB
  cat >"${BIN}/node" <<'STUB'
#!/usr/bin/env bash
printf 'node <%s> token=%s\n' "$*" "${CLOUDFLARE_API_TOKEN-unset}" >>"${LOG}"
cat >"${NODE_STDIN}"
printf 'wrangler output\n'
STUB
  cat >"${BIN}/npx" <<'STUB'
#!/usr/bin/env bash
printf 'npx used\n' >>"${LOG}"
STUB
  cat >"${BIN}/wrangler" <<'STUB'
#!/usr/bin/env bash
printf 'wrangler used\n' >>"${LOG}"
STUB
  chmod +x "${BIN}/npm" "${BIN}/node" "${BIN}/npx" "${BIN}/wrangler"
  export PATH="${BIN}:${PATH}"
  [[ "$(command -v npm)" == "${BIN}/npm" && "$(command -v node)" == "${BIN}/node" && "${DIR}" != "${ROOT}/workers/slack-relay" ]]
}

@test "the first call installs and hands the secret on unchanged" {
  printf secret-without-newline | "${ROOT}/bin/k3dm-wrangler" secret put WEBHOOK_TOKEN
  [ "$(cat "${NODE_STDIN}")" = secret-without-newline ]
  [ ! -s "${NPM_STDIN}" ]
}

@test "the second call installs nothing" {
  "${ROOT}/bin/k3dm-wrangler" --prepare
  "${ROOT}/bin/k3dm-wrangler" --prepare
  [ "$(grep -c '^npm ' "${LOG}")" -eq 1 ]
}

@test "a changed lock file is installed again" {
  "${ROOT}/bin/k3dm-wrangler" --prepare
  printf '\n' >>"${DIR}/package-lock.json"
  "${ROOT}/bin/k3dm-wrangler" --prepare
  [ "$(grep -c '^npm ' "${LOG}")" -eq 2 ]
}

@test "a failed install starts nothing and says so" {
  mkdir -p "${DIR}/node_modules/wrangler/bin"
  : >"${DIR}/node_modules/wrangler/bin/wrangler.js"
  run env FAIL_INSTALL=1 "${ROOT}/bin/k3dm-wrangler" deploy
  [ "${status}" -eq 1 ]
  [[ "${output}" == *'npm stderr marker'* && "${output}" == *'nothing was sent'* ]]
  run grep -q '^node ' "${LOG}"
  [ "${status}" -ne 0 ]
  run grep -E 'npx used|wrangler used' "${LOG}"
  [ "${status}" -ne 0 ]
  run "${ROOT}/bin/k3dm-wrangler" --prepare
  [ "${status}" -eq 0 ]
  [ "$(grep -c '^npm ' "${LOG}")" -eq 2 ]
}

@test "an install that was cut off is done again" {
  mkdir -p "${DIR}/node_modules/wrangler/bin"
  : >"${DIR}/node_modules/wrangler/bin/wrangler.js"
  "${ROOT}/bin/k3dm-wrangler" --prepare
  [ "$(grep -c '^npm ' "${LOG}")" -eq 1 ]
  [ -s "${DIR}/node_modules/.k3dm-wrangler-lock" ]
}

@test "npm sees no Cloudflare token and gets --ignore-scripts; node sees the token" {
  CLOUDFLARE_API_TOKEN=token "${ROOT}/bin/k3dm-wrangler" --prepare
  grep -q 'token=unset key=unset' "${LOG}"
  grep -q -- '--ignore-scripts' "${LOG}"
  CLOUDFLARE_API_TOKEN=token "${ROOT}/bin/k3dm-wrangler" deploy
  grep -q '^node .*token=token' "${LOG}"
}

@test "a good call prints only what wrangler prints" {
  run "${ROOT}/bin/k3dm-wrangler" deploy </dev/null
  [ "${status}" -eq 0 ]
  [ "${output}" = 'wrangler output' ]
  grep -q '^npm ' "${LOG}"
}

@test "the version is exact and the lock file agrees" {
  "${REAL_NODE}" -e 'const p=require(process.argv[1]); const l=require(process.argv[2]); const v=p.devDependencies.wrangler; if (!/^[0-9]+\.[0-9]+\.[0-9]+$/.test(v) || l.packages["node_modules/wrangler"].version !== v) process.exit(1);' "${ROOT}/workers/slack-relay/package.json" "${ROOT}/workers/slack-relay/package-lock.json"
  "${REAL_NODE}" -e 'const l=require(process.argv[1]); for (const p of Object.values(l.packages)) { if (p.resolved && !p.resolved.startsWith("https://registry.npmjs.org/")) process.exit(1); if (p.resolved && (!p.integrity || !p.integrity.startsWith("sha512-"))) process.exit(1); }' "${ROOT}/workers/slack-relay/package-lock.json"
}

@test "git does not ignore the lock file" {
  run git -C "${ROOT}" check-ignore --no-index -q workers/slack-relay/package-lock.json
  [ "${status}" -eq 1 ]
  run git -C "${ROOT}" check-ignore --no-index -q some/package-lock.json
  [ "${status}" -eq 0 ]
}

@test "nobody starts wrangler with npx" {
  run git -C "${ROOT}" grep -nE 'npx.*wrangler|wrangler-action' -- bin scripts Makefile .github ':!scripts/tests' ':!scripts/lib/foundation'
  [ "${status}" -eq 1 ]
  printf 'npx --yes wrangler deploy\n' >"${TEST_ROOT}/planted"
  run bash -c 'cd "$1" && git grep --no-index -nE "npx.*wrangler|wrangler-action" -- planted' _ "${TEST_ROOT}"
  [ "${status}" -eq 0 ]
}
