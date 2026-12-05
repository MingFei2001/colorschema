#!/usr/bin/env bash
set -euo pipefail

if (( $# != 0 )); then
    echo "Usage: bash scripts/test.sh" >&2
    exit 2
fi
if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null; then
    python=python3
elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(sys.version_info < (3, 8))' 2>/dev/null; then
    python=python
else
    echo "Error: Python 3.8 or newer is required to test palettes." >&2
    exit 1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec "$python" "$script_dir/test.py"
