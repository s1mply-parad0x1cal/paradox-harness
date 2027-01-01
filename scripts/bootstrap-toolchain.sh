#!/usr/bin/env bash
set -euo pipefail

BLOOD_VERSION="0.0.29"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="${ROOT_DIR}/.toolchain"

usage() {
    cat <<'EOF'
Usage: scripts/bootstrap-toolchain.sh [--version VERSION] [--dest DIR]

Downloads and SHA-256-verifies the pinned Blood pre-alpha compiler archive
from official GitHub Releases into .toolchain/. Existing caches are preserved.

Options:
  --version VERSION  Blood release version without leading 'v' (default: 0.0.29)
  --dest DIR         Destination directory (default: <repo>/.toolchain)
  -h, --help         Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "error: --version requires a value" >&2; exit 2; }
            BLOOD_VERSION="$2"
            shift 2
            ;;
        --dest)
            [[ $# -ge 2 ]] || { echo "error: --dest requires a path" >&2; exit 2; }
            DEST_DIR="$2"
            shift 2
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

if [[ ! "$BLOOD_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "error: invalid Blood version '$BLOOD_VERSION' (expected X.Y.Z)" >&2
    exit 2
fi

OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"
case "${OS_NAME}:${ARCH_NAME}" in
    Linux:x86_64) PLATFORM="linux-x86_64" ;;
    Linux:aarch64|Linux:arm64) PLATFORM="linux-arm64" ;;
    Darwin:arm64|Darwin:aarch64) PLATFORM="macos-arm64" ;;
    *)
        echo "error: unsupported host platform ${OS_NAME}/${ARCH_NAME}" >&2
        exit 1
        ;;
esac

ARCHIVE="blood-${BLOOD_VERSION}-${PLATFORM}.tar.gz"
BASE_URL="https://github.com/anomalyco/blood/releases/download/v${BLOOD_VERSION}"

pinned_sha256() {
    case "${1}:${2}" in
        0.0.29:linux-x86_64) printf '%s\n' "9b79537d6096747979ea1d63d92a14aacd4a041ab8e1b4c6e8e74329ab421083" ;;
        0.0.29:linux-arm64)  printf '%s\n' "7d89c373b932ae318c022644e7101fa9a2cd792ff293e76012c19abcc5b51025" ;;
        0.0.29:macos-arm64)  printf '%s\n' "f9d08c66232ecf20ac9b57653e9556fd1f21e956e72cae2ba7cf829e303e7e86" ;;
        0.0.28:linux-x86_64) printf '%s\n' "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b" ;;
        0.0.28:linux-arm64)  printf '%s\n' "657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce" ;;
        0.0.28:macos-arm64)  printf '%s\n' "67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1" ;;
        0.0.26:linux-x86_64) printf '%s\n' "48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6" ;;
        0.0.26:linux-arm64)  printf '%s\n' "5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870" ;;
        0.0.26:macos-arm64)  printf '%s\n' "d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028" ;;
        0.0.25:linux-x86_64) printf '%s\n' "0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84" ;;
        0.0.25:linux-arm64)  printf '%s\n' "68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249" ;;
        0.0.25:macos-arm64)  printf '%s\n' "d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566" ;;
        0.0.24:linux-x86_64) printf '%s\n' "e17a873659d8efbc8b772a50fdfda5d4caa34918f03d69b7bbc519028aceda94" ;;
        0.0.24:linux-arm64)  printf '%s\n' "668b100fa33ad18a6ecd06977bf758c0c24eccdcdf2ea8f813d37d83c7f483d9" ;;
        0.0.24:macos-arm64)  printf '%s\n' "092cfc0b1a1b47b59e237d0ccf419a0c39ccc57e2f88b348fea947490574fac7" ;;
        0.0.23:linux-x86_64) printf '%s\n' "22bc7b4896607dfc0d69dab91db54416b94367b81646e77d12054f682866ec9a" ;;
        0.0.23:linux-arm64)  printf '%s\n' "d91624e00ac7560d213b17b6e0e44bd147710971a15a4fbd6985bf6efb506d7e" ;;
        0.0.23:macos-arm64)  printf '%s\n' "f211878a859e2c230a952092a10b07979783afc18d68ab321f4ea927c3e34355" ;;
        0.0.22:linux-x86_64) printf '%s\n' "f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b" ;;
        0.0.22:linux-arm64)  printf '%s\n' "2a40114ff137097ea3910351f8859762712af567d5d4387ccf92ed15071da468" ;;
        0.0.22:macos-arm64)  printf '%s\n' "c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4" ;;
        *) printf '%s\n' "" ;;
    esac
}

