#!/usr/bin/env bash
# build-source.sh: digest gate, safe extraction, receipts, offline --check and
# refusal of unmanaged or changed installations. A stub curl serves a tiny
# autotools-shaped fixture, so nothing is downloaded or compiled.
set -euo pipefail
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/build-source.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/helper" "$work/bin" "$work/home"
cp "$root/scripts/security/build-source.sh" "$work/helper/"
cat > "$work/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ " $* " = *" --proto =https "* ]] || exit 9
while [ "$#" -gt 0 ]; do if [ "$1" = -o ]; then cp "$FIXTURE_ARCHIVE" "$2"; exit; fi; shift; done
exit 9
STUB
chmod +x "$work/bin/curl"
export PATH="$work/bin:$PATH" FIXTURE_ARCHIVE="$work/source.tar.gz"
fixture() {
  python3 - "$work" "$1" <<'PY'
import hashlib,io,json,pathlib,sys,tarfile
w=pathlib.Path(sys.argv[1]);case=sys.argv[2]
configure=(b"#!/bin/sh\nprefix=${1#--prefix=}\ncat > Makefile <<'EOF'\nall:\n\ttrue\ninstall:\n\tmkdir -p $(DESTDIR)PREFIX/lib\n"
           b"\tprintf lib > $(DESTDIR)PREFIX/lib/libevent.a\n"
           b"\tln -s 'target with spaces' $(DESTDIR)PREFIX/lib/aaa\nEOF\nsed -i.bak \"s|PREFIX|$prefix|g\" Makefile\n")
with tarfile.open(w/'source.tar.gz','w:gz') as tf:
    for name,data,mode in [('fixture-1/configure',configure,0o755)]+([('../escape',b'x',0o644)] if case=='traversal' else []):
        m=tarfile.TarInfo(name);m.size=len(data);m.mode=mode;tf.addfile(m,io.BytesIO(data))
    if case=='link':
        m=tarfile.TarInfo('fixture-1/out');m.type=tarfile.SYMTYPE;m.linkname='../../escape';tf.addfile(m)
digest=hashlib.sha256((w/'source.tar.gz').read_bytes()).hexdigest()
if case=='digest':digest='0'*64
(w/'helper/sources.json').write_text(json.dumps({'sources':{'libevent':{'version':'1','url':'https://example.invalid/fixture.tar.gz','sha256':digest,'root':'fixture-1'}}}))
PY
}
build() { HOME="$work/home" bash "$work/helper/build-source.sh" "$@"; }
prefix="$work/home/.local/share/dotfiles-src/libevent-1"
fixture normal
printf '#!/bin/sh\nexit 97\n' > "$work/bin/jq"
chmod +x "$work/bin/jq"
build --check libevent | grep -Fq 'ready to build reviewed source'
rm "$work/bin/jq"
test ! -e "$prefix"
build libevent >/dev/null
test "$(cat "$prefix/lib/libevent.a")" = lib
# Existing receipts sort by path even when a link target contains spaces.
expected=$(printf 'link:target with spaces ./lib/aaa\n%s ./lib/libevent.a' "$(shasum -a 256 "$prefix/lib/libevent.a" | cut -c1-64)")
test "$(jq -r .files "$work/home/.local/state/dotfiles-security/sources/libevent-1.json")" = "$expected"
build --check libevent | grep -Fq 'verified source build'
build libevent | grep -Fq 'verified source build'
# Simulate a restored tmux tree and receipt with its built libevent dependency.
python3 - "$work" <<'PYFIXTURE'
import json
import sys
from pathlib import Path

work = Path(sys.argv[1])
manifest = work / "helper/sources.json"
sources = json.loads(manifest.read_text())["sources"]
sources["tmux"] = sources["libevent"].copy()
manifest.write_text(json.dumps({"sources": sources}))
state = work / "home/.local/state/dotfiles-security/sources"
receipt = json.loads((state / "libevent-1.json").read_text())
receipt["id"] = "tmux-1"
(state / "tmux-1.json").write_text(json.dumps(receipt))
PYFIXTURE
cp -R "$prefix" "${prefix%/*}/tmux-1"
build --check tmux > "$work/tmux-check"
grep -Fq 'verified source build: libevent' "$work/tmux-check"
grep -Fq 'verified source build: tmux' "$work/tmux-check"
mv "$prefix" "$prefix.moved"
if build --check tmux > "$work/tmux-check" 2>&1; then echo 'missing dependency accepted' >&2; exit 1; fi
grep -Fq 'source build dependency missing:' "$work/tmux-check"
mv "$prefix.moved" "$prefix"
# Any change to the installed files, or to the receipt, is refused, and never rebuilt over.
printf changed >> "$prefix/lib/libevent.a"
if build tmux > "$work/tmux-check" 2>&1; then echo 'changed cached dependency accepted' >&2; exit 1; fi
grep -Fq 'installed source build changed:' "$work/tmux-check"
if build --check libevent >/dev/null 2>&1; then echo 'changed source build accepted' >&2; exit 1; fi
if build libevent >/dev/null 2>&1; then echo 'rebuilt over a changed installation' >&2; exit 1; fi
test "$(cat "$prefix/lib/libevent.a")" = libchanged
# An installation without a receipt is unmanaged and left untouched.
rm "$work/home/.local/state/dotfiles-security/sources/libevent-1.json"
if build --check libevent >/dev/null 2>&1; then echo 'unmanaged source build accepted' >&2; exit 1; fi
rm -rf "$prefix"
for case in digest traversal link; do
  fixture "$case"
  if build libevent >/dev/null 2>&1; then echo "unsafe source fixture accepted: $case" >&2; exit 1; fi
  test ! -e "$prefix"
done
test ! -e "$work/escape" && test ! -e "$work/helper/escape"
echo 'build-source: digest gate, safe extraction, receipts, offline check, changed and unmanaged installs refused'
