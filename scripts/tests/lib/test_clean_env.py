import os
import signal
import shutil
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parents[3]
PROGRAM = ROOT / "bin" / "k3dm-clean-env"
ALLOWED = "HOME USER LOGNAME SHELL PATH TMPDIR LANG TERM TZ PWD CODEX_HOME CARGO_HOME CARGO_TARGET_DIR RUSTUP_HOME GOPATH JAVA_HOME HOMEBREW_PREFIX SSL_CERT_FILE NODE_EXTRA_CA_CERTS DOCKER_CONTEXT".split()


def run_clean(env, *args, input_text=None):
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), **env}
    return subprocess.run([str(PROGRAM), "--", *args], env=env, text=True,
                          input=input_text, capture_output=True, check=False)


def test_allowed_names():
    # /usr/bin/env and not a shell: a shell sets PWD by itself.
    for name in ALLOWED + ["LC_TEST", "K3DM_TEST", "BATS_TEST", "CUSTOM_TEST"]:
        value = os.environ.get("PATH", "/usr/bin:/bin") if name == "PATH" else "present"
        result = run_clean({name: value, "K3DM_DISPATCH_ENV_KEEP": "CUSTOM_TEST"}, "/usr/bin/env")
        assert result.returncode == 0
        assert f"{name}={value}" in result.stdout.splitlines()


def test_never_allowed():
    for word in ("TOKEN", "SECRET", "PASS", "KEY", "CRED", "AUTH"):
        name = f"K3DM_{word[0]}{word[1:].lower()}_value"
        for keep in ("", name):
            result = run_clean({name: "made-up", "K3DM_DISPATCH_ENV_KEEP": keep}, "/usr/bin/env")
            assert result.returncode == 0
            assert not any(line.startswith(f"{name}=") for line in result.stdout.splitlines())
    env = {"KUBECONFIG": "x", "SSH_AUTH_SOCK": "x", "FAKE_PLAIN": "x", "BAD-NAME": "x",
           "BASH_FUNC_f%%": "() { :; }", "K3DM_PLAIN": "x"}
    for keep, expected in (("", {"K3DM_PLAIN"}),
                           ("SSH_AUTH_SOCK FAKE_PLAIN BAD-NAME BASH_FUNC_f%%", {"K3DM_PLAIN", "FAKE_PLAIN"})):
        result = run_clean({**env, "K3DM_DISPATCH_ENV_KEEP": keep}, "/usr/bin/env")
        assert result.returncode == 0
        names = {line.split("=")[0] for line in result.stdout.splitlines()}
        assert names & set(env) == expected


def test_it_is_the_command():
    assert run_clean({}, "/bin/sh", "-c", "exit 7").returncode == 7
    result = run_clean({}, "/bin/cat", input_text="stdin survives")
    assert result.stdout == "stdin survives"
    result = run_clean({}, "/bin/sh", "-c", "printf output")
    assert result.stdout == "output"
    result = run_clean({}, "/bin/sh", "-c", "kill -TERM $$")
    assert result.returncode == -signal.SIGTERM
    assert run_clean({}, "missing-clean-env-command").returncode == 127
    assert "missing-clean-env-command" in run_clean({}, "missing-clean-env-command").stderr
    assert run_clean({}, shutil.which("true") or "/usr/bin/true").returncode == 0
    wrong = subprocess.run([str(PROGRAM), "oops"], capture_output=True, text=True, check=False)
    assert wrong.returncode == 2
    assert run_clean({"FAKE_PLAIN": "secret-value"}, "missing-clean-env-command").stdout == ""
    assert "secret-value" not in run_clean({"FAKE_PLAIN": "secret-value"}, "missing-clean-env-command").stderr
