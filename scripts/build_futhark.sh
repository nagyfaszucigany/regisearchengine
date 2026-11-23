#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need futhark

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out_dir="${root_dir}/build/futhark"
mkdir -p "${out_dir}"
echo "[build_futhark] compiling futhark libraries (OpenCL backend)"

for f in embedding_search similarity index_builder reranker batch_encoder; do
  futhark opencl --library "${root_dir}/src/vector_engine/${f}.fut" -o "${out_dir}/${f}"
done
echo "[build_futhark] ok -> ${out_dir}"