verify_sha256() {
    local dir="$1"
    local file="$2"
    local expected="$3"
    local actual=""
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "${dir}/${file}" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        actual="$(shasum -a 256 "${dir}/${file}" | awk '{print $1}')"
    else
        echo "error: neither sha256sum nor shasum is installed" >&2
        exit 1
    fi
    if [[ "$actual" != "$expected" ]]; then
        echo "error: SHA-256 mismatch for ${file}" >&2
        echo "  expected: ${expected}" >&2
        echo "  actual:   ${actual}" >&2
        exit 1
    fi
}

WORK_TMP="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-blood-bootstrap.XXXXXXXX")"
cleanup() {
    rm -rf "$WORK_TMP"
}
trap cleanup EXIT

echo "Fetching Blood v${BLOOD_VERSION} (${PLATFORM}) checksums and archive..."
curl -fL --retry 3 --connect-timeout 15 -o "${WORK_TMP}/SHA256SUMS.txt" "${BASE_URL}/SHA256SUMS.txt"
EXPECTED_SHA="$(awk -v f="$ARCHIVE" '$2 == f || $2 == ("*" f) { print $1; exit }' "${WORK_TMP}/SHA256SUMS.txt")"
if [[ -z "$EXPECTED_SHA" ]]; then
    echo "error: ${ARCHIVE} not found in ${BASE_URL}/SHA256SUMS.txt" >&2
    exit 1
fi

PINNED_SHA="$(pinned_sha256 "$BLOOD_VERSION" "$PLATFORM")"
if [[ -n "$PINNED_SHA" && "$EXPECTED_SHA" != "$PINNED_SHA" ]]; then
    echo "error: upstream SHA256SUMS.txt does not match pinned digest for ${ARCHIVE}" >&2
    exit 1
fi

curl -fL --retry 3 --connect-timeout 15 -o "${WORK_TMP}/${ARCHIVE}" "${BASE_URL}/${ARCHIVE}"
verify_sha256 "$WORK_TMP" "$ARCHIVE" "$EXPECTED_SHA"
echo "Verified SHA-256: ${EXPECTED_SHA}  ${ARCHIVE}"

UNPACK_DIR="${WORK_TMP}/unpack"
mkdir -p "$UNPACK_DIR"
tar -xzf "${WORK_TMP}/${ARCHIVE}" -C "$UNPACK_DIR"

EXTRACTED_ROOT="$UNPACK_DIR"
if [[ ! -x "${EXTRACTED_ROOT}/blood" ]]; then
    CANDIDATE="$(find "$UNPACK_DIR" -maxdepth 2 -type f -name blood | head -n 1 || true)"
    if [[ -z "$CANDIDATE" ]]; then
        echo "error: extracted archive did not contain 'blood' binary" >&2
        exit 1
    fi
    EXTRACTED_ROOT="$(dirname "$CANDIDATE")"
fi

VER_OUT="$(cd "$EXTRACTED_ROOT" && NO_COLOR=1 ./blood --version)"
if [[ "$VER_OUT" != "blood ${BLOOD_VERSION}" && "$VER_OUT" != "blood ${BLOOD_VERSION} "* ]]; then
    echo "error: unexpected compiler version output: ${VER_OUT}" >&2
    exit 1
fi

if [[ ! -s "${EXTRACTED_ROOT}/std-store/sysroot.k2" ]]; then
    echo "error: missing Blood standard library store" >&2
    exit 1
fi

DEST_PARENT="$(dirname "$DEST_DIR")"
mkdir -p "$DEST_PARENT"
STAGE_DEST="${DEST_PARENT}/.toolchain.stage.$$"
OLD_DEST="${DEST_PARENT}/.toolchain.old.$$"
rm -rf "$STAGE_DEST" "$OLD_DEST"
mv "$EXTRACTED_ROOT" "$STAGE_DEST"
if [[ -e "$DEST_DIR" || -L "$DEST_DIR" ]]; then
    mv "$DEST_DIR" "$OLD_DEST"
fi
mv "$STAGE_DEST" "$DEST_DIR"
rm -rf "$OLD_DEST"

echo "Installed ${VER_OUT} -> ${DEST_DIR}"
