#!/usr/bin/env bash
# Build a reviewed source release from scripts/security/sources.json into
# ~/.local/share/dotfiles-src/NAME-VERSION. The tarball SHA-256 is verified before
# unpacking; a receipt records the SHA-256 of every installed file, and --check
# (also run before any rebuild) refuses an installation that no longer matches.
# libevent and protobuf are built static; OpenSSL is shared but lives in its own
# pinned prefix. Nothing here depends on Homebrew or a system package manager.
# usage: build-source.sh [--check] NAME
set -euo pipefail
check=0
if [ "${1:-}" = --check ]; then check=1; shift; fi
[ "$#" = 1 ] || { echo 'usage: build-source.sh [--check] NAME' >&2; exit 2; }
name=$1
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
manifest="$here/sources.json"
source_field() {
  python3 -I - "$manifest" "$1" "$2" <<'PYFIELD'
import json
import sys

path, name, field = sys.argv[1:]
with open(path, encoding="utf-8") as manifest:
    value = json.load(manifest)["sources"].get(name, {}).get(field)
if not isinstance(value, str) or not value:
    sys.exit(1)
print(value)
PYFIELD
}
field() { source_field "$name" "$1"; }
version=$(field version) || { echo "no reviewed source for $name" >&2; exit 1; }
url=$(field url); sha=$(field sha256); top=$(field root)
[[ "$sha" =~ ^[0-9a-f]{64}$ && "$url" == https://* && "$top" =~ ^[A-Za-z0-9._+-]+$ ]] || { echo 'invalid source metadata' >&2; exit 1; }
root="$HOME/.local/share/dotfiles-src"
prefix="$root/$name-$version"
state="$HOME/.local/state/dotfiles-security/sources"
receipt="$state/$name-$version.json"

# One "SHA-256 ./path" or "link:TARGET ./path" line per entry, sorted by path.
# shasum gets many files per process: one process per file took half a minute.
# Prefix each record with its path before sorting. Sorting on field two of
# the receipt itself fails when a link target contains spaces.
inventory() { (cd "$prefix" && {
  find . -type f -exec shasum -a 256 {} + |
    awk '{ path = substr($0, 67); print path "\t" $1 " " path }' || exit 1
  find . -type l -print | while IFS= read -r f; do
    target=$(readlink "$f") || exit 1
    printf '%s\tlink:%s %s\n' "$f" "$target" "$f"
  done
} | LC_ALL=C sort | cut -f 2-); }
verify() {
  [ -f "$receipt" ] || { echo "unmanaged installation: $prefix (no receipt); move it aside and rerun" >&2; return 1; }
  local files
  files=$(inventory) || return 1
  python3 -I - "$receipt" "$sha" "$prefix" 3<<< "$files" <<'PYVERIFY'
import json
import os
import sys

path, sha, prefix = sys.argv[1:]
with open(path, encoding="utf-8") as receipt:
    data = json.load(receipt)
with os.fdopen(3, encoding="utf-8") as files:
    inventory = files.read().rstrip("\n")
if data.get("sha256") != sha:
    sys.exit(f"receipt is for another source tarball: {prefix}")
if data.get("files") != inventory:
    sys.exit(f"installed source build changed: {prefix}")
PYVERIFY
}

# Dependencies are reviewed sources too. An existing installation requires
# every dependency to be present and verified, including on cache hits.
case "$name" in
  tmux) deps=(libevent) ;;
  mosh) deps=(protobuf); [ "$(uname -s)" = Darwin ] || deps+=(openssl) ;;
  postgresql) deps=(openssl) ;;
  *) deps=() ;;
esac
dep_prefix() {
  local dep_version
  dep_version=$(source_field "$1" version) || return 1
  printf '%s/%s-%s' "$root" "$1" "$dep_version"
}

if [ -e "$prefix" ]; then
  verify
  for dep in ${deps[@]+"${deps[@]}"}; do
    installed_dep=$(dep_prefix "$dep")
    if [ ! -d "$installed_dep" ]; then
      echo "source build dependency missing: $installed_dep" >&2
      exit 1
    fi
    "$0" --check "$dep"
  done
  echo "verified source build: $name $version"
  exit 0
fi
if [ "$check" = 1 ]; then
  for dep in ${deps[@]+"${deps[@]}"}; do "$0" --check "$dep"; done
  echo "ready to build reviewed source: $name $version"
  exit 0
fi
for dep in ${deps[@]+"${deps[@]}"}; do "$0" "$dep"; done

umask 022
work=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-src-$name.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
echo "Downloading $name $version"
curl -fsSL --proto =https --proto-redir =https -o "$work/source" "$url"
[ "$(shasum -a 256 "$work/source" | cut -c1-64)" = "$sha" ] || { echo "source SHA-256 mismatch: $name" >&2; exit 1; }
# Refuse unsafe entries before extraction: absolute or parent paths, entries
# outside the reviewed top directory, escaping links, devices and hard links.
python3 -I - "$work/source" "$top" <<'PYCHECK' || { echo "unsafe source archive: $name" >&2; exit 1; }
import posixpath,sys,tarfile
top=sys.argv[2]
with tarfile.open(sys.argv[1]) as archive:
    for member in archive.getmembers():
        name=posixpath.normpath(member.name)
        parts=name.split('/')
        if member.name.startswith('/') or '..' in member.name.split('/') or parts[0]!=top:
            sys.exit('unsafe path: '+member.name)
        if member.issym():
            target=posixpath.normpath(posixpath.join(posixpath.dirname(name),member.linkname))
            if member.linkname.startswith('/') or target.split('/')[0]!=top:
                sys.exit('escaping link: '+member.name)
        elif not (member.isfile() or member.isdir()):
            sys.exit('unsupported entry: '+member.name)
