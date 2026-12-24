"""Cache the exact public dependencies used by the alias documentation."""

import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def git_env(home):
    return {
        "HOME": str(home),
        "PATH": os.defpath,
        "LANG": "C",
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_TERMINAL_PROMPT": "0",
    }


def dependencies():
    lock = json.loads((ROOT / "nvim/lazy-lock.json").read_text())
    specs = (ROOT / "nvim/lua/config/plugins.lua").read_text()
    repos = dict(
        (slug.rsplit("/", 1)[1], slug)
        for slug in re.findall(r"""['"]([\w.-]+/[\w.-]+)['"]""", specs)
    )
    repos["lazy.nvim"] = "folke/lazy.nvim"
    deps = {
        f"lazy/{name}": (repos[name], entry["commit"])
        for name, entry in lock.items()
    }
    install = (ROOT / "assimilate.sh").read_text()
    for slug, dest, sha in re.findall(
        r'(?m)^clone_pinned https://github\.com/(\S+)\s+"\$HOME/([^"]+)"\s+([0-9a-f]{40})\b',
        install,
    ):
        if dest == ".oh-my-zsh" or dest.startswith(".tmux/plugins/"):
            deps[dest] = (slug, sha)
    return deps


def prepare():
    deps = dependencies()
    key = hashlib.sha256(json.dumps(deps, sort_keys=True).encode()).hexdigest()[:16]
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    target = cache / "dotfiles-alias-docs" / key
    target.mkdir(parents=True, exist_ok=True)
    env = git_env(target)

    def git(*args, cwd):
        subprocess.run(["git", *args], cwd=cwd, env=env, check=True,
                       stdout=subprocess.DEVNULL)

    def fetch(item):
        name, (slug, sha) = item
        dest = target / name
        if dest.is_dir():
            return
        dest.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
            temp = Path(temp)
            git("init", "-q", cwd=temp)
            git("fetch", "-q", "--depth", "1", f"https://github.com/{slug}.git", sha, cwd=temp)
            git("checkout", "-q", "--detach", "FETCH_HEAD", cwd=temp)
            try:
                temp.rename(dest)
            except OSError:
                if not dest.is_dir():
                    raise

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(fetch, deps.items()))
    return target


if __name__ == "__main__":
    print(prepare())
