#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LLAMA_SRC="${LLAMA_SRC:-/home/wzgrx/llama}"
LLAMA_BUILD="${LLAMA_BUILD:-/tmp/llama_android_arm64}"
NDK="${ANDROID_NDK_HOME:-/home/wzgrx/Android/Sdk/ndk/28.2.13676358}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
CXX="$TOOLCHAIN/bin/aarch64-linux-android26-clang++"
STRIP="$TOOLCHAIN/bin/llvm-strip"
OUT_DIR="$ROOT/apps/pure_live/android/app/src/main/jniLibs/arm64-v8a"
OUT_SO="$OUT_DIR/libpurelive_llama.so"

if [[ ! -f "$LLAMA_BUILD/src/libllama.a" ]]; then
  echo "[purelive_llama] Building llama.cpp static libs for Android arm64-v8a..."
  cmake -S "$LLAMA_SRC" -B "$LLAMA_BUILD" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a \
    -DANDROID_PLATFORM=android-26 \
    -DANDROID_STL=c++_static \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DBUILD_SHARED_LIBS=OFF \
    -DLLAMA_BUILD_COMMON=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_TOOLS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=OFF \
    -DGGML_OPENMP=OFF \
    -DGGML_VULKAN=OFF \
    -DGGML_CPU_ALL_VARIANTS=OFF \
    -DCMAKE_C_FLAGS="-O3 -fPIC -march=armv8.2-a+dotprod+fp16+i8mm" \
    -DCMAKE_CXX_FLAGS="-O3 -fPIC -march=armv8.2-a+dotprod+fp16+i8mm"
  cmake --build "$LLAMA_BUILD" --target llama ggml ggml-cpu ggml-base -j"$(nproc)"
fi

mkdir -p "$OUT_DIR"
echo "[purelive_llama] Linking $OUT_SO..."
"$CXX" -std=c++17 -O3 -fPIC -shared \
  -fvisibility=hidden -fvisibility-inlines-hidden \
  -Wl,--gc-sections \
  -Wl,-z,max-page-size=16384 \
  -Wl,--version-script=<(cat <<'MAP'
{
  global:
    pl_llama_init;
    pl_llama_generate_stream;
    pl_llama_reset_cache;
    pl_llama_free;
  local:
    *;
};
MAP
) \
  -I"$LLAMA_SRC/include" \
  -I"$LLAMA_SRC/ggml/include" \
  -I"$ROOT/native/purelive_llama" \
  "$ROOT/native/purelive_llama/purelive_llama.cpp" \
  "$LLAMA_BUILD/src/libllama.a" \
  "$LLAMA_BUILD/ggml/src/libggml.a" \
  "$LLAMA_BUILD/ggml/src/libggml-cpu.a" \
  "$LLAMA_BUILD/ggml/src/libggml-base.a" \
  -static-libstdc++ -llog -lm -ldl \
  -o "$OUT_SO"

"$STRIP" --strip-unneeded "$OUT_SO"
ls -lh "$OUT_SO"
"$TOOLCHAIN/bin/llvm-nm" -D --defined-only "$OUT_SO"
