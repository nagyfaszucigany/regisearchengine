#!/usr/bin/env bash
set -euo pipefail

need() { command -v "$1" >/dev/null 2>&1 || { echo "[error] missing prerequisite: $1" >&2; exit 2; }; }
need modal
need python3

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${root_dir}"

if [[ ! -f "${root_dir}/modal_functions/vector_search.py" ]]; then
  echo "[error] modal_functions not found" >&2
  exit 3
fi

echo "[deploy_modal] validating Modal auth"
modal token >/dev/null 2>&1 || true

echo "[deploy_modal] deploying Modal app"
modal deploy "${root_dir}/modal_functions/vector_search.py"
modal deploy "${root_dir}/modal_functions/embedding_encode.py"
modal deploy "${root_dir}/modal_functions/graph_compute.py"
modal deploy "${root_dir}/modal_functions/batch_indexer.py"

echo "[deploy_modal] done"
