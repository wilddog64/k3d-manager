import os
import tempfile


def header(path):
    data = path.read_bytes()
    lines = data.splitlines(keepends=True)
    end = next((i for i, line in enumerate(lines) if line.startswith(b"## ")), len(lines))
    values = {}
    for i, line in enumerate(lines[:end]):
        try:
            text = line.decode("utf-8").rstrip("\r\n")
        except UnicodeDecodeError:
            continue
        if text.startswith("**Introducing change reviewed:**"):
            values["reviewed"] = (i, text[len("**Introducing change reviewed:**"):].strip())
        elif text.startswith("**Introduced by:**"):
            values["introduced"] = (i, text[len("**Introduced by:**"):].strip())
    return data, lines, end, values


def selected(path):
    _, _, _, values = header(path)
    reviewed = values.get("reviewed")
    return reviewed is None or reviewed[1] == "unknown"


def write_value(path, proposed):
    data, lines, end, values = header(path)
    replacement = f"**Introducing change reviewed:** {proposed}".encode()
    newline = b"\r\n" if any(line.endswith(b"\r\n") for line in lines[:end]) else b"\n"
    if "reviewed" in values:
        index = values["reviewed"][0]
        ending = b"\r\n" if lines[index].endswith(b"\r\n") else b"\n" if lines[index].endswith(b"\n") else b""
        lines[index] = replacement + ending
    else:
        index = values["introduced"][0]
        lines.insert(index + 1, replacement + (b"\r\n" if lines[index].endswith(b"\r\n") else newline))
    updated = b"".join(lines)
    mode = path.stat().st_mode
    temp_name = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
            temp_name = temp.name
            temp.write(updated)
        os.chmod(temp_name, mode)
        os.replace(temp_name, path)
    except OSError:
        if temp_name and os.path.exists(temp_name):
            os.unlink(temp_name)
        raise

