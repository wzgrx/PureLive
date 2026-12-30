import 'package:material_ui/material_ui.dart';

import '../design64/liquid_glass_surface64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'ext_blueprint64_compliance.dart';
import 'framework.dart' show SurfaceSpec64;

/// Pack 11 (`mainline_v611` — 5 identities / 20 stages / 60 boards) syncing
/// PureLive Studio 6.4 with `origin/master` v6.1.1+6102 (`413f5467c`):
/// - `translation.pinned_settings`: Pinned-preview Cat 1-4 translation settings
/// - `translation.companion_host`: Built-in Desktop Companion Host & TLS pairing
/// - `mini.translated_window`: Full-form-factor mini-window translated danmaku & captions
/// - `translation.lease_isolation`: Owner-scoped lease handoff & cross-room isolation
/// - `system.v611_qa_matrix`: v6.1.1 16 real-device QA fixes & 313B QA matrix
Widget? buildExtMainlineV61164(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  final cfg = _pack11Specs[spec.id];
  if (cfg == null) return null;
  return BpSurfaceView64(
    key: ValueKey('${spec.id}::${spec.stage}'),
    spec: spec,
    config: cfg,
    onBack: onBack,
    onNavigate: onNavigate,
    onToast: onToast,
    previewBuilder: (t, st) => _buildMainlineV611Preview(spec, t, st),
  );
}

