#!/usr/bin/env bash
set -euo pipefail
bin="$(pwd)/pdxh"
if (( $# == 0 )); then
    if [[ -v PDXH_ENGINE_PORT ]]; then
        echo "Pass the exact model ID when using a direct worker" >&2
        exit 2
    fi
    set -- gemma-4-12b-it-pdx Qwen3.5-9B-pdx
fi
for model in "$@"; do
    scratch="$(mktemp -d /tmp/pdxh-smoke.XXXXXXXX)"
    printf '%s %s\n' "$model" "$scratch"
    (
        cd "$scratch"
        printf 'red\n' > value.txt
        "$bin" smoke "$model"
        printf 'red\n' | cmp - value.txt
    )
done
