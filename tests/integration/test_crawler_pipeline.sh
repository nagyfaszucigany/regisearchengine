#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if ! command -v inko >/dev/null 2>&1; then
  echo "[integration] inko missing" >&2
  exit 2
fi

"${root_dir}/scripts/build_inko.sh"
echo "[integration] crawler binary built"
