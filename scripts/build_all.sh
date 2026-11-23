#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[build_all] root=${root_dir}"

"${root_dir}/scripts/build_terra.sh"
"${root_dir}/scripts/build_futhark.sh"
"${root_dir}/scripts/build_bend.sh"
"${root_dir}/scripts/build_spiral.sh"
"${root_dir}/scripts/build_inko.sh"
"${root_dir}/scripts/build_zig.sh"

echo "[build_all] done"
