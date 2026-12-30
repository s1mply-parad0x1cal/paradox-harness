#!/usr/bin/env bash
set -euo pipefail

# Leave the 022 installation in a fresh prefix for the caller's prompt checks.
if [[ $# -ne 1 || -z "$1" ]]; then
    echo "Usage: scripts/check-release-package.sh NEW_INSTALL_PREFIX" >&2
    exit 2
fi
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ ! -x "$root/pdxh" ]]; then
    echo "error: prebuilt ./pdxh is required" >&2
    exit 1
fi
mkdir -p -- "$(dirname -- "$1")"
mkdir -- "$1"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-package-check.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
stem=pdxh-ci-smoke-linux-x86_64

for mask in 077 022; do
    dist="$scratch/dist-$mask"
    prefix="$1"
    if [[ "$mask" == 077 ]]; then
        prefix="$scratch/private"
    fi
    echo "==> Checking release archive and installation with umask $mask"
    (
        umask "$mask"
        "$root/scripts/package-release.sh" --skip-checks --version ci-smoke --out-dir "$dist"

        # Inspect stored modes directly. Extraction can mask excess permissions.
        LC_ALL=C tar --numeric-owner -tvzf "$dist/$stem.tar.gz" | awk -v stem="$stem" '
            $NF == stem "/"      { root++ }
            $NF == stem "/docs/" { docs++ }
            $NF == stem "/pdxh"  { binary++ }
            {
                expected = ($NF ~ /\/$/ ? "drwxr-xr-x" : "-rw-r--r--")
                if ($NF == stem "/pdxh") expected = "-rwxr-xr-x"
                if ($1 != expected) {
                    print "error: unexpected archive mode: " $0 > "/dev/stderr"
                    failed = 1
                }
            }
            END {
                if (root != 1 || docs != 1 || binary != 1) {
                    print "error: missing or duplicate archive root, docs directory or pdxh" > "/dev/stderr"
                    failed = 1
                }
                exit failed
            }
        '
        PDXH_ENGINE_PORT=1 "$root/scripts/install.sh" --from-dist "$dist" --prefix "$prefix/bin"
        cmp "$root/pdxh" "$prefix/bin/pdxh"
        for file in docs/{architecture,reference}.md templates/prompts/{review,commit-msg,audit}.md; do
            cmp "$root/$file" "$prefix/share/pdxh/$file"
        done
        echo "==> Verified archive modes, installed binary, docs and prompts (umask $mask)"
    )
done
