# Linux libmpv 0.42 / FFmpeg 9.1

在独立AlmaLinux8/manylinux2_28构建目录中复建，保留glibc2.28上限。`provenance.json`记录稳定源码和补丁，`build.sh`运行在`/workspace`；依赖环境来自录制构建器fac2076的工具镜像，并安装字体、X11、EGL、VAAPI、VDPAU、PulseAudio、LCMS开发包和Meson1.12.1。

先由`tools/ffmpeg_kit/rebuild/`准备OpenSSL等静态依赖，复制`prebuilt/linux-x86_64/libraries`至新工作目录；按provenance中的版本准备`sources/`下的FFmpeg、mpv、libplacebo（含子模块）、libass、dav1d和XPresent源码。分别向FFmpeg应用`../ffmpeg_system_ca.patch`、向mpv应用`mpv_cxx_link.patch`，挂载新目录至容器`/workspace`后执行`bash build.sh`。

mpv的X11后端启用GPL以保留VAAPI/VDPAU；FFmpeg未启用GPL组件。Flutter管理主窗口并提供GL上下文，mpv不创建Wayland窗口；保留EGL DMA-BUF互操作。XPresent静态链接，避免为客户端新增系统动态依赖。静态libplacebo包含C++数值转换代码，因此显式使用C++链接器并禁止未解析符号；不能以“共享库生成成功”替代实际加载。

Linux默认从常见系统CA文件加载信任来源，保留显式CA文件及SSL_CERT_FILE/SSL_CERT_DIR选择。真实HTTPS解码需与下载工具代理环境区分；不关闭TLS验证。原设备GPU兼容性仍需各设备复测。

## 5.8.0：内嵌解码与可选 PipeWire

Linux内嵌播放固定使用libmpv，显式关闭视频的null仍保留。默认请求auto-copy，兼容的硬解家族使用copy路径；GL纹理渲染与解码开关独立，GL失败仍走现有软件渲染回退。原设置值不改写。原机显卡/驱动与CPU降幅未实测，实际解码器以播放器信息为准。

FFmpeg显式启用ffnvcodec/cuda/nvdec/cuvid并关闭NVENC。n11.1.5.4是FFmpeg9.1与mpv0.42接受的维护API分支，支持常见H.264/HEVC/AV1解码并维持470.57.02驱动API基线；新GPU仍须其厂商支持的驱动。实现由用户驱动提供，客户端不捆绑NVIDIA驱动；13.1头文件会抬高驱动要求至610，本次保持解码兼容基线。[官方兼容头文件说明](https://raw.githubusercontent.com/FFmpeg/nv-codec-headers/n11.1.5.4/README)

准备provenance中的两个额外源码目录：sources/nv-codec-headers与sources/pipewire-0.3.57。复制prepare_optional_headers.py至/workspace，与build.sh一起使用；mpv除原C++链接补丁外再应用mpv_pipewire_optional.patch。新FFmpeg构建目录为build/ffmpeg-hw-runtime，输出在out-hw-runtime，旧构建保留。

PipeWire仅使用0.3.57编译头文件，运行时可选加载系统libpipewire-0.3.so.0；没有新增该库的DT_NEEDED，不捆绑配置、SPA插件或守护进程。缺库、符号不全、版本过旧、无服务或无sink时保留Pulse自动回退。手工强制pipewire仍是明确选择。自动顺序沿用上游，系统PipeWire可用时优先使用它；同时保留libpulse依赖用于兼容回退，加载了libpulse不表示当前正在使用Pulse输出。

原生验收用独立Ubuntu26.10容器、PipeWire1.6.8/WirePlumber0.5.17、虚拟sink与生成立体声440Hz音频；未启动pipewire-pulse，未接入主机声卡或GPU。强制与自动输出current-ao均为pipewire，实际PCM频率440.0Hz；上述五种回退均使用私有Pulse继续播放。新库还通过未知TLS CA拒绝、显式测试CA接受。probe_runtime.c是仅供生成媒体与私有服务使用的CAPI探针，实际客户端验收另行执行。
