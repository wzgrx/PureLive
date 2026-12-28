#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export GOOS=linux GOARCH=amd64 CGO_ENABLED=1
mkdir -p build
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard \
  -ldflags "-s -w -buildid=" -o build/libpurelive_singbox.so .
