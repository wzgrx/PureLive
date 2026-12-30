#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
name=libpurelive_tinyasr.dylib
out="build/$name"

cargo test --features purelive-ffi
for target in aarch64-apple-darwin x86_64-apple-darwin; do
  cargo build --release --features purelive-ffi --target "$target"
done

mkdir -p build
lipo -create \
  "${CARGO_TARGET_DIR:-target}/aarch64-apple-darwin/release/$name" \
  "${CARGO_TARGET_DIR:-target}/x86_64-apple-darwin/release/$name" \
  -output "$out"
install_name_tool -id "@rpath/$name" "$out"
strip -x "$out"

for arch in arm64 x86_64; do
  symbols="$(nm -gU -arch "$arch" "$out")"
  grep ' _pl_tinyasr_' <<< "$symbols"
  grep ' _pl_tinylid_' <<< "$symbols"
done
