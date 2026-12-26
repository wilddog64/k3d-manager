"""Select the release branch that should supply current-release data."""

import re


LS_REMOTE_ARGS = ("--heads", "--tags", "origin", "k3d-manager-v*", "v*")
_BRANCH_RE = re.compile(r"^k3d-manager-v([0-9]+)\.([0-9]+)\.([0-9]+)$")
_TAG_RE = re.compile(r"^v([0-9]+)\.([0-9]+)\.([0-9]+)$")
_COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")


def _version(match):
    return tuple(int(part) for part in match.groups())


def current_release_branch(text):
    """Return (branch, commit, open) from one ``git ls-remote`` result."""
    branches = {}
    tags = set()
    for line in text.splitlines():
        fields = line.split()
        if len(fields) != 2 or not _COMMIT_RE.fullmatch(fields[0]):
            continue
        ref = fields[1]
        if ref.startswith("refs/heads/"):
            name = ref.removeprefix("refs/heads/")
            match = _BRANCH_RE.fullmatch(name)
            if match:
                branches[_version(match)] = (name, fields[0])
        elif ref.startswith("refs/tags/"):
            name = ref.removeprefix("refs/tags/")
            match = _TAG_RE.fullmatch(name)
            if match:
                tags.add(_version(match))

    if not branches:
        return None
    if not tags:
        version = max(branches)
        name, commit = branches[version]
        return name, commit, False

    highest_tag = max(tags)
    open_versions = [version for version in branches
                     if version not in tags and version > highest_tag]
    if open_versions:
        version = min(open_versions)
        name, commit = branches[version]
        return name, commit, True

    eligible = [version for version in branches if version >= highest_tag]
    if not eligible:
        return None
    version = max(eligible)
    name, commit = branches[version]
    return name, commit, False
