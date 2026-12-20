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

## 生成构建清单

以下命令在 apps/client 目录执行。将环境变量指向本地权重目录、对应的公开只读 HTTPS 镜像根目录和仓库外的配置文件。网址应以斜线结尾，镜像保持相同的相对路径，直接返回文件内容，支持 Range，禁用重定向和压缩传输。

~~~sh
dart run tool/offline_catalog.dart "$MODEL_ROOT" "$MODEL_BASE_URL" > "$AI_DEFINES"
~~~

确认工具成功退出，再给对应的 AI 客户端构建命令传入 --dart-define-from-file="$AI_DEFINES"。该文件内的地址会随客户端分发，禁止包含私有令牌。Standard 构建省略此参数。

## 安装与恢复

构建清单锁定每个文件的精确长度与 SHA-256。下载依次进入同一版本的 pending 目录，续传时重新核对已完成文件。整组校验成功后一次改名到独立 bundle 目录。切换镜像且内容不变时复用同一组。升级失败时旧版目录保留，使用原清单的客户端仍可再次核对。清理缓存只移除临时下载，删除整个模型会移除该项所有版本。

“已安装”仅表示与当前清单匹配。推理还需要兼容后端和硬件准入。当前尚缺真实权重、推理试加载及各平台运行验证。不要使用已安装数量作为推理可用性指标。
