#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need bend

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out_dir="${root_dir}/build/bend"
mkdir -p "${out_dir}"
echo "[build_bend] compiling bend CUDA binaries"
for f in pagerank link_analysis domain_clustering knowledge_graph; do
  bend build --release --target cuda "${root_dir}/src/graph_ops/${f}.bend" -o "${out_dir}/${f}"
done
echo "[build_bend] ok -> ${out_dir}"
