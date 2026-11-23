#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
port="${GATEWAY_PORT:-8080}"

echo "[integration] /stats"
curl -fsS "http://127.0.0.1:${port}/stats" | grep -q "requests_total" || exit 1
echo "[integration] ok"
