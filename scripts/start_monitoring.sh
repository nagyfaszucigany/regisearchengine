#!/usr/bin/env bash
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1 || { echo "[error] missing prerequisite: $1" >&2; exit 2; }; }
need q

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "${root_dir}/.env" ]]; then
  set -a
  source "${root_dir}/.env"
  set +a
fi

kdb_port="${KDB_PORT:-5001}"
echo "[monitoring] starting KDB telemetry listener on :${kdb_port}"
exec q "${root_dir}/src/analytics/metrics.q" -p "${kdb_port}"
