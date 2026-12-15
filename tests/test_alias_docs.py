import contextlib
import importlib.util
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
spec = importlib.util.spec_from_file_location("alias_docs", ROOT / "scripts/alias-docs.py")
docs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(docs)


class AliasDocsTest(unittest.TestCase):
    def test_runtime_sources(self):
        rows = docs.collect()
        expected = {
            "Bash and Zsh aliases": ("gl", "git log --reverse -n 10"),
            "Bash aliases": ("ls", "lsd -al (with lsd)"),
            "Zsh widgets": ("^[begin", "backward-word"),
            "tmux": ("prefix: I", "run-shell $HOME/.tmux/plugins/tpm/bindings/install_plugins"),
            "Neovim: Global mappings": ("n: <Space>8", "<Cmd>BufferLineGoToBuffer8<CR>"),
            "Neovim: Lazy-load triggers": ("n: <leader>gs", "vim-fugitive — Git status"),
            "Neovim: LSP attach": ("n: gd", "Go to definition"),
            "Neovim: nvim-cmp": ("i: <C-Space>", "nvim-cmp: complete"),
            "Neovim: NvimTree": ("n: <CR>", "nvim-tree: Open"),
            "Neovim: Telescope picker": ("i: <C-C>", "telescope|close"),
            "Ghostty": ("shift+enter", r"text:\n"),
            "Zed: Workspace": ("ctrl-a h", "workspace::ActivatePaneLeft"),
            "Hammerspoon": ("ctrl+alt+cmd+C", "hs.application.launchOrFocus('Google Chrome')"),
        }
        for section, row in expected.items():
            with self.subTest(section=section):
                self.assertIn(row, rows[section])
        self.assertTrue(any(key.endswith(": s") and "'Stage'" in action
                            for key, action in rows["Neovim: Fugitive status"]))
        self.assertTrue(rows["iTerm2: Global"])
        self.assertEqual([], rows["Git aliases"])
        generated = docs.render(rows)
        self.assertNotIn("alias-docs-", generated)
        self.assertLessEqual(max(map(len, generated.splitlines())), 78)

    def test_check_reports_stale_without_writing(self):
        rows = {"Git aliases": [("example", "status")], "tmux": [("Prefix", "C-a")]}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "ALIASES.md"
            with patch.object(docs, "ROOT", root), patch.object(docs, "collect", return_value=rows):
                with patch.object(sys, "argv", ["alias-docs.py"]), contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(0, docs.main())
                self.assertIn("`example`", target.read_text())
                with patch.object(sys, "argv", ["alias-docs.py", "--check"]):
                    with contextlib.redirect_stdout(io.StringIO()):
                        self.assertEqual(0, docs.main())
                    target.write_text("stale\n")
                    with contextlib.redirect_stderr(io.StringIO()) as stderr:
                        self.assertEqual(1, docs.main())
                    self.assertIn("run python3 scripts/alias-docs.py", stderr.getvalue())
                    self.assertEqual("stale\n", target.read_text())


if __name__ == "__main__":
    unittest.main()
