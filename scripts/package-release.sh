#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${ROOT_DIR}/dist"
VERSION=""
SKIP_CHECKS=0

usage() {
    cat <<'EOF'
Usage: scripts/package-release.sh [--version vX.Y.Z] [--out-dir DIR] [--skip-checks]

Builds a portable Linux x86-64 release binary (BLOOD_CPU=generic), runs
blood check, native tests, blood lint, and dynamic linkage verification
(libc.so.6 + libm.so.6 only), then packages:
  <out-dir>/pdxh-<version>-linux-x86_64.tar.gz
  <out-dir>/SHA256SUMS.txt

Options:
  --version VERSION  Release version tag (default: git exact tag or v1.1.0)
  --out-dir DIR      Output directory (default: <repo>/dist)
  --skip-checks      Skip re-running blood test and blood lint when CI already
                     validated them (still builds/verifies ./pdxh, --version,
                     and ELF NEEDED linkage)
  -h, --help         Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "error: --version requires a value" >&2; exit 2; }
            VERSION="$2"
            shift 2
            ;;
        --out-dir)
            [[ $# -ge 2 ]] || { echo "error: --out-dir requires a path" >&2; exit 2; }
            OUT_DIR="$2"
            shift 2
            ;;
        --skip-checks)
            SKIP_CHECKS=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

cd "$ROOT_DIR"

if [[ -z "$VERSION" ]]; then
    VERSION="$(git describe --tags --exact-match 2>/dev/null || printf 'v1.1.0')"
fi
if [[ ! "$VERSION" =~ ^(v?[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9._]+)?|ci-[A-Za-z0-9._-]+)$ ]]; then
    echo "error: invalid release version '$VERSION'" >&2
    exit 2
fi
if [[ "$VERSION" != v* && "$VERSION" != ci-* ]]; then
    VERSION="v${VERSION}"
fi

if [[ -x "${ROOT_DIR}/.toolchain/blood" ]]; then
    export PATH="${ROOT_DIR}/.toolchain:${PATH}"
fi
export BLOOD_CC="${BLOOD_CC:-$(command -v clang)}"

for req in LICENSE THIRD-PARTY-NOTICES.md README.md docs/architecture.md docs/reference.md templates; do
    if [[ ! -e "${ROOT_DIR}/${req}" ]]; then
        echo "error: missing required release asset '${req}'" >&2
        exit 1
    fi
done

COMPILER="$(NO_COLOR=1 blood --version)"
PIN="$(awk -F'"' '/^[[:space:]]*toolchain:/ { print $2; exit }' package.blood)"
echo "==> Compiler: $COMPILER"
if [[ -z "$PIN" || ( "$COMPILER" != "blood $PIN" && "$COMPILER" != "blood $PIN "* ) ]]; then
    echo "error: expected Blood $PIN from package.blood" >&2
    exit 1
fi
if [[ "$SKIP_CHECKS" -eq 1 && -x "${ROOT_DIR}/pdxh" ]]; then
    echo "==> Reusing prebuilt ./pdxh (--skip-checks)..."
else
    echo "==> Building portable binary (BLOOD_CPU=generic; includes full type/access check)..."
    BLOOD_CPU=generic blood build -o ./pdxh
fi

ACTUAL_VER="$(./pdxh --version)"
if [[ "$ACTUAL_VER" != *" (Blood $PIN)" ]]; then
    echo "error: ./pdxh --version does not report Blood $PIN" >&2
    exit 1
