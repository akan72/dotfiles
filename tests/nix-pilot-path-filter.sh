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

printf '%s\n' 'Nix pilot path filter cases passed.'
