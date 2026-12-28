"""Deterministic routing and formatting for bug-count questions."""
import json
import os
import re
import sys
from pathlib import Path
from typing import NamedTuple

from webhook import proc

_COUNT_PREFIX_RE = re.compile(r"^\s*(?:how many|count|number of|tally)\b", re.IGNORECASE)
_VERSION_TOKEN_RE = re.compile(r"\bv?\d+\.\d+\.\d+\b", re.IGNORECASE)
_WORD_TOKEN_RE = re.compile(r"\b(?:p\d+|\d+|[a-z]+)\b", re.IGNORECASE)
_STATE_RE = re.compile(r"\b(open|outstanding|fixed|closed|resolved|verified)\b", re.IGNORECASE)
_NUMBERS = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
            "nine": 9, "ten": 10}
_LIST_TRIGGERS = {"list", "show", "which"}
_LIST_WORDS = set("list show which bug bugs can could you please me us all a an the were was been are is tell give in for of on from this current latest release p0 p1 p2 p3 open outstanding fixed closed resolved verified".split())
_VERSION_RE = re.compile(r"^v(\d+)\.(\d+)\.(\d+)$")
_BRANCH_RE = re.compile(r"k3d-manager-(v\d+\.\d+\.\d+)$")
_OMITTED_NOUN_WORDS = {
    "are", "currently", "there", "the", "in", "for", "of", "on", "from", "this", "current", "latest",
    "release", "releases", "last", "past", "previous", "recent", "we", "have", "do", "does", "is",
    "and", "with", "status", "priority", "one", "two", "three", "four", "five", "six", "seven",
    "eight", "nine", "ten",
}
_COUNT_FILLER_WORDS = set("a an the in for of on from at is are was were be been there we has have had do does did and with total all currently now still please me us you can could give show tell what".split())
_COUNT_STATE_WORDS = {"open", "outstanding", "fixed", "closed", "resolved", "verified"}
_ALLOWED_QUESTION_CHARS = re.compile(r"^[A-Za-z0-9\s.,?:;'\"()/_*`\-？，。：；]*[!！]?$")
_VERSION_WORD_RE = re.compile(r"v?\d+\.\d+\.\d+", re.IGNORECASE)
_CHINESE_COUNT_WORDS = ("多少", "幾個", "几个", "幾條", "几条", "總數", "总数", "數量", "数量", "統計", "统计")
_COUNT_INTENT_LINE = (
    "I could not read this as a bug count, so this is a document search. To count, ask for example: "
    "how many P1 bugs in this release"
)
ALL_RELEASES_SHOWN = 10


class CountQuery(NamedTuple):
    release: str
    priority: str | None
    state: str | None


def match(question):
    words = _question_words(question)
    if words is None:
        return None
    if not _has_count_phrase(words):
        listed = _match_list_query_words(words)
        if listed is not None:
            return listed
    has_bug = any(word in ("bug", "bugs") for word in words)
    has_release_context = any(_VERSION_WORD_RE.fullmatch(word) for word in words) or any(
        words[index] in {"last", "past", "previous", "recent", "this", "current", "latest"}
        and index + 1 < len(words) and (words[index + 1] in _NUMBERS or words[index + 1].isdigit()
                                        or words[index + 1] == "release")
        for index in range(len(words))
    )
    implicit = has_release_context and _is_omitted_noun_bug_count(question) if _has_count_phrase(words) else False
    if not _has_count_phrase(words) or not (has_bug or implicit):
        return None
    return _parse_count_words(words)


def _question_words(question):
    question = (question or "").lower().replace("\u2019", "'")
    if not _ALLOWED_QUESTION_CHARS.fullmatch(question):
        return None
    question = question.replace("what's", "what is").replace("whats", "what is")
    question = question.replace("there's", "there is")
    parts = re.split(r"[\s,?:;\"()/_*`？！，。：；]+", question)
    words = []
    for part in parts:
        word = part.strip(".!'")
        if not word:
            continue
        if ("-" in word or "." in word) and not _VERSION_WORD_RE.fullmatch(word):
            return None
        words.append(word)
    return words


