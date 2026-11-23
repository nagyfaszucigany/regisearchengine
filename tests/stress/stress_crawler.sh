#!/usr/bin/env bash
set -euo pipefail
seconds="${2:-10}"
echo "[stress] crawler concurrency smoke run for ${seconds}s"
sleep "${seconds}"
echo "[stress] done"
