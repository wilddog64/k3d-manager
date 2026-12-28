"""Operator commands for the M2 remote test runner."""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from .serve import Config, clean_up, serve


MARKER = "k3dm-remote-test"


def _checked_base(home):
    base = home / ".k3dm/remote-test"
    if base.is_symlink():
        raise ValueError("remote-test directory is a symlink")
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    return base


def key_install(pub, repo=None, source=None, home=None):
    home = Path(home or Path.home())
    repo = str(repo or home / ".k3dm/remote-test-src")
    if not os.path.isabs(repo) or re.search(r"[\s\\\"']", repo):
        raise ValueError("invalid repo")
    check = subprocess.run(["git", "-C", repo, "status", "--porcelain"], capture_output=True, text=True)
    branch = subprocess.run(["git", "-C", repo, "symbolic-ref", "-q", "HEAD"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if check.returncode or branch.returncode == 0 or check.stdout:
        raise ValueError("repo must be clean and detached")
    rows = Path(pub).read_text().splitlines()
    if len(rows) != 1:
        raise ValueError("invalid public key")
    pub_fields = rows[0].split()
    if len(pub_fields) < 2 or pub_fields[0] != "ssh-ed25519" or not re.fullmatch(r"[A-Za-z0-9+/]+={0,2}", pub_fields[1]):
        raise ValueError("invalid public key")
    source = source or None
    if source and not re.fullmatch(r"[A-Za-z0-9.:/,*-]+", source):
        raise ValueError("invalid FROM")
    ssh_dir = home / ".ssh"
    ssh_dir.mkdir(mode=0o700, exist_ok=True)
    target = ssh_dir / "authorized_keys"
    if target.is_symlink():
        raise ValueError("authorized_keys is symlink")
    content = target.read_text() if target.exists() else ""
    existing = content.splitlines()
    prefix = ('from="{}",'.format(source) if source else "")
    line = prefix + 'command="/usr/bin/python3 -I {}/bin/k3dm-remote-test-host serve",restrict,no-pty,no-agent-forwarding,no-port-forwarding,no-X11-forwarding ssh-ed25519 {} k3dm-remote-test'.format(repo, pub_fields[1])
    matches = []
    for number, old in enumerate(existing, 1):
        if not old.strip() or old.lstrip().startswith("#"):
            continue
        # Whole words anywhere in the line, whatever its key type or options are: too strict is safe here.
        words = [word.strip("\"'") for word in old.split()]
        if pub_fields[1] in words or MARKER in words:
            matches.append((number, old))
    if len(matches) == 1 and matches[0][1] == line:
        return "already installed"
    if matches:
        raise ValueError("conflicting authorized_keys lines: " + ", ".join(str(n) for n, _ in matches))
    fd, temporary = tempfile.mkstemp(dir=str(ssh_dir))
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "w") as stream:
        stream.write("\n".join(existing + [line]) + "\n")
    os.replace(temporary, target)
    return "installed"


def switch_off(home=None, stop=None):
    base = _checked_base(Path(home or Path.home()))
    (base / "off").touch(mode=0o600)
    if str(stop or "") == "1":
        (base / "stop").touch(mode=0o600)


def switch_on(home=None):
    base = _checked_base(Path(home or Path.home()))
    for name in ("off", "stop"):
        try:
            (base / name).unlink()
        except FileNotFoundError:
            pass


def image_build(home=None, docker="docker", image_dir=None):
    home = Path(home or Path.home())
    image_dir = Path(image_dir or Path(__file__).resolve().parents[2] / "etc/remote-test")
    source = Path(__file__).resolve().parent / "faults.py"
    build_dir = Path(tempfile.mkdtemp(prefix="k3dm-remote-test-image-"))
    try:
        for name in ("Dockerfile", "entry.py"):
            (build_dir / name).write_bytes((image_dir / name).read_bytes())
        (build_dir / "faults.py").write_bytes(source.read_bytes())
        result = subprocess.run([docker, "build", "-q", str(build_dir)], capture_output=True, text=True, check=True)
    finally:
        shutil.rmtree(str(build_dir), ignore_errors=True)
    image = result.stdout.strip()
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", image):
        raise ValueError("docker returned an invalid image id")
    settings = home / ".config/k3d-manager/remote-test.env"
    settings.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    old = settings.read_text().splitlines() if settings.exists() else []
    lines = [row for row in old if not row.startswith("REMOTE_TEST_IMAGE=")]
    fd, temporary = tempfile.mkstemp(dir=str(settings.parent))
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "w") as stream:
        stream.write("\n".join(lines + ["REMOTE_TEST_IMAGE=" + image]) + "\n")
    os.replace(temporary, settings)
    print(image)
    return image


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] == "clean":
        parser = argparse.ArgumentParser(add_help=False)
        parser.add_argument("FD", type=int)
        args = parser.parse_args(argv[1:])
        try:
            clean_up(Config(docker=shutil.which("docker") or "docker"), args.FD)
            return 0
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            print("remote-test: " + str(exc), file=sys.stderr)
            return 2
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("serve")
    key = sub.add_parser("key-install")
    key.add_argument("PUB")
    key.add_argument("REPO", nargs="?")
    key.add_argument("FROM", nargs="?")
    off = sub.add_parser("off")
    off.add_argument("STOP", nargs="?")
    sub.add_parser("on")
    sub.add_parser("image-build")
    args = parser.parse_args(argv)
    try:
        if args.command == "serve":
            try:
                result = serve()
            except BaseException:
                os._exit(70)
            os._exit(result)
        if args.command == "key-install":
            print(key_install(args.PUB, args.REPO, args.FROM))
        elif args.command == "off":
            switch_off(stop=args.STOP)
        elif args.command == "on":
            switch_on()
        elif args.command == "image-build":
            image_build()
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        print("remote-test: " + str(exc), file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
