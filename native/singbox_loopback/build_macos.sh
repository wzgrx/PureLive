#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
name=libpurelive_singbox.dylib
out="build/$name"
sb_ver=$(awk '$1 == "github.com/sagernet/sing-box" { sub(/^v/, "", $2); print $2; exit }' go.mod)
export CGO_ENABLED=1 GOOS=darwin MACOSX_DEPLOYMENT_TARGET=12.0 CC=clang

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for arch in arm64 amd64; do
  GOARCH="$arch" go build -buildmode=c-shared \
    -tags with_quic,with_utls,with_clash_api,with_wireguard,with_gvisor \
    -ldflags "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=${sb_ver}" \
    -o "$tmp/$arch-$name" .
done

mkdir -p build
lipo -create "$tmp/arm64-$name" "$tmp/amd64-$name" -output "$out"
install_name_tool -id "@rpath/$name" "$out"
strip -x "$out"

for arch in arm64 x86_64; do
  symbols="$(nm -gU -arch "$arch" "$out")"
  for symbol in pl_box_start pl_box_stop pl_box_is_running; do
    grep " _${symbol}$" <<< "$symbols"
  done
done
