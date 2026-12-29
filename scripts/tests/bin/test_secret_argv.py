"""The check that refuses a secret variable in a program argument."""
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "lib"))
import secret_argv  # noqa: E402

LIST = "scripts/etc/agent/secret-argv-allowlist"
BAD = 'curl -H "X-Key: $password" https://example.invalid/made-up-text\n'

FORMS = {
    "curl-header": [
        'curl -H "X: $password" u', "curl --header \"X: ${secret}\" u", 'curl -sS -H "X: $$TOKEN" u',
        'curl -H "X: $(API_TOKEN)" u', "curl -H $token u", "curl -H 'X: '\"$token\" u",
        'curl -sSH "X: $TOKEN" u', 'args+=("--header" "$token_header")',
    ],
    "curl-user": ['curl -u "admin:$DB_PASSWORD" u', 'curl --user "$api_key" u', 'curl -su "$user:$pw" u'],
    "curl-data": [
        'curl -d"p=$password" u', 'curl -sSd "p=$password" u',
        'curl -d "p=$password" u', 'curl --data-raw "$jwt" u', 'curl -d "{\\"p\\":\\"$PASS\\"}" u',
        'curl --data-urlencode "p=$secret" u', "curl -d '{\"p\":\"'\"$pw\"'\"}' u",
        'curl -d "$(jq -n --slurpfile a "$file" --rawfile b "$secret")" u',
    ],
    "keychain-write": [
        'security add-generic-password -s x -w "$value"', "security add-internet-password -w $$X",
    ],
    "option": ['tool --password "$password"', 'tool --client-secret="$OIDC_SECRET"', "tool --token $token"],
    "literal": [
        'kubectl create secret generic x --from-literal=password="$x"',
        'kubectl create secret generic x --from-literal=a="$token"',
        'kubectl create secret generic x --from-literal=db_pat="$value"',
        'kubectl create secret generic x --from-literal=tls.key="$value"',
        'kubectl create secret generic x --from-literal="$key=$value"',
    ],
    "vault-put": [
        'vault kv put secret/x password="$password"', "vault write auth/x a=b token=$(TOKEN)", 'vault login "$root_token"',
    ],
    "vault-heredoc": [
        "cat <<'EOF' | vault kv put %s -", "cat <<'EOF' | vault kv patch %s -",
        "cat <<'EOF_LDIF' | vault write %s config=-", "cat <<BODY | vault kv put %s -", 'cat <<-"X" | VAULT_TOKEN=y vault kv put %s -',
    ],
    "jq-arg": [
        'jq -n --arg p "$password" x', 'jq --argjson t "$token" x', 'jq --arg p "$old_bcrypt" x', 'jq --arg p "$new_bcrypt" x',
        'jq -n --arg password "$value" x', 'jq --argjson token "$value" x', 'jq -nc --arg admin_password "$old_admin" x',
        'jq -nc --arg db_password "$old_db" x',
    ],
    "slack-url": ['curl -X POST "$slack_url" u', 'curl -X POST "${slack_url}" u', 'grep -Fq -- "$slack_url" file', 'grep -Fq -- "${slack_url}" file'],
    "pagerduty-payload": ['curl -d "$_PD_PAYLOAD" u', 'curl -d "${_PD_PAYLOAD}" u'],
    "ldap-password": ['ldapsearch -x -w "$password" -b x', 'ldappasswd -x -s "$NEW_PASS" x', "ldapwhoami -w$pw"],
    "env-arg": ['env PGPASSWORD="$password" tool', "env -u X A=b T=$token tool", 'env "T=$token" tool',
                'env LABEL="two words" T="$token" tool', "env 'L=two words' \"M=two words\" T=$token tool"],
    "patch": [
        "kubectl patch secret x -p '{\"data\":{\"p\":\"'\"$password\"'\"}}'",
        'kubectl patch secret x --patch="{\\"p\\":\\"$TOKEN\\"}"',
    ],
    "sed": ['sed "s|@P@|$password|" x', 'sed -e "s/a/b/" -e "s/c/${TOKEN}/" x'],
    "sql": ["psql -U x -c \"ALTER USER x PASSWORD '$password'\"", 'psql --command="SELECT \'$token\'"'],
    "shell-arg": ["sh -c 'use \"$1\"' _ \"$password\"", "python3 -c 'print(1)' $token", "bash -lc 'x' _ a \"$pw\"",
                  "sh -c 'use \"$2\"' sh \"$path\" \"$secret_value\""],
}


