#!/bin/bash
# Build one PECL extension from the pinned tarball in pecl-sources.list.
# Usage: install-pecl-source.sh <name>
# This is a script and not a shell function: a function called with "|| exit"
# would ignore its own failures.
set -euo pipefail

LIST="${PECL_SOURCES_LIST:-/usr/local/share/pecl-sources.list}"
name="${1:-}"

if [ -z "$name" ]; then
    echo "Usage: $0 <extension name>" >&2
    exit 2
fi

url=""
sha256=""
options=""
while read -r n u s o; do
    if [ "$n" = "$name" ]; then
        url="$u"
        sha256="$s"
        options="$o"
        break
    fi
done < <(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$LIST")

if [ -z "$url" ] || [ -z "$sha256" ]; then
    echo "No source declared for PECL extension '$name' in $LIST" >&2
    exit 3
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

curl -fsSL --retry 5 -o "$workdir/source.tar.gz" "$url"

actual="$(sha256sum "$workdir/source.tar.gz" | cut -d' ' -f1)"
if [ "$actual" != "$sha256" ]; then
    echo "SHA256 mismatch for $name ($url)" >&2
    echo "  expected: $sha256" >&2
    echo "  actual:   $actual" >&2
    exit 4
fi

mkdir "$workdir/src"
tar -xzf "$workdir/source.tar.gz" -C "$workdir/src"

# PECL tarballs hold package.xml next to the source folder, GitHub ones only the folder
config_m4="$(find "$workdir/src" -maxdepth 2 -name config.m4 | head -n 1)"
if [ -z "$config_m4" ]; then
    echo "No config.m4 in the tarball of $name" >&2
    exit 5
fi
cd "$(dirname "$config_m4")"

phpize
# Options are split on purpose, each one is a separate configure argument
# shellcheck disable=SC2086
./configure $options
make -j"$(nproc)"
make install
