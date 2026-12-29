#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export GOOS=android GOARCH=arm64 CGO_ENABLED=1
ndk=${ANDROID_NDK_HOME:-}
if [[ -z "$ndk" ]]; then
  ndk_ver=$(sed -n 's/^ANDROID_NDK_VERSION=//p' ../../toolchain.env)
  ndk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}/ndk/${ndk_ver:?Missing ANDROID_NDK_VERSION in toolchain.env}"
fi
export CC="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang"
if [[ ! -x "$CC" ]]; then
  echo "Android NDK compiler missing or not executable: $CC" >&2
  exit 1
fi
out=../../apps/pure_live/android/app/src/main/jniLibs/arm64-v8a
sb_ver=$(awk '$1 == "github.com/sagernet/sing-box" { sub(/^v/, "", $2); print $2; exit }' go.mod)
mkdir -p "$out" build
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard,with_gvisor \
  -ldflags "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=${sb_ver} -extldflags=-Wl,-z,max-page-size=16384" -o build/libpurelive_singbox_android.so .
cp build/libpurelive_singbox_android.so "$out/libpurelive_singbox.so"
