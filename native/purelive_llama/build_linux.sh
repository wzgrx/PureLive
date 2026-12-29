#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LLAMA_SRC="${LLAMA_SRC-$HOME/llama}"
LLAMA_BUILD="${LLAMA_BUILD-/tmp/llama_linux_x64}"
MANAGED_MARKER=".purelive_llama_managed_build"

refuse_build() {
  echo "[purelive_llama] Refusing unsafe LLAMA_BUILD '$LLAMA_BUILD': $1" >&2
  exit 1
}

validate_build_dir() {
  local entry
  if [[ -L "$LLAMA_BUILD" ]]; then
    refuse_build "symbolic link"
  fi
  if [[ -z "$LLAMA_BUILD" || "$LLAMA_BUILD" == / || "$LLAMA_BUILD" == /tmp || "$LLAMA_BUILD" == /var/tmp ||
        "$ROOT/" == "$LLAMA_BUILD/"* || "${HOME-}/" == "$LLAMA_BUILD/"* ]]; then
    refuse_build "protected directory"
  fi
  if [[ "$LLAMA_BUILD/" == "${LLAMA_SRC%/}/"* || "$LLAMA_SRC/" == "$LLAMA_BUILD/"* ]]; then
    refuse_build "overlaps LLAMA_SRC '$LLAMA_SRC'"
  fi
  if [[ -e "$LLAMA_BUILD" ]]; then
    [[ -d "$LLAMA_BUILD" ]] || refuse_build "expected a directory"
    if [[ -L "$LLAMA_BUILD/.build_fingerprint" || -L "$LLAMA_BUILD/CMakeCache.txt" ]]; then
      refuse_build "linked build cache marker"
    fi
    entry="$(find "$LLAMA_BUILD" -mindepth 1 -maxdepth 1 -printf x -quit)" || refuse_build "cannot inspect directory"
    if [[ -n "$entry" && ( -L "$LLAMA_BUILD/$MANAGED_MARKER" || ! -f "$LLAMA_BUILD/$MANAGED_MARKER" ) ]]; then
      refuse_build "non-empty directory without a regular $MANAGED_MARKER file"
    fi
  fi
}

ROOT="$(realpath -m -- "${ROOT:?Empty ROOT}")"
if [[ -v HOME ]]; then
  HOME="$(realpath -m -- "${HOME:?Empty HOME}")"
fi
LLAMA_SRC="$(realpath -m -- "${LLAMA_SRC:?Empty LLAMA_SRC}")"
# Check the final component before realpath follows it, even with a trailing slash.
while [[ "$LLAMA_BUILD" != / && ( "$LLAMA_BUILD" == */ || "$LLAMA_BUILD" == */. ) ]]; do
  LLAMA_BUILD="${LLAMA_BUILD%/*}"
done
[[ ! -L "$LLAMA_BUILD" ]] || refuse_build "symbolic link"
LLAMA_BUILD="$(realpath -m -- "${LLAMA_BUILD:?Empty LLAMA_BUILD}")"
validate_build_dir

OUT_DIR="${OUT_DIR:-$ROOT/native/purelive_llama/build}"
OUT_SO="$OUT_DIR/libpurelive_llama.so"

cmake_flags=(
  -G Ninja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON
  -DBUILD_SHARED_LIBS=OFF
  -DLLAMA_BUILD_COMMON=OFF
  -DLLAMA_BUILD_TESTS=OFF
  -DLLAMA_BUILD_TOOLS=OFF
  -DLLAMA_BUILD_EXAMPLES=OFF
  -DLLAMA_BUILD_SERVER=OFF
  -DGGML_OPENMP=OFF
  -DGGML_VULKAN=OFF
  -DGGML_CUDA=OFF
  -DGGML_NATIVE=OFF
  -DGGML_AVX2=ON
  -DGGML_FMA=ON
  -DGGML_F16C=ON
  -DGGML_CPU_ALL_VARIANTS=OFF
)
revision="$(git -C "$LLAMA_SRC" rev-parse HEAD 2>/dev/null || echo unknown)"
compiler="$(g++ --version | head -n1)"
fingerprint="$(printf '%s\0' "$revision" "$compiler" "${cmake_flags[@]}" | sha256sum | cut -d' ' -f1)"
stamp="$LLAMA_BUILD/.build_fingerprint"

if [[ ! -f "$LLAMA_BUILD/src/libllama.a" || ! -f "$stamp" || "$(<"$stamp")" != "$fingerprint" ]]; then
  echo "[purelive_llama] Building llama.cpp static libs for Linux x64..."
  validate_build_dir
  rm -rf -- "$LLAMA_BUILD"
  mkdir -p "$LLAMA_BUILD"
  printf 'purelive_llama\n' > "$LLAMA_BUILD/$MANAGED_MARKER"
  cmake -S "$LLAMA_SRC" -B "$LLAMA_BUILD" "${cmake_flags[@]}"
  cmake --build "$LLAMA_BUILD" --target llama ggml ggml-cpu ggml-base -j"$(nproc)"
  printf '%s\n' "$fingerprint" > "$stamp"
fi

mkdir -p "$OUT_DIR"
echo "[purelive_llama] Linking $OUT_SO..."
g++ -std=c++17 -O3 -fPIC -shared -Werror=deprecated-declarations \
  -fvisibility=hidden -fvisibility-inlines-hidden \
  -Wl,--gc-sections \
  -Wl,--version-script=<(cat <<'MAP'
{
  global:
    pl_llama_init;
    pl_llama_generate_stream;
    pl_llama_generate_stream_ex;
    pl_llama_reset_cache;
    pl_llama_set_shutdown;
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
  -lpthread -lm -ldl \
  -o "$OUT_SO"

strip --strip-unneeded "$OUT_SO"
ls -lh "$OUT_SO"
nm -D --defined-only "$OUT_SO"
