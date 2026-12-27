#!/usr/bin/env bash
# Exercise the Linux bootstrap in a disposable home. Run from the repository root.
set -euo pipefail
export DOTFILES="$PWD"
[[ "$(uname -s)" == Linux ]] || { echo "This test exercises the Linux bootstrap" >&2; exit 2; }
scratch="$(mktemp -d)"
export HOME="$scratch"
trap 'rm -rf -- "$scratch"' EXIT
export PREFIX="$HOME"
BACKUPS="$HOME/backups"
export OS=Linux
mkdir -p "$HOME/.config/rex"
printf 'existing config\n' > "$HOME/.config/rex/init.lua"
eval "$(sed -n '/^function sym () {/,/^}/p' assimilate.sh)"
eval "$(sed -n '/^function link_config () {/,/^}/p' assimilate.sh)"
link_config
test "$(readlink "$HOME/.config/rex/init.lua")" = "$DOTFILES/rex/init.lua"
backups=("$BACKUPS"/init.lua.*)
test "${#backups[@]}" -eq 1
test "$(cat "${backups[0]}")" = 'existing config'
link_config
backups=("$BACKUPS"/init.lua.*)
test "${#backups[@]}" -eq 1
sed '/^# Require each shell/,$d' scripts/ci/verify-assimilate.sh | bash
printf '%s\n' 'Rex link fixture passed: existing file backed up, symlink reused, CI link assertions passed'