fi
if [[ "$VERSION" != ci-* ]]; then
    EXPECTED_VER="${VERSION#v}"
    echo "==> Verifying version synchronization (${VERSION})..."
    if [[ "$ACTUAL_VER" != "pdxh ${EXPECTED_VER} (Blood $PIN)" ]]; then
        echo "error: ./pdxh --version mismatch for release ${VERSION}: got '${ACTUAL_VER}', expected 'pdxh ${EXPECTED_VER} (Blood $PIN)'" >&2
        exit 1
    fi
    if [[ -f "${ROOT_DIR}/package.blood" ]]; then
        BASE_VER="${EXPECTED_VER%%-*}"
        PKG_BLOOD_VER="$(awk -F'"' '/^[[:space:]]*version:/ { print $2; exit }' "${ROOT_DIR}/package.blood")"
        if [[ "$PKG_BLOOD_VER" != "$BASE_VER" ]]; then
            echo "error: package.blood version='${PKG_BLOOD_VER}' does not match release version '${BASE_VER}'" >&2
            exit 1
        fi
    fi
    if [[ -f "${ROOT_DIR}/packaging/arch/PKGBUILD" ]]; then
        BASE_VER="${EXPECTED_VER%%-*}"
        PKGVER="$(awk -F= '/^pkgver=/ { print $2; exit }' "${ROOT_DIR}/packaging/arch/PKGBUILD")"
        if [[ "$PKGVER" != "$BASE_VER" ]]; then
            echo "error: packaging/arch/PKGBUILD pkgver='${PKGVER}' does not match release version '${BASE_VER}'" >&2
            exit 1
        fi
    fi
    if [[ -f "${ROOT_DIR}/CHANGELOG.md" ]] && ! grep -Fq "## [${VERSION}]" "${ROOT_DIR}/CHANGELOG.md"; then
        echo "error: CHANGELOG.md is missing heading '## [${VERSION}]'" >&2
        exit 1
    fi
fi

if [[ "$SKIP_CHECKS" -eq 0 ]]; then
    echo "==> Running native test suite..."
    blood test --engine native

    echo "==> Running blood lint..."
    blood lint src tests
else
    echo "==> Skipping blood test and blood lint (--skip-checks)..."
fi

echo "==> Auditing ELF dynamic dependencies (libc.so.6 + libm.so.6 only)..."
NEEDED_LIBS="$(readelf -d ./pdxh | awk '/\(NEEDED\)/ { gsub(/\[|\]/, "", $NF); print $NF }' | LC_ALL=C sort)"
EXPECTED_LIBS="$(printf 'libc.so.6\nlibm.so.6')"
if [[ "$NEEDED_LIBS" != "$EXPECTED_LIBS" ]]; then
    echo "error: unexpected dynamic library dependencies on ./pdxh:" >&2
    printf '%s\n' "$NEEDED_LIBS" >&2
    exit 1
fi

PKG_STEM="pdxh-${VERSION}-linux-x86_64"
TARBALL="${PKG_STEM}.tar.gz"
STAGE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-pkg.XXXXXXXX")"
cleanup() {
    rm -rf "$STAGE_TMP"
}
trap cleanup EXIT

BUNDLE_DIR="${STAGE_TMP}/${PKG_STEM}"
mkdir -p "${BUNDLE_DIR}" "${BUNDLE_DIR}/docs"
chmod 0755 "${BUNDLE_DIR}" "${BUNDLE_DIR}/docs"
install -m 0755 "${ROOT_DIR}/pdxh" "${BUNDLE_DIR}/pdxh"
install -m 0644 "${ROOT_DIR}/LICENSE" "${BUNDLE_DIR}/LICENSE"
install -m 0644 "${ROOT_DIR}/THIRD-PARTY-NOTICES.md" "${BUNDLE_DIR}/THIRD-PARTY-NOTICES.md"
install -m 0644 "${ROOT_DIR}/README.md" "${BUNDLE_DIR}/README.md"
for md in "${ROOT_DIR}"/docs/*.md; do
    install -m 0644 "$md" "${BUNDLE_DIR}/docs/$(basename "$md")"
done
cp -R "${ROOT_DIR}/templates" "${BUNDLE_DIR}/templates"
find "${BUNDLE_DIR}/templates" -type d -exec chmod 0755 {} +
find "${BUNDLE_DIR}/templates" -type f -exec chmod 0644 {} +

mkdir -p "$OUT_DIR"
OUT_ABS="$(cd "$OUT_DIR" && pwd)"
LC_ALL=C tar --owner=0 --group=0 --numeric-owner -C "$STAGE_TMP" -czf "${OUT_ABS}/${TARBALL}" "$PKG_STEM"

(
    cd "$OUT_ABS"
    if [[ -f SHA256SUMS.txt ]]; then
        grep -v -E "[ *]${TARBALL}\$" SHA256SUMS.txt > SHA256SUMS.txt.tmp || true
        mv -f SHA256SUMS.txt.tmp SHA256SUMS.txt
    fi
    sha256sum "$TARBALL" >> SHA256SUMS.txt
    LC_ALL=C sort -u -k2,2 SHA256SUMS.txt -o SHA256SUMS.txt
)

echo "==> Packaged: ${OUT_ABS}/${TARBALL}"
cat "${OUT_ABS}/SHA256SUMS.txt"
