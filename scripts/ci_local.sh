#!/usr/bin/env bash
# Local GitHub Actions CI parity runner for paradox-harness (pdxh).
# Mirrors .github/workflows/ci.yml natively or inside an Ubuntu 24.04 container
# (default image: paradox-ci-noble:host).
set -euo pipefail
export LC_ALL=C

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="${PDXH_CI_IMAGE:-paradox-ci-noble:host}"

usage() {
    cat <<'EOF'
Usage: scripts/ci_local.sh [OPTIONS]

Run the exact .github/workflows/ci.yml verification sequence locally:
  1. Verify pinned Blood toolchain and pdxh version pins + provenance self-test
  2. blood pkg fetch --offline (falling back to online fetch if empty)
  3. BLOOD_CPU=generic blood check
  4. BLOOD_CPU=generic blood build -o ./pdxh
  5. blood test --engine native
  6. blood lint src tests
  7. Dynamic linkage audit (libc.so.6 + libm.so.6 only)
  8. Release packaging (--skip-checks) + install + pdxh --version / doctor / docs & template smoke

Options:
  --native               Run directly on the host toolchain (default)
  --docker               Run inside an Ubuntu 24.04 Docker container (paradox-ci-noble:host)
  --image NAME           Override Docker image for --docker (default: paradox-ci-noble:host)
  --toolchain-dir DIR    Explicit directory containing the pinned `blood` binary
  --skip-package         Skip step 8 (package-release.sh + install.sh smoke)
  --keep-work            Preserve temporary scratch directory on exit
  -h, --help             Show this help
EOF
}

use_docker=0
skip_package=0
keep_work=0
toolchain_dir=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --native)
            use_docker=0
            shift
            ;;
        --docker)
            use_docker=1
            shift
            ;;
        --image)
            IMAGE="${2:?missing value for --image}"
            shift 2
            ;;
        --toolchain-dir)
            toolchain_dir="${2:?missing value for --toolchain-dir}"
            shift 2
            ;;
        --skip-package)
            skip_package=1
            shift
            ;;
        --keep-work)
            keep_work=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

BLOOD_VERSION="$(awk -F'"' '/^[[:space:]]*toolchain:/ { print $2; exit }' "$REPO/package.blood")"
if [[ -z "$BLOOD_VERSION" ]]; then
    echo "error: could not parse pinned toolchain version from package.blood" >&2
    exit 1
fi

matches_blood_version() {
    local bin="$1"
    [[ -x "$bin" ]] || return 1
    local ver
    ver="$(NO_COLOR=1 "$bin" --version 2>/dev/null || true)"
    [[ "$ver" == "blood ${BLOOD_VERSION}" || "$ver" == "blood ${BLOOD_VERSION} "* ]]
}

resolve_toolchain_dir() {
    if [[ -n "$toolchain_dir" ]]; then
        local resolved
        resolved="$(realpath -e -- "$toolchain_dir")"
        if ! matches_blood_version "$resolved/blood"; then
            echo "error: $resolved/blood does not match pinned Blood $BLOOD_VERSION" >&2
            exit 1
        fi
        printf '%s\n' "$resolved"
        return 0
    fi
    if matches_blood_version "$REPO/.toolchain/blood"; then
        printf '%s\n' "$REPO/.toolchain"
        return 0
    fi
    # Support git worktrees reusing the primary checkout's .toolchain directory.
    local common_git common_root
    common_git="$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null || true)"
    if [[ -n "$common_git" ]]; then
        common_root="$(cd -- "$REPO/$common_git/.." 2>/dev/null && pwd || cd -- "$common_git/.." 2>/dev/null && pwd || true)"
        if [[ -n "$common_root" ]] && matches_blood_version "$common_root/.toolchain/blood"; then
            printf '%s\n' "$common_root/.toolchain"
            return 0
        fi
    fi
    local path_blood
    path_blood="$(command -v blood 2>/dev/null || true)"
    if [[ -n "$path_blood" ]] && matches_blood_version "$path_blood"; then
        dirname -- "$(realpath -e -- "$path_blood")"
        return 0
    fi
    return 1
}

