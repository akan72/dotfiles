#!/usr/bin/env bash

set -euo pipefail

system="${1:?usage: test-nix-pilot-nonactivation.sh <x86_64-linux|aarch64-darwin>}"
case "$system" in
  x86_64-linux|aarch64-darwin) ;;
  *) printf 'Unsupported pilot system: %s\n' "$system" >&2; exit 2 ;;
esac

case "$HOME" in
  /tmp/*|/private/tmp/*) ;;
  *)
    if [[ -z "${RUNNER_TEMP:-}" ]]; then
      printf 'Refusing to probe a profile outside a disposable HOME: %s\n' "$HOME" >&2
      exit 2
    fi
    if [[ "$HOME" != "$RUNNER_TEMP/"* ]]; then
      printf 'Refusing to probe a profile outside a disposable HOME: %s\n' "$HOME" >&2
      exit 2
    fi
    ;;
esac

profile_snapshot() {
  local path
  for path in \
    "$HOME/.local/state/nix/profiles/profile" \
    "$HOME/.nix-profile" \
    /nix/var/nix/profiles/default \
    /nix/var/nix/profiles/system; do
    if [[ -L "$path" ]]; then
      printf '%s -> %s\n' "$path" "$(readlink "$path")"
    elif [[ -e "$path" ]]; then
      printf '%s exists\n' "$path"
    else
      printf '%s absent\n' "$path"
    fi
  done
}

before="$(profile_snapshot)"
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

set +e
nix build --no-link --print-build-logs ".#lib.intentionalFailure.$system" >"$log" 2>&1
status=$?
set -e

if [[ "$status" -eq 0 ]]; then
  cat "$log" >&2
  printf 'The intentional failure derivation unexpectedly succeeded.\n' >&2
  exit 1
fi

if ! grep -Fq 'intentional non-activating pilot failure' "$log"; then
  cat "$log" >&2
  printf 'The derivation failed before reaching its intentional builder failure.\n' >&2
  exit 1
fi

after="$(profile_snapshot)"
if [[ "$before" != "$after" ]]; then
  printf 'Profile links changed during the failed build:\nBefore:\n%s\nAfter:\n%s\n' "$before" "$after" >&2
  exit 1
fi

printf 'Expected builder failure; user and system profile links unchanged for %s.\n' "$system"
