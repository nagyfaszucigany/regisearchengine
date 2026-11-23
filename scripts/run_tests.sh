#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[tests] unit"
if command -v zig >/dev/null 2>&1; then
  (cd "${root_dir}/src/gateway" && zig test src/router.zig -Dtarget=native)
fi

echo "[tests] integration"
bash "${root_dir}/tests/integration/test_end_to_end.sh"

echo "[tests] performance"
python3 "${root_dir}/tests/performance/benchmark_gateway.py" --quick

echo "[tests] stress"
bash "${root_dir}/tests/stress/stress_search.sh" --seconds 10

echo "[tests] done"