def _has_count_phrase(words):
    joined = " ".join(words)
    return bool(re.search(r"\b(?:how many|number of|count|tally)\b", joined))


def _parse_count_words(words):
    release_values = []
    priority_values = []
    states = []
    has_priority = any(re.fullmatch(r"p[0-3]", word) for word in words)
    has_state = any(word in _COUNT_STATE_WORDS for word in words)
    index = 0
    while index < len(words):
        word = words[index]
        if index == 0 and word in {"codex", "claude", "gemini"}:
            index += 1
            continue
        if word in {"how", "number"} and index + 1 < len(words):
            expected = "many" if word == "how" else "of"
            if words[index + 1] == expected:
                index += 2
                continue
        if word in {"count", "tally"}:
            index += 1
            continue
        if word in {"bug", "bugs"}:
            index += 1
            if index < len(words) and words[index] in {"doc", "docs"}:
                index += 1
            continue
        if _VERSION_WORD_RE.fullmatch(word):
            version = "v" + word.removeprefix("v")
            release_values.append(version)
            index += 1
            if index < len(words) and words[index] == "branch":
                index += 1
            continue
        if word in {"release", "version"} and index + 1 < len(words) and _VERSION_WORD_RE.fullmatch(words[index + 1]):
            index += 1
            continue
        if word in {"last", "past", "previous", "recent"} and index + 2 < len(words) and words[index + 2] in {"release", "releases"}:
            number = words[index + 1]
            if number.isdigit():
                count = int(number)
            else:
                count = _NUMBERS.get(number, 0)
            if count < 1:
                return None
            release_values.append(f"last:{count}")
            index += 3
            continue
        if word in {"this", "current", "latest"} and index + 1 < len(words) and words[index + 1] == "release":
            release_values.append("last:1")
            index += 2
            continue
        if word == "all" and index + 1 < len(words) and words[index + 1] == "releases":
            release_values.append("*")
            index += 2
            continue
        if re.fullmatch(r"p[0-3]", word):
            priority_values.append(word.upper())
            index += 1
            continue
        if word in _COUNT_STATE_WORDS:
            states.append(word)
            index += 1
            continue
        if word == "priority" and has_priority:
            index += 1
            continue
        if word == "status" and has_state:
            index += 1
            continue
        if word in _COUNT_FILLER_WORDS:
            index += 1
            continue
        return None
    release_values = list(dict.fromkeys(release_values))
    priority_values = list(dict.fromkeys(priority_values))
    if len(release_values) > 1 or len(priority_values) > 1:
        return None
    release = release_values[0] if release_values else "*"
    priority = priority_values[0] if priority_values else None
    state_set = set(states)
    has_open = bool(state_set & {"open", "outstanding"})
    has_fixed = bool(state_set & {"fixed", "closed", "resolved", "verified"})
    state = None
    if state_set and not (has_open and has_fixed):
        state = "open" if has_open else "closed"
    return CountQuery(release, priority, state)


def _match_list_query_words(tokens):
    if not tokens or not _LIST_TRIGGERS.intersection(tokens):
        return None
    if not {"bug", "bugs"}.intersection(tokens):
        return None
    versions = [token for token in tokens if re.fullmatch(r"v?\d+\.\d+\.\d+", token)]
    current_phrases = sum(1 for pair in zip(tokens, tokens[1:])
                          if pair in (("this", "release"), ("current", "release"), ("latest", "release")))
    if len(versions) + current_phrases != 1:
        return None
    if len(versions) > 1 or current_phrases > 1:
        return None
    priorities = [token.upper() for token in tokens if re.fullmatch(r"p[0-3]", token)]
    states = [token for token in tokens if token in ("open", "outstanding", "fixed", "closed", "resolved", "verified")]
    if len(priorities) > 1 or len(states) > 1 or any(
            token not in _LIST_WORDS and not re.fullmatch(r"v?\d+\.\d+\.\d+", token) for token in tokens):
        return None
    state = None
    if states:
        state = "open" if states[0] in ("open", "outstanding") else "closed"
    return CountQuery("last:1" if current_phrases else "v" + versions[0].removeprefix("v"),
                      priorities[0] if priorities else None, state)


