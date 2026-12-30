#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
export GIT_NO_REPLACE_OBJECTS=1

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFIER="$REPO_DIR/pdxh"
ATTESTATION=""
RUN_PINS=0
RUN_PROV=0
RUN_SELFTEST=0
BASE_SHA=""
HEAD_SHA="HEAD"

usage() {
    cat <<'EOF'
Usage: scripts/check-pins-and-provenance.sh [OPTIONS]

Enforces Blood toolchain / pdxh version synchronization and Hybrid AI-only
commit provenance + test-delta invariants.

Options:
  --pins                 Verify Blood (0.0.28) and pdxh (1.1.0) version pins
                         across manifest, source, scripts, packaging, and CI
  --provenance           Validate Hybrid AI-only commit trailers and test-delta
                         rules for a PR or squash (pdxh requires one direct commit)
  --base <sha>           Base commit/ref for --provenance
  --head <sha>           Head commit/ref for --provenance (default: HEAD)
  --attestation <path>   Verify a detached manifest for a single non-merge commit
  --repo-dir <dir>       Repository root override (default: parent of scripts/)
  --self-test            Run offline self-test suite in a temporary repository
  -h, --help             Show this help text
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --pins)
            RUN_PINS=1
            shift
            ;;
        --provenance)
            RUN_PROV=1
            shift
            ;;
        --base)
            [[ $# -ge 2 ]] || { echo "error: --base requires a commit or ref" >&2; exit 2; }
            BASE_SHA="$2"
            shift 2
            ;;
        --head)
            [[ $# -ge 2 ]] || { echo "error: --head requires a commit or ref" >&2; exit 2; }
            HEAD_SHA="$2"
            shift 2
            ;;
        --attestation)
            [[ $# -ge 2 && -n "$2" && -z "$ATTESTATION" ]] || { echo "error: expected one manifest path" >&2; exit 2; }
            ATTESTATION="$2"
            shift 2
            ;;
        --repo-dir)
            [[ $# -ge 2 ]] || { echo "error: --repo-dir requires a directory" >&2; exit 2; }
            REPO_DIR="$2"
            shift 2
            ;;
        --self-test)
            RUN_SELFTEST=1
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

if [[ -n "$ATTESTATION" && "$RUN_PROV" -ne 1 ]]; then
    echo "error: --attestation requires --provenance" >&2
    exit 2
fi

if [[ "$RUN_PINS" -eq 0 && "$RUN_PROV" -eq 0 && "$RUN_SELFTEST" -eq 0 ]]; then
    usage >&2
    exit 2
fi

check_pins() {
    local root="$1"
    local pkg="${root}/package.blood"
    [[ -f "$pkg" ]] || { echo "pin error: missing ${pkg}" >&2; return 1; }

    local ver tc
    ver="$(awk -F'"' '/^[[:space:]]*version:[[:space:]]*"/ { print $2; exit }' "$pkg")"
    tc="$(awk -F'"' '/^[[:space:]]*toolchain:[[:space:]]*"/ { print $2; exit }' "$pkg")"
    if [[ -z "$ver" || -z "$tc" ]]; then
        echo "pin error: failed to parse version/toolchain from package.blood" >&2
        return 1
    fi

    local errs=0
    fail_pin() {
        echo "pin error: $1" >&2
        errs=$((errs + 1))
    }

    local main_ver
    main_ver="$(awk -F'"' '/^pub const VERSION: str = "/ { print $2; exit }' "${root}/src/main.blood" 2>/dev/null || true)"
    [[ "$main_ver" == "$ver" ]] || fail_pin "src/main.blood VERSION='${main_ver}' != package.blood '${ver}'"
    grep -Fq "pdxh \$VERSION (Blood ${tc})" "${root}/src/main.blood" || fail_pin "src/main.blood --version string missing '(Blood ${tc})'"

    grep -Fq "pdxh \$VERSION (Blood ${tc})" "${root}/src/main_tests.blood" || fail_pin "src/main_tests.blood missing '(Blood ${tc})'"

    local boot_tc
    boot_tc="$(awk -F'"' '/^BLOOD_VERSION="/ { print $2; exit }' "${root}/scripts/bootstrap-toolchain.sh" 2>/dev/null || true)"
    [[ "$boot_tc" == "$tc" ]] || fail_pin "scripts/bootstrap-toolchain.sh BLOOD_VERSION='${boot_tc}' != '${tc}'"
    grep -Fq "${tc}:linux-x86_64)" "${root}/scripts/bootstrap-toolchain.sh" || fail_pin "scripts/bootstrap-toolchain.sh missing pinned SHA-256 case for ${tc}:linux-x86_64"

    local ci_tc
    ci_tc="$(awk -F'"' '/^[[:space:]]*BLOOD_VERSION:[[:space:]]*"/ { print $2; exit }' "${root}/.github/workflows/ci.yml" 2>/dev/null || true)"
    [[ "$ci_tc" == "$tc" ]] || fail_pin ".github/workflows/ci.yml BLOOD_VERSION='${ci_tc}' != '${tc}'"

    local rel_tc
    rel_tc="$(awk -F'"' '/^[[:space:]]*BLOOD_VERSION:[[:space:]]*"/ { print $2; exit }' "${root}/.github/workflows/release.yml" 2>/dev/null || true)"
    [[ "$rel_tc" == "$tc" ]] || fail_pin ".github/workflows/release.yml BLOOD_VERSION='${rel_tc}' != '${tc}'"

    local pkgver
    pkgver="$(awk -F= '/^pkgver=/ { print $2; exit }' "${root}/packaging/arch/PKGBUILD" 2>/dev/null || true)"
    [[ "$pkgver" == "$ver" ]] || fail_pin "packaging/arch/PKGBUILD pkgver='${pkgver}' != '${ver}'"

    grep -Fq "placeholder: \"pdxh ${ver} (Blood ${tc})\"" "${root}/.github/ISSUE_TEMPLATE/bug_report.yml" || \
        fail_pin ".github/ISSUE_TEMPLATE/bug_report.yml placeholder does not match 'pdxh ${ver} (Blood ${tc})'"

    local bf ns_count
    local search_dirs=()
    [[ -d "${root}/src" ]] && search_dirs+=("${root}/src")
    [[ -d "${root}/tests" ]] && search_dirs+=("${root}/tests")
    if [[ "${#search_dirs[@]}" -gt 0 ]]; then
        # The sandbox has no /dev/fd for process substitution. Propagate
        # namespace failures from the pipeline as well as find/sort errors.
        find "${search_dirs[@]}" -type f -name '*.blood' -print0 | sort -z | (
            while IFS= read -r -d '' bf; do
                ns_count="$(grep -Ec '^[[:space:]]*namespace[[:space:]]+[A-Za-z0-9_.]+([[:space:]]|$)' "$bf" || true)"
                if [[ "$ns_count" != 1 ]]; then
                    fail_pin "${bf#"${root}/"} declares ${ns_count} namespace block(s) (expected exactly 1)"
                fi
            done
            (( errs == 0 ))
        ) || return 1
    fi

    if [[ "$errs" -gt 0 ]]; then
        return 1
    fi
    echo "ok: pins synchronized (pdxh ${ver}, Blood ${tc})"
}

extract_trailer() {
    local msg="$1"
    local key="$2"
    printf '%s\n' "$msg" | awk -v k="${key}:" '
        index($0, k) == 1 {
            val = substr($0, length(k) + 1)
            sub(/^[[:space:]]+/, "", val)
            sub(/[[:space:]]+$/, "", val)
            if (val != "") last = val
        }
        END { printf "%s", last }
    '
}

# The binary belongs to this checkout, even when testing another Git repository.
verify_manifest() (
    local root="$1" sha="$2" digest="$3" file="$4" parent actual
    shift 4
    local path="attestations/$digest.json"
    parent="$(git -C "$root" rev-parse --verify "$sha^")" || return 1
    if [[ -z "$file" ]]; then
        local size temporary
        size="$(git -C "$root" cat-file -s "$sha:$path")" || return 1
        [[ "$size" =~ ^[0-9]+$ ]] && (( size > 0 && size <= 4194304 )) || return 1
        temporary="$(mktemp "${TMPDIR:-/tmp}/pdxh-manifest.XXXXXXXX")" || return 1
        trap 'rm -f -- "$temporary"' EXIT
        file="$temporary"
        git -C "$root" cat-file blob "$sha:$path" > "$file" || return 1
    fi
    if [[ "$file" != /* ]]; then
        while [[ "$file" = ./* ]]; do file="${file#./}"; done
        [[ -n "$file" && "$file" != /* ]] || return 1
        file="$PWD/$file"
    fi
    actual="$(cd -- "$root" && "$VERIFIER" attest-pr --verify "$file" --base "$parent" --head "$sha" "$@")" || return 1
    [[ "$actual" == "Attestation-Digest: $digest" ]]
)

# One unambiguous trailer per commit. Only the pdxh harness must supply
# evidence automatically. Other harnesses may opt in with --attestation.
check_attestation() {
    local root="$1" sha="$2" harness="$3" trailers="$4" file="$5" digest
    local entries=()
    mapfile -t entries < <(printf '%s\n' "$trailers" | grep -i '^Attestation-Digest:' || true)
    if [[ "${#entries[@]}" -eq 0 && "${harness%%/*}" != pdxh && -z "$file" ]]; then return 0; fi
    if [[ "${#entries[@]}" -ne 1 || ! "${entries[0]}" =~ ^Attestation-Digest:\ (b3-[0-9a-f]{48,64})$ ]]; then
        echo "provenance error (${sha:0:12}): expected one valid Attestation-Digest: b3-<hex> trailer" >&2
        return 1
    fi
    digest="${BASH_REMATCH[1]}"
    if [[ "${harness%%/*}" == pdxh || -n "$file" ]]; then
        if ! verify_manifest "$root" "$sha" "$digest" "$file" \
            --require-check 'bash scripts/check-pins-and-provenance.sh --pins'; then
            echo "provenance error (${sha:0:12}): missing or invalid manifest, commit range, digest or required check" >&2
            return 1
        fi
    fi
}

check_provenance() {
    local root="$1"
    local base="$2"
    local head="$3" file="${4:-}"
    if [[ -z "$base" ]]; then
        echo "provenance error: --base <sha> is required with --provenance" >&2
        return 2
    fi

    local base_oid head_oid sidecars expected_sidecar=""
    base_oid="$(git -C "$root" rev-parse --verify --end-of-options "${base}^{commit}" 2>/dev/null)" || {
        echo "provenance error: unresolvable --base commit '${base}'" >&2
        return 1
    }
    head_oid="$(git -C "$root" rev-parse --verify --end-of-options "${head}^{commit}" 2>/dev/null)" || {
        echo "provenance error: unresolvable --head commit '${head}'" >&2
        return 1
    }

    local commits=() listing merge_harnesses
    merge_harnesses="$(git -C "$root" log --merges --format='%(trailers:key=Agent-Harness,valueonly,unfold)' "$base_oid..$head_oid" --)" || return 1
    if grep -Eq '^pdxh(/|$)' <<< "$merge_harnesses"; then
        echo "provenance error: pdxh work must be a single non-merge commit" >&2
        return 1
    fi
    listing="$(git -C "$root" rev-list --no-merges "$base_oid..$head_oid" --)" || return 1
    # Reserve this directory for the one newly added manifest. A squash that
    # drops or replaces the pdxh trailers must not silently orphan the evidence.
    # Only inspect this branch's delta. A newer base can have unrelated manifests.
    sidecars="$(git -C "$root" diff --no-ext-diff --no-textconv --no-renames --name-only "$base_oid...$head_oid" -- attestations/)" || return 1
    if [[ -n "$listing" ]]; then mapfile -t commits <<< "$listing"; fi
    if [[ -n "$file" && "${#commits[@]}" -ne 1 ]]; then
        echo "provenance error: --attestation requires exactly one non-merge commit" >&2
        return 1
    fi

    if [[ "${#commits[@]}" -eq 0 && -z "$sidecars" ]]; then
        echo "ok: provenance check (${base}..${head}: 0 non-merge commits)"
        return 0
    fi

    local errs=0
    local has_no_test_justification=0
    local touched_prod=0
    local touched_test=0

    for sha in "${commits[@]}"; do
        local short="${sha:0:12}"
        local msg
        msg="$(git -C "$root" show -s --format=%B "$sha")"

        if printf '%s\n' "$msg" | grep -Eq '\[no-test-delta:[[:space:]]*[^][:space:]][^]]*\]'; then
            has_no_test_justification=1
        fi

        local harness model spec_author receipt signoff
        msg="$(printf '%s\n' "$msg" | git -C "$root" interpret-trailers --parse)" || return 1
        if [[ "$(grep -ic '^Agent-Harness:' <<< "$msg")" != 1 ]]; then
            echo "provenance error (${short}): expected one Agent-Harness trailer" >&2
            errs=$((errs + 1))
        fi
        harness="$(extract_trailer "$msg" "Agent-Harness")"
        model="$(extract_trailer "$msg" "Agent-Model")"
        spec_author="$(extract_trailer "$msg" "Human-Spec-Author")"
        receipt="$(extract_trailer "$msg" "Verification-Receipt")"
        signoff="$(extract_trailer "$msg" "Signed-off-by")"

        local harness_re='^(pdxh|antigravity|codex-cli|pi|hermes|opencode)(/[A-Za-z0-9._+-]+)?$'
        if [[ -z "$harness" ]]; then
            echo "provenance error (${short}): missing 'Agent-Harness:' trailer" >&2
            errs=$((errs + 1))
        elif [[ ! "$harness" =~ $harness_re ]]; then
            echo "provenance error (${short}): unapproved Agent-Harness '${harness}' (expected {pdxh,antigravity,codex-cli,pi,hermes,opencode}[/version])" >&2
            errs=$((errs + 1))
        fi

        if [[ "${harness%%/*}" == pdxh ]]; then
            # A GitHub squash changes the commit ID, but the parent and the
            # entire proposed tree must still match the attested change.
            if [[ "${#commits[@]}" -ne 1 || "$sha" != "$head_oid" ||
                  "$(git -C "$root" rev-list --parents -n 1 "$head_oid")" != "$head_oid $base_oid" ]]; then
                echo "provenance error ($short): squash pdxh work into one commit directly on the current base and regenerate evidence" >&2
                return 1
            fi
            if [[ -z "$file" || -n "$sidecars" ]]; then
                expected_sidecar="attestations/$(extract_trailer "$msg" "Attestation-Digest").json"
            fi
        fi
        if ! check_attestation "$root" "$sha" "$harness" "$msg" "$file"; then
            errs=$((errs + 1))
        fi
        if [[ -z "$model" ]]; then
            echo "provenance error (${short}): missing 'Agent-Model:' trailer" >&2
            errs=$((errs + 1))
        fi
        if [[ -z "$spec_author" ]]; then
            echo "provenance error (${short}): missing 'Human-Spec-Author:' trailer" >&2
            errs=$((errs + 1))
        fi
        if [[ -z "$receipt" ]]; then
            echo "provenance error (${short}): missing 'Verification-Receipt:' trailer" >&2
            errs=$((errs + 1))
        fi
        local signoff_re='^[^[:cntrl:]<>]+[[:space:]]+<[^[:cntrl:]<>@[:space:]]+@[^[:cntrl:]<>@[:space:]]+>$'
        if [[ -z "$signoff" ]]; then
            echo "provenance error (${short}): missing 'Signed-off-by:' DCO trailer" >&2
            errs=$((errs + 1))
        elif [[ ! "$signoff" =~ $signoff_re ]]; then
            echo "provenance error (${short}): malformed 'Signed-off-by:' trailer '${signoff}' (expected 'Name <email>')" >&2
            errs=$((errs + 1))
        fi

        while IFS= read -r f; do
            [[ -z "$f" ]] && continue
            if [[ "$f" =~ (_tests\.blood|_spec\.blood)$ || "$f" =~ ^tests/.*\.blood$ ]]; then
                touched_test=1
            elif [[ "$f" =~ ^src/.*\.blood$ ]]; then
                touched_prod=1
            fi
        done < <(git -C "$root" diff-tree --no-commit-id --name-only -r -m --root "$sha")
    done

    if [[ "$sidecars" != "$expected_sidecar" ]]; then
        echo "provenance error: attestations/ changes must match a single pdxh commit and its Attestation-Digest" >&2
        errs=$((errs + 1))
    fi

    if [[ "$touched_prod" -eq 1 && "$touched_test" -eq 0 && "$has_no_test_justification" -eq 0 ]]; then
        echo "provenance error (${base}..${head}): production src/**/*.blood modified without any *_tests.blood, *_spec.blood, or tests/*.blood update or '[no-test-delta: <reason>]' justification" >&2
        errs=$((errs + 1))
    fi

    if [[ "$errs" -gt 0 ]]; then
        return 1
    fi
    echo "ok: provenance verified (${#commits[@]} non-merge commit(s) in ${base}..${head})"
}

run_selftest() {
    local tmp
    tmp="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-prov-selftest.XXXXXXXX")"
    trap 'rm -rf -- "$tmp"' RETURN

    local p="${tmp}/pins"
    mkdir -p "${p}/src" "${p}/scripts" "${p}/.github/workflows" "${p}/.github/ISSUE_TEMPLATE" "${p}/packaging/arch"
    cat > "${p}/package.blood" <<'EOF'
Package {
    name: "pdxh"
    version: "1.0.0"
    toolchain: "0.0.28"
}
EOF
    cat > "${p}/src/main.blood" <<'EOF'
namespace pdxh
pub const VERSION: str = "1.0.0"
fn v() -> str { "pdxh $VERSION (Blood 0.0.28)\n" }
EOF
    cat > "${p}/src/main_tests.blood" <<'EOF'
namespace pdxh
fn t() -> str { "pdxh $VERSION (Blood 0.0.28)\n" }
EOF
    cat > "${p}/scripts/bootstrap-toolchain.sh" <<'EOF'
BLOOD_VERSION="0.0.28"
0.0.28:linux-x86_64) ;;
EOF
    printf 'env:\n  BLOOD_VERSION: "0.0.28"\n' > "${p}/.github/workflows/ci.yml"
    printf 'env:\n  BLOOD_VERSION: "0.0.28"\n' > "${p}/.github/workflows/release.yml"
    printf 'pkgver=1.0.0\n' > "${p}/packaging/arch/PKGBUILD"
    printf '      placeholder: "pdxh 1.0.0 (Blood 0.0.28)"\n' > "${p}/.github/ISSUE_TEMPLATE/bug_report.yml"

    check_pins "$p" >/dev/null
    printf 'namespace pdxh\nnamespace pdxh.extra\n' > "${p}/src/multi.blood"
    if check_pins "$p" >/dev/null 2>&1; then
        echo "self-test failure: expected multi-namespace .blood file to fail --pins" >&2
        return 1
    fi
    rm -f "${p}/src/multi.blood"
    printf 'pkgver=0.9.3\n' > "${p}/packaging/arch/PKGBUILD"
    if check_pins "$p" >/dev/null 2>&1; then
        echo "self-test failure: expected drifted PKGBUILD pkgver to fail --pins" >&2
        return 1
    fi

    local g="${tmp}/git"
    mkdir -p "${g}/src" "${g}/tests"
    git -C "$g" init -q
    git -C "$g" config commit.gpgsign false
    git -C "$g" config user.name "Spec Author"
    git -C "$g" config user.email "spec@example.com"
    echo "base" > "${g}/README.md"
    git -C "$g" add README.md
    git -C "$g" commit -qm "initial base"
    local base_sha
    base_sha="$(git -C "$g" rev-parse HEAD)"

    echo "pub fn f() -> i32 { 1 }" > "${g}/src/mod.blood"
    echo 'test "f" { assert true }' > "${g}/src/mod_tests.blood"
    git -C "$g" add src/mod.blood src/mod_tests.blood
    git -C "$g" commit -qm "$(cat <<'EOF'
Add mod and unit test

Agent-Harness: codex-cli/1.0.0
Agent-Model: mock-coder
Human-Spec-Author: Spec Author <spec@example.com>
Verification-Receipt: ci_local.sh PASS
Signed-off-by: Spec Author <spec@example.com>
EOF
)"
    check_provenance "$g" "$base_sha" "HEAD" >/dev/null

    local good_sha
    good_sha="$(git -C "$g" rev-parse HEAD)"

    # A local replacement must not hide or substitute the actual commit metadata.
    git -C "$g" replace "$good_sha" "$base_sha"
    check_provenance "$g" "$base_sha" "$good_sha" >/dev/null
    git -C "$g" replace -d "$good_sha" >/dev/null

    # Test trailer dispatch before a binary exists. Native integration tests
    # exercise the real verifier against committed manifests and changed blobs.
    (
        local expected="b3-$(printf '%064d' 1)" ok bad
        ok="Attestation-Digest: $expected"
        verify_manifest() {
            [[ "$3" == "$expected" && "$4" != "wrong-file" && $# -eq 6 &&
               "$5" == --require-check && "$6" == 'bash scripts/check-pins-and-provenance.sh --pins' ]]
        }
        check_attestation "$g" "$good_sha" pdxh "$ok" ""
        check_attestation "$g" "$good_sha" pdxh/1.0.0 "$ok" "proof.json"
        check_attestation "$g" "$good_sha" codex-cli "" ""
        check_attestation "$g" "$good_sha" codex-cli "$ok" "proof.json"
        check_attestation "$g" "$good_sha" antigravity "$ok" ""
        # Construct divergent histories without touching the caller's branch.
        local tree newer msg marked ordinary
        mkdir "$g/attestations"
        printf '%s\n' fixture > "$g/attestations/$expected.json"
        git -C "$g" add "attestations/$expected.json"
        tree="$(git -C "$g" write-tree)"
        git -C "$g" restore --staged -- "attestations/$expected.json"
        msg="$(git -C "$g" show -s --format=%B "$good_sha")"
        msg="${msg/codex-cli/pdxh}"
        newer="$(git -C "$g" commit-tree "$tree" -p "$base_sha" -m "$msg"$'\n'"$ok")"
        check_provenance "$g" "$base_sha" "$newer" >/dev/null
        check_provenance "$g" "$newer" "$good_sha" >/dev/null
        marked="$(git -C "$g" commit-tree "$tree" -p "$newer" -p "$good_sha" -m "$msg")"
        ordinary="$(git -C "$g" commit-tree "$tree" -p "$newer" -p "$good_sha" -m "Merge branch")"
        check_provenance "$g" "$newer" "$ordinary" >/dev/null
        if check_provenance "$g" "$newer" "$marked" >/dev/null 2>&1 ||
           check_provenance "$g" "$good_sha" "$newer" >/dev/null 2>&1; then
            echo "self-test failure: accepted pdxh merge or stale base" >&2
            exit 1
        fi
        for bad in "" "Attestation-Digest: b3-abcd" "$ok!" "$ok"$'\n'"$ok" "Attestation-Digest: b3-$(printf '%064d' 2)"; do
            if check_attestation "$g" "$good_sha" pdxh/1.0.0 "$bad" "" 2>/dev/null; then
                echo "self-test failure: accepted missing, malformed, duplicate or mismatched digest" >&2
                exit 1
            fi
        done
        if check_attestation "$g" "$good_sha" codex-cli "Attestation-Digest: invalid" "" 2>/dev/null ||
           check_attestation "$g" "$good_sha" pdxh "$ok" wrong-file 2>/dev/null; then
            echo "self-test failure: invalid optional trailer or mismatched manifest" >&2
            exit 1
        fi
    )

    echo "pub fn f() -> i32 { 2 }" > "${g}/src/mod.blood"
    git -C "$g" add src/mod.blood
    git -C "$g" commit -qm "$(cat <<'EOF'
Modify production Blood without test delta

Agent-Harness: antigravity
Agent-Model: mock-coder
Human-Spec-Author: Spec Author <spec@example.com>
Verification-Receipt: ci_local.sh PASS
Signed-off-by: Spec Author <spec@example.com>
EOF
)"
    if check_provenance "$g" "$good_sha" "HEAD" >/dev/null 2>&1; then
        echo "self-test failure: expected missing test delta on src/mod.blood to fail" >&2
        return 1
    fi

    git -C "$g" reset -q --hard "$good_sha"
    echo "/// Contract docstring." > "${g}/src/mod.blood"
    echo "pub fn f() -> i32 { 1 }" >> "${g}/src/mod.blood"
    git -C "$g" add src/mod.blood
    git -C "$g" commit -qm "$(cat <<'EOF'
Annotate f contract [no-test-delta: docstrings only]

Agent-Harness: codex-cli/0.1.0
Agent-Model: mock-coder
Human-Spec-Author: Spec Author <spec@example.com>
Verification-Receipt: blood show --sig --docs PASS
Signed-off-by: Spec Author <spec@example.com>
EOF
)"
    check_provenance "$g" "$good_sha" "HEAD" >/dev/null

    local doc_sha
    doc_sha="$(git -C "$g" rev-parse HEAD)"
    echo "doc" >> "${g}/README.md"
    git -C "$g" add README.md
    git -C "$g" commit -qm "$(cat <<'EOF'
Bad harness name

Agent-Harness: unapproved-agent
Agent-Model: mock-coder
Human-Spec-Author: Spec Author <spec@example.com>
Verification-Receipt: ci_local.sh PASS
Signed-off-by: Spec Author <spec@example.com>
EOF
)"
    if check_provenance "$g" "$doc_sha" "HEAD" >/dev/null 2>&1; then
        echo "self-test failure: expected unapproved Agent-Harness to fail" >&2
        return 1
    fi

    rm -rf -- "$tmp"
    trap - RETURN
    echo "ok: check-pins-and-provenance self-test passed"
}

if [[ "$RUN_PINS" -eq 1 ]]; then
    check_pins "$REPO_DIR"
fi
if [[ "$RUN_SELFTEST" -eq 1 ]]; then
    run_selftest
fi
if [[ "$RUN_PROV" -eq 1 ]]; then
    check_provenance "$REPO_DIR" "$BASE_SHA" "$HEAD_SHA" "$ATTESTATION"
fi