Widget? _buildMainlineV611Preview(
  SurfaceSpec64 spec,
  PureLiveTokens64 t,
  BpStageSpec64 st,
) {
  switch (spec.id) {
    case 'translation.pinned_settings':
      final isWide = st.id == 'wide_split' || spec.width >= 760;
      final previewBox = DecoratedBox(
        decoration: ShapeDecoration(
          color: const Color(0xFF0E1420),
          shape: SurfaceScale64.squircle(
            12,
            side: BorderSide(color: t.accent.withValues(alpha: 0.42)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  bpPill64(t, isWide ? '348px 左固预览' : '顶部固定实时预览', t.accent),
                  const Text(
                    '18 ms · 实时同步',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFF64D69A),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFeatures: bpTabular64,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: const Color(0xB8090D16),
                  shape: SurfaceScale64.squircle(8),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Column(
                    children: [
                      Text(
                        '今晚决赛加时赛马上开始，全员准备！',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Finals overtime starting now, everyone get ready!',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xD1FFFFFF),
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final modeBar = Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          bpPill64(
            t,
            '本机离线 · Hy-MT3',
            st.id == 'cloud_byok' ? t.inkMuted : t.accent,
          ),
          bpPill64(
            t,
            '云端 API · BYOK',
            st.id == 'cloud_byok' ? t.accent : t.inkMuted,
          ),
          bpPill64(t, '局域网主机 · 18765', t.inkMuted),
        ],
      );
      return bpCard64(
        t,
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: previewBox),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 6,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '独立滚动配置区 · 拖动滑块预览常驻不动',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: t.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        modeBar,
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  previewBox,
                  const SizedBox(height: 8),
                  modeBar,
                ],
              ),
      );

    case 'translation.companion_host':
      final isTls = st.id == 'tls_pinned_pair';
      final isErr = st.id == 'pairing_error_401';
      final isLan = st.id == 'lan_http_warn';
      final badgeColor = isErr
          ? t.danger
          : isLan
          ? t.warning
          : isTls
          ? t.success
          : t.accent;
      final endpoint = isTls
          ? 'https://192.168.1.10:18765'
          : isLan
          ? 'http://0.0.0.0:18765 (LAN 明文)'
          : 'http://127.0.0.1:18765';
      return bpCard64(
        t,
        borderColor: badgeColor.withValues(alpha: 0.45),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    endpoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                      fontFeatures: bpTabular64,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                bpPill64(
                  t,
                  isErr
                      ? 'HTTP 401 / 429'
                      : isTls
                      ? 'SHA-256 已锁'
                      : '6 位一次性码',
                  badgeColor,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                bpPill64(t, '配对码 482 917 · 5 分钟有效', t.accent),
                bpPill64(t, 'GET /v1/speech 16kHz WS · 1 路', t.success),
                bpPill64(
                  t,
                  isTls ? 'TLS 握手 31 ms' : 'POST /v1/translate <=16 句',
                  badgeColor,
                ),
              ],
            ),
          ],
        ),
      );

    case 'mini.translated_window':
      final compact = st.id == 'compact_240';
      final avoid = st.id == 'controls_avoid';
      final sysPip = st.id == 'system_pip';
      final bottomInset = sysPip ? 8.0 : (avoid ? 44.0 : 32.0);
      return bpCard64(
        t,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 228 : 340),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: const Color(0xFF0A101B),
                  shape: SurfaceScale64.squircle(
                    12,
                    side: BorderSide(
                      color: const Color(0xFF5B93F5).withValues(alpha: 0.55),
                      width: 1.2,
                    ),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const Positioned(
                      left: 8,
                      top: 7,
                      right: 8,
                      child: Row(
                        children: [
                          Icon(
                            Icons.fiber_manual_record_rounded,
                            size: 9,
                            color: Color(0xFFEF4444),
                          ),
                          SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              '译 · 原：太强了这波操作 · Insane clutch play!',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: bottomInset,
                      child: Center(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: const Color(0xB8080C14),
                            shape: SurfaceScale64.squircle(
                              8,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.16),
                                width: 0.5,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 6 : 8,
                              vertical: compact ? 3 : 4,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '正在推进高地，注意左侧视野',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact ? 10.5 : 11.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.22,
                                  ),
                                ),
                                if (!compact) ...[
                                  const SizedBox(height: 1),
                                  const Text(
                                    'Pushing high ground, watch left flank',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Color(0xD1FFFFFF),
                                      fontSize: 10,
                                      height: 1.22,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!sysPip)
                      Positioned(
                        left: 6,
                        bottom: 6,
                        right: 6,
                        child: Row(
                          children: [
                            _miniChip('弹幕', false),
                            const SizedBox(width: 6),
                            _miniChip('翻译开', true),
                            const SizedBox(width: 6),
                            if (avoid)
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: _miniChip('音量 72% · 44dp', false),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

    case 'translation.lease_isolation':
      return bpCard64(
        t,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            bpPill64(t, 'RoomRuntime (Owner A)', t.accent),
            bpPill64(
              t,
              st.id == 'pip_handoff'
                  ? 'Overlay/PiP 活跃保活'
                  : 'PlayerView (Owner B)',
              t.success,
            ),
            bpPill64(
              t,
              st.id == 'srt_pts_zero'
                  ? '.bilingual.srt 00:00:00'
                  : 'roomKey + sourceText 隔离',
              t.accent,
            ),
          ],
        ),
      );

    case 'system.v611_qa_matrix':
      return Align(
        alignment: Alignment.centerLeft,
        child: LiquidGlassSurface64(
          borderRadius: 12,
          useSquircle: true,
          tintColor: t.accentSoft,
          borderColor: t.accent.withValues(alpha: 0.4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Text(
              st.id == 'qa_space_313b'
                  ? '主线 313,128,816,000 空间 (1,015 任务 / 7,262 对) <-> 6.4 32,000 票据 (8,548 对 / 62 锚点)'
                  : 'Redmi ARM64 35 源 0 崩 · 30m 压测 PSS -146.0 MB · 峰值 39.7°C · 0 重复 / 0 串味',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: t.onAccentSoft,
                fontFeatures: bpTabular64,
              ),
            ),
          ),
        ),
      );
  }
  return null;
}

Widget _miniChip(String label, bool active) {
  return DecoratedBox(
    decoration: ShapeDecoration(
      color: active ? const Color(0xFF5B93F5) : const Color(0x99121826),
      shape: SurfaceScale64.squircle(
        8,
        side: BorderSide(
          color: Colors.white.withValues(alpha: active ? 0.45 : 0.18),
          width: 0.6,
        ),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          fontFeatures: bpTabular64,
        ),
      ),
    ),
  );
}

const _pack11Specs = <String, BpBoardSpec64>{
  'translation.pinned_settings': BpBoardSpec64(
    '实时字幕顶固预览设置页 · Cat 1–4',
    'v6.1.1+6102 · 顶固/348px 左固预览 · 26 模型目录 · 魔搭 SHA-256 直连',
    [
      BpStageSpec64(
        'main', '顶固预览', 'Cat 1–4 重构', BpTone64.accent,
        '窄屏 (<760px) 顶部固定实时预览 + 独立滚动长列表设置',
        '下滑调节字号、颜色、底衬透明度、描边与发光时顶部预览画布常驻不动，支持一键折叠；01 基础与三推理模式清晰分栏。',
        Icons.subtitles_rounded,
        [('模型清单', '26 个', 26, BpTone64.accent), ('推理模式', '3 档切换', 3, BpTone64.success), ('B站实测延迟', '18 ms', 18, BpTone64.success), ('魔搭直连', 'SHA-256', 1, BpTone64.accent)],
        [
          ('01 基础与推理模式：本机离线 / 云端 API / 局域网主机', '默认关闭总开关，支持源语自动检测、目标语种与原字幕优先', '三模式', BpTone64.accent, Icons.tune_rounded, true, false),
          ('02A 设备性能推荐与国内镜像加速', '按 8 端硬件推荐 3 档配置；魔搭 ModelScope / hf-mirror 校验官方 SHA-256', '国内直连', BpTone64.success, Icons.speed_rounded, false, false),
          ('03 外观预设与隐私隔离', '清爽/影院/高对比/默认预设、描边发光、黑箱词库与同步隔离', '实时生效', BpTone64.accent, Icons.palette_rounded, false, false),
        ],
        actionLabel: '实时测速并刷新状态', actionToast: '云端/本地状态已实时刷新 · B站语音字幕 18 ms',
      ),
      BpStageSpec64(
        'wide_split', '宽屏左固', '>=760 · 348px', BpTone64.accent,
        '宽屏 (>=760px) 348px 左固预览 + 右侧独立滚动配置栏',
        '平板与桌面端自动切为左右分栏：左侧 348px 固定双语与横屏锚点预览，右侧独立滚动；TV 方向键自动跳过预览区防焦点死角。',
        Icons.splitscreen_rounded,
        [('左固宽度', '348 px', 348, BpTone64.accent), ('草稿同步', '0 延迟', 0, BpTone64.success), ('TV 跳焦', '防死角', 1, BpTone64.success), ('重绘边界', '分节隔离', 1, BpTone64.accent)],
        [
          ('ValueNotifier 草稿实时驱动预览', '滑动字号/透明度即时渲染预览，松手后原子落盘偏好与横竖屏锚点', '60fps', BpTone64.success, Icons.touch_app_rounded, true, false),
          ('退役模型一键安全清理入口', '清理已淘汰 HY-MT1.5 / 旧川渝 Paraformer / 旧 Zipformer，不误删现役权重', '安全释放', BpTone64.warning, Icons.cleaning_services_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'cat1_tinyasr', 'Cat 1 离线矩阵', 'TinyASR 11 包', BpTone64.success,
        'Silero VAD v6.3 + X-ASR 480ms + Peel Listen 1 + TinyLID/TinyASR v10',
        '集成 purelive_tinyasr 0.1.0 Rust FFI：TinyLID v10 (3.7 MB / 78 语) 自动路由 11 个 TinyASR 语言包 (30-38 MB)，英语新增 Peel Listen 1 (44/68 MB) 热词增强。',
        Icons.graphic_eq_rounded,
        [('TinyLID v10', '3.7 MB · 78语', 3.7, BpTone64.success), ('TinyASR 包', '11 语言包', 11, BpTone64.accent), ('Peel Listen 1', '44 / 68 MB', 44, BpTone64.success), ('Parakeet 110M', 'P50 58ms', 58, BpTone64.accent)],
        [
          ('X-ASR 480ms + Paraformer + CT-Transformer', '中英流式默认首选，普通话专精回退，标点恢复实测 2-4 ms', 'Apache-2.0', BpTone64.success, Icons.mic_rounded, true, false),
          ('SenseVoice / Parakeet 0.6B v3 / Nemotron 0.6B EN / Dolphin', '桌面 25 语旗舰与东南亚/中东 40 语 + 22 方言全补盲', '全语种', BpTone64.accent, Icons.public_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'cloud_byok', 'Cat 3 BYOK 云端', '9 语音预设', BpTone64.accent,
        'BYOK 文本与 9 路独立语音预设 + 实时测速刷新与预算护栏',
        '支持 OpenCode Go (DeepSeek 1214)、OpenAI、DeepSeek、Qwen-MT、Gemini、DeepL 与 9 路独立语音预设（Groq/百炼/Deepgram/硅基流动/本机独显）。',
        Icons.cloud_done_rounded,
        [('语音预设', '9 路独立', 9, BpTone64.accent), ('密钥存储', '本地加密', 1, BpTone64.success), ('测速刷新', '即时回显', 1, BpTone64.success), ('预算护栏', '会话+日限', 2, BpTone64.warning)],
        [
          ('阿里云百炼 Qwen3-ASR-Realtime / Deepgram Nova-3 (16kHz WS)', '支持流式 WSS、WAV input_audio 与可选 OpenAI 24kHz WS', '16kHz WS', BpTone64.accent, Icons.stream_rounded, true, false),
          ('OpenCode Go DeepSeek 1214 / DeepL 术语表 / llama-server 18080', '隔离服务商草稿，测速完成后通过 ListenableBuilder 即时刷新状态', 'BYOK 就绪', BpTone64.success, Icons.vpn_key_rounded, false, false),
        ],
      ),
    ],
  ),
  'translation.companion_host': BpBoardSpec64(
    '桌面内置 Companion 翻译主机与 TLS 配对',
    'Desktop Server 18765 · 6 位一次性配对码 · HTTP 局域网自愿开关 vs 固定 TLS 指纹',
    [
      BpStageSpec64(
        'main', '主机运行态', '127.0.0.1:18765', BpTone64.accent,
        '桌面内置 Companion 主机：手机/TV 卸载 Hy-MT3 7B / 30B-A3B 推理',
        '默认仅监听本机回环 127.0.0.1:18765，生成 5 分钟有效 6 位一次性配对码，自动广播已装 Hy-MT3 与离线 ASR 能力及活跃语音连接数。',
        Icons.dns_rounded,
        [('默认端口', '18765', 18765, BpTone64.accent), ('配对码有效期', '5 分钟', 5, BpTone64.success), ('单批翻译上限', '16 句', 16, BpTone64.accent), ('语音协议', '16kHz WS', 16, BpTone64.success)],
        [
          ('GET /v1/health · /v1/capabilities · /v1/models', '免鉴权健康发现 + Bearer Token 保护能力与模型清单', 'v6.1.0 API', BpTone64.accent, Icons.api_rounded, true, false),
          ('POST /v1/translate + GET /v1/speech', '支持 5 句上下文、256 术语与 16kHz mono pcmS16le 流式转写', '运行中', BpTone64.success, Icons.swap_horiz_rounded, false, false),
        ],
        actionLabel: '刷新 6 位一次性配对码', actionToast: '已轮换 6 位配对码（5 分钟有效，旧码即时作废）',
      ),
      BpStageSpec64(
        'lan_http_warn', 'LAN 明文警示', 'allowInsecureLan', BpTone64.warning,
        '局域网明文 HTTP (0.0.0.0:18765) 需显式自愿开启并提示风险',
        '内置控制器默认不注入 TLS 证书，开启局域网访问时绑定 0.0.0.0:18765 并强警示：仅限受信家庭 Wi-Fi，公网访问必须经 TLS 反向代理。',
        Icons.wifi_protected_setup_rounded,
        [('监听地址', '0.0.0.0', 0, BpTone64.warning), ('传输模式', '明文 HTTP', 0, BpTone64.warning), ('运行期锁定', '禁改开关', 1, BpTone64.accent), ('令牌鉴权', 'Bearer 强制', 1, BpTone64.success)],
        [
          ('局域网访问开关仅停机态可切换', '运行期间禁用 LAN 切换防止监听竞态，自动展示本机非回环 IPv4', '安全约束', BpTone64.warning, Icons.warning_amber_rounded, true, false),
          ('Ollama (11434) / llama-server (8080) 协同卸载', '桌面端运行 Hy-MT3 7B (16GB) / 30B-A3B (32GB) 供移动与电视共享', '7B / 30B', BpTone64.accent, Icons.computer_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'tls_pinned_pair', 'TLS 指纹锁定', '握手 31 ms', BpTone64.success,
        '自签 HTTPS/WSS + 64 位十六进制 SHA-256 证书指纹预发送固定校验',
        '配对页支持填入 64 位 SHA-256 指纹并在发送前校验（覆盖 HTTPS 与 WSS）；先探测握手通过再加密持久化凭据，失败绝不覆盖既有配置。',
        Icons.verified_user_rounded,
        [('TLS 实测握手', '31 ms', 31, BpTone64.success), ('指纹长度', '64 Hex', 64, BpTone64.accent), ('覆盖信道', 'HTTPS+WSS', 2, BpTone64.success), ('凭据保存', '探测先通', 1, BpTone64.success)],
        [
          ('POST /v1/pair 交换 64-hex Bearer Token + tls_fingerprint', '6 位码触发自动回填指纹并执行 testConnection() 实测延迟', '已配对', BpTone64.success, Icons.lock_rounded, true, false),
          ('解除配对一键清空本地加密令牌与字段', '关停主机时同步清理令牌、取消翻译任务、关闭 WS 并释放 Hy-MT 租约', '零泄漏', BpTone64.accent, Icons.link_off_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'pairing_error_401', '鉴权拒绝 401/429', '安全拦截', BpTone64.danger,
        '错码 401 拦截 + 1 分钟 5 次失败触发 429 限流 · 脱敏诊断面板',
        '实机已验证错误配对码返回 401、连续 5 次失败返回 429，强停 Companion 主机零并发释放崩溃，诊断面板自动脱敏密钥信息。',
        Icons.gpp_bad_rounded,
        [('错码响应', 'HTTP 401', 401, BpTone64.danger), ('限流阈值', '5次/分->429', 429, BpTone64.danger), ('强停崩溃', '0 次', 0, BpTone64.success), ('已有配置', '完整保留', 1, BpTone64.success)],
        [
          ('错误配对码或过期 5 分钟码直接 401 拒绝', '保留原有已保存配置不被污染，输入与按钮在探测期间锁定防重入', 'BLOCKED', BpTone64.danger, Icons.block_rounded, true, false),
          ('重配对成功即原子替换活跃 Bearer Token', '旧令牌立即失效，杜绝过期客户端继续调用 /v1/translate', '单活令牌', BpTone64.accent, Icons.security_rounded, false, false),
        ],
      ),
    ],
  ),
  'mini.translated_window': BpBoardSpec64(
    '全形态小窗翻译弹幕与防遮挡迷你字幕',
    '应用内悬浮窗 · Android 浮窗 · 系统 PiP · 桌面小窗 · 160ms 智能避让',
    [
      BpStageSpec64(
        'main', '标准小窗翻译', '译·原 + 字幕', BpTone64.accent,
        '四形态小窗共享翻译层：单行「译 · 原」弹幕 + 底部紧凑双语字幕',
        '小窗弹幕按 36 条上限、3s 保鲜与 350ms 节流输出「译 · 原」，底部字幕以 0.72 透明深底 + 8px 圆角呈现，右上/左下提供独立翻译快捷切换键。',
        Icons.picture_in_picture_alt_rounded,
        [('弹幕队列', '36 条 / 3s', 36, BpTone64.accent), ('节流间隔', '350 ms', 350, BpTone64.accent), ('字幕底衬', '0.72 Alpha', 72, BpTone64.success), ('快捷按钮', '#5B93F5', 1, BpTone64.accent)],
        [
          ('小窗显示弹幕 / 小窗显示实时字幕 / 小窗弹幕实时翻译', '3 个独立持久化开关（enablePipDanmaku / enablePipCaptions / enablePipDanmakuTranslate）', '三独立开关', BpTone64.accent, Icons.toggle_on_rounded, true, false),
          ('mini-translate-toggle 原子切换小窗翻译与字幕', '全局翻译开启时显现；点按即显示控制栏并同步切换小窗弹幕译文与迷你字幕', '一键切换', BpTone64.success, Icons.translate_rounded, false, false),
        ],
        actionLabel: '切换小窗翻译与字幕', actionToast: '小窗弹幕实时翻译与迷你语音字幕已同步切换',
      ),
      BpStageSpec64(
        'compact_240', '<240dp 折叠', '单行译文模式', BpTone64.success,
        '窄小窗 (<240dp) 自动折叠双语字幕为单行译文 · 字号 10.5sp',
        '当小窗宽度低于 240dp 时自动隐藏次行原文、收紧内边距为 6×3dp（高 <110dp 时纵向 2dp），确保极小画中画画面清晰不挤爆。',
        Icons.compress_rounded,
        [('折叠阈值', '<240 dp', 240, BpTone64.accent), ('主字号', '10.5 sp', 10.5, BpTone64.success), ('内边距', '6 × 3 dp', 6, BpTone64.accent), ('高度 <145', '控栏让位', 145, BpTone64.warning)],
        [
          ('三档响应式字号：<240 (10.5/10) · 240-360 (11.5/10) · >=360 (13/11)', '双语自动去重，原文为空或译文相同仅显一行，高度 <145 显控栏时自动抑制防遮挡', '自适应', BpTone64.success, Icons.aspect_ratio_rounded, true, false),
          ('保留表情、标记用户与撤回状态', '通过 RepaintBoundary(mini-danmaku) 复用 StyledDanmakuOverlay 零冗余重绘', '低开销', BpTone64.accent, Icons.auto_awesome_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'controls_avoid', '160ms 防遮挡', '6 / btn+14 / 44dp', BpTone64.accent,
        '160ms easeOutCubic 动态底边距避让：控制栏与桌面音量条零重叠',
        '桌面音量条弹出时优先抬升至 44dp，底栏控件展开时抬升至 buttonSize+14dp，控栏隐藏 3s 后平滑回落 6dp。',
        Icons.layers_clear_rounded,
        [('抬升动画', '160 ms', 160, BpTone64.accent), ('音量条避让', '44 dp', 44, BpTone64.success), ('底控栏避让', 'btn+14 dp', 50, BpTone64.accent), ('空闲回落', '6 dp', 6, BpTone64.success)],
        [
          ('优先级：桌面音量条 44dp > 底部控栏 buttonSize+14dp > 空闲 6dp', 'bottomInset 钳位 [4, max(4, height-28)]，任意缩窗比例零裁剪', '零遮挡', BpTone64.success, Icons.vertical_align_top_rounded, true, false),
          ('左下角控件顺序：弹幕 -> 翻译 -> 可选系统 PiP（6dp 间距）', '右下角保留桌面置顶与拖拽缩放手柄，控栏 200ms 淡出且隐藏态忽略误点', '统一布局', BpTone64.accent, Icons.grid_view_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'system_pip', '系统 PiP / 浮窗', '纯字幕保活', BpTone64.success,
        'Android 系统画中画 / 系统浮窗：隐去交互控栏、保持租约不断流',
        '系统 PiP 态仅渲染视频、翻译弹幕与底部迷你字幕，加载/重连/失败态自动抑制字幕，录制角标固定于 (8,8) 避让视频内容。',
        Icons.picture_in_picture_rounded,
        [('交互控栏', '自动隐藏', 0, BpTone64.success), ('翻译租约', '持续保活', 1, BpTone64.success), ('录制角标', '(8, 8)', 8, BpTone64.accent), ('异常抑制', '自动静音隐藏', 1, BpTone64.warning)],
        [
          ('effectiveBackground = (paused || hidden) && !externalMiniWindowVisible', '退回桌面切系统浮窗或 PiP 时不触发后台休眠回收，字幕流无缝延续', '不断流', BpTone64.success, Icons.all_inclusive_rounded, true, false),
          ('红米 ARM64 Twitch 实流小窗压测 0 异常日志', '小窗翻译弹幕、迷你字幕、快捷开关与无损回切大屏全链路实测通过', '真机通过', BpTone64.accent, Icons.verified_rounded, false, false),
        ],
      ),
    ],
  ),
  'translation.lease_isolation': BpBoardSpec64(
    '小窗大屏租约移交与跨房零串味隔离',
    'Owner-Scoped FIFO 租约 · roomKey+sourceText 隔离 · YT 0 重复 · .bilingual.srt PTS 归零',
    [
      BpStageSpec64(
        'main', '双持有租约', 'Owner-Scoped FIFO', BpTone64.accent,
        'Map<TranslationRoomBinding, Set<Object>> 按持有者计数防过早释放',
        '直播间由 RoomRuntime 与 PlayerView 各自独立持权（owner: this），所有 attach/detach 经 FIFO 队列串行化，仅最后持有者退出才释放离线权重。',
        Icons.key_rounded,
        [('持有模型', '按 Owner 计数', 2, BpTone64.accent), ('变更调度', 'FIFO 串行', 1, BpTone64.success), ('离线超时', '850 ms', 850, BpTone64.accent), ('云端超时', '1600 ms', 1600, BpTone64.accent)],
        [
          ('attachRoom 幂等增权 + detachRoom 精准减权', '某个视图销毁仅释放自身 owner，仍存其他 owner 时活跃转写不中断', '零断流', BpTone64.success, Icons.sync_lock_rounded, true, false),
          ('最后 owner 退出即递增 epoch 并释放端侧句柄', '杜绝后台孤儿 ASR/Hy-MT 句柄驻留与内存泄漏', '即时回收', BpTone64.accent, Icons.memory_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'pip_handoff', '小窗无损回切', 'FloatingRoom.claim', BpTone64.success,
        '大屏 -> 浮窗/PiP -> 无损回切大屏：全程零重建、退出即释放',
        'FloatingRoom.show 移交现有 RoomRuntime，PlayerView 销毁只解绑自身；回切同房经 FloatingRoom.claim 复用运行态跳过重复 start()。',
        Icons.swap_horizontal_circle_rounded,
        [('切窗重载', '0 次', 0, BpTone64.success), ('同房回切', '复用 Runtime', 1, BpTone64.success), ('异房认领', '先释放旧房', 1, BpTone64.accent), ('真后台回收', '自动释放', 1, BpTone64.success)],
        [
          ('同平台同房号回切大屏免重启播放器与翻译器', '跳过 controller.start()，画面与字幕上下文连续无黑屏', '无损衔接', BpTone64.success, Icons.play_arrow_rounded, true, false),
          ('关小窗或切入真后台立即停止护栏定时器并卸载端侧模型', '前后台切换自动重建时钟原点与音频就绪态', '省电防漏', BpTone64.accent, Icons.battery_saver_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'cross_room_guard', '跨房零串味', '0 串味 · 0 重复', BpTone64.success,
        'roomKey + sourceText 双绑定隔离 + YouTube 规范 roomKey 去重',
        '切房即时清空待译队列/缓存/VAD/草稿并递增 roomAttachEpoch；校验 (roomKey, presentationId) 与清洗原文前缀，实测 YT 重复提交由 11,206 降至 0。',
        Icons.shield_rounded,
        [('跨房串味', '0 条', 0, BpTone64.success), ('YT 重复提交', '11206 -> 0', 0, BpTone64.success), ('同语跳过重试', '0 次', 0, BpTone64.success), ('重连残影', '0 残影', 0, BpTone64.success)],
        [
          ('Relay 签名 = roomAttachEpoch:providerConfigEpoch:identityKey', '异步返回前任一字段失配或超 3s 立即丢弃，绝不污染新直播间', '0 串味', BpTone64.success, Icons.verified_user_rounded, true, false),
          ('CHZZK {:emote:} 剥离 + CJK/假名空格折叠（保留韩语词间空格）', '同步根治 ML Kit 跨语误判乱码与 Hy-MT3 上下文回溯旧句', '高纯净', BpTone64.accent, Icons.cleaning_services_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'srt_pts_zero', '.bilingual.srt 归零', 'PTS 00:00:00', BpTone64.accent,
        '录制导出双语字幕精确归零起点 + 冷启「生成字幕」即时显现',
        '修正导出 .bilingual.srt 沿用直播流数小时原始 PTS 导致回放对不上的缺陷，统一对齐录制起点 00:00:00；录制中心冷启即监听 TranslationHost。',
        Icons.closed_caption_rounded,
        [('SRT 起点', '00:00:00', 0, BpTone64.success), ('多小时漂移', '已归零', 0, BpTone64.success), ('冷启按钮', '即时可见', 1, BpTone64.success), ('导出格式', '双语 SRT', 2, BpTone64.accent)],
        [
          ('录制首包 PTS 归零对齐（00:00:00.000）', '无论直播已开播 6 小时还是 12 小时，导出双语 SRT 均与本地录像秒级对齐', '精确同步', BpTone64.success, Icons.timer_rounded, true, false),
          ('冷启即订阅 TranslationHost 刷新「生成字幕」入口', '消除必须先切页再返回才出现离线转写按钮的延迟缺陷', '即时响应', BpTone64.accent, Icons.flash_on_rounded, false, false),
        ],
      ),
    ],
  ),
  'system.v611_qa_matrix': BpBoardSpec64(
    '主线 v6.1.1 真机 16 修复与 313B QA 矩阵',
    'v6.1.1+6102 (413f5467c) · #361–#365 全关闭 · Redmi 30m 压测 · 313B 对齐 32K',
    [
      BpStageSpec64(
        'main', '发版总览', 'v6.1.1+6102', BpTone64.success,
        'PureLive v6.1.1 (6102) 全端基线与 #361–#365 社区 Issue 全部关闭',
        '基于 Flutter 3.50.4 / Dart 3.14.4 / Gradle 9.9.4 / AGP 9.5.3 / Kotlin 2.5.0 / JDK 27 / SDK 37.2；开放 Issue 0 个，macOS 26 产出 Universal 双原生库。',
        Icons.verified_rounded,
        [('开放 Issue', '0 / 258', 0, BpTone64.success), ('35 源巡检', '48 房 0 崩', 48, BpTone64.success), ('门禁包数', '16/16 全绿', 16, BpTone64.success), ('未实测诚实标注', 'TV/Apple', 2, BpTone64.warning)],
        [
          ('Android ARM64/ARMv7 + Windows x64 + Linux x64 实跑通过', 'Win/Linux 退出码 0；Android 保留 5.8-6.0 签名 (#361) 无损覆盖通过', '实机验证', BpTone64.success, Icons.devices_rounded, true, false),
          ('macOS 26 CI + Universal libpurelive_tinyasr / singbox dylib (#364)', 'codesign --verify --deep --strict 全绿；实体 TV 与 Apple 真机标注 [未实测]', '[未实测]标明', BpTone64.warning, Icons.laptop_mac_rounded, false, false),
        ],
        navTarget: 'verification.certification_dashboard', navLabel: '打开 6.4 32K 认证台',
      ),
      BpStageSpec64(
        'soak_telemetry', '30m 长稳遥测', 'PSS -146 MB', BpTone64.success,
        'Redmi ARM64 30 分钟跨平台混合长稳压测实录数据',
        'YouTube EN 10m -> CHZZK KO 10m -> 虎牙 ZH 5m -> YouTube EN 5m：单 PID 30/30 采样点 0 崩溃/0 ANR，内存净降 146 MB，峰值温度 39.7°C。',
        Icons.monitor_heart_rounded,
        [('PSS 漂移', '-146.0 MB', -146, BpTone64.success), ('峰值温升', '39.7°C', 39.7, BpTone64.success), ('累计弹幕', '2,424 条', 2424, BpTone64.accent), ('重复/串味', '0 / 0', 0, BpTone64.success)],
        [
          ('Parakeet 110M ASR P50 58 ms · 哔哩哔哩语音 18 ms', '纯 ML Kit 轻量化档内存 911-968 MB，字幕耗时 P50 46 ms', '高性能', BpTone64.success, Icons.speed_rounded, true, false),
          ('35 源全量巡检（34 直播 + 165 频道 IPTV + 小红书）', 'TinyLID 国内无代理直连下载并通过 SHA-256 校验，全程 0 致命日志', '35/35 绿', BpTone64.accent, Icons.fact_check_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'fixes_16', '16 项真机修复', '16 / 16 清零', BpTone64.accent,
        '真机全量实测暴露的 16 项 P0/P1/P2 缺陷全部闭环归档',
        '覆盖跨房串味、YT 重复提交、Companion TLS 死锁/释放竞态、SRT PTS 归零、冷启按钮、测速刷新、ML Kit 乱码、小红书横幅、IPTV Undefined、六间房 s 前缀等。',
        Icons.bug_report_rounded,
        [('P0 根治', '4 项', 4, BpTone64.success), ('P1/P2 根治', '12 项', 12, BpTone64.success), ('#365 一级切房', 'Win 实机验', 1, BpTone64.accent), ('Astra xhigh', '0 阻塞', 0, BpTone64.success)],
        [
          ('P0 四连根治：跨房串味 / YT 11206->0 / Companion TLS 31ms / 释放竞态', '全数通过真机实流与 401/强停压力测试闭环', 'P0 清零', BpTone64.success, Icons.verified_rounded, true, false),
          ('P1/P2 十二连根治：SRT 00:00:00 / ML Kit / 小红书 / IPTV / 六间房 / Hy-MT3 回溯', '同步落地 Windows WS_CLIPCHILDREN 冷启防白窗与 #362 TV 720px 对齐', 'P1/P2 清零', BpTone64.accent, Icons.build_circle_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'qa_space_313b', '313B <-> 32K', '双矩阵对齐', BpTone64.accent,
        '主线 tools/qa_matrix (313B 空间 / 1,015 任务) 与 6.4 32,000 票据引擎对账',
        '主线 12 因子 23 约束覆盖 7,262 合法二元组与 1,426 关键三元组（P0-P8 硬锁）；6.4 认证引擎进一步扩展至 32,000 唯一票据 / 8,548 合法二元组 / 62 锚点。',
        Icons.grid_4x4_rounded,
        [('主线因子空间', '313B', 313, BpTone64.accent), ('主线任务账本', '1,015 条', 1015, BpTone64.accent), ('6.4 认证票据', '32,000 条', 32000, BpTone64.success), ('6.4 合法二元组', '8,548 对', 8548, BpTone64.success)],
        [
          ('硬门槛对齐：A/V -125..+45ms · 字幕 P95 <=300ms · ASR RTF <=0.70', '中文 CER <=8% · 英/日/韩 <=12% · 内存增长 <=15 MB/h · 峰值 <=43°C · 切节点 <=1.5s', '量化硬门', BpTone64.success, Icons.rule_rounded, true, false),
          ('严格区分「生成覆盖」与「已完成真机认证」', '主线 1,015 账本与 6.4 32,000 票据均拒绝口头宣称，必须凭真实工件回执解锁', '防偷懒门禁', BpTone64.accent, Icons.verified_user_rounded, false, false),
        ],
      ),
    ],
  ),
};
