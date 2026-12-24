#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/../test_helpers.bash"
  init_test_env
  source "${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
}

@test "stock-demo ApplicationSet is pinned, hub scoped, and preserves resources" {
  local appset="${BATS_TEST_DIRNAME}/../../etc/argocd/disabled/tw-stock-demo.yaml"
  run grep -E 'targetRevision:[[:space:]]*[0-9a-f]{40}([[:space:]]+#.*)?$' "$appset"
  [ "$status" -eq 0 ]
  run grep -F "targetRevision: '\${K3D_MANAGER_BRANCH}'" "$appset"
  [ "$status" -eq 0 ]
  run grep -E 'namespace:[[:space:]]*stock-demo' "$appset"
  [ "$status" -eq 0 ]
  run grep -E 'project:[[:space:]]*platform' "$appset"
  [ "$status" -eq 0 ]
  run grep -E 'rollout-stage:[[:space:]]*hub' "$appset"
  [ "$status" -eq 0 ]
  run awk '
    /^  template:/ { exit }
    /^  syncPolicy:$/ { in_policy=1; next }
    in_policy { print }
  ' "$appset"
  [ "$status" -eq 0 ]
  [[ "$output" == *'    preserveResourcesOnDeletion: true'* ]]
  [[ "$output" != *'template:'* ]]
  run grep -E 'app-cluster|role:[[:space:]]*app-cluster' "$appset"
  [ "$status" -eq 1 ]
}

@test "Postgres ExternalSecret reads both fields from the stock-demo key at wave minus one" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/tw-stock-demo/externalsecret-pg.yaml"
  run grep -E 'namespace:[[:space:]]*stock-demo' "$manifest"; [ "$status" -eq 0 ]
  run grep -F 'argocd.argoproj.io/sync-wave: "-1"' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'name:[[:space:]]*vault-backend' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'kind:[[:space:]]*ClusterSecretStore' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'name:[[:space:]]*stock-demo-pg' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'key:[[:space:]]*stock-demo/postgres' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'property:[[:space:]]*password$' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'property:[[:space:]]*grafana_password$' "$manifest"; [ "$status" -eq 0 ]
}

@test "Grafana datasource ExternalSecret exposes only grafana_ro credentials" {
  local manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/tw-stock-demo/externalsecret-grafana-datasource.yaml"
  run grep -E 'namespace:[[:space:]]*monitoring' "$manifest"; [ "$status" -eq 0 ]
  run grep -F 'grafana_datasource: "1"' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'uid:[[:space:]]*tw-stock-pg' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'user:[[:space:]]*grafana_ro' "$manifest"; [ "$status" -eq 0 ]
  run grep -E 'maxOpenConns:[[:space:]]*4' "$manifest"; [ "$status" -eq 0 ]
  [ "$(grep -c '^[[:space:]]*- secretKey:' "$manifest")" -eq 1 ]
  run grep -E 'property: grafana_password|dataFrom:|property: password$|user: stockdemo' "$manifest"
  [ "$status" -eq 0 ]
  [[ "$output" == *"property: grafana_password"* ]]
  [[ "$output" != *"dataFrom:"* ]]
  [[ "$output" != *"property: password"* ]]
  [[ "$output" != *"user: stockdemo"* ]]
}

@test "platform allows stock-demo while retaining vectordb" {
  local project="${BATS_TEST_DIRNAME}/../../etc/argocd/projects/platform.yaml.tmpl"
  run grep -A1 -E 'namespace: (stock-demo|vectordb)' "$project"
  [ "$status" -eq 0 ]
  [[ "$output" == *"namespace: stock-demo"* ]]
  [[ "$output" == *"namespace: vectordb"* ]]
}

@test "ESO policy prefix includes stock-demo and both references are authorized" {
  local vars="${BATS_TEST_DIRNAME}/../../etc/ldap/vars.sh"
  local pg="${BATS_TEST_DIRNAME}/../../etc/argocd/tw-stock-demo/externalsecret-pg.yaml"
  local grafana="${BATS_TEST_DIRNAME}/../../etc/argocd/tw-stock-demo/externalsecret-grafana-datasource.yaml"
  run grep -E '^export LDAP_VAULT_POLICY_PREFIX=.*stock-demo' "$vars"
  [ "$status" -eq 0 ]
  run grep -E 'key: stock-demo/postgres' "$pg" "$grafana"
  [ "$status" -eq 0 ]
}