def rules_of(line, path="x.sh"):
    return [finding.rule for finding in secret_argv.scan_text(path, line)]


def git(root, *args, check=True):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    return subprocess.run(["git", *args], cwd=root, env=env, text=True, capture_output=True, check=check)


@pytest.fixture
def repo(tmp_path):
    root = tmp_path / "repo"
    for name in ("scripts/check-secret-argv.py", "scripts/lib/secret_argv.py"):
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / name, root / name)
    (root / LIST).parent.mkdir(parents=True)
    (root / LIST).write_text("")
    (root / "docs/bugs").mkdir(parents=True)
    (root / "docs/bugs/known.md").write_text("known\n")
    git(root, "init", "-q")
    git(root, "config", "user.email", "test@example.invalid")
    git(root, "config", "user.name", "Test")
    git(root, "config", "core.hooksPath", "/dev/null")
    git(root, "add", ".")
    git(root, "commit", "-qm", "base")
    assert root.resolve() != ROOT.resolve()
    return root


def put(root, name, text):
    (root / name).write_text(text)
    git(root, "add", name)


def entry(name, line, reason="docs/bugs/known.md"):
    found = secret_argv.scan_text(name, line)
    assert len(found) == 1
    return f"{found[0].fingerprint}\t{name}\t{found[0].rule}\t{reason}\n"


def check(root, *args):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    return subprocess.run([sys.executable, "scripts/check-secret-argv.py", *args], cwd=root, env=env,
                          text=True, capture_output=True, check=False)


def test_each_rule_finds_its_form():
    assert set(FORMS) == set(secret_argv.RULES) and len(FORMS) == 17  # agent-audit: allow assert-removed one new rule, 16 became 17
    for rule, lines in FORMS.items():
        for line in lines:
            assert rule in rules_of(line), (rule, line)
    for name in ("DB_PASSWORD", "db_password", "Token2", "my_sk", "GH_PAT", "API_KEY", "x9_cred"):
        assert rules_of(f'tool --token "${name}"') == ["option"], name


def test_safe_forms_pass():
    for line in (
        "curl -H @file u",
        "curl -H @<(printf 'X: %s' \"$token\") u",
        'curl -H "@$dir/x" -d @- u <<<"$password"',
        'curl --data-urlencode password@"$secret" u',
        'curl --data-urlencode "password@$secret" u',
        "security add-generic-password -s x -w",
        'printf %s "$password" | tool --password-stdin',
        'printf %s "$password" | vault kv put secret/x password=-',
        'vault write auth/x - <<<"$token"',
        'vault login - <<< "$token"',
        'sed "s|@R@|$(pwd)|" x',
        'vault login - <<<  "$token"',
        '[ -d "$secret" ]',
        'kubectl create secret generic x --from-literal=monkey="$animal"',
        "# curl -u $password u",
        "   # curl -u $password u",
        'tool --token "$value"',
    ):
        assert rules_of(line) == [], line
    for end in ("_path", "_key", "_name", "_names", "_ns", "_namespace", "_policy", "_file", "_count", "_dir", "_hash",
                "_mount", "tokens"):
        for name in (f"token{end}", f"TOKEN{end.upper()}"):
            assert rules_of(f'tool --token "${name}"') == [], name
    assert rules_of('tool --token "$secret_path_x"') == ["option"]
    assert rules_of('tool --token "$api_key"') == rules_of('tool --token "$x_api_key"') == ["option"]
    for mark in ("|", ";", "&&"):
        assert rules_of(f"kubectl patch x -p '{{}}' {mark} echo \"$password\"") == []
        assert rules_of(f"sh -c 'x' {mark} echo \"$password\"") == []


