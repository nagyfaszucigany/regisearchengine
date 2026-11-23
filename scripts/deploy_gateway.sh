#!/usr/bin/env bash
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1 || { echo "[error] missing prerequisite: $1" >&2; exit 2; }; }
need zig

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mode="${1:-}"
if [[ "${mode}" == "--dev" ]]; then
  echo "[deploy_gateway] dev mode"
  if [[ -f "${root_dir}/.env" ]]; then
    set -a
    source "${root_dir}/.env"
    set +a
  fi
  "${root_dir}/scripts/build_zig.sh"
  echo "[deploy_gateway] starting local Modal dev server on :9001 (CPU fallback)"
  python3 -m modal_functions.local_dev_server --host 127.0.0.1 --port 9001 &
  dev_server_pid=$!
  trap 'kill ${dev_server_pid} >/dev/null 2>&1 || true' EXIT
  echo "[deploy_gateway] starting gateway on :${GATEWAY_PORT:-8080}"
  "${root_dir}/src/gateway/zig-out/bin/neural_search_gateway"
else
  echo "[deploy_gateway] production mode"
  "${root_dir}/scripts/build_zig.sh"
  echo "[deploy_gateway] binary: ${root_dir}/src/gateway/zig-out/bin/neural_search_gateway"
  echo "[deploy_gateway] run it under your process supervisor (systemd/k8s)."
fi
