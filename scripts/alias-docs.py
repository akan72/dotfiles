#!/usr/bin/env python3
"""Generate the terminal-readable binding reference from this checkout."""

import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from alias_docs_deps import ROOT, git_env, prepare


def run(*args, env, cwd=ROOT, input=None, allowed=(0,)):
    proc = subprocess.run(args, cwd=cwd, env=env, input=input, timeout=60,
                          capture_output=True, text=True)
    if proc.returncode not in allowed:
        detail = proc.stderr.strip() or proc.stdout.strip()
        raise RuntimeError(f"{Path(args[0]).name} exited {proc.returncode}: {detail}")
    return proc.stdout


def shell_rows(home, env):
    fake_bin = home / "bin"
    fake_bin.mkdir()
    for program in ("awk", "cat", "chmod", "cut", "diff", "dirname", "git", "grep",
                    "head", "id", "ls", "mkdir", "rm", "sed", "sort", "stty", "tee",
                    "tr", "tty", "uname", "wc"):
        path = shutil.which(program, path=os.defpath)
        if path:
            (fake_bin / program).symlink_to(path)
    zsh_cache = home / "zsh-cache"
    zsh_cache.mkdir()
    shell_env = dict(env, PATH=str(fake_bin), TERM="xterm-256color", DOTFILES_ALIAS_DOCS="1",
                     ZSH_DISABLE_COMPFIX="true", ZSH_CACHE_DIR=str(zsh_cache))

    def aliases(program, startup):
        output = run(shutil.which(program), *startup, env=shell_env)
        result = {}
        for line in output.splitlines():
            if not line.startswith("alias "):
                continue
            args = shlex.split(line)
            key, value = args[-1].split("=", 1)
            flag = next((flag for flag in ("-g", "-s") if flag in args[1:-1]), "")
            if flag:
                key += {"-g": " (global)", "-s": " (suffix)"}[flag]
            if program == "zsh" and key == "ls" and value in {"ls --color=tty", "ls -G"}:
                value = "ls --color=tty (GNU) or ls -G (BSD)"
            result[key] = value.replace(str(home), "$HOME")
        return result

    scripts = {
        "bash": ("--noprofile", "--norc", "-c", '. "$HOME/.bash_profile"; alias -p'),
        "zsh": ("-f", "-c",
                'zstyle ":omz:update" mode disabled; source "$HOME/.zshrc"; alias -L'),
    }
    without_lsd = {shell: aliases(shell, args) for shell, args in scripts.items()}
    (fake_bin / "lsd").symlink_to(shutil.which("true"))
    with_lsd = {shell: aliases(shell, args) for shell, args in scripts.items()}
    result = defaultdict(list)
    all_keys = set().union(*(aliases for scope in (without_lsd, with_lsd)
                             for aliases in scope.values()))
    for key in all_keys:
        common = key in without_lsd["bash"] and all(
            scope[shell].get(key) == without_lsd["bash"][key]
            for scope in (without_lsd, with_lsd) for shell in scripts
        )
        if common:
            result["Bash and Zsh aliases"].append((key, without_lsd["bash"][key]))
            continue
        for shell in scripts:
            default = without_lsd[shell].get(key)
            optional = with_lsd[shell].get(key)
            if default is not None:
                result[f"{shell.title()} aliases"].append(
                    (key, default + (" (without lsd)" if default != optional else "")))
            if optional is not None and optional != default:
                result[f"{shell.title()} aliases"].append((key, optional + " (with lsd)"))

    zsh = shutil.which("zsh")
    baseline = run(zsh, "-f", "-c", "bindkey -e; bindkey -L", env=shell_env).splitlines()
    current = run(zsh, "-f", "-c", scripts["zsh"][-1].replace("; alias -L", "; bindkey -L"),
                  env=shell_env).splitlines()
    for binding in set(current) - set(baseline):
        _, *flags, key, action = shlex.split(binding)
        result["Zsh widgets"].append((key, f"macro: {action}" if "-s" in flags else action))
    return result


