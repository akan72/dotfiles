#!/usr/bin/env python3
"""Generate ALIASES.md from the bindings written in this repository.

Only config files are read; no shell, tmux, editor, or plugin is started, so
tool and plugin defaults never appear. A description comes from a trailing
comment, a Lua `desc`, or the comment that heads the binding's block (a run of
lines with no blank line). A binding this parser cannot read is an error.
"""

import argparse
import json
from pathlib import Path
import plistlib
import re
import shlex
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
WIDTH = 78


def error(path, number, message):
    raise ValueError(f"{path.relative_to(ROOT)}:{number}: {message}")


def split_comment(line):
    """Split a shell-style line into its code and trailing comment."""
    for match in re.finditer(r"(?:^|\s)#+(?=\s|$)", line):
        try:
            shlex.split(line[:match.start()])
        except ValueError:
            continue  # The # is inside quotes.
        return line[:match.start()].rstrip(), line[match.end():].strip()
    return line.rstrip(), ""


def commented_lines(path):
    """Yield (number, code, trailing comment, block comment) for each code line."""
    block, previous_was_comment = "", False
    for number, line in enumerate(path.read_text().splitlines(), 1):
        code, comment = split_comment(line)
        if code.strip():
            yield number, code, comment, block
            previous_was_comment = False
        elif comment:
            block = f"{block} {comment}" if previous_was_comment else comment
            previous_was_comment = True
        else:
            block, previous_was_comment = "", False


def shell_rows(path, title):
    rows, function = [], None
    for number, code, comment, block in commented_lines(path):
        section = f"{title}: {block}" if block else title
        if function:
            if code.startswith("}"):
                name, body, where = function
                rows.append((where, f"{name}()", "; ".join(body), ""))
                function = None
            else:
                function[1].append(code.strip())
            continue
        start = re.match(r"(?:function\s+)?([\w-]+)\s*\(\)\s*\{\s*(.*)$", code)
        if start:
            name, rest = start.groups()
            if rest.endswith("}"):
                if not name.startswith("_"):
                    rows.append((section, f"{name}()", rest[:-1].strip(" ;"), comment))
            elif name.startswith("_"):
                function = (name, [], None)
            else:
                function = (name, [], section)
            continue
        match = re.search(r"(?:^|&&|;)\s*alias\s+(.+)$", code)
        if match:
            words = shlex.split(match[1])
            if len(words) != 1 or "=" not in words[0]:
                error(path, number, "write one plain alias name=value per line")
            name, value = words[0].split("=", 1)
            needs = re.match(r"\s*command -v (\S+)", code)
            note = f"if {needs[1]} is installed" if needs else comment
            rows.append((section, name, value, note))
        elif re.search(r"(?:^|[\s;&])alias\s", code):
            error(path, number, "cannot read this alias")
        elif re.match(r"\s*bindkey\s", code):
            words = shlex.split(code)[1:]
            if words in (["-e"], ["-v"]):
                rows.append(("Zsh keys", "keymap", {"-e": "emacs", "-v": "vi"}[words[0]], comment))
            elif len(words) == 2 and not words[0].startswith("-"):
                rows.append(("Zsh keys", words[0], words[1], comment or block))
            else:
                error(path, number, "cannot read this bindkey")
    # Private helper functions end up with no section.
    return [row for row in rows if row[0]]


def tmux_rows(path):
    rows = []
    for number, code, comment, block in commented_lines(path):
        words = shlex.split(code) if re.match(r"\s*(un)?bind|\s*set.*\sprefix2?\s", code) else []
        if not words:
            continue
        note = comment or block
        if words[0] in ("set", "set-option"):
            rows.append(("tmux", words[-2], words[-1], note))
            continue
        # Keep the command as written, quotes included.
        match = re.match(r"\s*(?:un)?bind(?:-key)?((?:\s+-(?:[nr]+|[TN]\s+(?:\"[^\"]*\"|'[^']*'|\S+)))*)"
                         r"\s+(\S+)\s*(.*)$", code)
        if not match or match[2].startswith("-") and len(match[2]) > 1:
            error(path, number, "cannot read this binding")
        flags = shlex.split(match[1])
        options = iter(flags)
        root = False
        for flag in options:
            if flag in ("-T", "-N"):
                next(options)
            elif "n" in flag:
                root = True
        table = "root" if root else "prefix"
        if "-T" in flags:
            table = flags[flags.index("-T") + 1]
        if "-N" in flags:
            note = flags[flags.index("-N") + 1]
        key, action = shlex.split(match[2])[0], match[3]
        if words[0].startswith("un"):
            action = "unbound"
        elif not action:
            error(path, number, "binding has no command")
        rows.append(("tmux", key if table == "root" else f"{table} {key}", action, note))
    return rows


