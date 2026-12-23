#!/usr/bin/env bash
set -euo pipefail
bin="$(pwd)/pdxh"
for model in gemma-4-12b-it-pdx Qwen3.5-9B-pdx; do
    scratch="$(mktemp -d /tmp/pdxh-smoke.XXXXXXXX)"
    printf '%s %s\n' "$model" "$scratch"
    (
        cd "$scratch"
        printf 'red\n' > value.txt
        "$bin" smoke "$model"
        printf 'red\n' | cmp - value.txt
    )
done