def tmux_rows(home, env):
    tmux = shutil.which("tmux")
    socket = home / "tmux"
    bin_dir = home / "tmux-bin"
    bin_dir.mkdir()
    (bin_dir / "tmux").symlink_to(tmux)
    tmux_env = dict(env, TERM="xterm-256color", PATH=f"{bin_dir}:{env['PATH']}")

    def command(*args, **kwargs):
        return run(tmux, "-S", socket, *args, env=tmux_env, **kwargs)

    try:
        command("-f", os.devnull, "new-session", "-d", "-s", "aliases", "sleep 120")
        baseline = set(command("list-keys").splitlines())
        command("source-file", ROOT / "tmux.conf")
        current = set(command("list-keys").splitlines())
        rows = [("Prefix", command("show-options", "-gv", "prefix").strip())]
        for line in current - baseline:
            match = re.fullmatch(r"bind-key\s+(-r\s+)?-T\s+(\S+)\s+(\S+)\s+(.+)", line)
            if not match:
                raise RuntimeError(f"Unrecognized tmux binding: {line}")
            repeat, table, key, action = match.groups()
            rows.append((f"{table}: {shlex.split(key)[0]}",
                         action.replace(str(home), "$HOME") + (" (repeatable)" if repeat else "")))
        rows += [(key, "Unbound") for key in re.findall(
            r"(?m)^\s*unbind(?:-key)?\s+(.+)$", (ROOT / "tmux.conf").read_text())]
        return rows
    finally:
        command("kill-server", allowed=(0, 1))


def nvim_rows(home, env):
    workspace = home / "workspace"
    workspace.mkdir()
    run("git", "init", "-q", env=env, cwd=workspace)
    (workspace / "example.txt").touch()
    run("git", "add", "example.txt", env=env, cwd=workspace)
    output = home / "nvim-rows.json"
    run(shutil.which("nvim"), "--headless", "-u", "NONE", "-i", "NONE", "-l",
        ROOT / "scripts/alias-docs-nvim.lua", ROOT, output,
        env=env, cwd=workspace)
    result = defaultdict(list)
    for scope, mode, key, action in json.loads(output.read_text()):
        key = key.replace(" ", "<Space>")
        result[f"Neovim: {scope}"].append((f"{mode}: {key}", action))
    return result


def desktop_rows():
    result = defaultdict(list)
    for match in re.finditer(r"(?m)^\s*keybind\s*=\s*([^=]+)=(.+)$",
                             (ROOT / "ghostty/config").read_text()):
        result["Ghostty"].append(match.groups())
    for group in json.loads((ROOT / "zed/keymap.json").read_text()):
        context = group.get("context", "global")
        for key, action in group.get("bindings", {}).items():
            result[f"Zed: {context}"].append((key, action if isinstance(action, str)
                                              else json.dumps(action, ensure_ascii=False)))

    hs = ROOT / "hammerspoon"
    modifiers = dict(re.findall(r'(?m)^(\w+)\s*=\s*\{([^}]+)\}', (hs / "init.lua").read_text()))
    for source in hs.glob("*.lua"):
        for keyset, key, handler, body in re.findall(
            r'(?m)^\s*hs\.hotkey\.bind\(\s*(\w+)\s*,\s*"([^"]+)"\s*,\s*'
            r'(\w+)(?:\s*\([^\n]*\)\s*\n\s*([^\n]+))?',
            source.read_text(),
        ):
            mods = re.findall(r'"([^"]+)"', modifiers.get(keyset, "")) or [keyset]
            label = body.strip() if handler == "function" else handler
            result["Hammerspoon"].append(("+".join([*mods, key]), label))

    prefs = plistlib.loads((ROOT / "iterm2/com.googlecode.iterm2.plist").read_bytes())
    maps = {"Global": prefs.get("GlobalKeyMap", {})}
    maps.update({profile["Name"]: profile.get("Keyboard Map", {})
                 for profile in prefs.get("New Bookmarks", [])})
    for name, bindings in maps.items():
        for key, details in bindings.items():
            code, modifiers, *physical = map(lambda piece: int(piece, 16), key.split("-"))
            mods = [mod for bit, mod in enumerate(
                ("CapsLock", "Shift", "Ctrl", "Option", "Cmd", "NumPad", "Help", "Fn"), 16)
                    if modifiers & (1 << bit)]
            symbol = {9: "Tab", 13: "Enter", 27: "Esc", 32: "Space", 127: "Backspace",
                      0xF700: "Up", 0xF701: "Down", 0xF702: "Left", 0xF703: "Right"}.get(code)
            if symbol is None:
                symbol = chr(code) if 33 <= code <= 126 else f"U+{code:04X}"
            label = "+".join([*mods, symbol])
            if physical:
                label += f" (hardware {physical[0]:#x})"
            action = details.get("Label") or f"iTerm2 action {details['Action']}"
            if details.get("Text"):
                action += f": {details['Text']}"
            result[f"iTerm2: {name}"].append((label, action))
    return result