def mask_lua(text):
    """Blank comments and string bodies, preserving offsets, and list comments."""
    masked, comments, i = list(text), [], 0
    while i < len(text):
        match = re.compile(r"--\[(=*)\[.*?\]\1\]|--[^\n]*|\[(=*)\[.*?\]\2\]"
                           r"|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'", re.S).match(text, i)
        if not match:
            i += 1
            continue
        if match[0].startswith("--"):
            comments.append((match.start(), match[0]))
        for at in range(match.start(), match.end()):
            if text[at] != "\n":
                masked[at] = " " if match[0].startswith("--") else "_"
        i = match.end()
    return "".join(masked), comments


def lua_args(text, masked, start):
    """Split the argument list whose opening bracket is at start."""
    depth, begin, args = 0, start + 1, []
    # Lua blocks also nest: commas inside a function body are not separators.
    for match in re.compile(r"[({\[]|[)}\]]|,|\b(?:function|if|do|end)\b").finditer(masked, start):
        token = match[0]
        if token in ("(", "{", "[", "function", "if", "do"):
            depth += 1
        elif token == "," and depth == 1:
            args.append(text[begin:match.start()].strip())
            begin = match.end()
        elif token != ",":
            depth -= 1
            if depth == 0:
                last = text[begin:match.start()].strip()
                return args + ([last] if last else []), match.end()
    raise ValueError("unbalanced Lua call")


def lua_string(value):
    match = re.fullmatch(r"(['\"])(.*)\1", value, re.S)
    if not match or re.search(r"(?<!\\)" + match[1], match[2]):
        return None
    return re.sub(r"\\(['\"\\])", r"\1", match[2])


def lua_text(value):
    """Render a string, or a concatenation with variables shown as {name}."""
    if lua_string(value) is not None:
        return lua_string(value)
    parts = [part.strip() for part in value.split("..")]
    if len(parts) > 1 and any(lua_string(part) is not None for part in parts):
        rendered = [lua_string(part) if lua_string(part) is not None
                    else f"{{{part}}}" if part.isidentifier() else None for part in parts]
        if None not in rendered:
            return "".join(rendered)
    return None


def lua_action(value):
    if lua_text(value) is not None:
        return lua_text(value)
    masked, comments = mask_lua(value)
    for start, comment in reversed(comments):
        value = value[:start] + value[start + len(comment):]
    body = re.fullmatch(r"function\s*\([^)]*\)(.*)\bend", value, re.S)
    if not body:
        return " ".join(line.strip() for line in value.splitlines() if line.strip())
    return "; ".join(line.strip().rstrip(";") for line in (body[1] if body else value).splitlines()
                     if line.strip())


def lua_note(text, comments, at, end):
    """Find the trailing comment, else the comment heading this block."""
    line_end = text.find("\n", end)
    line_end = len(text) if line_end < 0 else line_end
    for start, comment in comments:
        if end <= start < line_end:
            return comment.lstrip("- ").strip()
    by_line = {text.count("\n", 0, start): comment for start, comment in comments
               if not text[text.rfind("\n", 0, start) + 1:start].strip()}
    lines, row, found = text.splitlines(), text.count("\n", 0, at) - 1, []
    while row >= 0 and lines[row].strip():
        if row in by_line:
            found.insert(0, by_line[row].lstrip("- ").strip())
        elif found:
            break
        row -= 1
    return " ".join(found)


