#!/usr/bin/env bash

# Install a pinned, checksum-verified CI tool binary for linux/amd64 runners.
# Hashes match each release's checksums file; bump version and hash together.

set -euo pipefail

tool="${1:?usage: $0 actionlint|gitleaks BIN_DIR}"
bin_dir="${2:?usage: $0 actionlint|gitleaks BIN_DIR}"

case "$tool" in
  actionlint)
    url="https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz"
    sha256=8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8
    ;;
  gitleaks)
    url="https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz"
    sha256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
    ;;
  *)
    echo "unsupported tool: $tool" >&2
    exit 2
    ;;
esac

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --proto '=https' --retry 3 -o "$tmp/tool.tar.gz" "$url"
echo "$sha256  $tmp/tool.tar.gz" | sha256sum -c -
tar -xzf "$tmp/tool.tar.gz" -C "$tmp" "$tool"
mkdir -p "$bin_dir"
install -m 755 "$tmp/$tool" "$bin_dir/$tool"
