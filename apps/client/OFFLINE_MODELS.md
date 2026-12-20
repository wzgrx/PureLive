# PureLive AI 离线模型交付

默认客户端使用 Standard。构建配置没有提供有效清单时，五个条目仅显示参考容量，下载保持关闭。模型文件、镜像地址、本机路径和设备准入结果不通过 WebDAV 或局域网设置同步。

## 准备

只将已核对来源、授权、语言、运行时及模型输入输出的文件放到独立发布目录。每种模型使用下列固定目录。允许只准备其中一部分。每个目录都要带 release.json，生产构建需要维护者审阅原始文件和生成的摘要。生成摘要只用于锁定已核对的内容。

| 目录 | 权重和配套资源 |
| --- | --- |
| silero-vad-v5 | silero_vad.onnx |
| streaming-zipformer-int8 | encoder.onnx、decoder.onnx、joiner.onnx、tokens.txt |
| marian-mt-ja-zh-int8、marian-mt-en-zh-int8、marian-mt-ko-zh-int8 | encoder_model_int8.onnx、decoder_model_int8.onnx、source.spm、target.spm、vocab.json、config.json |

文件命名对照 [Sherpa 流式模型](https://k2-fsa.github.io/sherpa/onnx/pretrained_models/online-transducer/zipformer-transducer-models.html)、[Marian 分词文件](https://huggingface.co/Helsinki-NLP/opus-mt-en-zh/tree/main) 和 [ONNX 拆分模型](https://huggingface.co/Xenova/opus-mt-en-zh/tree/main/onnx)。每项总大小上限 512 MiB。语言和授权按实际权重填写，单语言识别模型仅登记该语言。

release.json 包含 version、runtime、license 三个字符串和 languages、targets 两个语言数组。VAD 使用 languages 为 ["auto"]。VAD 与语音识别的 targets 均为空数组。翻译模型的 languages 与目录中的 ja、en 或 ko 一致，targets 仅填实际支持的 zh-CN 或 zh-TW。

## 选择语音运行库

Standard 默认解析 [speech_standard](../../native/speech_standard/pubspec.yaml)，这里没有任何原生依赖。AI 版使用 [speech_ai](../../native/speech_ai/pubspec.yaml) 和 [sherpa_onnx 2.0.4](https://pub.dev/packages/sherpa_onnx/versions/2.0.4)。在独立的 AI 构建工作树中将 apps/client/pubspec_overrides.ai.yaml 复制为同目录的 pubspec_overrides.yaml，再从 apps/client 解析依赖。已有本机覆盖时只合并 astra_speech 条目。参见 [Dart 工作区依赖覆盖规则](https://dart.dev/tools/pub/workspaces#dependency-overrides-in-a-workspace)。

构建清单与依赖覆盖分别控制产品能力和原生库的打包。Standard 使用无覆盖的独立工作树，禁止复用 AI 的插件注册表、锁文件和构建缓存。集中验收时对照两端的依赖树和成品动态库，确认 Standard 内无 Sherpa 或 ONNX。单独传入 PURELIVE_FLAVOR=ai 不会引入推理依赖。

## 生成构建清单

以下命令在 apps/client 目录执行。将环境变量指向本地权重目录、对应的公开只读 HTTPS 镜像根目录和仓库外的配置文件。网址应以斜线结尾，镜像保持相同的相对路径，直接返回文件内容，支持 Range，禁用重定向和压缩传输。

~~~sh
dart run tool/offline_catalog.dart "$MODEL_ROOT" "$MODEL_BASE_URL" > "$AI_DEFINES"
~~~

确认工具成功退出，再给对应的 AI 客户端构建命令传入 --dart-define-from-file="$AI_DEFINES"。该文件内的地址会随客户端分发，禁止包含私有令牌。Standard 构建省略此参数。

## 安装与恢复

构建清单锁定每个文件的精确长度与 SHA-256。下载依次进入同一版本的 pending 目录，续传时重新核对已完成文件。整组校验成功后一次改名到独立 bundle 目录。切换镜像且内容不变时复用同一组。升级失败时旧版目录保留，使用原清单的客户端仍可再次核对。清理缓存只移除临时下载，删除整个模型会移除该项所有版本。

## 端侧识别

VAD 和 ASR 在安装前分别试加载。VAD 接受静音采样，ASR 走一次完整的静音解码。试加载失败保留已校验的临时数据和旧版目录。只有硬件通过、两组文件齐全且存在 AI 语音运行库时才注册本机语音提供方。每次打开会话前再次复核文件。缺失、损坏或不匹配时停止，不自动切换到付费服务。

直播和录播共用单一端侧语音租约。输入为 16 kHz 单声道有符号小端 PCM16，512 样本一窗。Silero 检出说话后回送最多 320 毫秒上下文。Zipformer 逐块解码，直播允许多次断句，录播只在输入结束时关闭结果流。字幕时间取自播放器或文件音频时间轴。补齐的静音不增加字幕时长。硬件准入后仍需用所选权重实测语种、静音、长句、断流和时间轴跳变。

内存保护取整个进程相对会话启动时的常驻内存增量，可能含播放器等其他分配。实时系数使用识别线程处理时间与输入音频时长的比值。本机 Marian 文本翻译和各平台实机运行仍待完成。试加载和文件校验均不代表语音质量验收。

## 系统温控

直播离线推理、录播音频转写和模型试加载共用[温控监听](lib/offline_thermal.dart)。只在需要时订阅。通过系统压力等级判断负载，不显示猜测的摄氏温度。

- Android 10 起和对应 Android TV 使用 [PowerManager 热状态](https://developer.android.com/reference/android/os/PowerManager#addThermalStatusListener(android.os.PowerManager.OnThermalStatusChangedListener))。严重级别立即停预览，临界及更高等级停止本机推理。
- iOS、iPadOS、macOS 共用 [ProcessInfo 温控通知](https://developer.apple.com/documentation/foundation/processinfo/thermalstatedidchangenotification)。订阅时读取当前等级。
- Linux 按 [thermal sysfs](https://docs.kernel.org/driver-api/thermal/sysfs-api.html) 中各区域的内核阈值采样，间隔三秒。主动散热对应升温，被动降频对应严重，hot 或 critical 对应临界。缺少可用阈值时保留未上报状态。Windows 和 Android 10 以下尚无温控来源。读数缺失不会解除已经触发的温控保护。

严重时保留直播句末识别，暂停预览、录播转写和模型试加载。临界时取消本机推理和等待中的翻译。降温后直播重新检查设备和会话许可，原有内存和持续高负载限制独立保留。录播在录制中心手动继续，从最近可用检查点恢复。已存字幕导出和直播录制不受本机转写暂停影响。需用各平台实测升降级、会话切换、断点恢复与监听释放。
