#!/usr/bin/env bash
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1 || { echo "[error] missing prerequisite: $1" >&2; exit 2; }; }
need inko

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "${root_dir}/.env" ]]; then
  set -a
  source "${root_dir}/.env"
  set +a
fi

"${root_dir}/scripts/build_inko.sh"
echo "[deploy_crawler] starting crawler"
exec "${root_dir}/bin/crawler"