work="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-local-ci.XXXXXXXX")"
cleanup() {
    if [[ "$keep_work" -eq 0 ]]; then
        rm -rf -- "$work"
    else
        echo "Preserved local CI work directory: $work"
    fi
}
trap cleanup EXIT

stage_clean_copy() {
    local dst="$1"
    mkdir -p "$dst"
    # Stage tracked + untracked source files without build/cache/toolchain clutter.
    tar -C "$REPO" \
        --exclude='.git' \
        --exclude='.toolchain' \
        --exclude='.blood' \
        --exclude='.pdxh' \
        --exclude='dist' \
        --exclude='./pdxh' \
        -cf - . | tar -C "$dst" -xf -
}

seed_pkg_cache() {
    local dst_cache="$1"
    local src_cache="${BLOOD_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/blood}"
    mkdir -p "$dst_cache/v1"
    if [[ -d "$src_cache/v1/pkgs" ]]; then
        cp -a "$src_cache/v1/pkgs" "$dst_cache/v1/pkgs"
    fi
}

run_ci_body() {
    local repo_dir="$1"
    local tc_dir="$2"
    local cache_dir="$3"
    local skip_pkg="$4"

    cd "$repo_dir"
    export PATH="${tc_dir}:${PATH}"
    export BLOOD_CC="${BLOOD_CC:-$(command -v clang)}"
    export BLOOD_CPU="generic"
    export BLOOD_CACHE_DIR="$cache_dir"
    unset XDG_CACHE_HOME || true

    echo "==> Toolchain: $(NO_COLOR=1 blood --version) | CC: $BLOOD_CC ($("$BLOOD_CC" --version | head -n 1))"
    echo "==> Verifying toolchain/version pins and provenance gate self-test"
    ./scripts/check-pins-and-provenance.sh --pins --self-test

    if ! blood pkg fetch --offline 2>/dev/null; then
        blood pkg fetch
        blood pkg fetch --offline
    fi

    echo "==> BLOOD_CPU=generic blood check"
    BLOOD_CPU=generic blood check

    echo "==> BLOOD_CPU=generic blood build -o ./pdxh"
    BLOOD_CPU=generic blood build -o ./pdxh

    echo "==> blood test --engine native"
    blood test --engine native

    echo "==> blood lint src tests"
    blood lint src tests

    echo "==> Auditing ELF dynamic dependencies (libc.so.6 + libm.so.6 only)"
    local needed expected
    needed="$(readelf -d ./pdxh | awk '/\(NEEDED\)/ { gsub(/\[|\]/, "", $NF); print $NF }' | LC_ALL=C sort)"
    expected="$(printf 'libc.so.6\nlibm.so.6')"
    if [[ "$needed" != "$expected" ]]; then
        echo "error: unexpected dynamic library dependencies on ./pdxh:" >&2
        printf '%s\n' "$needed" >&2
        exit 1
    fi

    if [[ "$skip_pkg" -eq 0 ]]; then
        echo "==> Smoke-testing release packaging, installer, and clean-account /prompts discovery"
        local dist_dir="$work/dist"
        local prefix_dir="$work/install-prefix"
        local clean_home="$work/clean-home"
        local clean_ws="$work/clean-ws"
        local sys_bin="$work/sys-bin"
        local sys_share="$work/sys-usr/share"
        ./scripts/package-release.sh --skip-checks --version ci-smoke --out-dir "$dist_dir"
        ./scripts/install.sh --from-dist "$dist_dir" --prefix "$prefix_dir/bin"
        "$prefix_dir/bin/pdxh" --version
        "$prefix_dir/bin/pdxh" doctor
        test -f "$prefix_dir/share/pdxh/docs/architecture.md"
        test -f "$prefix_dir/share/pdxh/docs/reference.md"
        test -f "$prefix_dir/share/pdxh/templates/prompts/review.md"
        test -f "$prefix_dir/share/pdxh/templates/prompts/commit-msg.md"
        test -f "$prefix_dir/share/pdxh/templates/prompts/audit.md"

        mkdir -p "$clean_home" "$clean_ws" "$sys_bin" "$sys_share/pdxh"
        local prompts_prefix
        prompts_prefix="$(cd "$clean_ws" && printf '/prompts\n/quit\n' | env -i PATH="/usr/bin:/bin" HOME="$clean_home" "$prefix_dir/bin/pdxh" --plain chat local-offline)"
        grep -Fq '/review [system]' <<<"$prompts_prefix"
        grep -Fq '/commit-msg [system]' <<<"$prompts_prefix"
        grep -Fq '/audit [system]' <<<"$prompts_prefix"
        test ! -e "$clean_home/.local/share/pdxh"

        install -m 0755 "$prefix_dir/bin/pdxh" "$sys_bin/pdxh"
        cp -R "$prefix_dir/share/pdxh/templates" "$sys_share/pdxh/templates"
        local prompts_sys
        prompts_sys="$(cd "$clean_ws" && printf '/prompts\n/quit\n' | env -i PATH="/usr/bin:/bin" HOME="$clean_home" XDG_DATA_DIRS="$sys_share" "$sys_bin/pdxh" --plain chat local-offline)"
        grep -Fq '/review [system]' <<<"$prompts_sys"
        grep -Fq '/commit-msg [system]' <<<"$prompts_sys"
        grep -Fq '/audit [system]' <<<"$prompts_sys"
    fi
}