@test "stock-demo seed logs in before probes and only writes for missing fields" {
  local argocd="${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  local body
  body=$(awk '/^function _argocd_seed_stock_demo_postgres\(\)/ { in_function=1 } in_function { print } in_function && /^}/ { exit }' "$argocd")
  [[ "$body" == *'_vault_login "$ns" "$release"'* ]]
  [[ "$body" == *'-cas=0 -mount=secret stock-demo/postgres -'* ]]
  [[ "$body" == *'vault kv patch -mount=secret stock-demo/postgres -'* ]]
  [[ "$body" != *'--stdin'* ]]
  [[ "$body" != *'grafana_password='* ]]
  [[ "$body" == *'2>&1 >/dev/null'* ]]
  [ "$(printf '%s\n' "$body" | grep -c 'vault kv get')" -eq 2 ]
  [ "$(printf '%s\n' "$body" | grep -n '_vault_login' | head -1 | cut -d: -f1)" -lt "$(printf '%s\n' "$body" | grep -n 'vault kv get' | head -1 | cut -d: -f1)" ]
}

@test "stock-demo seed keeps an existing secret and rejects probe errors without writing" {
  local mode="present"
  local writes_file="$BATS_TEST_TMPDIR/writes"
  : > "$writes_file"
  _vault_login() { printf 'login\n'; }
  _vault_exec_stream() {
    local joined="$*"
    [[ "$joined" != *'--stdin'* ]] || return 99
    if [[ "$joined" == *'vault kv get'* ]]; then
      if [[ "$mode" == "error" ]]; then printf 'Error reading secret/data/stock-demo/postgres: permission denied\n'; return 2; fi
      if [[ "$joined" == *'grafana_password'* ]]; then return 0; fi
      return 0
    fi
    if [[ "$joined" == *'vault kv put'* || "$joined" == *'vault kv patch'* ]]; then
      printf 'write\n' >> "$writes_file"
      printf 'write\n'
      return 0
    fi
    return 88
  }
  run _argocd_seed_stock_demo_postgres
  [ "$status" -eq 0 ]
  [[ "$output" != *"write"* ]]
  mode="error"
  run _argocd_seed_stock_demo_postgres
  [ "$status" -ne 0 ]
  [[ "$output" != *"write"* ]]
  [ ! -s "$writes_file" ]
}

@test "stock-demo seed creates absent credentials once with compare-and-set after login" {
  local calls_file="$BATS_TEST_TMPDIR/seed-calls"
  local calls="" rc=0
  : > "$calls_file"
  _vault_login() { printf 'login;' >> "$calls_file"; }
  _vault_exec_stream() {
    local joined="$*"
    [[ "$joined" != *'--stdin'* ]] || return 99
    if [[ "$joined" == *'vault kv get'* ]]; then
      printf 'probe;' >> "$calls_file"
      printf 'No value found at secret/data/stock-demo/postgres\n'
      return 2
    fi
    if [[ "$joined" == *'vault kv put'* ]]; then
      printf 'write;' >> "$calls_file"
      [[ "$joined" == *'-cas=0'* ]] || return 98
      return 0
    fi
    return 88
  }
  _argocd_seed_stock_demo_postgres || rc=$?
  calls=$(cat "$calls_file")
  [ "$rc" -eq 0 ]
  [ "$calls" = "login;probe;write;" ]
}

@test "stock-demo seed takes the absent path through the real Vault stream helper" {
  local writes_file="$BATS_TEST_TMPDIR/real-helper-writes"
  : > "$writes_file"
  VAULT_CONTAINER_NAME_OVERRIDE=""
  _vault_login() { :; }
  _kubectl() {
    local joined="$*"
    if [[ "$joined" == *'vault kv get'* ]]; then
      printf 'No value found at secret/data/stock-demo/postgres\n' >&2
      return 2
    fi
    if [[ "$joined" == *'vault kv put'* ]]; then
      printf 'write\n' >> "$writes_file"
      return 0
    fi
    return 0
  }
  run _argocd_seed_stock_demo_postgres
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$writes_file" | tr -d ' ')" -eq 1 ]
}

@test "stock-demo seed patches a missing Grafana field without a password argument" {
  local mode="missing-field"
  _vault_login() { :; }
  _vault_exec_stream() {
    local joined="$*"
    [[ "$joined" != *'--stdin'* ]] || return 99
    if [[ "$joined" == *'vault kv get'*grafana_password* ]]; then printf 'Field "grafana_password" not present in secret\n'; return 1; fi
    if [[ "$joined" == *'vault kv get'* ]]; then return 0; fi
    [[ "$joined" == *'vault kv patch'* ]] && [[ "$joined" == *' -'* ]] && [[ "$joined" != *'grafana_password='* ]] && printf 'patched\n'
  }
  run _argocd_seed_stock_demo_postgres
  [ "$status" -eq 0 ]
  [[ "$output" == *"patched"* ]]
}