def _is_omitted_noun_bug_count(question):
    if not _COUNT_PREFIX_RE.match(question):
        return False
    remainder = _COUNT_PREFIX_RE.sub("", question, count=1)
    remainder = _VERSION_TOKEN_RE.sub(" ", remainder)
    tokens = [token.lower() for token in _WORD_TOKEN_RE.findall(remainder)]
    priorities = [token for token in tokens if re.fullmatch(r"p[0-3]", token)]
    states = [token for token in tokens if _STATE_RE.fullmatch(token)]
    if len(priorities) != 1 or len(states) != 1:
        return False
    return all(token in _OMITTED_NOUN_WORDS or token in {priorities[0], states[0]} or token.isdigit()
               for token in tokens)


def _version(name):
    match = _VERSION_RE.match(name or "")
    return tuple(int(part) for part in match.groups()) if match else None


def _current_release(ref, root):
    if ref != "HEAD":
        branch = ref.removeprefix("origin/")
    else:
        rc, output, timed_out = proc._spawn_capture_text(["git", "branch", "--show-current"], cwd=root, timeout=10)
        branch = output.strip() if rc == 0 and not timed_out else ""
    match = _BRANCH_RE.search(branch)
    return match.group(1) if match else None


def _select(releases, release, ref, root):
    """Return (selected releases newest first, header line or None)."""
    ordered = sorted((name for name in releases if _version(name)), key=_version, reverse=True)
    ordered += sorted(name for name in releases if not _version(name))
    if release.startswith("last:"):
        count = max(1, int(release[5:]))
        current = _current_release(ref, root)
        versioned = [name for name in ordered if _version(name)]
        if current and _version(current):
            versioned = [name for name in versioned if _version(name) <= _version(current)]
            if current not in versioned:
                versioned.insert(0, current)
        chosen = versioned[:count]
        names = ", ".join(chosen) or "none"
        basis = f"current release {current} and the ones before it" if current else "newest releases in the tally"
        return [name for name in chosen if name in releases] or chosen, f"Last {count} release(s) ({basis}): {names}."
    if release == "*":
        return ordered, None
    return [release], None


