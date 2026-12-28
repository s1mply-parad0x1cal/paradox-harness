#!/usr/bin/env bash
set -euo pipefail

VERSION="latest"
DEFAULT_PREFIX="${HOME}/.local/bin"
PREFIX="$DEFAULT_PREFIX"
CUSTOM_PREFIX=0
DATA_DIR=""
FROM_DIST=""
UNINSTALL=0
REPO="${PDXH_GITHUB_REPO:-s1mply-parad0x1cal/paradox-harness}"

usage() {
    cat <<'EOF'
Usage: scripts/install.sh [OPTIONS]

Verified binary installer and in-place upgrader for paradox-harness (pdxh)
on Linux x86-64. Re-running install.sh atomically upgrades the installed
binary in place; existing workspace .pdxh/ledger.db SQLite schemas migrate
automatically when opened by the new release.

Options:
  --version <vX.Y.Z|latest>  Release tag to install (default: latest)
  --prefix <dir>             Binary install directory (default: ~/.local/bin)
  --data-dir <dir>           Starter templates & notices dir
                             (default: ${XDG_DATA_HOME:-~/.local/share}/pdxh,
                             or <prefix>/share/pdxh when --prefix is custom)
  --from-dist <dir>          Install from a local dist/ directory containing
                             pdxh-*-linux-x86_64.tar.gz and SHA256SUMS.txt
  --repo <owner/name>        GitHub repository slug for network downloads
  --uninstall                Remove installed pdxh binary and template data dir
  -h, --help                 Show this help text

Note: install.sh never edits ~/.bashrc, ~/.zshrc, or shell profile files.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "error: --version requires a value" >&2; exit 2; }
            VERSION="$2"
            shift 2
            ;;
        --prefix)
            [[ $# -ge 2 ]] || { echo "error: --prefix requires a path" >&2; exit 2; }
            PREFIX="$2"
            CUSTOM_PREFIX=1
            shift 2
            ;;
        --data-dir)
            [[ $# -ge 2 ]] || { echo "error: --data-dir requires a path" >&2; exit 2; }
            DATA_DIR="$2"
            shift 2
            ;;
        --from-dist)
            [[ $# -ge 2 ]] || { echo "error: --from-dist requires a directory" >&2; exit 2; }
            FROM_DIST="$2"
            shift 2
            ;;
        --repo)
            [[ $# -ge 2 ]] || { echo "error: --repo requires owner/name" >&2; exit 2; }
            REPO="$2"
            shift 2
            ;;
        --uninstall)
            UNINSTALL=1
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

if [[ -z "$DATA_DIR" ]]; then
    if [[ "$CUSTOM_PREFIX" -eq 0 ]]; then
        DATA_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/pdxh"
    elif [[ "$PREFIX" == */bin ]]; then
        DATA_DIR="$(dirname "$PREFIX")/share/pdxh"
    else
        DATA_DIR="${PREFIX}/share/pdxh"
    fi
fi

if [[ "$UNINSTALL" -eq 1 ]]; then
    REMOVED=0
    if [[ -f "${PREFIX}/pdxh" ]]; then
        rm -f "${PREFIX}/pdxh"
        echo "Removed binary: ${PREFIX}/pdxh"
        REMOVED=1
    fi
    if [[ -d "$DATA_DIR" ]]; then
        rm -rf "$DATA_DIR"
        echo "Removed starter templates: ${DATA_DIR}"
        REMOVED=1
    fi
    if [[ "$CUSTOM_PREFIX" -eq 1 && -d "${PREFIX}/share" ]]; then
        rmdir "${PREFIX}/share" 2>/dev/null || true
    fi
    if [[ "$REMOVED" -eq 0 ]]; then
        echo "Nothing to uninstall under ${PREFIX} or ${DATA_DIR}."
    fi
    exit 0
fi

OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"
if [[ "$OS_NAME" != "Linux" || "$ARCH_NAME" != "x86_64" ]]; then
    echo "error: prebuilt pdxh binaries require Linux x86_64 (detected ${OS_NAME}/${ARCH_NAME})" >&2
    exit 1
fi

if ! command -v sha256sum >/dev/null 2>&1; then
    echo "error: sha256sum is required to verify release integrity before extraction" >&2
    exit 1
fi

WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-install.XXXXXXXX")"
cleanup() {
    rm -rf "$WORK_TMP"
}
trap cleanup EXIT

TARBALL=""
if [[ -n "$FROM_DIST" ]]; then
    if [[ ! -d "$FROM_DIST" || ! -f "${FROM_DIST}/SHA256SUMS.txt" ]]; then
        echo "error: --from-dist '${FROM_DIST}' must contain SHA256SUMS.txt and a release tarball" >&2
        exit 1
    fi
    cp "${FROM_DIST}/SHA256SUMS.txt" "${WORK_TMP}/SHA256SUMS.txt"
    if [[ "$VERSION" == "latest" ]]; then
        CANDIDATE="$(awk '/pdxh-.*-linux-x86_64\.tar\.gz$/ { sub(/^\*/, "", $2); print $2 }' "${WORK_TMP}/SHA256SUMS.txt" | tail -n 1)"
        if [[ -z "$CANDIDATE" ]]; then
            echo "error: no linux-x86_64 tarball entry found in ${FROM_DIST}/SHA256SUMS.txt" >&2
            exit 1
        fi
        TARBALL="$CANDIDATE"
    else
        [[ "$VERSION" == v* ]] || VERSION="v${VERSION}"
        TARBALL="pdxh-${VERSION}-linux-x86_64.tar.gz"
    fi
    if [[ ! -f "${FROM_DIST}/${TARBALL}" ]]; then
        echo "error: release archive not found: ${FROM_DIST}/${TARBALL}" >&2
        exit 1
    fi
    cp "${FROM_DIST}/${TARBALL}" "${WORK_TMP}/${TARBALL}"
else
    if ! command -v curl >/dev/null 2>&1; then
        echo "error: curl is required to download releases" >&2
        exit 1
    fi
    if [[ "$VERSION" == "latest" ]]; then
        API_URL="https://api.github.com/repos/${REPO}/releases/latest"
        TAG="$(curl -fsSL "$API_URL" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
        if [[ -z "$TAG" ]]; then
            echo "error: unable to resolve latest release tag from ${API_URL}" >&2
            exit 1
        fi
        VERSION="$TAG"
    else
        [[ "$VERSION" == v* ]] || VERSION="v${VERSION}"
    fi
    TARBALL="pdxh-${VERSION}-linux-x86_64.tar.gz"
    BASE_URL="${PDXH_RELEASE_BASE_URL:-https://github.com/${REPO}/releases/download/${VERSION}}"
    echo "Downloading ${TARBALL} and SHA256SUMS.txt from ${BASE_URL}..."
    curl -fL --retry 3 --connect-timeout 15 -o "${WORK_TMP}/SHA256SUMS.txt" "${BASE_URL}/SHA256SUMS.txt"
    curl -fL --retry 3 --connect-timeout 15 -o "${WORK_TMP}/${TARBALL}" "${BASE_URL}/${TARBALL}"
fi

echo "Verifying SHA-256 checksum prior to extraction..."
(
    cd "$WORK_TMP"
    MATCH_LINE="$(awk -v f="$TARBALL" '$2 == f || $2 == ("*" f) { print $0; exit }' SHA256SUMS.txt)"
    if [[ -z "$MATCH_LINE" ]]; then
        echo "error: ${TARBALL} missing from SHA256SUMS.txt" >&2
        exit 1
    fi
    printf '%s\n' "$MATCH_LINE" | sha256sum -c -
)

UNPACK_DIR="${WORK_TMP}/unpack"
mkdir -p "$UNPACK_DIR"
tar -xzf "${WORK_TMP}/${TARBALL}" -C "$UNPACK_DIR"

STEM="${TARBALL%.tar.gz}"
BUNDLE_DIR="${UNPACK_DIR}/${STEM}"
if [[ ! -x "${BUNDLE_DIR}/pdxh" ]]; then
    echo "error: extracted archive did not contain executable ${STEM}/pdxh" >&2
    exit 1
fi

mkdir -p "$PREFIX"
PREFIX_ABS="$(cd "$PREFIX" && pwd)"
TMP_BIN="${PREFIX_ABS}/.pdxh.install.$$"
install -m 0755 "${BUNDLE_DIR}/pdxh" "$TMP_BIN"
mv -f "$TMP_BIN" "${PREFIX_ABS}/pdxh"

mkdir -p "$DATA_DIR"
DATA_ABS="$(cd "$DATA_DIR" && pwd)"
for doc in LICENSE THIRD-PARTY-NOTICES.md README.md; do
    if [[ -f "${BUNDLE_DIR}/${doc}" ]]; then
        install -m 0644 "${BUNDLE_DIR}/${doc}" "${DATA_ABS}/${doc}"
    fi
done
if [[ -d "${BUNDLE_DIR}/docs" ]]; then
    rm -rf "${DATA_ABS}/docs.tmp.$$"
    mkdir -p "${DATA_ABS}/docs.tmp.$$"
    for md in "${BUNDLE_DIR}"/docs/*.md; do
        [[ -f "$md" ]] && install -m 0644 "$md" "${DATA_ABS}/docs.tmp.$$/$(basename "$md")"
    done
    chmod 0755 "${DATA_ABS}/docs.tmp.$$"
    rm -rf "${DATA_ABS}/docs"
    mv -f "${DATA_ABS}/docs.tmp.$$" "${DATA_ABS}/docs"
fi
if [[ -d "${BUNDLE_DIR}/templates" ]]; then
    rm -rf "${DATA_ABS}/templates.tmp.$$"
    cp -R "${BUNDLE_DIR}/templates" "${DATA_ABS}/templates.tmp.$$"
    find "${DATA_ABS}/templates.tmp.$$" -type d -exec chmod 0755 {} +
    find "${DATA_ABS}/templates.tmp.$$" -type f -exec chmod 0644 {} +
    rm -rf "${DATA_ABS}/templates"
    mv -f "${DATA_ABS}/templates.tmp.$$" "${DATA_ABS}/templates"
fi

echo "Installed pdxh -> ${PREFIX_ABS}/pdxh"
echo "Installed starter templates & notices -> ${DATA_ABS}"
echo "Upgrade note: re-run install.sh at any time for an atomic in-place upgrade; existing .pdxh/ledger.db workspaces migrate automatically."

case ":${PATH}:" in
    *":${PREFIX_ABS}:"*|*":${PREFIX}:"*) ;;
    *)
        echo "PATH hint: export PATH=\"${PREFIX_ABS}:\$PATH\""
        ;;
esac

echo "Running pdxh doctor..."
"${PREFIX_ABS}/pdxh" doctor
