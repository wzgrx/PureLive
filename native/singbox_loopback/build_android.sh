#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export GOOS=android GOARCH=arm64 CGO_ENABLED=1
ndk=${ANDROID_NDK_HOME:-/home/wzgrx/Android/Sdk/ndk/28.2.13676358}
export CC="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang"
out=../../apps/pure_live/android/app/src/main/jniLibs/arm64-v8a
mkdir -p "$out" build
go build -buildmode=c-shared -tags with_quic,with_utls,with_clash_api,with_wireguard \
  -ldflags "-s -w -buildid= -extldflags=-Wl,-z,max-page-size=16384" -o build/libpurelive_singbox_android.so .
cp build/libpurelive_singbox_android.so "$out/libpurelive_singbox.so"
