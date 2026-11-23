#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need dotnet

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[build_spiral] building training solution"
cd "${root_dir}/src/training"
dotnet build -c Release
echo "[build_spiral] ok"
