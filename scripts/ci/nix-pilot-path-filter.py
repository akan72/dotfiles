#!/usr/bin/env python3

import json
import os
import re
import subprocess
import sys


RELEVANT_PATHS = {
    ".github/workflows/ci.yml",
    "docs/nix-package-pilot.md",
    "flake.lock",
    "flake.nix",
    "nvim/lazy-lock.json",
    "scripts/ci/nix-pilot-path-filter.py",
    "scripts/ci/test-nix-pilot-nonactivation.sh",
    "tests/nix-pilot-path-filter.sh",
}
SHA_PATTERN = re.compile(r"[0-9a-fA-F]{40,64}\Z")


def valid_sha(value):
    return isinstance(value, str) and SHA_PATTERN.fullmatch(value) is not None


def commit_exists(revision):
    try:
        result = subprocess.run(
            ["git", "cat-file", "-e", f"{revision}^{{commit}}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except OSError:
        return False
    return result.returncode == 0


def changed_paths(revisions):
    try:
        result = subprocess.run(
            ["git", "diff", "--no-renames", "--name-only", "-z", *revisions],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except OSError:
        return None
    if result.returncode != 0:
        return None
    return {
        os.fsdecode(path)
        for path in result.stdout.split(b"\0")
        if path
    }


def should_run(event_name, event):
    if event_name == "workflow_dispatch":
        return True
    if not isinstance(event, dict):
        return True

    if event_name == "pull_request":
        pull_request = event.get("pull_request")
        if not isinstance(pull_request, dict):
            return True
        base_data = pull_request.get("base")
        if not isinstance(base_data, dict):
            return True
        base = base_data.get("sha")
        head = os.environ.get("GITHUB_SHA")
        if not valid_sha(base) or not valid_sha(head):
            return True
        if not commit_exists(base) or not commit_exists(head):
            return True
        revisions = [f"{base}...{head}"]
    elif event_name == "push":
        before = event.get("before")
        after = event.get("after") or os.environ.get("GITHUB_SHA")
        if isinstance(before, str) and before and set(before) == {"0"}:
            return True
        if not valid_sha(before) or not valid_sha(after):
            return True
        if not commit_exists(before) or not commit_exists(after):
            return True
        revisions = [before, after]
    else:
        return True

    paths = changed_paths(revisions)
    return paths is None or not paths.isdisjoint(RELEVANT_PATHS)


def main():
    event_name = os.environ.get("GITHUB_EVENT_NAME", "")
    try:
        if event_name == "workflow_dispatch":
            event = {}
        else:
            with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as event_file:
                event = json.load(event_file)
    except (KeyError, OSError, json.JSONDecodeError):
        event = {}
        run = True
    else:
        run = should_run(event_name, event)

    print(f"run={'true' if run else 'false'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
