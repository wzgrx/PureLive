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

## 选择端侧运行库

Standard 默认解析 [speech_standard](../../native/speech_standard/pubspec.yaml)，这里没有任何原生依赖。AI 版使用 [speech_ai](../../native/speech_ai/pubspec.yaml) 和 [sherpa_onnx 2.0.4](https://pub.dev/packages/sherpa_onnx/versions/2.0.4)。在独立的 AI 构建工作树中将 apps/client/pubspec_overrides.ai.yaml 复制为同目录的 pubspec_overrides.yaml，再从 apps/client 解析依赖。Apple AI 构建使用 pubspec_overrides.ai_apple.yaml 并一同合并 astra_ort 覆盖。Android、Windows 和 Linux 复用语音插件随包运行库的 C API 17，Apple AI 通过独立原生资源装载。已有覆盖时保留其他本机配置。参见 [Dart 工作区依赖覆盖规则](https://dart.dev/tools/pub/workspaces#dependency-overrides-in-a-workspace)。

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

内存保护取整个进程相对会话启动时的常驻内存增量，可能含播放器等其他分配。实时系数使用识别线程处理时间与输入音频时长的比值。各平台真实模型推理仍待验收。试加载和文件校验均不代表语音质量验收。

## 本机文本翻译

[翻译队列](lib/offline_text.dart) 与语音独立注册。一个双语包对应一种源语言和一个实际中文目标。简繁体分别标注，模型不做额外字形转换。自动模式优先使用语音给出的语种，缺失时按假名、韩文和拉丁字母做有限推断。仅汉字和混合假名与韩文等情况需指定语种。术语按最长字面匹配优先，按原顺序拼接未命中片段的翻译。跨语言切换先释放当前模型，空闲 20 秒释放，队列上限 12 项。

[分词与贪心解码](../../native/speech_ai/lib/marian.dart) 只接受共享词表的 Marian。source.spm 与 target.spm 分别核对词表覆盖。源词片用 vocab.json 映射，末尾补 EOS。config.json 需声明 model_type 为 marian、vocab_size、max_position_embeddings、eos_token_id、pad_token_id 和等于 pad_token_id 的 decoder_start_token_id。仅支持词片空白标记解码。连续编号的共享词表须包含 <unk>、</s> 和 <pad>。不接受需要语言前缀或独立解码词表的包。

[推理接口](../../native/speech_ai/lib/marian_ort.dart) 只支持单批、无缓存的两张图。编码器输入 int64 input_ids 和可选 attention_mask，输出 last_hidden_state。解码器输入 input_ids 或 decoder_input_ids 之一、encoder_hidden_states 及可选 encoder_attention_mask、decoder_attention_mask。输出 float32 logits，维度为 1 × 步数或单步 × 词表大小。每张图使用一个计算线程。每个片段限 128 个位置，未结束的译文丢弃。安装试加载执行编码与首个解码步。模型授权、词表对应关系、翻译质量、内存、各端动态库加载与流畅度需集中验收。

### 语言选择与录播

设置与电视菜单均支持选择源语言和目标语言。自动模式优先读取字幕轨或语音识别输出的语种，手动选择优先于检测。直播、可见聊天与醒目留言按真实语对选择翻译包。遇到不支持的消息保留原文，同批其他消息继续。日语仅含汉字时可手动选择日语。拉丁字母只能提供英文启发式判断，无法区分所有外语。

录播需要语音识别模型和翻译模型有共同源语言。仅原文导出只检查语音识别，已有日志直接导出独立处理。录播提交时固定适用的本机术语，只有正在观看同一房间且主播名匹配时才应用主播级术语。录播检查点仅保存配置摘要。验证时覆盖简繁语对交叉、第二个语言包热安装和删除、语言切换后的迟到结果、混合文字批次及电视遥控焦点。

## 系统温控

直播离线推理、录播音频转写和模型试加载共用[温控监听](lib/offline_thermal.dart)。只在需要时订阅。通过系统压力等级判断负载，不显示猜测的摄氏温度。

- Android 10 起和对应 Android TV 使用 [PowerManager 热状态](https://developer.android.com/reference/android/os/PowerManager#addThermalStatusListener(android.os.PowerManager.OnThermalStatusChangedListener))。严重级别立即停预览，临界及更高等级停止本机推理。
- iOS、iPadOS、macOS 共用 [ProcessInfo 温控通知](https://developer.apple.com/documentation/foundation/processinfo/thermalstatedidchangenotification)。订阅时读取当前等级。
- Linux 按 [thermal sysfs](https://docs.kernel.org/driver-api/thermal/sysfs-api.html) 中各区域的内核阈值采样，间隔三秒。主动散热对应升温，被动降频对应严重，hot 或 critical 对应临界。缺少可用阈值时保留未上报状态。Windows 和 Android 10 以下尚无温控来源。读数缺失不会解除已经触发的温控保护。

严重时保留直播句末识别，暂停预览、录播转写和模型试加载。临界时取消本机推理和等待中的翻译。降温后直播重新检查设备和会话许可，原有内存和持续高负载限制独立保留。录播在录制中心手动继续，从最近可用检查点恢复。已存字幕导出和直播录制不受本机转写暂停影响。需用各平台实测升降级、会话切换、断点恢复与监听释放。

## 下载队列与空间

[下载队列](lib/offline_model_transfer.dart)逐项执行空间检查、下载、校验和试加载，取消排队不打断当前任务。按同卷临时文件实际大小扣除可续传部分，额外留出 1 MiB 给清单和文件系统分配。该数值是下载前的估算。其他应用占用空间仍可能导致写入失败。重试时重新检查文件和空间。

[容量查询](lib/offline_device.dart)只在用户发起安装时读取目标卷。Android 与电视使用应用目录的可用空间，Linux 使用 statvfs，Windows 使用 GetDiskFreeSpaceExW，Apple 使用 [ModelStorage.swift](apple/ModelStorage.swift) 和 [iOS](ios/Runner/PrivacyInfo.xcprivacy)、[macOS](macos/Runner/PrivacyInfo.xcprivacy) 主程序清单中的 [E174.1](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)。容量未知或空间不足时显示原因，保留可续传文件。磁盘读数仅在本机判断。

清理临时缓存跳过已安装的模型、已排队和进行中的任务。删除已安装模型需再次确认，并在执行前检查直播和录制占用。校验失败和试加载失败仍可重试，即使下载进度已到 100% 也不计作安装完成。
