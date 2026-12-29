#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
CRATE_DIR="$ROOT/native/purelive_tinyasr"

if [[ -n "${ANDROID_NDK_HOME:-}" ]]; then
  NDK="$ANDROID_NDK_HOME"
else
  ndk_ver="$(awk -F= '$1 == "ANDROID_NDK_VERSION" { sub(/\r$/, "", $2); print $2; exit }' "$ROOT/toolchain.env")"
  : "${ndk_ver:?Missing ANDROID_NDK_VERSION in toolchain.env}"
  NDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}/ndk/$ndk_ver"
fi
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
STRIP="$TOOLCHAIN/bin/llvm-strip"
NM="$TOOLCHAIN/bin/llvm-nm"
JNI_ROOT="${OUT_JNI_ROOT:-$ROOT/apps/pure_live/android/app/src/main/jniLibs}"

build_abi() {
  local abi="$1"
  local triple="$2"
  local cc="$3"
  local env_triple="$4"
  local extra_flags="${5:-}"

  echo "[purelive_tinyasr] Building Android $abi ($triple)..."
  export "CARGO_TARGET_${env_triple}_LINKER=$cc"
  export "CARGO_TARGET_${env_triple}_RUSTFLAGS=$extra_flags -C link-arg=-Wl,--gc-sections -C link-arg=-Wl,-z,max-page-size=16384"

  cargo build --manifest-path "$CRATE_DIR/Cargo.toml" \
    --release --features purelive-ffi --target "$triple"

  local built="$CRATE_DIR/target/$triple/release/libpurelive_tinyasr.so"
  local out_dir="$JNI_ROOT/$abi"
  local out_so="$out_dir/libpurelive_tinyasr.so"
  mkdir -p "$out_dir"
  cp -f "$built" "$out_so"
  "$STRIP" --strip-unneeded "$out_so"
  ls -lh "$out_so"
  "$NM" -D --defined-only "$out_so" | grep -E ' pl_tiny(asr|lid)_' || true
}

build_abi "arm64-v8a" "aarch64-linux-android" "$TOOLCHAIN/bin/aarch64-linux-android26-clang" "AARCH64_LINUX_ANDROID" ""
build_abi "armeabi-v7a" "armv7-linux-androideabi" "$TOOLCHAIN/bin/armv7a-linux-androideabi26-clang" "ARMV7_LINUX_ANDROIDEABI" "-C target-feature=+neon"
echo "[purelive_tinyasr] Android build complete."
