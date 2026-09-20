#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTRACT="$ROOT_DIR/SameBlockFlashGuard.sol"
OUT_DIR="${1:-$ROOT_DIR/build}"

if ! command -v solc >/dev/null 2>&1; then
  echo 'solc is required' >&2
  exit 127
fi

if [[ ! -f "$CONTRACT" ]]; then
  echo "contract not found: $CONTRACT" >&2
  exit 2
fi

mkdir -p "$OUT_DIR"
solc --version
solc --bin --abi --optimize "$CONTRACT" -o "$OUT_DIR" --overwrite
echo "artifacts written to $OUT_DIR"
