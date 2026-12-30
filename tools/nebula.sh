#!/bin/bash
# Downloads the official Nebula for macOS into build/nebula and checks checksum and signature.
# tools/nebula.sh --help explains the rest. Runs with the bash 3.2 of macOS.
set -euo pipefail
cd "$(dirname "$0")/.."

# For a newer Nebula: change both lines, then run the tests. The checksum is in SHASUM256.txt of the release on GitHub.
version=1.12.0
checksum=fa9c408ec42bfd7391055ab81fb8571d4f27a046aa82481e8dab6230205a049a

team=576H3XS7FP # Defined Networking, the makers of Nebula. ViaduktKit/Sources/ViaduktKit/CodeTrust.swift expects the same.
out=build/nebula
fail() { echo "✗ $*" >&2; exit 1; }

case ${1:-} in
    -V) echo "nebula.sh, Nebula $version"; exit ;;
    -h | --help)
        echo "tools/nebula.sh      puts nebula and nebula-cert $version into $out, unless they are already there"
        echo "tools/nebula.sh -V   prints the version"
        exit ;;
    "") ;;
    *) fail "Unknown option: $1 (see --help)" ;;
esac

check() {
    local name
    for name in nebula nebula-cert; do
        codesign --verify --strict --all-architectures \
            -R="anchor apple generic and identifier \"net.defined.$name\" and certificate leaf[subject.OU] = \"$team\"" "$out/$name" 2> /dev/null || return 1
        [ "$("$out/$name" -version)" = "Version: $version" ] || return 1
    done
}
if [ -x "$out/nebula" ] && [ -f "$out/LICENSE" ] && check; then exit; fi

echo "→ Loading Nebula $version"
work=$(mktemp -d "${TMPDIR:-/tmp}/viadukt-nebula.XXXXXX")
trap 'rm -rf "$work"' EXIT
source=https://github.com/slackhq/nebula
curl -fsSL --retry 3 -o "$work/nebula.zip" "$source/releases/download/v$version/nebula-darwin.zip" || fail "Nebula could not be downloaded."
[ "$(shasum -a 256 "$work/nebula.zip" | cut -d' ' -f1)" = "$checksum" ] || fail "The download does not match the expected checksum."
curl -fsSL --retry 3 -o "$work/LICENSE" "https://raw.githubusercontent.com/slackhq/nebula/v$version/LICENSE" || fail "The license could not be downloaded."
mkdir "$work/files"
ditto -x -k "$work/nebula.zip" "$work/files"
rm -rf "$out"
mkdir -p "$out"
cp "$work/files/nebula" "$work/files/nebula-cert" "$work/LICENSE" "$out/"
chmod 755 "$out/nebula" "$out/nebula-cert"
check || fail "Nebula is not signed by its makers."
