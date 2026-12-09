# V02.102 Linux硬解复测失败重新跟进

来源：[300复测](https://github.com/wzgrx/PureLive/issues/300#issuecomment-7386356635)。作者确认5.8.0仍无法硬解、CPU高；PipeWire正常。已重新打开，当前原GPU/驱动/编码日志不足，不能把全部问题标作解决。

## 已确认并修正的选项合同

Linux嵌入输出原生策略一直使用libmpv，显式null除外；设置却仍列出会被转换的外部窗口输出。现只展示本端实际选项，旧gpu/gpu-next偏好保留，明确说明实际使用libmpv；其他平台不改。

实际选中库未编入Vulkan时，Linux不再提供这两个解码选项；旧设置保持，播放请求兼容auto-copy。未知、无法完整枚举或有Vulkan的自定义库不据此排除。初始化后对当前NativePlayer实例的准确库只读枚举，构造和open采用同一元信息；null实例不借另一全局库。默认真实VideoController不变。

## 仍需原设备的部分

FFmpeg/MPV实际包含VAAPI、VDPAU、NVDEC，ASM/SSE/AVX与O3及运行时SIMD分派存在，未证明漏编或缺优化。编译能力不代表显卡/驱动/编码能用，copy模式也可能保留CPU成本。沿用实际/请求hwdec、interop、编码/尺寸/FPS及初始化日志，不新增重复诊断、不猜GPU、不做无因果内核改动。
