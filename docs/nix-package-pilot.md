# Non-activating Nix package pilot

This is Phase 1 evaluation for [issue #48](https://github.com/akan72/dotfiles/issues/48), against current main at e4193e0214b37d8ac661b98d009effb4c900c982. The work stops at package evaluation/build evidence: it adds no Home Manager or nix-darwin modules, profile install, activation, host configuration change, or replacement of the existing bootstrap.

**Decision: stop here; do not migrate or activate.** The pilot establishes package and runtime evidence on Linux and on a hosted Apple Silicon runner, not that issue #48's security invariants, editor behavior, stateful settings, or recovery are preserved.

## Baseline and candidate scope

The flake compares current-main candidates: git-delta, Google Cloud CLI, Neovim, rustup, rustc/cargo, the current Jedi/Lua/TypeScript/ESLint/Rust language servers, Oh My Zsh, tmux TPM and tmux-powerline, and the plugin sources in nvim/lazy-lock.json.

Nixpkgs unstable was chosen deliberately for fresh package versions and broad candidate coverage during this experiment. flake.lock pins the exact Nixpkgs snapshot at revision 7687e73ff4391c39d61e37f5628756e47bfb0cdf with NAR hash sha256-cz+smfRvoExHTYYbJfw+1pm6BcXZlK5redY2ukHI77g=. This is an evaluation snapshot, not an endorsed production channel, a replacement for current release-age policy, or authorization to update a host.

To intentionally advance this input, use nix flake update nixpkgs in a reviewed change. Inspect the resulting flake.lock revision and NAR hash, then repeat both-system evaluation, native candidate builds, and the behavioral smoke checks. Updates are explicit; the pilot does not refresh the unstable channel automatically.

Open PRs were checked and are not folded into this baseline. [PR #45](https://github.com/akan72/dotfiles/pull/45) contains pending bootstrap/security changes, including Socket-related work and source-snapshot controls; [PR #46](https://github.com/akan72/dotfiles/pull/46) is pending editor/LSP work. [PR #49](https://github.com/akan72/dotfiles/pull/49) replaces Jedi with ty/Ruff and drops ESLint; [PR #50](https://github.com/akan72/dotfiles/pull/50) and [PR #51](https://github.com/akan72/dotfiles/pull/51) also change the candidate set, including TPM and external Treesitter. Re-evaluate against the chosen baseline after those changes settle; do not treat pending PR behavior as current-main protection.

## Availability and build evidence

The matrix distinguishes Nixpkgs metadata availability from buildability. platformAvailable means the attribute resolves and Nixpkgs reports it available for that system; it does not claim that a build succeeded. The matrix keeps every candidate, including an absent one. The aggregate package closure omits candidates that cannot resolve or are not platform-available, while checks.candidate-<name> exposes a separate build derivation for each platform-available candidate. Buildability is evidenced only by realizing those checks on the stated system.

There are 36 candidate rows. On both target systems, 35 are platform-available; the absent row remains visible as pkgs.tmuxPlugins.tpm with exists=false and platformAvailable=false. Nixpkgs exposes TypeScript and its language server as top-level attributes rather than under nodePackages; tmux-powerline is pkgs.tmuxPlugins.tmux-powerline.

Linux x86_64 evaluation and builds passed: nix flake check --no-build --all-systems
passed, and nix flake check --print-build-logs built the Linux candidate checks,
package matrix, aggregate closure, and behavioral smoke derivation. Runtime
probes reported delta 0.23.0, Google Cloud SDK 594.0.0, rustup 1.29.3,
rustc 1.99.1, cargo 1.99.0, Jedi Language Server 0.47.0, Lua Language
Server 3.19.2, TypeScript Language Server 6.1.0, tsc Version 7.0.2, and
rust-analyzer 2026-11-23. Neovim started headlessly with --clean and asserted
the 0.12 interface. The ESLint language server completed an initialize/shutdown
exchange. The TypeScript and Rust samples both compiled and ran with output 42.
The gcloud config was temporary and no authentication was attempted. The
intentional failing derivation reached its expected builder failure, and the
user/system profile link snapshots were unchanged.

The smoke test sets a temporary HOME and Cloud SDK config. It does not run Google authentication. An earlier PATH-based probe selected the Rustup shim and reported no active toolchain. Invoking the selected pkgs.rustc output by its absolute store path reports rustc 1.99.1; the smoke test now uses that absolute path for its compile and run check. Cargo metadata says 1.99.1 while the built cargo executable reports 1.99.0; runtime output is more relevant for behavior comparisons.

The version and source comparison below is against the same current-main package pins previously recorded for the pilot:

| Candidate | Current-main baseline | Locked Nixpkgs candidate |
| --- | --- | --- |
| git-delta | 0.19.2 | 0.23.0 |
| Google Cloud CLI | 577.0.0 | 594.0.0 |
| Neovim (Linux baseline) | 0.12.4 | 0.12.6 |
| rustup | 1.29.0 | 1.29.3 |
| Rust compiler | toolchain 1.95.0 | rustc 1.99.1 |
| Cargo | toolchain 1.95.0 | metadata 1.99.1; executable 1.99.0 |
| Jedi / Lua / TypeScript language tools | Mason-managed; not pinned on main | Jedi 0.47.0, Lua LS 3.19.2, TypeScript LS 6.1.0, TypeScript 7.0.2 |
| ESLint language server | Mason-managed; not pinned on main | vscode-langservers-extracted 1.143.17232 |
| rust-analyzer | Mason-managed; not pinned on main | 2026-11-23 |
| Oh My Zsh | commit e7aa0c56e68348afefdd6af4c5bdb314a2bd6640 | 2026-11-25, source rev 1eebae3a3f2071b1502211547791e23495bbfb42 |
| tmux TPM | commit 7bdb7ca33c9cc6440a600202b50142f401b6fe21 | no pkgs.tmuxPlugins.tpm attribute |
| tmux-powerline | commit 6079ace8d534a01d4d964b8b854b223f72edaf4b | 3.0.0, source rev 2480e5531e0027e49a90eaf540f973e624443937 |

Of the 21 Neovim plugin sources, three exposed sourceRev commit IDs exactly matching lazy-lock.json (Comment.nvim, markdown-preview.nvim, and plenary.nvim); most other rows expose a different ref/tag, and some omit sourceRev. These are replacement candidates requiring compatibility review, not an unchanged copy of the current plugin lock.

With Nix 2.35.6 and the locked Nixpkgs revision above, the x86_64-linux aggregate pilot output closure measured 3.5 GiB using nix path-info --closure-size --human-readable. This is the closure for the available pilot package links and their store references; the absent TPM candidate is excluded. It is not a measured host disk delta, download size, Darwin closure, or Homebrew comparison.

Darwin aarch64 builds passed natively on a GitHub-hosted macos-26 runner in [Actions run 51103855715](https://github.com/akan72/dotfiles/actions/runs/51103855715) for commit bff0ca9. nix flake check built the Darwin candidate checks, aggregate closure, and behavioral smoke derivation; the smoke probes reported the same tool versions as Linux, the ESLint exchange passed, and the TypeScript and Rust samples both ran with output 42. rustc warned that xcrun was unavailable in the build environment, but the sample still linked and ran. The intentional failing derivation left user and system profile links unchanged. The Darwin closure size was not measured. No real Apple Silicon laptop, Mac mini, Ubuntu host, or Amazon Linux host was changed or activated.

## Host impact

| Host | Pilot evidence and impact |
| --- | --- |
| Apple Silicon laptops | Package checks and smoke tests built on a hosted macos-26 runner, not on a real laptop; nothing was installed. Existing Homebrew ownership and active profiles are unchanged. |
| Headless Apple Silicon Mac mini | Not accessed. docs/mac-mini-setup-guide.md remains the owner for remote availability and physical-security constraints; no package, service, or login behavior changed. |
| Ubuntu x86_64 | Package checks and smoke tests built in a disposable Linux container, not on a real Ubuntu host. Existing bootstrap and user profile are unchanged. |
| Amazon Linux | Not evaluated as a distro-specific Nix target. Existing VPS install/security checks remain intact; no Nix installation or package-manager substitution was attempted. |

## Issue security-invariant ownership

| Issue invariant | Current owner on main / pilot status |
| --- | --- |
| Release-age and package lifecycle | .bunfig.toml sets a seven-day Bun minimum age, uv/uv.toml excludes packages newer than seven days, and assimilate.sh appends min-release-age=7 to .npmrc. This flake lock is not an equivalent release-age control. No npm/Bun lifecycle installation runs in the pilot; current main has no explicit lifecycle-script allowlist in .bunfig.toml, so the invariant remains outside this pilot. |
| Socket controls | A current-main search found no Socket wrapper/reference. Socket installer/wrapper work is pending in PR #45 and is not imported here. Do not treat this pilot as satisfying Socket policy. |
| Scanners and security gates | Current .github/workflows/ci.yml runs static checks, pre-commit, Gitleaks secret-history scanning, actionlint, and zizmor. No OSV or ShellCheck job was found on the main baseline. The new Nix job depends on static-checks, pre-commit, actions-security, and secret-history; it does not remove or skip those jobs or change actor/security gates. |
| Source snapshot confidentiality and coverage | Existing checkout steps use persist-credentials: false. This pilot adds no source-export/snapshot pipeline. The flake source tree enters the Nix store; checked-in content must be safe for local store readers. PR #45's pending source-snapshot controls are not current-main controls and were not copied into this pilot. |
| Editor startup installs and real behavior | Current nvim/lua/config/plugins.lua clones lazy.nvim when missing; nvim/lua/config/plugins/lsp.lua configures Mason ensure_installed; nvim/lua/config/plugins/nvim-treesitter.lua enables auto_install. This conflicts with the issue's no-startup-install invariant. The smoke starts Neovim with --clean and does not load that configuration, so it does not prove the invariant for the real editor. No editor config was changed. |
| Credential routing | docs/github-auth.md and the existing machine-local Git configuration remain the owners; no credential file was read or routing changed. CI checkout uses a read-only token with persisted credentials disabled, and no credential is passed to the Nix build step. This is not a general claim that arbitrary Nix expressions or impure invocations cannot read credentials. |
| Mutable Codex and Claude settings | codex/sync-config.sh and claude/sync-settings.sh retain ownership of managed-fragment merges. codex/config.managed.toml and claude/settings.managed.json remain mutable application configuration; the flake does not package, replace, or overwrite them. |
| Mac mini availability and physical security | docs/mac-mini-setup-guide.md remains the owner. The pilot does not install, activate, update, or remotely inspect the Mac mini. Any future service/profile migration needs an explicit availability and rollback plan. |
| Homebrew trust and rolling updates | Existing Brewfile and assimilate.sh behavior remains the owner for Homebrew/manual and OS-integrated packages. The pilot neither removes Homebrew entries nor makes Homebrew and Nix co-owners of an activated package. |

## Store, cache, credentials, and recovery

The Nix flake source is not only flake.nix: the checked-out repository source is copied into the Nix store for evaluation. Assume checked-in data is public-safe for store readers. Use a clean, disposable checkout with only the repository mounted; do not mount a host home/credential directory, pass credential-bearing environment variables, or rely on whether a particular dirty/untracked invocation includes files. Impure modes and unsafe invocations are not covered or made safe by this pilot.

The Linux run used the digest-pinned official nixos/nix container with only /home/ubuntu/repos/dotfiles mounted at /work; host HOME and credential files were not mounted or passed explicitly. That image reported sandbox=false, so this is container isolation, not evidence of Nix build sandboxing. A builder could access the repository and other files/network available inside that container. Do not generalize this result to an unsandboxed or credential-bearing environment.

In that Nix environment the defaults were substituters=https://cache.nixos.org/, require-sigs=true, and trusted-public-keys=cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=. Substituted store paths require signatures from that configured key. This authenticates the configured cache response; it does not establish upstream package safety or make the Nixpkgs unstable channel an issue release-age policy. The new CI job uses the official Nix 2.35.6 installer script pinned by SHA-256 6f7bf206efb54cd4941fb274930dbc74fdfc16fcb06757ef261c8d7d69cfd60e and does not pass a GitHub token to Nix.

Build/check operations produce store paths, not Home Manager or nix-darwin profile changes. The intentional failure test verifies that the expected builder marker appears and snapshots the XDG and legacy user profile links plus Nix default/system profile links before and after. It does not test rollback from an activation, because no activation is authorized. The disposable local container is removed afterward and GitHub-hosted runners are ephemeral. A future host migration still needs a separate tested recovery procedure covering prior profile generations, Homebrew/manual packages, credentials, and mutable application settings. No GC or profile rollback was run on a real host.

## Reproducible checks

The Linux checks were run with Nix 2.35.6 in this digest-pinned container:

    docker run --rm --platform linux/amd64 \
      --mount type=bind,source="$PWD",target=/work --workdir /work \
      --entrypoint sh \
      nixos/nix@sha256:a3b3e3eb3883e5af5327757c5304c0093426a0d11c58a9056df46cfefe30319e \
      -c 'set -eu; export HOME=/tmp/nix-pilot-home NIX_CONFIG="experimental-features = nix-command flakes"; mkdir -p "$HOME"; git config --global --add safe.directory /work; nix flake check --no-build --all-systems; nix flake check --print-build-logs; bash scripts/ci/test-nix-pilot-nonactivation.sh x86_64-linux'

The check script deliberately refuses a HOME outside /tmp or RUNNER_TEMP. The CI job supplies a temporary HOME and runs the same profile-preservation probe on both native systems. The native aarch64-darwin checks passed on a hosted Apple Silicon runner in run 51103855715.

## CI path-gating policy

The workflow retains its existing pull-request, push-to-main, and manual-dispatch triggers. A lightweight `nix-pilot-path-filter` job checks out full history with read-only contents permission and persisted credentials disabled, including for `workflow_dispatch` so its helper is present. For pull requests it compares the base with `GITHUB_SHA`; for pushes it compares `before` and `after`. The no-renames diff mode includes both removed and renamed paths.

Only the Nix matrix is gated. Changes to the workflow, `flake.nix`, `flake.lock`, pilot documentation, the Neovim lockfile, or the Nix pilot helper/smoke/filter tests select the matrix. Unrelated pull requests and pushes to `main` still run the existing required jobs and security gates but skip the full Linux/macOS Nix builds. `workflow_dispatch` explicitly opts into the pilot; the matrix still depends on static checks, pre-commit, Actions security, and secret-history checks. If recognized-event diff metadata is missing or cannot be read, the filter fails open rather than risk silently skipping a relevant change. The path-filter test validates both event selection and that the workflow checks out before invoking the helper, gates only the Nix matrix, and retains its security dependencies.

## Stop/no-migration conclusion

The evidence supports continuing only the non-activating pilot. It does not support migrating a real host, replacing Homebrew/manual paths, enabling a profile, or activating Home Manager/nix-darwin. The editor startup-install conflict on current main, Socket/scanner/source-snapshot ownership gaps, mutable settings and credential boundaries, and Mac mini recovery/availability remain unresolved. Keep current host behavior and security gates until those owners close the gaps and a separate rollback/activation plan is reviewed.
