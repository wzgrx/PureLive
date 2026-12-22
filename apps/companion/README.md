# PureLive Translate Companion

这是独立的桌面翻译主机，供标准版客户端在本机或局域网使用。模型、Python 环境和计算资源归主机管理。已用 Windows 客户端和 WSL 主机验证短视频英文识别及英译中。长录播、跨设备连接和其他语种仍需分别验收。

## 环境和模型

在本目录使用 Python 3.11 或 3.12 的独立虚拟环境。语音识别和文本翻译各自串行，可同时运行，合计最多 8 个在途任务。使用 CPU 时每个模型默认配置两条推理线程。选择 GPU 前请核对本机 [CTranslate2 运行环境](https://opennmt.net/CTranslate2/installation.html) 与驱动。模型能加载后还需用短语音试译，首次推理才会加载部分动态库。若提示检查模型，请确认主机进程能找到与当前引擎匹配的 cuBLAS 和 cuDNN。

~~~sh
python -m venv .venv
~~~

在 Windows PowerShell 中运行 `.\.venv\Scripts\Activate.ps1`，在 macOS 或 Linux 中运行 `source .venv/bin/activate`。安装主机依赖。

~~~sh
python -m pip install -r requirements.txt
~~~

自行准备可用的本地模型。主机启动时检查以下目录，缺少文件会停止启动，客户端不会代为下载权重。

- `--whisper` 使用 [faster-whisper](https://github.com/SYSTRAN/faster-whisper) 可加载的 CTranslate2 模型目录，至少包含 model.bin、config.json、tokenizer.json。多语种语音需使用多语种模型。
- 每个 `--mt` 传入语言对、转换后的 [MarianMT 模型目录](https://opennmt.net/CTranslate2/guides/transformers.html#marianmt) 和同一模型的原始分词器目录。模型目录包含 model.bin 和 config.json。分词器目录包含 source.spm、target.spm、vocab.json 及原有分词配置。当前支持独立的双语模型，可以多次指定此选项。
- 使用日中、英中、韩中模型时分别填 `ja:zh`、`en:zh`、`ko:zh`。繁体中文目标使用 `zh-hant` 对应的模型。极短弹幕的语言检测可能不准确，可以在客户端手动选择原文语言。

## 连接

本机示例仅监听 `127.0.0.1:18765`。请把示例文件夹替换成实际路径。

~~~sh
python server.py --whisper models/asr --mt ja:zh models/ja-zh/ct2 models/ja-zh/tokenizer --pair
~~~

局域网需明确指定主机的内网 IPv4 地址、证书链和私钥。证书须受客户端信任且覆盖实际访问的地址。`--advertise studio` 会在指定网卡上发布 `_purelive-tr._tcp`，客户端使用 `studio.local` 连接。使用 IP 证书时省略发布参数并手动输入主机地址。

~~~sh
python server.py --bind 192.168.1.24 --port 18765 --cert certs/fullchain.pem --key certs/key.pem --advertise studio --whisper models/asr --mt ja:zh models/ja-zh/ct2 models/ja-zh/tokenizer --pair
~~~

1. 进入客户端的「实时字幕与翻译 → 局域网翻译主机」。在终端输入 `p` 并回车可重新发放配对码。手动输入六位码或扫描终端二维码后确认主机地址。二维码只在局域网模式显示。电视接受手机代填地址，六位码仍在电视上输入。
2. 两种方式共享一次授权，有效期 120 秒，最多尝试 5 次。成功后任一方式均失效。设备凭据由客户端本机保存，主机将校验摘要存入用户目录下的 `.purelive-companion/devices.json`。请勿分享终端截图。旧主机已有配置继续使用，重新输入旧版长期凭据时需加 `token:` 前缀。
3. 更换设备或清除全部配对时，先用 Ctrl+C 停止主机，再运行 `python server.py --revoke-all`，重启并重新配对。请勿在同一用户目录并行运行多个主机进程。

## 协议与限制

配对完成后检查健康、可用能力和模型目录。识别使用 16 kHz 单声道 PCM。直播从 4 秒分段开始，主机忙时按待处理的输入量临时扩到最多 10 秒，追上后缩回。录播仍按最多 12 秒分段。窗口满时优先在靠近结尾的连续停顿处切分，保留下一句的起音。背景噪声较强或说话连续时仍按窗口上限切分。主机收到时间定位时先处理上一段剩余音频，再应用新时间。

主机收到直播断句后立即处理。若前一次识别期间已有多句完整语音排队，客户端通过 `input.clock` 的可选字段 `after_pause` 标记同一来源内的停顿。主机仅合并相隔 0 至 1 秒、总长不超过 10 秒的完整片段，补回对应时长的静音以保留时间码。不会等下一句话。模型可能将相邻语句放在同一条字幕中。旧客户端、换源、时钟跳变和录播仍独立处理。

直播在识别期间继续接收音频。同批多条字幕会依次显示，保留原始时间码。接收队列限制为 1024 条消息和 384000 字节，超过上限会提示繁忙并结束该次翻译。关闭直播识别时丢弃尚未处理的输入，已经运行的模型调用会自然结束。模型故障时，检查主机环境，恢复服务后在原房间的翻译面板点“重试”。请使用原有的配对记录和地址。语种或音频格式不匹配时需要检查设置。

客户端按主机确认控制录播发送量，最终字节数不符会中止该次任务。窗口长度不含模型推理耗时。首个 CUDA 实时语音会话会在接收语音期间用本地静音样本预热识别模型，结果直接丢弃。CPU、录播任务和纯文本翻译不触发预热。首次出字时间仍受设备、分句和模型影响，长句跨段时需检查断词和时码。

主机按语言对批量翻译，术语表按最长字面命中保留指定译文。当前没有跨句上下文推理和逐字预览。部署在局域网时，所选音频和翻译文字会传给该主机。主机取不到匹配模型时返回错误，不转发到付费服务。

集中验证时从此目录运行 `python -m unittest test_protocol`。协议用例用内存样例检查流程，实际模型、局域网 TLS、扫码、中文排版、CPU 与显卡吞吐量需分别验证。
