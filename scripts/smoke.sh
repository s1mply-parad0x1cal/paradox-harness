#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${PDXH_BIN:-${ROOT_DIR}/pdxh}"

usage() {
    cat <<'EOF'
Usage: scripts/smoke.sh [MODEL_ID ...]

Runs an end-to-end live loopback inference smoke test against an already-running
OpenAI-compatible local worker on 127.0.0.1:${PDXH_ENGINE_PORT:-18080}.

Each model executes a 3-step sequence in a fresh temporary workspace:
  1. fs_read value.txt
  2. fs_edit value.txt (red -> green)
  3. shell_exec 'grep -qx green value.txt'
followed by an isolated verifier check and WAL /undo rollback verification.

Environment:
  PDXH_SMOKE_MODEL   Space-separated model ID(s) when none are passed on CLI
  PDXH_ENGINE_PORT   Loopback worker port (1..65535, default: 18080)
  PDXH_VERIFIER_PORT Optional separate verifier worker port (1..65535)
  PDXH_BIN           Path to pdxh executable (default: ./pdxh)
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

if [[ ! -x "$BIN" ]]; then
    echo "error: pdxh binary not found or not executable at ${BIN}" >&2
    echo "Build it first with: BLOOD_CPU=generic blood build -o ./pdxh" >&2
    exit 1
fi

MODELS=()
if [[ $# -gt 0 ]]; then
    MODELS=("$@")
elif [[ -n "${PDXH_SMOKE_MODEL:-}" ]]; then
    read -r -a MODELS <<< "${PDXH_SMOKE_MODEL}"
fi

if [[ ${#MODELS[@]} -eq 0 ]]; then
    echo "error: specify at least one model ID via arguments or PDXH_SMOKE_MODEL" >&2
    usage >&2
    exit 2
fi

for model in "${MODELS[@]}"; do
    scratch="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-smoke.XXXXXXXX")"
    printf '%s %s\n' "$model" "$scratch"
    (
        cd "$scratch"
        printf 'red\n' > value.txt
        "$BIN" smoke "$model"
        printf 'red\n' | cmp - value.txt
    )
done
