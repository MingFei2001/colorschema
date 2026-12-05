#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    echo "Error: PowerShell 7 (pwsh) is required to generate palettes." >&2
    exit 1
fi

case $# in
    0) args=() ;;
    1)
        if [[ $1 != --check ]]; then
            echo "Usage: bash scripts/generate.sh [--check]" >&2
            exit 2
        fi
        args=(-Check)
        ;;
    *) echo "Usage: bash scripts/generate.sh [--check]" >&2; exit 2 ;;
esac

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec pwsh -NoProfile -File "$script_dir/generate.ps1" "${args[@]}"
