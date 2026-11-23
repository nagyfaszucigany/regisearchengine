#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need cmake
need make
need gcc

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[build_terra] building preprocessing shared library"
build_dir="${root_dir}/build/preprocessing"
mkdir -p "${build_dir}"
cd "${build_dir}"
cmake "${root_dir}/src/preprocessing" -DCMAKE_BUILD_TYPE=Release
make -j"$(nproc)"
echo "[build_terra] ok -> ${build_dir}/libpreprocessing.so"
