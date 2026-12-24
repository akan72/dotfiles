import contextlib
import importlib.util
import io
import os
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
    def test_tmux_bootstrap_sees_selected_binary(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            tmux = home / "homebrew" / "tmux"
            system = home / "system"
            env = {"PATH": str(system)}

            def check_path(*args, env, **kwargs):
                lookup = Path(env["PATH"].split(os.pathsep)[0]) / "tmux"
                self.assertEqual(tmux, lookup.readlink())
                return "C-a\n" if args[3] == "show-options" else ""

            with patch.object(docs.shutil, "which", return_value=tmux):
                with patch.object(docs, "run", side_effect=check_path):
                    self.assertIn(("Prefix", "C-a"), docs.tmux_rows(home, env))

    def test_runtime_sources(self):
        with tempfile.TemporaryDirectory() as directory:
            host_bin = Path(directory)
            (host_bin / "lsd").symlink_to(docs.shutil.which("true"))
            with patch.dict(os.environ, {"PATH": f"{host_bin}{os.pathsep}{os.environ['PATH']}"}):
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
        self.assertNotIn(("ls", "lsd -al"), rows["Bash and Zsh aliases"])
        self.assertIn(("^[l", "macro: ^Q ls^J"), rows["Zsh widgets"])
        self.assertTrue(any(key.endswith(": s") and "'Stage'" in action
                            for key, action in rows["Neovim: Fugitive status"]))
        self.assertTrue(rows["iTerm2: Global"])
        self.assertEqual([], rows["Git aliases"])
        generated = docs.render(rows)
        self.assertNotIn("alias-docs-", generated)
        self.assertNotIn("<SNR>", generated)
        for line in generated.splitlines():
            if len(line) > 78:
                self.assertTrue(line.startswith("  `") or line.endswith("` —"), line)

    def test_long_action_stays_in_one_code_span(self):
        action = ":" + ("a" * 63) + ".get() && echo done"
        generated = docs.render({"Neovim: Global mappings": [("n: <F1>", action)]})
        self.assertIn(f"- `n: <F1>` —\n  `{action}`\n", generated)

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
