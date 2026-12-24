import os
import signal
import shutil
import subprocess
from pathlib import Path

import pytest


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


def test_access_without_a_secret_word_is_never_allowed():
    names = ("K3DM_SLACK_WEBHOOK_URL", "K3DM_HUB_DATA_AGE_IDENTITY", "K3DM_ASK_KUBECONFIG", "K3DM_HERMES_APP_KUBECONFIG")
    for keep in ("", " ".join(names)):
        env = {**dict.fromkeys(names, "made-up"), "K3DM_PUSHGATEWAY_URL": "x", "K3DM_DISPATCH_ENV_KEEP": keep}
        result = run_clean(env, "/usr/bin/env")
        assert result.returncode == 0
        assert "K3DM_PUSHGATEWAY_URL=x" in result.stdout.splitlines()
        assert "made-up" not in result.stdout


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


def test_shells_do_not_read_home(tmp_path):
    zsh = shutil.which("zsh")
    if not zsh:
        pytest.skip("zsh is not installed")
    home = tmp_path / "home"
    home.mkdir()
    for filename, name in ((".zshenv", "FAKE_ZSHENV_TOKEN"),
                           (".zprofile", "FAKE_ZPROFILE_TOKEN"),
                           (".zshrc", "FAKE_ZSHRC_TOKEN")):
        (home / filename).write_text(f"export {name}=made-up\n")

    for flags in (("-c",), ("-l", "-c"), ("-i", "-c"), ("-l", "-i", "-c")):
        command = [zsh, *flags,
                   'if [[ -n ${HISTFILE+x} ]]; then print -r -- HISTFILE_SET; fi; env']
        env = {"HOME": str(home), "PATH": os.environ.get("PATH", "/usr/bin:/bin")}
        clean = run_clean(env, *command)
        assert clean.returncode == 0
        assert not any(name in clean.stdout for name in
                       ("FAKE_ZSHENV_TOKEN", "FAKE_ZPROFILE_TOKEN", "FAKE_ZSHRC_TOKEN"))
        if "-i" in flags:
            assert "HISTFILE_SET" not in clean.stdout
        direct = subprocess.run(command, env=env, text=True, capture_output=True, check=False)
        assert "FAKE_ZSHENV_TOKEN=made-up" in direct.stdout

    env = {"HOME": str(home), "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
           "ZDOTDIR": str(home), "K3DM_DISPATCH_ENV_KEEP": "ZDOTDIR"}
    result = run_clean(env, zsh, "-c", "env")
    assert result.returncode == 0
    assert "FAKE_ZSHENV_TOKEN" not in result.stdout


def test_shells_keep_the_path(tmp_path):
    zsh = shutil.which("zsh")
    if not zsh:
        pytest.skip("zsh is not installed")
    first = tmp_path / "first"
    first.mkdir()
    path = f"{first}:/usr/bin:/bin"
    for flags in (("-c",), ("-l", "-c"), ("-i", "-c"), ("-l", "-i", "-c")):
        result = run_clean({"PATH": path}, zsh, *flags, "printf %s $PATH; env | grep _worker_path")
        assert result.returncode == 1
        assert result.stdout == path

    marker = tmp_path / "pyenv-ran"
    stub = tmp_path / "shim"
    stub.mkdir()
    (stub / "python3").write_text(f"#!/bin/sh\ntouch {marker}\nexport PATH=/wrong:$PATH\nexec /usr/bin/python3 \"$@\"\n")
    (stub / "python3").chmod(0o755)
    result = subprocess.run([str(PROGRAM), "--", "/usr/bin/env"],
                            env={"PATH": f"{stub}:/usr/bin:/bin"}, text=True,
                            capture_output=True, check=False)
    assert result.returncode == 0
    assert not marker.exists()


def test_pipes_end_as_before():
    result = run_clean({}, "/bin/sh", "-c", "kill -PIPE $$")
    assert result.returncode == -signal.SIGPIPE
    result = run_clean({}, "/bin/sh", "-c", "kill -XFSZ $$")
    assert result.returncode == -signal.SIGXFSZ
    result = run_clean({"TMPDIR": os.environ.get("TMPDIR", "/tmp")},
                       "/bin/bash", "-c", 'yes | head -1; printf "%s %s\\n" "${PIPESTATUS[@]}"')
    assert result.returncode == 0
    assert result.stdout == "y\n141 0\n"
    assert result.stderr == ""
