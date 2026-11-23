#!/usr/bin/env bash
set -euo pipefail

need() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[error] missing prerequisite: $1" >&2
    exit 2
  fi
}

need inko

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
echo "[build_inko] building crawler"
cd "${root_dir}/src/crawler"
inko build -o "${root_dir}/bin/crawler" main.ik
echo "[build_inko] ok"
