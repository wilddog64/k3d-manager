#!/usr/bin/env bats

setup() {
  # shellcheck disable=SC1091
  source "${BATS_TEST_DIRNAME}/../python_yaml.bash"
  manifest="${BATS_TEST_DIRNAME}/../../etc/argocd/applicationsets/tw-stock-demo.yaml"
  python="$(k3dm_python_yaml)"
}

@test "stock-demo ApplicationSet ignores only the Postgres StatefulSet's defaulted claim fields" {
  "$python" - "$manifest" <<'PY'
import sys, yaml
s = yaml.safe_load(open(sys.argv[1]))['spec']['template']['spec']
assert s['ignoreDifferences'] == [{
    'group': 'apps',
    'kind': 'StatefulSet',
    'name': 'stock-demo-pg',
    'namespace': 'stock-demo',
    'jqPathExpressions': [
        '.spec.volumeClaimTemplates[].spec.storageClassName',
        '.spec.volumeClaimTemplates[].spec.volumeMode',
        '.spec.volumeClaimTemplates[].status',
        '.spec.volumeClaimTemplates[].apiVersion',
        '.spec.volumeClaimTemplates[].kind',
    ],
}]
assert s['syncPolicy']['syncOptions'] == ['CreateNamespace=true', 'ServerSideApply=true']
assert 'ignoreApplicationDifferences' not in s
PY
}
