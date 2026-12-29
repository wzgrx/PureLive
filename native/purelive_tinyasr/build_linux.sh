#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CRATE_DIR="$ROOT/native/purelive_tinyasr"
OUT_DIR="${OUT_DIR:-$CRATE_DIR/build}"
OUT_SO="$OUT_DIR/libpurelive_tinyasr.so"

echo "[purelive_tinyasr] Running cargo test..."
cargo test --manifest-path "$CRATE_DIR/Cargo.toml" --features purelive-ffi

echo "[purelive_tinyasr] Building Linux x64 release shared library..."
RUSTFLAGS="${RUSTFLAGS:-} -C link-arg=-Wl,--gc-sections" \
  cargo build --manifest-path "$CRATE_DIR/Cargo.toml" \
  --release --features purelive-ffi

BUILT="$CRATE_DIR/target/release/libpurelive_tinyasr.so"
mkdir -p "$OUT_DIR"
cp -f "$BUILT" "$OUT_SO"
strip --strip-unneeded "$OUT_SO"
ls -lh "$OUT_SO"
nm -D --defined-only "$OUT_SO" | grep -E ' pl_tiny(asr|lid)_' || true