def nvim_rows(paths):
    rows, lazy, bound = [], [], set()
    for path in paths:
        text = path.read_text()
        masked, comments = mask_lua(text)
        line = lambda at: text.count("\n", 0, at) + 1
        # A local helper whose body calls vim.keymap.set takes (mode, key, action).
        helpers = re.findall(r"local function (\w+)\(mode, key, \w+\)\s*vim\.keymap\.set\(", masked)
        # Native LSP wraps the setter in a per-mode guard and passes the
        # description as a fourth positional argument.
        guarded = re.findall(r"local function (\w+)\(mode, key, action, desc\)", masked)
        helpers.extend(guarded)
        names = "|".join(["vim\\.keymap\\.set", *helpers])
        wrapped = [match.end() - 1 for match in re.finditer(
            r"local function \w+\(mode, key, \w+\)\s*vim\.keymap\.set\(", masked)]
        for match in re.finditer(rf"(?<![\w.])(?:{names})\(", masked):
            start = match.end() - 1
            if start in wrapped or re.search(r"function\s+$", masked[:match.start()]):
                continue
            args, end = lua_args(text, masked, start)
            if guarded and args[:3] == ["m", "key", "action"] and match[0] == "vim.keymap.set(":
                continue
            modes = [lua_string(mode.strip()) for mode in args[0].strip("{} ").split(",")]
            key = lua_text(args[1]) if len(args) > 2 else None
            if None in modes or key is None:
                error(path, line(start), "use literal modes and keys so ALIASES.md can list them")
            desc = re.search(r"\bdesc\s*=\s*(\"[^\"]*\"|'[^']*')", args[3]) if len(args) > 3 else None
            note = lua_string(desc[1]) if desc else lua_note(text, comments, match.start(), end)
            if match[0][:-1] in guarded and len(args) > 3:
                note = lua_string(args[3]) or note
            action = lua_action(args[2])
            # Expand numeric bindings from the enclosing ipairs loop. Keep
            # placeholders for expressions outside this supported pattern.
            loop = re.search(r"for\s+_,\s*(\w+)\s+in\s+ipairs\((\w+)\)\s+do\s*$",
                             masked[:match.start()])
            bindings = [(key, action)]
            if loop and "{" + loop[1] + "}" in key:
                values = re.findall(rf"local\s+{loop[2]}\s*=\s*\{{([\d,\s]*)\}}",
                                    masked[:loop.start()])
                if not values:
                    error(path, line(start), "cannot read binding indices")
                mark = "{" + loop[1] + "}"
                bindings = [(key.replace(mark, i), action.replace(mark, i))
                            for i in re.findall(r"\d+", values[-1])]
            for binding, command in bindings:
                bound.add(binding.lower())
                rows.append(("Neovim", f"{','.join(modes)} {binding}", command, note))
        for match in re.finditer(r"nvim_(?:buf_)?set_keymap\(", masked):
            error(path, line(match.start()), "use vim.keymap.set so ALIASES.md can list this")
        for match in re.finditer(r"cmp\.mapping\.preset\.insert\(", masked):
            _, end = lua_args(text, masked, match.end() - 1)
            entry = re.compile(r"\[\s*(_+)\s*\]\s*=\s*")
            at = match.end()
            while (found := entry.search(masked, at, end)):
                # Only a comma at the table's own depth ends this action.
                depth = 0
                stop = end - 1
                for token in re.compile(r"[({\[]|[)}\]]|,|\b(?:function|if|do|end)\b").finditer(
                        masked, found.end(), end):
                    if token[0] in ("(", "{", "[", "function", "if", "do"):
                        depth += 1
                    elif not depth:
                        stop = token.start()
                        break
                    elif token[0] != ",":
                        depth -= 1
                rows.append(("Neovim completion menu", lua_string(text[slice(*found.span(1))]),
                             lua_action(text[found.end():stop]),
                             lua_note(text, comments, found.start(), stop)))
                at = stop
        # lazy.nvim `keys` only load a plugin early; the plugin's config binds them.
        for match in re.finditer(r"\bkeys\s*=\s*\{", masked):
            args, _ = lua_args(text, masked, match.end() - 1)
            for arg in args:
                key = lua_string(arg.strip("{} ").split(",")[0].strip())
                lazy.append((path, line(match.start()), key))
    for path, number, key in lazy:
        if key is None or key.lower() not in bound:
            error(path, number, f"lazy key {key} has no matching vim.keymap.set")
    return rows


def hammerspoon_rows(paths):
    sources = [(path, path.read_text()) for path in paths]
    names = {name: re.findall(r'"([^"]+)"', body) for _, text in sources
             for name, body in re.findall(r"(?m)^(?:local )?(\w+)\s*=\s*\{([^}]*)\}", text)}
    rows = []
    for path, text in sources:
        masked, comments = mask_lua(text)
        for match in re.finditer(r"hs\.hotkey\.(\w+)\(", masked):
            args, end = lua_args(text, masked, match.end() - 1)
            number = text.count("\n", 0, match.start()) + 1
            mods = re.findall(r'"([^"]+)"', args[0]) if args[0].startswith("{") else names.get(args[0])
            key = lua_string(args[1])
            if match[1] != "bind" or mods is None or key is None:
                error(path, number, "cannot read this hotkey")
            rows.append(("Hammerspoon", "+".join([*mods, key]), lua_action(args[2]),
                         lua_note(text, comments, match.start(), end)))
    return rows