PYCHECK
mkdir "$work/src"; tar -xf "$work/source" -C "$work/src"
[ -d "$work/src/$top" ] || { echo "unexpected source layout: $name" >&2; exit 1; }
cd "$work/src/$top"
jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
# A partially updated Command Line Tools install can ship an SDK newer than its
# linker understands. Use the default SDK when it links, else the newest one that does.
if [ "$(uname -s)" = Darwin ] && [ -z "${SDKROOT:-}" ]; then
  printf 'int main(void){return 0;}\n' > "$work/probe.c"
  if ! cc "$work/probe.c" -o "$work/probe" 2>/dev/null; then
    for sdk in $(printf '%s\n' "$(xcode-select -p)"/SDKs/MacOSX[0-9]*.sdk | sort -t X -k 3 -V -r); do
      if SDKROOT="$sdk" cc "$work/probe.c" -o "$work/probe" 2>/dev/null; then
        export SDKROOT="$sdk"
        echo "NOTE: default macOS SDK does not link with this linker; using ${sdk##*/}. Update the Command Line Tools." >&2
        break
      fi
    done
    [ -n "${SDKROOT:-}" ] || { echo 'no macOS SDK links with the installed Command Line Tools' >&2; exit 1; }
  fi
fi
stage="$work/stage"
echo "Building $name $version"
case "$name" in
  openssl)
    # Shared as well as static: PostgreSQL's libpq refuses a static OpenSSL
    # because OpenSSL registers an atexit handler.
    ./Configure --prefix="$prefix" --openssldir="$prefix/ssl" --libdir=lib no-tests no-docs
    make -j"$jobs"; make DESTDIR="$stage" install_sw install_ssldirs
    # Trust the pinned Mozilla CA bundle by default, so TLS verification works
    # without SSL_CERT_FILE (for example psql's sslrootcert=system).
    ln -s "$HOME/.local/share/dotfiles-ca/cacert.pem" "$stage$prefix/ssl/cert.pem" ;;
  libevent)
    ./configure --prefix="$prefix" --disable-shared --disable-openssl --disable-samples --disable-libevent-regress --disable-debug-mode
    make -j"$jobs"; make DESTDIR="$stage" install ;;
  protobuf)
    ./configure --prefix="$prefix" --disable-shared
    make -j"$jobs"; make DESTDIR="$stage" install ;;
  tmux)
    ev=$(dep_prefix libevent)
    ./configure --prefix="$prefix" --disable-utf8proc --disable-jemalloc \
      LIBEVENT_CORE_CFLAGS="-I$ev/include" LIBEVENT_CORE_LIBS="$ev/lib/libevent_core.a" \
      LIBEVENT_CFLAGS="-I$ev/include" LIBEVENT_LIBS="$ev/lib/libevent.a"
    make -j"$jobs"; make DESTDIR="$stage" install ;;
  mosh)
    pb=$(dep_prefix protobuf)
    crypto=(--with-crypto-library=apple-common-crypto)
    if [ "$(uname -s)" != Darwin ]; then
      ssl=$(dep_prefix openssl)
      crypto=(--with-crypto-library=openssl OPENSSL_CFLAGS="-I$ssl/include" OPENSSL_LIBS="$ssl/lib/libcrypto.a")
    fi
    ./configure --prefix="$prefix" "${crypto[@]}" PROTOC="$pb/bin/protoc" \
      protobuf_CFLAGS="-I$pb/include" protobuf_LIBS="$pb/lib/libprotobuf.a" \
      ZLIB_CFLAGS=" " ZLIB_LIBS="-lz" CXXFLAGS="-O2 -std=c++17"
    make -j"$jobs"; make DESTDIR="$stage" install ;;
  postgresql)
    ssl=$(dep_prefix openssl)
    readline=(--with-libedit-preferred); [ "$(uname -s)" = Darwin ] || readline=(--without-readline)
    ./configure --prefix="$prefix" --with-openssl --without-icu "${readline[@]}" \
      CPPFLAGS="-I$ssl/include" LDFLAGS="-L$ssl/lib"
    make -j"$jobs"; make DESTDIR="$stage" install ;;
  *) echo "no build recipe for $name" >&2; exit 1 ;;
esac
[ -d "$stage$prefix" ] || { echo "build produced no installation: $name" >&2; exit 1; }
mkdir -p "$root" "$state"; chmod 700 "$state"
mv "$stage$prefix" "$prefix"
files=$(inventory)
jq -n --arg id "$name-$version" --arg sha "$sha" --arg files "$files" '{id: $id, sha256: $sha, files: $files}' > "$receipt.tmp"
chmod 600 "$receipt.tmp"; mv "$receipt.tmp" "$receipt"
echo "installed source build: $name $version"
