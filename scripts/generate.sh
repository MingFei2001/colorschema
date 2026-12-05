#!/usr/bin/env bash
set -euo pipefail

case $# in
    0) ;;
    1)
        if [[ $1 != --check ]]; then
            echo "Usage: bash scripts/generate.sh [--check]" >&2
            exit 2
        fi
        ;;
    *) echo "Usage: bash scripts/generate.sh [--check]" >&2; exit 2 ;;
esac

if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null; then
    python=python3
elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null; then
    python=python
else
    echo "Error: Python 3.8 or newer is required to generate palettes." >&2
    exit 1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec "$python" "$script_dir/generate.py" "$@"