def iterm_rows(path):
    prefs, rows = plistlib.loads(path.read_bytes()), []
    maps = [prefs.get("GlobalKeyMap", {})]
    maps += [profile.get("Keyboard Map", {}) for profile in prefs.get("New Bookmarks", [])]
    names = {0x09: "Tab", 0x0D: "Enter", 0x1B: "Esc", 0x20: "Space", 0x7F: "Backspace",
             0xF700: "Up", 0xF701: "Down", 0xF702: "Left", 0xF703: "Right"}
    for bindings in maps:
        for key, details in bindings.items():
            # iTerm2 stamps Version on bindings edited in its UI, not on its defaults.
            if "Version" not in details:
                continue
            code, flags = (int(part, 16) for part in key.split("-")[:2])
            mods = [name for bit, name in ((17, "shift"), (18, "ctrl"), (19, "option"), (20, "cmd"))
                    if flags & 1 << bit]
            symbol = names.get(code) or (chr(code) if 33 <= code <= 126 else f"U+{code:04X}")
            action = (f"send ^[{details['Text']}" if details["Action"] == 10
                      else f"iTerm2 action {details['Action']} {details.get('Text', '')}".strip())
            rows.append(("iTerm2", "+".join([*mods, symbol]), action, details.get("Label", "")))
    return rows


def tracked_lua(directory):
    # Pre-commit hides unstaged edits but leaves untracked files visible.
    files = subprocess.check_output(
        ["git", "ls-files", "-z", "--", directory], cwd=ROOT, text=True)
    return sorted(ROOT / name for name in files.split("\0")
                  if name.endswith(".lua") and (ROOT / name).is_file())


def collect():
    rows = []
    for name, title in (("shared.sh", "Shell"), ("bash_profile", "Bash only"),
                        ("bashrc", "Bash only"), ("zshrc", "Zsh only")):
        rows += shell_rows(ROOT / name, title)
    rows += tmux_rows(ROOT / "tmux.conf")
    git = subprocess.run(["git", "config", "--file", ROOT / "gitconfig", "--no-includes",
                          "--get-regexp", r"^alias\."], capture_output=True, text=True)
    if git.returncode > 1:
        raise ValueError(f"gitconfig: {git.stderr.strip()}")
    for line in git.stdout.splitlines():
        name, _, value = line.partition(" ")
        rows.append(("Git", name[len("alias."):], value, ""))
    rows += nvim_rows(tracked_lua("nvim"))
    for _, code, _, block in commented_lines(ROOT / "ghostty/config"):
        match = re.match(r"\s*keybind\s*=\s*(.+?)=(?!=)(.+)$", code)
        if match:
            rows.append(("Ghostty", match[1], match[2], block))
    for group in json.loads((ROOT / "zed/keymap.json").read_text()):
        for key, action in group.get("bindings", {}).items():
            rows.append((f"Zed: {group.get('context', 'global')}", key,
                         action if isinstance(action, str) else json.dumps(action), ""))
    rows += hammerspoon_rows(tracked_lua("hammerspoon"))
    rows += iterm_rows(ROOT / "iterm2/com.googlecode.iterm2.plist")
    return rows


def code_span(value):
    value = value.replace("\n", r"\n").replace("\t", r"\t")
    fence = "`" * (1 + max(map(len, re.findall(r"`+", value)), default=0))
    return f"{fence} {value} {fence}" if "`" in value else f"{fence}{value}{fence}"


def render(rows):
    lines = ["# Aliases and keybindings", "",
             "Generated by `python3 scripts/alias-docs.py`. Do not edit by hand.",
             "Lists only what this repository sets, not tool or plugin defaults.", "",
             "Neovim modes: n normal, i insert, v visual and select, x visual.", ""]
    # Sections and entries keep the order of the config files.
    for section in dict.fromkeys(row[0] for row in rows):
        lines += [f"## {section}", ""]
        for _, key, action, note in (row for row in rows if row[0] == section):
            # Bare <leader> would vanish as an HTML tag on GitHub.
            note = re.sub(r"(?:<[^<>\s]+>)+\w*", lambda match: code_span(match[0]), note)
            head = f"- {code_span(key)} —" + (f" {note}:" if note else "")
            value = code_span(action)
            lines += [f"{head} {value}"] if len(head) + len(value) < WIDTH else [head, f"  {value}"]
        lines.append("")
    return "\n".join(lines[:-1]) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="fail if ALIASES.md is stale")
    args = parser.parse_args()
    output = ROOT / "ALIASES.md"
    try:
        generated = render(collect())
    except (ValueError, OSError) as problem:
        print(f"alias-docs: {problem}", file=sys.stderr)
        return 1
    if not args.check:
        output.write_text(generated)
    elif not output.exists() or output.read_text() != generated:
        print("ALIASES.md is stale; run python3 scripts/alias-docs.py and stage it.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