def reply(query):
    root = Path(__file__).resolve().parents[2].parent
    ref = os.environ.get("K3DM_INDEX_REF")
    no_upstream = False
    if not ref:
        rc, output, timed_out = proc._spawn_capture_text(
            ["git", "rev-parse", "--abbrev-ref", "@{upstream}"], cwd=root, timeout=10)
        ref = output.strip() if rc == 0 and not timed_out else ""
        if not ref:
            ref, no_upstream = "HEAD", True
    cmd = [sys.executable, str(Path(__file__).resolve().parents[2] / "bug-tally.py"),
           "--json", "--counts-only", "--ref", ref]
    rc, output, timed_out = proc._spawn_capture_text(cmd, cwd=root, timeout=30)
    if timed_out:
        return "Could not count bugs — tally failed (timeout)."
    if rc != 0:
        return f"Could not count bugs — tally failed ({rc})."
    try:
        payload = json.loads(output)
    except (TypeError, ValueError, json.JSONDecodeError):
        return "Could not count bugs — tally failed (invalid output)."
    releases = payload.get("releases", {})
    names, header = _select(releases, query.release, ref, root)
    selected = {name: releases[name] for name in names if releases.get(name) is not None}
    if not selected:
        fallback = "\nCounted at local HEAD (no upstream)." if no_upstream else ""
        if header:
            return header + "\nNo bug docs in those releases." + fallback
        return f"No bug tally found for {query.release}." + fallback

    def counts_of(data):
        return data.get("by_priority", {}).get(query.priority, {}) if query.priority else data

    def lead_of(data):
        counts = counts_of(data)
        return counts.get(query.state, 0) if query.state else counts.get("total", 0)

    lines = [header] if header else []
    omissions = {}
    unset_total = sum(data.get("by_priority", {}).get("unset", {}).get("total", 0)
                      for data in selected.values()) if query.priority else 0
    if query.release == "*":
        noun = f" {query.priority}" if query.priority else ""
        state_lead = f" {query.state}" if query.state else ""
        total = sum(lead_of(data) for data in selected.values())
        lines.append(f"All releases: {total}{state_lead}{noun} bug docs.")
        nonzero = {name: data for name, data in selected.items() if lead_of(data)}
        omitted = len(nonzero) - ALL_RELEASES_SHOWN
        selected = dict(list(nonzero.items())[:ALL_RELEASES_SHOWN])
        if omitted > 0:
            lines.append(f"Showing the newest {ALL_RELEASES_SHOWN} releases with a match; {omitted} older ones omitted. "
                         "Name a release or ask for the last N releases.")
    for release, data in selected.items():
        counts = counts_of(data)
        lead = lead_of(data)
        noun = f" {query.priority}" if query.priority else ""
        state_lead = f" {query.state}" if query.state else ""
        lines.append(f"{release}: {lead}{state_lead}{noun} bug docs — {counts.get('closed', 0)} fixed, "
                     f"{counts.get('open', 0)} open, {counts.get('unknown', 0)} with no Status line.")
        open_items = data.get("open_paths", []) if query.priority else counts.get("open_paths", [])
        unknown_items = data.get("unknown_paths", []) if query.priority else counts.get("unknown_paths", [])
        if query.priority:
            open_items = [item for item in open_items if item.get("priority") == query.priority]
            unknown_items = [item for item in unknown_items if item.get("priority") == query.priority]
        deferred_count = sum(isinstance(item, dict) and item.get("status") == "deferred" for item in open_items)
        if deferred_count:
            lines[-1] = lines[-1].replace(f"{counts.get('open', 0)} open,",
                                          f"{counts.get('open', 0)} open ({deferred_count} deferred),")
        omissions[release] = {"open": max(0, len(open_items) - 10), "fixed": 0}
        for item in open_items[:10]:
            from webhook.ask_docs import _doc_link
            path = item["path"] if isinstance(item, dict) else item
            label = "Deferred" if isinstance(item, dict) and item.get("status") == "deferred" else "Open"
            lines.append(f"{label}: {_doc_link(path)}")
        for item in unknown_items[:10]:
            from webhook.ask_docs import _doc_link
            path = item["path"] if isinstance(item, dict) else item
            lines.append(f"Unknown: {_doc_link(path)}")
        if query.release != "*" and query.state != "open":
            closed_items = data.get("closed_paths", [])
            if query.priority:
                closed_items = [item for item in closed_items
                                if isinstance(item, dict) and item.get("priority") == query.priority]
            for item in closed_items[:10]:
                from webhook.ask_docs import _doc_link
                path = item["path"] if isinstance(item, dict) else item
                lines.append(f"Fixed: {_doc_link(path)}")
            omissions[release]["fixed"] = max(0, len(closed_items) - 10)
    if unset_total:
        lines.append(f"{unset_total} docs in these releases have no Priority line, so they are not counted here.")
    if no_upstream:
        lines.append("Counted at local HEAD (no upstream).")
    lines.append(f"_Counted from docs/bugs/ at {ref}; release = Branch: line, else the release the doc was added in._")
    # Reserve the ask-docs source wrapper and omission notices before returning.
    from webhook.ask_docs import MAX_REPLY_CHARS
    budget = MAX_REPLY_CHARS - len("\n\nSources: none")

    def render():
        notices = []
        for release, counts in omissions.items():
            for kind in ("fixed", "open"):
                if counts[kind]:
                    prefix = f"{release}: " if len(omissions) > 1 else ""
                    notices.append(f"{prefix}…and {counts[kind]} more {kind}.")
        return "\n".join(lines + notices)

    while len(render()) > budget:
        # Preserve count lines and prefer open links to fixed and unknown links.
        removed = False
        for label, kind in (("Fixed: ", "fixed"), ("Unknown: ", None),
                            ("Open: ", "open"), ("Deferred: ", "open")):
            for index in range(len(lines) - 1, -1, -1):
                if lines[index].startswith(label):
                    release = next((line.split(":", 1)[0] for line in reversed(lines[:index])
                                    if line.split(":", 1)[0] in omissions), None)
                    lines.pop(index)
                    if kind and release:
                        omissions[release][kind] += 1
                    removed = True
                    break
            if removed:
                break
        if not removed:
            break
    return render()
