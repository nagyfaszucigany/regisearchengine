#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ -f "${root_dir}/.env" ]]; then
  set -a; source "${root_dir}/.env"; set +a
fi

port="${GATEWAY_PORT:-8080}"

echo "[integration] starting gateway (dev) in background"
"${root_dir}/scripts/deploy_gateway.sh" --dev >/tmp/gateway.log 2>&1 &
pid=$!
trap 'kill ${pid} >/dev/null 2>&1 || true' EXIT

sleep 1

echo "[integration] /health"
curl -fsS "http://127.0.0.1:${port}/health" | grep -q '"ok"' || exit 1

echo "[integration] /search SSE"
curl -N -sS -X POST "http://127.0.0.1:${port}/search" \
  -H "Content-Type: application/json" \
  -d '{"query":"Summarize: IVF, PQ, and reranking.","deep_research":false}' \
  | head -n 30 | grep -q "data:" || exit 1

echo "[integration] ok"
