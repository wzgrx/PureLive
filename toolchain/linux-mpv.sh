#!/usr/bin/env bash
# Source this script in Bash to use the same x86-64 Linux engine as the development build.
# No files under /usr are changed.
astra_mpv_prepare() {
  local root name url
  root="${XDG_CACHE_HOME:-$HOME/.cache}/purelive-astra/mpv-0.42.0"
  if [[ "$(uname -m)" != x86_64 || "$(uname -s)" != Linux ]]; then
    echo "Use your distribution's mpv development package on this platform." >&2
    return 1
  fi
  (
    set -eu
    mkdir -p "$root/lib/pkgconfig" "$root/include/mpv"
    cd "$root"
    url=https://github.com/wzgrx/PureLive/releases/download/native-libmpv-0.42.0-ff9.1-linux-b3
    if [[ ! -e libmpv_x86_64.zip ]]; then
      curl -fLsS --retry 3 "$url/libmpv_x86_64.zip" -o libmpv_x86_64.zip.tmp
      mv libmpv_x86_64.zip.tmp libmpv_x86_64.zip
    fi
    for name in client.h render.h render_gl.h stream_cb.h; do
      if [[ ! -e include/mpv/$name ]]; then
        curl -fLsS --retry 3 "https://raw.githubusercontent.com/mpv-player/mpv/v0.42.0/include/mpv/$name" -o "include/mpv/$name.tmp"
        mv "include/mpv/$name.tmp" "include/mpv/$name"
      fi
    done
    sha256sum -c <<'HASHES' || exit 1
9b5516ca355e3a0f158e38f1c556c15dd2b00ad9e9b7cf7164314635a7257664  libmpv_x86_64.zip
3da9b8c61c3fb4e2d76bd248cebf72f3ee830331411b71a76adbd5e05660cc50  include/mpv/client.h
f2550aa29b2e9b20988bd954b4383e9fa05fd9e40d1669fbc6edf2afac603f15  include/mpv/render.h
48662c0ed9872a14dd9e1684105c97f69f94a0414709c254c5d372adc41d2e69  include/mpv/render_gl.h
188e58b6d14383e15a5dffdc4ecebbdfbf2e412b9c099ff21b571f747a8ce32d  include/mpv/stream_cb.h
HASHES
    unzip -qo libmpv_x86_64.zip libmpv.so.2 -d lib
    ln -sfn libmpv.so.2 lib/libmpv.so
    cat > lib/pkgconfig/mpv.pc <<PC
Name: mpv
Description: Video playback client API
Version: 2.6.0
Libs: -L"$root/lib" -lmpv
Cflags: -I"$root/include"
PC
  )
  local rc=$?
  if ((rc != 0)); then return "$rc"; fi
  export ASTRA_MPV_ROOT="$root"
  export PKG_CONFIG_PATH="$root/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
  export LD_LIBRARY_PATH="$root/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
}
astra_mpv_prepare