def test_names_of_key_values_are_found():
    for name in ("secret_key", "aws_secret_access_key", "CLIENT_SECRET_KEY", "private_key", "signing_key", "ENCRYPTION_KEY"):
        assert rules_of(f'curl -H "Authorization: Bearer ${name}" u') == ["curl-header"], name
    for name in ("sort_key", "public_key", "password_key", "private_key_file"):
        assert rules_of(f'tool --token "${name}"') == [], name


def test_more_forms_of_known_tools_are_found():
    for line, rule in (
        ('vault kv patch secret/x password="$pw"', "vault-put"),
        ("""curl --json '{"p":"'"$pw"'"}' u""", "curl-data"),
        ("python3 -I -c 'print(1)' \"$secret\"", "shell-arg"),
        ('python3 -I -B -c "print(1)" "$secret"', "shell-arg"),
        ('sh -c "cat" sh "$secret"', "shell-arg"),
    ):
        assert rules_of(line) == [rule], line
    assert rules_of('curl --json @- u <<<"$body"') == []
    assert rules_of('python3 -I -c "print(1)" "$name" <<<"$secret"') == []


def test_joined_lines_are_one_command():
    found = secret_argv.scan_text("x.sh", 'echo\ncurl \\\n  -sS \\\n  -H "X: $password" \\\n  u\necho\n')
    assert [(f.line, f.rule) for f in found] == [(2, "curl-header")]
    found = secret_argv.scan_text("x.sh", "# example \\\ncurl -u $password u\n")
    assert [(f.line, f.rule) for f in found] == [(2, "curl-user")]


def test_original_ldap_heredoc_builders_are_found():
    builders = (
        "printf -v script \"cat <<'EOF' | vault kv put %s -\\n%s\\nEOF\" \\",
        "printf -v script \"cat <<'EOF_LDIF' | vault kv put %s %s=-\\n%s\\nEOF_LDIF\"",
    )
    for builder in builders:
        assert "vault-heredoc" in rules_of(builder), builder