resolved_tc=""
if ! resolved_tc="$(resolve_toolchain_dir)"; then
    echo "==> Bootstrapping pinned Blood $BLOOD_VERSION into $work/toolchain"
    "$REPO/scripts/bootstrap-toolchain.sh" --version "$BLOOD_VERSION" --dest "$work/toolchain"
    resolved_tc="$work/toolchain"
fi

if [[ "$use_docker" -eq 0 ]]; then
    echo "=== [native] paradox-harness Local CI ==="
    stage_clean_copy "$work/repo"
    cp -a "$resolved_tc" "$work/repo/.toolchain"
    # Reuse host Blood cache directly for fast native incremental checks.
    host_cache="${BLOOD_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/blood}"
    run_ci_body "$work/repo" "$work/repo/.toolchain" "$host_cache" "$skip_package"
    echo "=== [native] paradox-harness Local CI PASSED ==="
else
    command -v docker >/dev/null 2>&1 || { echo "error: docker not found in PATH" >&2; exit 127; }
    if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
        echo "error: Docker image '$IMAGE' not found. Build it from paradox-engine with:" >&2
        echo "  tools/ci/run_local_ci.sh --build-images host" >&2
        exit 1
    fi
    echo "=== [docker:$IMAGE] paradox-harness Ubuntu 24.04 CI Parity ==="
    stage_clean_copy "$work/repo"
    cp -a "$resolved_tc" "$work/repo/.toolchain"
    # Copy only pure source packages (never host clang-compiled objs) into container cache.
    seed_pkg_cache "$work/blood-cache"
    # Verify cache completeness against package.lock before disabling container networking.
    net_flag="--network bridge"
    if (
        cd "$work/repo"
        export PATH="$work/repo/.toolchain:$PATH"
        export BLOOD_CACHE_DIR="$work/blood-cache"
        unset XDG_CACHE_HOME || true
        blood pkg fetch --offline >/dev/null 2>&1
    ); then
        net_flag="--network none"
    fi
    # Unconfined seccomp/apparmor/systempaths + tmpfs /tmp lets unprivileged
    # pdxh __sandbox_init create nested user/mount/pid/overlay namespaces and
    # mount /proc without --privileged.
    # shellcheck disable=SC2086
    docker run --rm --platform linux/amd64 $net_flag \
        --user "$(id -u):$(id -g)" \
        --tmpfs /tmp:rw,exec,nosuid,nodev,mode=1777 \
        --security-opt seccomp=unconfined \
        --security-opt apparmor=unconfined \
        --security-opt systempaths=unconfined \
        --env "BLOOD_VERSION=$BLOOD_VERSION" \
        --env "SKIP_PACKAGE=$skip_package" \
        --env "HOME=/work/home" \
        --env "TMPDIR=/tmp" \
        --mount "type=bind,src=$work,dst=/work" \
        --workdir /work/repo \
        "$IMAGE" \
        /bin/bash -euo pipefail -c '
            mkdir -p /work/home
            export PATH="/work/repo/.toolchain:$PATH"
            export BLOOD_CC="$(command -v clang)"
            export BLOOD_CPU="generic"
            export BLOOD_CACHE_DIR="/work/blood-cache"
            unset XDG_CACHE_HOME || true

            echo "==> Container OS: $(. /etc/os-release && echo "$PRETTY_NAME") | glibc: $(ldd --version | head -n 1)"
            echo "==> Toolchain: $(NO_COLOR=1 blood --version) | CC: $(clang --version | head -n 1)"
            echo "==> Verifying toolchain/version pins and provenance gate self-test"
            ./scripts/check-pins-and-provenance.sh --pins --self-test

            if ! blood pkg fetch --offline 2>/dev/null; then
                blood pkg fetch
                blood pkg fetch --offline
            fi

            echo "==> BLOOD_CPU=generic blood check"
            BLOOD_CPU=generic blood check

            echo "==> BLOOD_CPU=generic blood build -o ./pdxh"
            BLOOD_CPU=generic blood build -o ./pdxh

            echo "==> blood test --engine native"
            blood test --engine native

            echo "==> blood lint src tests"
            blood lint src tests

            echo "==> Auditing ELF dynamic dependencies (libc.so.6 + libm.so.6 only)"
            needed="$(readelf -d ./pdxh | awk "/\\(NEEDED\\)/ { gsub(/\\[|\\]/, \"\", \$NF); print \$NF }" | LC_ALL=C sort)"
            expected="$(printf "libc.so.6\nlibm.so.6")"
            if [[ "$needed" != "$expected" ]]; then
                echo "error: unexpected dynamic library dependencies on ./pdxh:" >&2
                printf "%s\n" "$needed" >&2
                exit 1
            fi

            if [[ "$SKIP_PACKAGE" -eq 0 ]]; then
                echo "==> Smoke-testing release packaging, installer, and clean-account /prompts discovery"
                ./scripts/package-release.sh --skip-checks --version ci-smoke --out-dir /work/dist
                ./scripts/install.sh --from-dist /work/dist --prefix /work/install-prefix/bin
                /work/install-prefix/bin/pdxh --version
                /work/install-prefix/bin/pdxh doctor
                test -f /work/install-prefix/share/pdxh/docs/architecture.md
                test -f /work/install-prefix/share/pdxh/docs/reference.md
                test -f /work/install-prefix/share/pdxh/templates/prompts/review.md
                test -f /work/install-prefix/share/pdxh/templates/prompts/commit-msg.md
                test -f /work/install-prefix/share/pdxh/templates/prompts/audit.md

                mkdir -p /work/clean-home /work/clean-ws /work/sys-bin /work/sys-usr/share/pdxh
                prompts_prefix="$(cd /work/clean-ws && printf "/prompts\n/quit\n" | env -i PATH="/usr/bin:/bin" HOME="/work/clean-home" /work/install-prefix/bin/pdxh --plain chat local-offline)"
                grep -Fq "/review [system]" <<<"$prompts_prefix"
                grep -Fq "/commit-msg [system]" <<<"$prompts_prefix"
                grep -Fq "/audit [system]" <<<"$prompts_prefix"
                test ! -e /work/clean-home/.local/share/pdxh

                install -m 0755 /work/install-prefix/bin/pdxh /work/sys-bin/pdxh
                cp -R /work/install-prefix/share/pdxh/templates /work/sys-usr/share/pdxh/templates
                prompts_sys="$(cd /work/clean-ws && printf "/prompts\n/quit\n" | env -i PATH="/usr/bin:/bin" HOME="/work/clean-home" XDG_DATA_DIRS="/work/sys-usr/share" /work/sys-bin/pdxh --plain chat local-offline)"
                grep -Fq "/review [system]" <<<"$prompts_sys"
                grep -Fq "/commit-msg [system]" <<<"$prompts_sys"
                grep -Fq "/audit [system]" <<<"$prompts_sys"
            fi
        '
    echo "=== [docker:$IMAGE] paradox-harness Ubuntu 24.04 CI Parity PASSED ==="
fi
