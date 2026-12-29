#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
CC_BIN="${CC:-}"
if [[ -z "$CC_BIN" ]]; then
  if command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
    CC_BIN="$(command -v x86_64-w64-mingw32-gcc)"
  elif [[ -x /usr/local/mingw-w64/bin/x86_64-w64-mingw32-gcc ]]; then
    CC_BIN="/usr/local/mingw-w64/bin/x86_64-w64-mingw32-gcc"
  else
    echo "x86_64-w64-mingw32-gcc not found" >&2
    exit 1
  fi
fi
export GOOS=windows GOARCH=amd64 CGO_ENABLED=1 CC="$CC_BIN"
sb_ver=$(awk '$1 == "github.com/sagernet/sing-box" { sub(/^v/, "", $2); print $2; exit }' go.mod)
mkdir -p build
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard,with_gvisor \
  -ldflags "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=${sb_ver}" -o build/purelive_singbox.dll .
ls -lh build/purelive_singbox.dll
