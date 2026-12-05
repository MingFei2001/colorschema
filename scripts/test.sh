#!/usr/bin/env bash
set -euo pipefail

if (( $# != 0 )); then
    echo "Usage: bash scripts/test.sh" >&2
    exit 2
fi
if ! command -v pwsh >/dev/null 2>&1; then
    echo "Error: PowerShell 7 (pwsh) is required to test palettes." >&2
    exit 1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec pwsh -NoProfile -File "$script_dir/test.ps1"