@test "stock-demo prerequisite help and dry run perform no changes" {
  _vault_configure_secret_reader_role() { return 90; }
  _argocd_seed_stock_demo_postgres() { return 91; }
  _argocd_deploy_appproject() { return 92; }
  run deploy_tw_stock_demo_prereqs -h
  [ "$status" -eq 0 ]
  DRY_RUN=1 run deploy_tw_stock_demo_prereqs
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | grep -c 'DRY_RUN:')" -eq 3 ]
}

@test "stock-demo prerequisite action order is policy, seed, AppProject" {
  local calls=""
  _vault_configure_secret_reader_role() { calls="${calls}policy;"; }
  _argocd_seed_stock_demo_postgres() { calls="${calls}seed;"; }
  _argocd_deploy_appproject() { calls="${calls}project;"; }
  local rc=0
  deploy_tw_stock_demo_prereqs || rc=$?
  [ "$rc" -eq 0 ]
  [ "$calls" = "policy;seed;project;" ]
}

@test "stock-demo prerequisite positive control runs all three steps when not dry" {
  local calls="" rc=0
  _vault_configure_secret_reader_role() { calls="${calls}policy;"; }
  _argocd_seed_stock_demo_postgres() { calls="${calls}seed;"; }
  _argocd_deploy_appproject() { calls="${calls}project;"; }
  LDAP_VAULT_POLICY_PREFIX=ldap,vectordb,stock-demo
  DRY_RUN=0 deploy_tw_stock_demo_prereqs || rc=$?
  [ "$rc" -eq 0 ]
  [ "$calls" = "policy;seed;project;" ]
}

@test "stock-demo prerequisite rejects a prefix override without stock-demo before calling steps" {
  local calls_file="$BATS_TEST_TMPDIR/prereq-calls"
  : > "$calls_file"
  _vault_configure_secret_reader_role() { printf 'policy;' >> "$calls_file"; }
  _argocd_seed_stock_demo_postgres() { printf 'seed;' >> "$calls_file"; }
  _argocd_deploy_appproject() { printf 'project;' >> "$calls_file"; }
  export LDAP_VAULT_POLICY_PREFIX=ldap,vectordb
  run deploy_tw_stock_demo_prereqs
  [ "$status" -ne 0 ]
  [ ! -s "$calls_file" ]
}

@test "bootstrap does not seed stock-demo and still seeds vectordb before the AppProject" {
  local argocd="${BATS_TEST_DIRNAME}/../../plugins/argocd.sh"
  local seed_v project
  seed_v=$(grep -nF '_argocd_seed_vectordb_postgres || _warn' "$argocd" | tail -1 | cut -d: -f1)
  project=$(grep -nE '^[[:space:]]*_argocd_deploy_appproject$' "$argocd" | tail -1 | cut -d: -f1)
  [ -n "$seed_v" ]
  [ "$seed_v" -lt "$project" ]
  run grep -qF '_argocd_seed_stock_demo_postgres' <(sed -n '/^function deploy_argocd_bootstrap()/,/^}/p' "$argocd")
  [ "$status" -eq 1 ]
  [ "$(grep -n '^function deploy_tw_stock_demo_prereqs()' "$argocd" | cut -d: -f1)" -lt "$(grep -n '^function deploy_argocd_bootstrap()' "$argocd" | cut -d: -f1)" ]
}

@test "no ApplicationSet that bootstrap applies installs stock-demo" {
  local dir="${BATS_TEST_DIRNAME}/../../etc/argocd/applicationsets"
  local disabled="${BATS_TEST_DIRNAME}/../../etc/argocd/disabled/tw-stock-demo.yaml"
  local scratch="${BATS_TEST_TMPDIR}/appsets-positive-control"
  local count=0 file
  refuses_stock_demo() {
    local candidate
    for candidate in "$1"/*.yaml; do
      [ -f "$candidate" ] || continue
      if grep -q 'stock-demo' "$candidate"; then return 1; fi
    done
    return 0
  }
  for file in "$dir"/*.yaml; do [ -f "$file" ] && count=$((count + 1)); done
  [ "$count" -gt 0 ]
  refuses_stock_demo "$dir"
  mkdir -p "$scratch"
  cp "$dir"/*.yaml "$scratch/"
  cp "$disabled" "$scratch/tw-stock-demo.yaml"
  run refuses_stock_demo "$scratch"
  [ "$status" -ne 0 ]
}

@test "stock-demo manifests contain no Secret, literal password, or default namespace" {
  local dir="${BATS_TEST_DIRNAME}/../../etc/argocd/tw-stock-demo"
  run grep -R -nE '^kind: Secret$|namespace: default|password:[[:space:]]+[A-Za-z0-9]{8,}' "$dir"
  [ "$status" -eq 1 ]
}