def test_long_lines_are_fast():
    parts = ("curl ", 'curl -d "x" ', "sed ", 'sed "x" ', "env A=b ", "sh -c 'x' ", "sh -c 'x' a ", "psql -c ", "vault login a ",
             "ldapadd -w ", "kubectl -p ", "--from-literal=pass", '-H "', "pass", '"', "'")
    start = time.monotonic()
    for part in parts:
        secret_argv.scan_text("x.sh", part * (4000 // len(part)))
    secret_argv.scan_text("x.sh", "curl " * 30000)
    secret_argv.scan_text("x.sh", "--from-literal=" + "pass" * 1000)
    assert time.monotonic() - start < 10


def test_new_finding_fails_and_hides_the_text(repo):
    put(repo, "x.sh", "echo\n" + BAD)
    done = check(repo)
    assert done.returncode == 1
    assert "x.sh:2: curl-header:" in done.stderr
    shown = done.stdout + done.stderr
    assert "made-up-text" not in shown and "$password" not in shown and "X-Key" not in shown
    staged = check(repo, "--staged")
    assert staged.returncode == 1 and staged.stderr == done.stderr
    hides(staged)
    printed = check(repo, "--print")
    assert printed.returncode == 0 and "\tx.sh\tcurl-header\t" in printed.stdout
    hides(printed)


def hides(done):
    for part in ("made-up-text", "$password", "X-Key"):
        assert part not in done.stdout + done.stderr


def test_listed_finding_passes(repo):
    put(repo, "x.sh", BAD)
    line = entry("x.sh", BAD)
    put(repo, LIST, line)
    assert check(repo).returncode == 0
    put(repo, "x.sh", BAD + BAD)
    assert check(repo).returncode == 1
    put(repo, LIST, line + line)
    assert check(repo).returncode == 0


def test_stale_line_fails(repo):
    put(repo, "x.sh", BAD)
    put(repo, LIST, entry("x.sh", BAD))
    assert check(repo).returncode == 0
    put(repo, "x.sh", "echo repaired\n")
    done = check(repo)
    assert done.returncode == 1 and "remove this line" in done.stderr


def test_swap_fails(repo):
    put(repo, "x.sh", BAD)
    put(repo, LIST, entry("x.sh", BAD))
    put(repo, "x.sh", BAD.replace("X-Key", "X-Other"))
    done = check(repo)
    assert done.returncode == 1
    assert "x.sh:1: curl-header:" in done.stderr and "remove this line" in done.stderr


def test_broken_list_is_exit_2(repo):
    put(repo, "x.sh", BAD)
    good = entry("x.sh", BAD)
    mark, name, rule, _ = good.rstrip("\n").split("\t")
    for line in (
        f"{mark}\t{name}\t{rule}",
        f"{mark}\t{name}\tno-rule\tdocs/bugs/known.md",
        f"{mark}\t{name}\t{rule}\t",
        f"{mark}\t{name}\t{rule}\tsafe: ",
        f"{mark}\t{name}\t{rule}\tbecause",
        f"{mark}\t{name}\t{rule}\tdocs/bugs/none.md",
        "",
    ):
        put(repo, LIST, good + line + "\n")
        for args in ((), ("--staged",)):
            assert check(repo, *args).returncode == 2, (line, args)
    put(repo, LIST, good)
    assert check(repo).returncode == 0
    git(repo, "rm", "-q", "--cached", LIST)
    assert check(repo, "--staged").returncode == 2


def test_staged_reads_the_index(repo):
    put(repo, "x.sh", BAD)
    (repo / "x.sh").write_text("echo good\n")
    assert check(repo, "--staged").returncode == 1
    assert check(repo).returncode == 0
    put(repo, "x.sh", "echo good\n")
    (repo / "x.sh").write_text(BAD)
    assert check(repo, "--staged").returncode == 0
    assert check(repo).returncode == 1
    put(repo, "x.sh", BAD)
    (repo / LIST).write_text(entry("x.sh", BAD))
    assert check(repo, "--staged").returncode == 1
    git(repo, "add", LIST)
    git(repo, "commit", "-qm", "listed")
    put(repo, "other.sh", "echo other\n")
    assert check(repo, "--staged").returncode == 0


@pytest.mark.parametrize("agent_rigor", [True, False])
def test_hook_refuses_a_real_commit(repo, agent_rigor):
    (repo / ".githooks").mkdir()
    shutil.copy2(ROOT / ".githooks/pre-commit", repo / ".githooks/pre-commit")
    for name in ("scripts/check-hidden-text.py", "scripts/lib/hidden_text.py"):
        shutil.copy2(ROOT / name, repo / name)
    (repo / "scripts/lib/system.sh").write_text("")
    if agent_rigor:
        (repo / "scripts/lib/agent_rigor.sh").write_text("_agent_audit() { return 0; }\n")
    git(repo, "add", ".")
    git(repo, "commit", "-qm", "hook")
    git(repo, "config", "core.hooksPath", str(repo / ".githooks"))

    def commit():
        before = git(repo, "rev-parse", "HEAD").stdout
        done = git(repo, "commit", "-qm", "try", check=False)
        assert (git(repo, "rev-parse", "HEAD").stdout != before) == (done.returncode == 0)
        return done

    put(repo, "x.sh", BAD)
    refused = commit()
    assert refused.returncode != 0 and "x.sh:1: curl-header:" in refused.stderr
    hides(refused)
    put(repo, "x.sh", "echo good\n")
    put(repo, LIST, "broken\n")
    refused = commit()
    assert refused.returncode != 0 and "could not run" in refused.stderr
    put(repo, LIST, "")
    accepted = commit()
    assert accepted.returncode == 0, accepted.stderr


def test_make_test_pytest_runs_the_check():
    shown = subprocess.check_output(["make", "-n", "test-pytest"], cwd=ROOT, text=True)
    assert "scripts/check-secret-argv.py" in shown
    phony = [line for line in (ROOT / "Makefile").read_text().splitlines() if line.startswith(".PHONY:")]
    assert any("check-secret-argv" in line.split() for line in phony)


def test_repo_list_is_true():
    done = check(ROOT)
    assert done.returncode == 0, done.stderr
    bugs = {"docs/bugs/2026-12-21-in-pod-scripts-put-secrets-in-argv.md",
            "docs/bugs/2026-12-23-more-mac-scripts-put-secrets-in-argv.md"}
    safe = {("Makefile", "keychain-write"), ("scripts/plugins/vault.sh", "vault-put"),
            ("bin/dr-drill", "jq-arg"), ("scripts/plugins/hub_data.sh", "jq-arg"),
            ("scripts/lib/test.sh", "shell-arg"),
            ("bin/k3dm-orbstack-upgrade", "jq-arg")}
    for line in (ROOT / LIST).read_text().splitlines():
        _, path, rule, reason = line.split("\t")
        assert reason in bugs or (reason.startswith("safe: ") and (path, rule) in safe), line


# Repaired by batches 2a to 2c-1; copied, and shortened, from commit 7b255b6a.
OLD_CODE = [
    # bin/cluster-up:1164
    ("curl-data", """_kc_token=$(curl -sf -X POST "http://localhost:${_port}/token" \\
      -d "client_id=admin-cli&grant_type=password&username=admin&password=${_kc_admin_pass}" | x)"""),
    # bin/cluster-up:1180
    ("sed", """_realm_json=$(sed \\
      -e "s/\\${ARGOCD_CLIENT_SECRET}/${_argocd_client_secret}/g" \\
      "$file")"""),
    # bin/cluster-up:1190
    ("curl-header", """curl -sS -o /dev/null -X POST -H "Authorization: Bearer ${_kc_token}" "$url")"""),
    # bin/cluster-up:1350
    ("env-arg", """if kubectl exec -i -n identity "${_kc_pod}" -- \\
        env KC_ADMIN_PASS="${_kc_admin_pass}" LDAP_BIND="${_ldap_bind_pass}" sh -c '"""),
    # bin/cluster-up:1602
    ("patch", """kubectl patch secret argocd-secret -n cicd \\
      --type merge --patch "{\\"stringData\\":{\\"oidc.keycloak.clientSecret\\":\\"${_argocd_client_secret}\\"}}\""""),
    # bin/cluster-status:455
    ("curl-user", """_code="$(curl -sk --max-time 3 -u "${_user}:${_password}" -o /dev/null "${_url}")\""""),
    # scripts/plugins/shopping_cart.sh:302
    ("jq-arg", """jq -n --arg token "${_pat}" '{data: {token: $token}}' > "${_body}\""""),
    # scripts/plugins/shopping_cart.sh:1278
    ("sql", """kubectl exec -n shopping-cart-data postgresql-products-0 -- \\
      psql -U postgres -c "ALTER USER postgres PASSWORD '${_pg_pass_products}';" >/dev/null"""),
    # scripts/plugins/keycloak.sh:212
    ("vault-put", """x -- vault kv put "$secret_path" "${KEYCLOAK_ADMIN_PASSWORD_KEY}=${password}" || rc=$?"""),
    # bin/k3dm-webhook-setup:44
    ("keychain-write", """if ! security add-generic-password -U -s "${SERVICE}" -a "${ACCOUNT}" -w "${TOKEN}"; then"""),
]


def test_rules_find_the_old_code():
    assert len(OLD_CODE) == 10
    for rule, command in OLD_CODE:
        found = secret_argv.scan_text("x.sh", command)
        assert rule in [f.rule for f in found], (rule, found)
        assert {f.line for f in found} == {1}
