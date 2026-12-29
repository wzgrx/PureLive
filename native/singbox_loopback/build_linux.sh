#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export GOOS=linux GOARCH=amd64 CGO_ENABLED=1
sb_ver=$(awk '$1 == "github.com/sagernet/sing-box" { sub(/^v/, "", $2); print $2; exit }' go.mod)
mkdir -p build
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard,with_gvisor \
  -ldflags "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=${sb_ver}" -o build/libpurelive_singbox.so .
