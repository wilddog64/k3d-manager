from pathlib import Path

import yaml


MANIFEST = Path(__file__).resolve().parents[2] / 'etc' / 'ask-readonly' / 'rbac.yaml'


def documents():
    assert MANIFEST.parent.name == 'ask-readonly'
    return list(yaml.safe_load_all(MANIFEST.read_text()))


def test_rbac_has_no_secret_objects_or_wildcards():
    docs = documents()
    assert all(d['kind'] != 'Secret' for d in docs)
    account = next(d for d in docs if d['kind'] == 'ServiceAccount')
    assert account['automountServiceAccountToken'] is False
    for d in docs:
        for rule in d.get('rules', []):
            assert 'nonResourceURLs' not in rule
            assert all('*' not in str(v) for v in rule.values())


def test_rbac_verbs_are_read_only():
    role = next(d for d in documents() if d['kind'] == 'ClusterRole')
    assert any('pods' in r['resources'] and r['verbs'] == ['get', 'list', 'watch'] for r in role['rules'])
    assert all(set(r['verbs']) <= {'get', 'list', 'watch'} for r in role['rules'])


def test_rbac_excludes_exec_proxy_token_resources():
    for d in documents():
        for rule in d.get('rules', []):
            for resource in rule['resources']:
                assert resource not in {'secrets', 'configmaps', 'serviceaccounts'}
                assert not resource.endswith(('/exec', '/portforward', '/attach', '/token'))
                if resource.endswith('/proxy'):
                    assert d['kind'] == 'Role' and resource == 'services/proxy'


def test_vault_proxy_is_scoped_to_the_vault_service_in_secrets():
    docs = documents()
    role = next(d for d in docs if d['kind'] == 'Role')
    assert role['metadata']['namespace'] == 'secrets'
    assert role['rules'] == [{'apiGroups': [''], 'resources': ['services/proxy'],
                              'resourceNames': ['vault', 'vault:8200'], 'verbs': ['get']}]
    assert all('services/proxy' not in r['resources'] for d in docs if d['kind'] == 'ClusterRole' for r in d['rules'])


def test_rbac_binds_one_serviceaccount_in_its_own_namespace():
    bindings = [d for d in documents() if d['kind'] in ('RoleBinding', 'ClusterRoleBinding')]
    assert len(bindings) == 2
    assert all(d['subjects'] == [{'kind': 'ServiceAccount', 'name': 'ask-readonly', 'namespace': 'ask-readonly'}] for d in bindings)
    assert {d['kind']: (d['roleRef']['kind'], d['roleRef']['name']) for d in bindings} == {
        'ClusterRoleBinding': ('ClusterRole', 'ask-readonly'),
        'RoleBinding': ('Role', 'ask-vault-seal-status'),
    }


def test_clusterrole_resources_are_exactly_the_allowlist():
    expected = {
        '': 'namespaces nodes pods pods/log pods/status events services endpoints persistentvolumeclaims persistentvolumes resourcequotas limitranges',
        'apps': 'deployments statefulsets daemonsets replicasets',
        'batch': 'jobs cronjobs',
        'networking.k8s.io': 'ingresses networkpolicies ingressclasses',
        'autoscaling': 'horizontalpodautoscalers',
        'policy': 'poddisruptionbudgets',
        'discovery.k8s.io': 'endpointslices',
        'events.k8s.io': 'events',
        'metrics.k8s.io': 'pods nodes',
        'storage.k8s.io': 'storageclasses',
        'argoproj.io': 'applications applicationsets appprojects',
        'external-secrets.io': 'externalsecrets clustersecretstores secretstores',
        'networking.istio.io': 'virtualservices gateways destinationrules serviceentries',
        'security.istio.io': 'authorizationpolicies peerauthentications requestauthentications',
    }
    role = next(d for d in documents() if d['kind'] == 'ClusterRole')
    actual = {r['apiGroups'][0]: set(r['resources']) for r in role['rules']}
    assert len(actual) == len(role['rules'])
    assert actual == {group: set(resources.split()) for group, resources in expected.items()}
