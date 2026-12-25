import importlib.util
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("alias_docs", ROOT / "scripts/alias-docs.py")
docs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(docs)


class AliasDocsTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        patcher = patch.object(docs, "ROOT", self.root)
        patcher.start()
        self.addCleanup(patcher.stop)

    def write(self, text):
        path = self.root / "config"
        path.write_text(text)
        return path

    def test_shell(self):
        path = self.write("# git\nalias a='echo \"# x\"'  # Note\n# alias off='no'\n"
                          "command -v lsd >/dev/null && alias ls=\"lsd -al\"\n\n"
                          "_private() {\n  true\n}\nver() {\n  pip list\n}\n")
        self.assertEqual([
            ("Shell: git", "a", 'echo "# x"', "Note"),
            ("Shell: alias off='no'", "ls", "lsd -al", "if lsd is installed"),
            ("Shell", "ver()", "pip list", ""),
        ], docs.shell_rows(path, "Shell"))

    def test_tmux(self):
        path = self.write("set -g prefix C-a\nset-hook -g x 'split -h'\n\n# Split\n"
                          "bind '\"' split-window -c \"#{path}\"\n\nbind -n -N 'Go left' M-h select-pane -L\n"
                          "unbind C-Up\n")
        self.assertEqual([
            ("tmux", "prefix", "C-a", ""),
            ("tmux", 'prefix "', 'split-window -c "#{path}"', "Split"),
            ("tmux", "M-h", "select-pane -L", "Go left"),
            ("tmux", "prefix C-Up", "unbound", ""),
        ], docs.tmux_rows(path))

    def test_neovim(self):
        path = self.write("local function map(mode, key, val)\n  vim.keymap.set(mode, key, val, {})\nend\n\n"
                          "-- Save\nmap({ 'n', 'i' }, '<C-s>', function()\n  if x then save(a, b) end\nend)\n\n"
                          "-- vim.keymap.set('n', 'dead', 'x')\n\n"
                          "vim.keymap.set('n', '<leader>' .. i, ':b' .. i, { desc = 'Buffer' })\n")
        self.assertEqual([
            ("Neovim", "n,i <C-s>", "if x then save(a, b) end", "Save"),
            ("Neovim", "n <leader>{i}", ":b{i}", "Buffer"),
        ], docs.nvim_rows([path]))

    def test_hammerspoon(self):
        path = self.write('hyper = {"ctrl", "cmd"}\nhs.hotkey.bind(hyper, "C", function ()\n  go()\nend)\n'
                          'hs.hotkey.bind({"cmd"}, "J", jump)\n')
        self.assertEqual([("Hammerspoon", "ctrl+cmd+C", "go()", ""), ("Hammerspoon", "cmd+J", "jump", "")],
                         docs.hammerspoon_rows([path]))

    def test_iterm_skips_defaults(self):
        path = self.root / "prefs"
        path.write_bytes(plistlib.dumps({"GlobalKeyMap": {
            "0x9-0x40000": {"Action": 32, "Text": ""},
            "0xf702-0x240000-0x7b": {"Action": 10, "Text": "begin", "Version": 1}}}))
        self.assertEqual([("iTerm2", "ctrl+Left", "send ^[begin", "")], docs.iterm_rows(path))

    def test_unreadable_bindings_are_errors(self):
        for parse, text in (
            (lambda path: docs.shell_rows(path, "Shell"), "if true; then alias a=b c=d; fi\n"),
            (lambda path: docs.shell_rows(path, "Shell"), "bindkey -s '^x' 'ls'\n"),
            (docs.tmux_rows, "bind -Z x y\n"),
            (lambda path: docs.nvim_rows([path]), "vim.keymap.set(mode, 'x', 'y')\n"),
            (lambda path: docs.nvim_rows([path]), "x = { keys = { '<leader>x' } }\n"),
            (lambda path: docs.hammerspoon_rows([path]), "hs.hotkey.bind(unknown, \"x\", f)\n"),
        ):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "config:1:"):
                parse(self.write(text))

    def test_render_keeps_key_names_visible(self):
        self.assertIn("- `x` — Toggle with `<leader>t`: `y`\n",
                      docs.render([("Neovim", "x", "y", "Toggle with <leader>t")]))


if __name__ == "__main__":
    unittest.main()
