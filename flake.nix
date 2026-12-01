{
  description = "Non-activating package pilot for dotfiles";

  inputs.nixpkgs.url = "tarball+https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.xz";

  outputs = { nixpkgs, ... }:
    let
      systems = [ "aarch64-darwin" "x86_64-linux" ];

      candidates = [
        { name = "delta"; attrPath = [ "delta" ]; }
        { name = "google-cloud-sdk"; attrPath = [ "google-cloud-sdk" ]; }
        { name = "neovim"; attrPath = [ "neovim" ]; }
        { name = "rustup"; attrPath = [ "rustup" ]; }
        { name = "rustc"; attrPath = [ "rustc" ]; }
        { name = "cargo"; attrPath = [ "cargo" ]; }
        { name = "jedi-language-server"; attrPath = [ "python3Packages" "jedi-language-server" ]; }
        { name = "lua-language-server"; attrPath = [ "lua-language-server" ]; }
        { name = "typescript-language-server"; attrPath = [ "typescript-language-server" ]; }
        { name = "typescript"; attrPath = [ "typescript" ]; }
        { name = "vscode-langservers-extracted"; attrPath = [ "vscode-langservers-extracted" ]; }
        { name = "rust-analyzer"; attrPath = [ "rust-analyzer" ]; }
        { name = "oh-my-zsh"; attrPath = [ "oh-my-zsh" ]; }
        { name = "tmux-tpm"; attrPath = [ "tmuxPlugins" "tpm" ]; }
        { name = "tmux-powerline"; attrPath = [ "tmuxPlugins" "tmux-powerline" ]; }
        { name = "vim-plugin-comment"; attrPath = [ "vimPlugins" "comment-nvim" ]; }
        { name = "vim-plugin-luasnip"; attrPath = [ "vimPlugins" "luasnip" ]; }
        { name = "vim-plugin-bufferline"; attrPath = [ "vimPlugins" "bufferline-nvim" ]; }
        { name = "vim-plugin-cmp-nvim-lsp"; attrPath = [ "vimPlugins" "cmp-nvim-lsp" ]; }
        { name = "vim-plugin-gruvbox"; attrPath = [ "vimPlugins" "gruvbox-nvim" ]; }
        { name = "vim-plugin-indent-blankline"; attrPath = [ "vimPlugins" "indent-blankline-nvim" ]; }
        { name = "vim-plugin-lazy"; attrPath = [ "vimPlugins" "lazy-nvim" ]; }
        { name = "vim-plugin-lsp-zero"; attrPath = [ "vimPlugins" "lsp-zero-nvim" ]; }
        { name = "vim-plugin-lualine"; attrPath = [ "vimPlugins" "lualine-nvim" ]; }
        { name = "vim-plugin-markdown-preview"; attrPath = [ "vimPlugins" "markdown-preview-nvim" ]; }
        { name = "vim-plugin-mason-lspconfig"; attrPath = [ "vimPlugins" "mason-lspconfig-nvim" ]; }
        { name = "vim-plugin-mason"; attrPath = [ "vimPlugins" "mason-nvim" ]; }
        { name = "vim-plugin-nvim-cmp"; attrPath = [ "vimPlugins" "nvim-cmp" ]; }
        { name = "vim-plugin-nvim-lspconfig"; attrPath = [ "vimPlugins" "nvim-lspconfig" ]; }
        { name = "vim-plugin-nvim-tree"; attrPath = [ "vimPlugins" "nvim-tree-lua" ]; }
        { name = "vim-plugin-nvim-treesitter"; attrPath = [ "vimPlugins" "nvim-treesitter" ]; }
        { name = "vim-plugin-web-devicons"; attrPath = [ "vimPlugins" "nvim-web-devicons" ]; }
        { name = "vim-plugin-plenary"; attrPath = [ "vimPlugins" "plenary-nvim" ]; }
        { name = "vim-plugin-telescope"; attrPath = [ "vimPlugins" "telescope-nvim" ]; }
        { name = "vim-plugin-fugitive"; attrPath = [ "vimPlugins" "vim-fugitive" ]; }
        { name = "vim-plugin-gitgutter"; attrPath = [ "vimPlugins" "vim-gitgutter" ]; }
      ];

      forSystems = f: builtins.listToAttrs (map (system: {
        name = system;
        value = f system;
      }) systems);

      pilotFor = system:
        let
          pkgs = import nixpkgs { inherit system; };
          resolve = candidate:
            let
              result = builtins.tryEval (pkgs.lib.attrByPath candidate.attrPath null pkgs);
              package = if result.success then result.value else null;
              availability = if package == null then { success = true; value = false; } else
                builtins.tryEval (pkgs.lib.meta.availableOn pkgs.stdenv.hostPlatform package);
              platformAvailable = package != null && availability.success && availability.value;
            in {
              inherit (candidate) name;
              attribute = "pkgs.${builtins.concatStringsSep "." candidate.attrPath}";
              exists = package != null;
              inherit platformAvailable;
              version = if package == null then null else package.version or "unknown";
              sourceRev = if package == null || !(package ? src) || !(builtins.isAttrs package.src) then null else package.src.rev or null;
              package = if platformAvailable then package else null;
            };
          resolved = map resolve candidates;
          status = map (candidate: builtins.removeAttrs candidate [ "package" ]) resolved;
          platformAvailable = builtins.filter (candidate: candidate.platformAvailable) resolved;
          links = map (candidate: {
            name = candidate.name;
            path = candidate.package;
          }) platformAvailable;
          candidateChecks = builtins.listToAttrs (map (candidate: {
            name = "candidate-${candidate.name}";
            value = candidate.package;
          }) platformAvailable);
          smoke = pkgs.runCommand "dotfiles-nix-pilot-smoke-${system}" {
            nativeBuildInputs = [
              pkgs.delta
              pkgs.google-cloud-sdk
              pkgs.neovim
              pkgs.rustup
              pkgs.rustc
              pkgs.cargo
              pkgs.stdenv.cc
              pkgs.python3
              pkgs.nodejs
              pkgs.python3Packages.jedi-language-server
              pkgs.lua-language-server
              pkgs.typescript-language-server
              pkgs.typescript
              pkgs.vscode-langservers-extracted
              pkgs.rust-analyzer
            ];
          } ''
            set -eu
            export HOME="$TMPDIR/home"
            export CLOUDSDK_CONFIG="$TMPDIR/cloudsdk"
            export CLOUDSDK_CORE_DISABLE_PROMPTS=1
            export CLOUDSDK_COMPONENT_MANAGER_DISABLE_UPDATE_CHECK=1
            export CLOUDSDK_PYTHON_ARGS=-B
            mkdir -p "$HOME" "$CLOUDSDK_CONFIG"

            ${pkgs.delta}/bin/delta --version
            ${pkgs.google-cloud-sdk}/bin/gcloud version
            ${pkgs.rustup}/bin/rustup --version
            ${pkgs.rustc}/bin/rustc --version
            ${pkgs.cargo}/bin/cargo --version
            ${pkgs.python3Packages.jedi-language-server}/bin/jedi-language-server --version
            ${pkgs.lua-language-server}/bin/lua-language-server --version
            ${pkgs.typescript-language-server}/bin/typescript-language-server --version
            ${pkgs.rust-analyzer}/bin/rust-analyzer --version
            ${pkgs.typescript}/bin/tsc --version

            python3 - <<'PY'
            import json
            import os
            import select
            import subprocess
            import time

            def frame(message):
                body = json.dumps(message, separators=(",", ":")).encode()
                return f"Content-Length: {len(body)}\r\n\r\n".encode() + body

            process = subprocess.Popen(
                ["${pkgs.vscode-langservers-extracted}/bin/vscode-eslint-language-server", "--stdio"],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                bufsize=0,
            )
            buffer = bytearray()

            def send(message):
                process.stdin.write(frame(message))

            def receive():
                deadline = time.monotonic() + 15
                while True:
                    marker = buffer.find(b"\r\n\r\n")
                    if marker >= 0:
                        header = bytes(buffer[:marker])
                        length = int(next(line.split(b":", 1)[1] for line in header.split(b"\r\n") if line.lower().startswith(b"content-length:")))
                        end = marker + 4 + length
                        if len(buffer) >= end:
                            body = bytes(buffer[marker + 4:end])
                            del buffer[:end]
                            return json.loads(body)
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not select.select([process.stdout], [], [], remaining)[0]:
                        raise SystemExit("Timed out waiting for ESLint language-server response")
                    chunk = os.read(process.stdout.fileno(), 65536)
                    if not chunk:
                        raise SystemExit("ESLint language server closed its output before responding")
                    buffer.extend(chunk)

            def receive_response(request_id):
                while True:
                    response = receive()
                    if response.get("id") == request_id:
                        if "error" in response:
                            raise SystemExit(f"ESLint language server error: {json.dumps(response['error'])}")
                        return response
                    if "id" in response and "method" in response:
                        raise SystemExit(f"Unexpected ESLint language-server request: {json.dumps(response)}")

            send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
                    "processId": None,
                    "rootUri": "file:///tmp",
                    "workspaceFolders": [{"uri": "file:///tmp", "name": "pilot"}],
                    "capabilities": {},
                }})
            response = receive_response(1)
            if "result" not in response:
                raise SystemExit(f"ESLint language server did not initialize: {json.dumps(response)}")
            send({"jsonrpc": "2.0", "method": "initialized", "params": {}})
            send({"jsonrpc": "2.0", "id": 2, "method": "shutdown", "params": None})
            response = receive_response(2)
            if "result" not in response:
                raise SystemExit(f"ESLint language server did not shut down: {json.dumps(response)}")
            send({"jsonrpc": "2.0", "method": "exit", "params": None})
            process.stdin.close()
            process.wait(timeout=15)
            if process.returncode != 0:
                raise SystemExit(f"ESLint language server exited {process.returncode}: {process.stderr.read().decode(errors='replace')}")
            print("ESLint language-server initialize/shutdown: passed")
            PY

            ${pkgs.neovim}/bin/nvim --headless --clean --cmd 'lua assert(vim.fn.has("nvim-0.12") == 1)' +qa
            test ! -e "$HOME/.local/share/nvim/lazy/lazy.nvim"

            cat > "$TMPDIR/smoke.ts" <<'EOF'
            const sum = (left: number, right: number): number => left + right;
            console.log(sum(19, 23));
            EOF
            ${pkgs.typescript}/bin/tsc --strict --target ES2020 --module commonjs --outDir "$TMPDIR/ts-out" "$TMPDIR/smoke.ts"
            result="$(${pkgs.nodejs}/bin/node "$TMPDIR/ts-out/smoke.js")"
            test "$result" = 42
            printf 'TypeScript compile and run: %s\n' "$result"

            cat > "$TMPDIR/smoke.rs" <<'EOF'
            fn main() {
                println!("{}", 19 + 23);
            }
            EOF
            ${pkgs.rustc}/bin/rustc "$TMPDIR/smoke.rs" -o "$TMPDIR/smoke-rust"
            result="$("$TMPDIR/smoke-rust")"
            test "$result" = 42
            printf 'Rust compile and run: %s\n' "$result"

            touch "$out"
          '';
          intentionalFailure = pkgs.runCommand "dotfiles-nix-pilot-intentional-failure-${system}" { } ''
            echo 'intentional non-activating pilot failure'
            exit 73
          '';
        in {
          pilot = pkgs.linkFarm "dotfiles-nix-pilot-${system}" links;
          matrix = pkgs.writeText "dotfiles-nix-pilot-${system}.json" (builtins.toJSON status);
          inherit candidateChecks smoke intentionalFailure;
          inherit status;
        };
    in {
      packages = forSystems (system:
        let pilot = pilotFor system;
        in {
          default = pilot.pilot;
          inherit (pilot) pilot;
        });

      checks = forSystems (system:
        let pilot = pilotFor system;
        in {
          package-matrix = pilot.matrix;
          pilot-closure = pilot.pilot;
          smoke = pilot.smoke;
        } // pilot.candidateChecks);

      lib.pilotStatus = forSystems (system: (pilotFor system).status);
      lib.intentionalFailure = forSystems (system: (pilotFor system).intentionalFailure);
    };
}