def collect():
    for program in ("bash", "zsh", "tmux", "nvim", "git"):
        if shutil.which(program) is None:
            raise RuntimeError(f"{program} is required; see README.md")
    plugins = prepare()
    with tempfile.TemporaryDirectory(prefix="alias-docs-") as directory:
        home = Path(directory)
        for name in ("bash_profile", "bashrc", "shared.sh", "zshrc", "tmux.conf"):
            (home / f".{name}").symlink_to(ROOT / name)
        for relative in (".oh-my-zsh", ".tmux/plugins", "data/nvim/lazy"):
            link = home / relative
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(plugins / ("lazy" if relative == "data/nvim/lazy" else relative))
        (home / "config").mkdir()
        for config in ("nvim", "tmux-powerline"):
            (home / "config" / config).symlink_to(ROOT / config)
        env = dict(git_env(home), LC_ALL="C", XDG_CONFIG_HOME=str(home / "config"),
                   XDG_DATA_HOME=str(home / "data"), XDG_STATE_HOME=str(home / "state"),
                   XDG_CACHE_HOME=str(home / "cache"), ZDOTDIR=str(home))
        rows = shell_rows(home, env)
        rows["tmux"] = tmux_rows(home, env)
        aliases = run("git", "config", "--file", ROOT / "gitconfig", "--no-includes",
                      "--get-regexp", r"^alias\.", env=env, allowed=(0, 1))
        rows["Git aliases"] = [(name.removeprefix("alias."), value)
                               for name, _, value in (line.partition(" ")
                                                     for line in aliases.splitlines())]
        rows.update(nvim_rows(home, env))
        rows.update(desktop_rows())
        return rows


def code(value):
    value = value.replace("\n", r"\n").replace("\t", r"\t").replace("\r", r"\r")
    fence = "`" * (1 + max((len(run) for run in re.findall(r"`+", value)), default=0))
    return f"{fence} {value} {fence}" if "`" in value else f"{fence}{value}{fence}"


def render(rows):
    sections = ["# Alias and keybinding reference", "",
                "Generated by `python3 scripts/alias-docs.py`. Do not edit by hand.", "",
                "This lists the checked-in setup and sampled plugin contexts, not",
                "every application default, internal <Plug> mapping, or local",
                "override. Some desktop apps, tools, and LSP servers are unavailable",
                "in the browser terminal. Shell results can vary with installed tools.", "",
                "Neovim modes: n normal, i insert, v visual/select, x visual,",
                "s select, o operator-pending, c command-line, t terminal, l lang.", ""]
    def section_order(name):
        prefixes = ("Bash and", "Bash", "Zsh aliases", "Zsh widgets", "tmux",
                    "Git", "Neovim: Global", "Neovim", "Ghostty", "Zed",
                    "Hammerspoon", "iTerm2")
        return next(i for i, prefix in enumerate(prefixes) if name.startswith(prefix)), name

    for section in sorted(rows, key=section_order):
        entries = rows[section]
        sections.extend((f"## {section}", ""))
        if not entries:
            sections.append("None configured.")
        for key, action in sorted(set(entries), key=lambda item: (item[0].lower(), item)):
            label, value = f"- {code(key)} —", code(action)
            if len(label) + 1 + len(value) <= 78:
                sections.append(f"{label} {value}")
            else:
                sections.extend((label, f"  {value}"))
        sections.append("")
    return "\n".join(sections)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if ALIASES.md is stale")
    args = parser.parse_args()
    output = ROOT / "ALIASES.md"
    try:
        generated = render(collect()).encode()
        if args.check:
            if not output.exists() or output.read_bytes() != generated:
                print("ALIASES.md is stale; run python3 scripts/alias-docs.py and stage it.",
                      file=sys.stderr)
                return 1
            print("ALIASES.md is up to date.")
        else:
            output.write_bytes(generated)
            print("Wrote ALIASES.md.")
    except (RuntimeError, OSError, subprocess.SubprocessError, ValueError) as error:
        print(f"Alias docs: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
