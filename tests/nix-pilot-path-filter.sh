#!/usr/bin/env bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
repo="$tmp/repo"
mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" config user.name "CI path filter test"
git -C "$repo" config user.email "ci-path-filter@example.invalid"
cd "$repo"

printf 'pilot\n' >flake.nix
printf 'before\n' >unrelated.txt
git add -- flake.nix unrelated.txt
git commit -qm "baseline"
base="$(git rev-parse HEAD)"

printf 'after\n' >unrelated.txt
git add -- unrelated.txt
git commit -qm "unrelated change"
unrelated="$(git rev-parse HEAD)"
printf '{"pull_request":{"base":{"sha":"%s"}}}\n' "$base" >"$tmp/pull-request.json"
printf '{"before":"%s","after":"%s"}\n' "$base" "$unrelated" >"$tmp/push.json"

run_filter() {
  local event_name="$1"
  local event_file="$2"
  local sha="$3"
  local expected="$4"
  local actual

  : >"$tmp/output"
  GITHUB_EVENT_NAME="$event_name" \
    GITHUB_EVENT_PATH="$event_file" \
    GITHUB_SHA="$sha" \
    python3 "$root/scripts/ci/nix-pilot-path-filter.py" >>"$tmp/output"
  actual="$(sed -n 's/^run=//p' "$tmp/output")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'Expected %s for %s, got %s\n' "$expected" "$event_name" "$actual" >&2
    return 1
  fi
}

run_filter pull_request "$tmp/pull-request.json" "$unrelated" false
run_filter push "$tmp/push.json" "$unrelated" false

rm flake.nix
git add -- flake.nix
git commit -qm "delete pilot flake"
deleted="$(git rev-parse HEAD)"
printf '{"pull_request":{"base":{"sha":"%s"}}}\n' "$base" >"$tmp/pull-request.json"
printf '{"before":"%s","after":"%s"}\n' "$unrelated" "$deleted" >"$tmp/push.json"
run_filter pull_request "$tmp/pull-request.json" "$deleted" true
run_filter push "$tmp/push.json" "$deleted" true

printf 'pilot\n' >flake.nix
git add -- flake.nix
git commit -qm "restore pilot flake"
restored="$(git rev-parse HEAD)"
mv flake.nix moved.nix
git add --all -- flake.nix moved.nix
git commit -qm "rename pilot flake"
renamed="$(git rev-parse HEAD)"
printf '{"pull_request":{"base":{"sha":"%s"}}}\n' "$restored" >"$tmp/pull-request.json"
run_filter pull_request "$tmp/pull-request.json" "$renamed" true

run_filter workflow_dispatch "$tmp/missing-event.json" "$renamed" true
printf '{"pull_request":{"base":{"sha":"invalid"}}}\n' >"$tmp/invalid-event.json"
run_filter pull_request "$tmp/invalid-event.json" "$renamed" true
printf '{"before":"0000000000000000000000000000000000000000","after":"%s"}\n' "$renamed" >"$tmp/initial-push.json"
run_filter push "$tmp/initial-push.json" "$renamed" true

python3 - "$root/.github/workflows/ci.yml" <<'PY'
import re
import sys
from pathlib import Path


workflow = Path(sys.argv[1]).read_text(encoding="utf-8")
lines = workflow.splitlines()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def job_block(name):
    marker = f"  {name}:"
    start = next((index for index, line in enumerate(lines) if line == marker), None)
    require(start is not None, f"Missing workflow job: {name}")
    end = next(
        (
            index
            for index in range(start + 1, len(lines))
            if re.fullmatch(r"  [a-z0-9_-]+:", lines[index])
        ),
        len(lines),
    )
    return "\n".join(lines[start:end])


require(re.search(r"(?m)^  workflow_dispatch:$", workflow) is not None,
        "Workflow must retain manual evaluation.")

filter_job = job_block("nix-pilot-path-filter")
checkout_marker = "      - name: Check out repository history\n"
require(checkout_marker in filter_job, "Path filter must check out the repository.")
checkout_step = filter_job.split(checkout_marker, 1)[1].split("      - name:", 1)[0]
require("uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1" in checkout_step,
        "Path filter checkout must use the pinned action.")
require(re.search(r"(?m)^\s+if:", checkout_step) is None,
        "Path filter checkout must also run for workflow_dispatch.")
require("fetch-depth: 0" in checkout_step and "persist-credentials: false" in checkout_step,
        "Path filter checkout must fetch history without persisting credentials.")
require("run: ${{ steps.filter.outputs.run }}" in filter_job,
        "Path filter output must be exposed to downstream jobs.")
require('run: python3 scripts/ci/nix-pilot-path-filter.py >> "$GITHUB_OUTPUT"' in filter_job,
        "Path filter job must execute the helper and publish its output.")

nix_job = job_block("nix-pilot")
require(
    re.search(r"(?m)^    if: needs\.nix-pilot-path-filter\.outputs\.run == 'true'$", nix_job)
    is not None,
    "Nix pilot matrix must be gated by the path-filter output.",
)
needs = nix_job.split("    needs:\n", 1)[1].split("    strategy:", 1)[0]
for required_job in (
    "nix-pilot-path-filter",
    "static-checks",
    "pre-commit",
    "actions-security",
    "secret-history",
):
    require(
        re.search(rf"(?m)^      - {re.escape(required_job)}$", needs) is not None,
        f"Nix pilot must retain its {required_job} dependency.",
    )

print("Nix pilot workflow wiring cases passed.")
PY

printf '%s\n' 'Nix pilot path filter cases passed.'
