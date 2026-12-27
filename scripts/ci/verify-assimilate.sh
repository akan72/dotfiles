#!/usr/bin/env bash

set -euo pipefail

: "${DOTFILES:?DOTFILES must point to the checked-out repository}"
export PATH="$HOME/.local/bin:$PATH"

assert_link() {
  local source="$DOTFILES/$1"
  local target="$HOME/$2"

  test -L "$target"
  test "$(realpath "$target")" = "$(realpath "$source")"
}

assert_link .bunfig.toml .bunfig.toml
assert_link .bunfig.toml .config/.bunfig.toml
assert_link bash_profile .bash_profile
assert_link gitconfig .gitconfig
assert_link tmux.conf .tmux.conf
assert_link zshrc .zshrc
assert_link nvim .config/nvim
assert_link tmux-powerline/config.sh .config/tmux-powerline/config.sh
assert_link tmux-powerline/themes/theme.sh .config/tmux-powerline/themes/theme.sh
assert_link claude/statusline.sh .claude/statusline.sh
assert_link rex/init.lua .config/rex/init.lua

if [ "$(uname -s)" = Darwin ]; then
  assert_link bashrc .bashrc
  assert_link hammerspoon .hammerspoon
  assert_link vscode/code_settings.json .vscode/settings.json
  assert_link zed/settings.json .config/zed/settings.json
  assert_link zed/keymap.json .config/zed/keymap.json
  assert_link ghostty/config 'Library/Application Support/com.mitchellh.ghostty/config'
else
  test ! -L "$HOME/.bashrc"
  grep -Fq 'dotfiles/bashrc' "$HOME/.bashrc"
fi

# Require each shell to set this itself, even when CI exports it globally.
# shellcheck disable=SC2016 # Each child shell must expand its own environment.
env -u UV_MALWARE_CHECK HOME="$HOME" bash --noprofile -ic 'test "$UV_MALWARE_CHECK" = 1' >/dev/null 2>&1
# shellcheck disable=SC2016 # Each child shell must expand its own environment.
env -u UV_MALWARE_CHECK HOME="$HOME" zsh -ic 'test "$UV_MALWARE_CHECK" = 1' >/dev/null 2>&1
test "$("$HOME/.local/bin/delta" --version)" = "delta 0.19.2"
test -x "$HOME/.cargo/bin/rustc"
test -d "$HOME/.oh-my-zsh/.git"
test -d "$HOME/.tmux/plugins/tpm/.git"
test -d "$HOME/.tmux/plugins/tmux-powerline/.git"
if [ -f "$DOTFILES/nvim/lazy-lock.json" ]; then
  test -d "$HOME/.local/share/nvim/lazy/lazy.nvim/.git"
else
  test -d "$HOME/.local/share/nvim/site/pack/packer/start/packer.nvim/.git"
fi

nvim_log="$(mktemp)"
if ! HOME="$HOME" nvim --headless -i NONE -c 'lua dofile(vim.env.DOTFILES .. "/tests/editor-startup.lua")' >"$nvim_log" 2>&1; then
  cat "$nvim_log" >&2
  rm -f "$nvim_log"
  exit 1
fi
if ! HOME="$HOME" nvim --headless -i NONE -c 'lua dofile(vim.env.DOTFILES .. "/tests/editor-native-lsp.lua")' >>"$nvim_log" 2>&1; then
  cat "$nvim_log" >&2
  rm -f "$nvim_log"
  exit 1
fi
if grep -Fq 'Error detected while processing' "$nvim_log"; then
  cat "$nvim_log" >&2
  rm -f "$nvim_log"
  exit 1
fi
rm -f "$nvim_log"

if command -v bun >/dev/null 2>&1; then
  python3 -I -S -B "$DOTFILES/tests/bun-age.py"
else
  printf 'Bun not installed; native release-age fixture skipped.\n'
fi

case "${ASSIMILATE_SOURCE_MODE:-git}" in
  archive) python3 "$DOTFILES/scripts/security/source-snapshot.py" --verify "$DOTFILES" ;;
  git)
    test -d "$DOTFILES/.git"
    git -c core.fsmonitor=false -c core.hooksPath=/dev/null -C "$DOTFILES" diff --exit-code
    git -c core.fsmonitor=false -c core.hooksPath=/dev/null -C "$DOTFILES" diff --cached --exit-code
    ;;
  *) echo 'unknown assimilation source mode' >&2; exit 1 ;;
esac
