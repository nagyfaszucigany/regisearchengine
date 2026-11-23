#!/usr/bin/env bash
set -euo pipefail

seconds=30
if [[ "${1:-}" == "--seconds" ]]; then
  seconds="${2:-30}"
fi

url="${SEARCH_URL:-http://127.0.0.1:8080/search}"

end=$(( $(date +%s) + seconds ))
ok=0
fail=0
while [[ $(date +%s) -lt ${end} ]]; do
  if curl -sS -N -X POST "${url}" -H "Content-Type: application/json" -d '{"query":"Stress test query: vector search and caching."}' >/dev/null; then
    ok=$((ok+1))
  else
    fail=$((fail+1))
  fi
done

echo "[stress] ok=${ok} fail=${fail}"
if [[ ${fail} -gt 0 ]]; then
  exit 1
fi
