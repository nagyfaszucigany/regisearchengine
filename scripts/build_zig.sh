#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need zig

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[build_zig] building gateway"
cd "${root_dir}/src/gateway"
zig build -Doptimize=ReleaseSafe
echo "[build_zig] ok"
