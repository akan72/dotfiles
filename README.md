Dotfiles
==============================

## Description

### Config

For my development setup, I use [Neovim](https://neovim.io/) as a text editor, [iTerm2](https://www.iterm2.com/index.html)
as a terminal replacement (with [tmux](https://github.com/tmux/tmux/wiki), and [Oh My Zsh](https://ohmyz.sh/) as my shell.

I'm also a fan of [Nerd-Fonts](https://github.com/ryanoasis/nerd-fonts) and am currently using [Hack](https://github.com/ryanoasis/nerd-fonts/tree/master/patched-fonts/Hack).
For my plugin manager I use [lazy.nvim](https://github.com/folke/lazy.nvim).

[VSCode](https://code.visualstudio.com/) is my main editor/IDE.

### Productivity

I also use [Hammerspoon](https://www.hammerspoon.org/) to enable focus switching
between applications via hotkeys, where the `Hyper` key is mapped to the result of the long press mentioned previously.

Examples usage of focus switching with `Hyper + <key>`:

`C` : Chrome
`V` : VSCode
`W` : Word
`M` : Messages
`Q` : Quip

`1` : `open ~/`
`2` : `open ~/Documents`
`3` : `open ~/Dropbox/projects`

## Installation

Install the prerequisites in the [security and maintenance guide](docs/editor-security.md#bootstrap-and-release-policy),
then clone, review and run the setup entry point:

```sh
git clone https://github.com/akan72/dotfiles.git "$HOME/dotfiles"
cd "$HOME/dotfiles"
git status --short
bash ./assimilate.sh
```

Setup prints nine named stages and stores detailed command output in private
`~/.local/state/dotfiles-security/assimilate/run.*/` logs. A failure shows its stage,
exit status, diagnostic tail and exact log path; `--verbose` prints each stage's
full captured output. CLI downloads show live tool/version status, ten-second
elapsed-time updates and checksum/install milestones. Run
`bash ./assimilate.sh --check` to validate existing checkouts and CLI installations first; this creates logs but changes no configuration or packages.
Preflight checks pinned artifact metadata, existing installation receipts and hashes,
destination/launcher conflicts and checkout integrity before linking files or
installing anything. Unmanaged artifact copies are reported together and left
untouched; missing destinations are ready for later installation. Existing rustup
is retained under the separate playbook update policy. Setup never uses Homebrew; only the optional local secret scanners (gitleaks, ShellCheck, OSV-Scanner) still come from it.

### Reviewed release policy

Read the shared [security and maintenance guide](docs/editor-security.md) before
installing or updating tools. It covers prerequisites, pinned artifacts, checkout
integrity, source builds, package cooldowns, Socket, local scans and reviewed
editor updates. Use uv for personal Python.

Neovim 0.12+ uses native LSP/completion/snippets with externally managed servers.
See [reviewed editor setup](docs/editor-security.md#explicit-external-server-setup)
for hash-pinned language servers and exact replication commands.

### Container installation tests

Tests export committed HEAD only, never the live checkout, uncommitted edits or
`.git`; commit to a branch to test a change:

```sh
scripts/ci/run-vps-container.sh run ubuntu
```

`source-snapshot.py` refuses sensitive-named or non-regular entries before reading
any content and never changes the Git index or object database. The container
gets a read-only mount of that temporary export and verifies its file-hash
manifest after installing, so setup cannot have modified the source. Registry
access and package installs occur only inside the disposable container.

The installer shares `agent-instructions.md` with Claude Code and Codex by
linking it to `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`.

### Codex configuration

`assimilate.sh` uses `yq` to structurally merge the portable root settings from
`codex/config.managed.toml` into `~/.codex/config.toml`. It validates the merged
file with Codex's strict config loader before replacing the live config
atomically. Settings outside the managed fragment are preserved, and the first
existing config is retained as `~/.codex/config.toml.dotfiles-backup`.

The checked-in settings enable turn notifications, automatic review, low
verbosity, concise reasoning summaries, and the pragmatic personality. Codex
uses `AGENTS.md` natively and falls back to `CLAUDE.md` when it is absent.

Enable continuous Claude Code import once in the Codex UI and leave session
imports disabled. Those choices are desktop-local state and are deliberately
not automated through internal state files or JSON-RPC APIs.

The portable Git preferences—branch prefix, squash merge method, and PR and
commit instructions—are managed in the schema-supported `[desktop]` table.
Other desktop preferences such as appearance, editor target, and queue behavior
remain local. Generated and machine-specific state such as local paths,
installed plugins, connector authentication, caches, session history, and
per-project trust also remains local. Never check in
`.codex-global-state.json`, Codex session databases, or the complete live
`config.toml`.

### Claude Code configuration

`assimilate.sh` uses `jq` to structurally merge the portable settings from
`claude/settings.managed.json` into `~/.claude/settings.json`. Local settings
such as permissions, hooks, plugins, and model selection are preserved. The
managed fragment enables concise output, configures the checked-in statusline,
and disables commit attribution, PR attribution, and cloud or Remote Control
session links. The first existing settings file is retained as
`~/.claude/settings.json.dotfiles-backup`.

### Tmux plugins

Assimilation installs only reviewed full commits. TPM is not installed; powerline
uses guarded local rendering. Review changed commits before changing pins and
rerunning bootstrap. See
[editor security and reversible legacy migration](docs/editor-security.md).

### Rex

[Rex](https://www.superlogical.com/rex/docs) is configured by `rex/init.lua`, which
holds the tmux-style keys and the Ghostty look. Install the app by hand, then apply
changes with `rex config reload`. Rex stores appearance in the app, so also run
"Apply Dotfiles Settings" from its command palette once per Mac and after editing
those values.

The `Ctrl+A` keys match tmux, and `Ctrl+A ?` lists them. These parts of the tmux and
Ghostty setup have no match in Rex 1.0.1:

- **Status bar:** no now playing, weather, battery, date or git branch.
- **Keyboard layouts:** the punctuation keys (`%`, `"`, `&`, `{`, `}`, `(`, `)`, `:`,
  `?`, `$`, `!`) assume a US keyboard, because Rex matches keys without Shift applied.
- **Repeating keys:** `Ctrl+A` is needed before every `h/j/k/l`. `Option+Cmd+arrows`
  moves between panes without it.
- **Resizing:** `Ctrl+A Option+arrows` moves a split by 5% instead of 5 cells.
- **Choosers:** `Ctrl+A w` and `Ctrl+A :` open Rex's command palette, which searches
  tabs and sessions but doesn't run tmux commands.
- **Unused tmux defaults:** preset layouts (`Space`), pane numbers (`q`), the clock
  (`t`) and other keys the tmux config never set are not bound.
- **Copy mode:** Escape leaves copy mode instead of only clearing the selection.
- **Ghostty window options:** no fixed 120x32 start size or whole-cell resizing.
- **Scripts:** anything that calls `tmux` needs the `rex` command instead. The Claude
  "ready" notification shows `(?)` for the window number.

## Headless Mac mini

- [Setup and restart verification](docs/mac-mini-setup-guide.md)
- [Tailscale SSH architecture](docs/tailscale-ssh.md)
- [Personal/work GitHub authentication](docs/github-auth.md)

## Aliases and keybindings

[ALIASES.md](ALIASES.md) lists the tracked shell aliases and keybindings for
tmux, Ghostty, Neovim and the other tools it indexes. For Rex, use
`Ctrl+A ?` in the app or read [rex/init.lua](rex/init.lua). After changing an
indexed binding, run:

```sh
python3 scripts/alias-docs.py
```

The generator needs only Python 3.9+ and Git. Comments next to a binding become
its description. `pre-commit` and CI fail when the file is stale or a binding
cannot be parsed.
