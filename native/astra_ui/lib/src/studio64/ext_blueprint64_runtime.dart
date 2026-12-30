import 'package:material_ui/material_ui.dart';

import '../design64/liquid_glass_surface64.dart';
import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'ext_blueprint64_compliance.dart';
import 'framework.dart' show SurfaceSpec64;

/// Blueprint Pack 10 (`blueprint_runtime` — 7 P1/P2 model governance, multiview
/// lease, TV SurfaceView underlay, desktop host lifecycle, anchor-locked seek,
/// read-anchor moderation, and IPTV cross-midnight EPG surfaces).
Widget? buildExtBlueprint64Runtime64(
  BuildContext context,
  SurfaceSpec64 spec, {
  required VoidCallback onBack,
  required ValueChanged<String> onNavigate,
  required ValueChanged<String> onToast,
}) {
  final cfg = _pack10Specs[spec.id];
  if (cfg == null) return null;
  return BpSurfaceView64(
    key: ValueKey('${spec.id}::${spec.stage}'),
    spec: spec,
    config: cfg,
    onBack: onBack,
    onNavigate: onNavigate,
    onToast: onToast,
    previewBuilder: (t, st) => _buildRuntimePreview(spec.id, t, st),
  );
}

Widget? _buildRuntimePreview(String id, PureLiveTokens64 t, BpStageSpec64 st) {
  if (id == 'translation.multiview_lease') {
    final focus = st.id == 'focus_audio_split' || st.id == 'lease_transfer' ? 1 : 0;
    final audio = st.id == 'captions_withdrawn' ? -1 : (st.id == 'lease_transfer' ? 1 : 0);
    return bpCard64(
      t,
      child: LayoutBuilder(
        builder: (_, box) {
          final tileW = (box.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < 4; i++)
                SizedBox(
                  width: tileW,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: const Color(0xFF101624),
                      shape: SurfaceScale64.squircle(
                        11,
                        side: BorderSide(
                          color: i == focus ? t.accent : (i == audio ? t.success : const Color(0xFF283042)),
                          width: i == focus || i == audio ? 1.6 : 0.8,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '格 ${i + 1}${i == focus ? ' · 焦点' : ''}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, fontFeatures: bpTabular64),
                                ),
                              ),
                              Icon(
                                i == audio ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                                size: 14,
                                color: i == audio ? const Color(0xFF64D69A) : Colors.white54,
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            i == audio ? '实时字幕：持有唯一转写租约' : (audio < 0 ? '全静音 · 字幕已自动撤下' : '静音监控 · 0 ASR 开销'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: i == audio ? const Color(0xFFAED5FF) : Colors.white60, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
  if (id == 'room.read_anchor_moderation' && st.id == 'history_locked') {
    return Align(
      alignment: Alignment.centerRight,
      child: LiquidGlassSurface64(
        borderRadius: 18,
        useSquircle: true,
        tintColor: t.accentSoft,
        borderColor: t.accent.withValues(alpha: 0.45),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_downward_rounded, size: 14, color: t.accent),
              const SizedBox(width: 4),
              Text('回到最新 18 条', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.onAccentSoft, fontFeatures: bpTabular64)),
            ],
          ),
        ),
      ),
    );
  }
  return null;
}

const _pack10Specs = <String, BpBoardSpec64>{
  'translation.model_governance': BpBoardSpec64(
    '离线模型准入与 Cat 1–4 AI 治理诊断',
    'purelive_tinyasr Rust FFI · Sherpa/Peel/Hy-MT3 Apache-2.0 · 单 ORT · 4 层静音门',
    [
      BpStageSpec64(
        'main', '治理总览', '26 模型 · 0 冲突', BpTone64.accent,
        'Standard 零 AI 残留 + Cat 1–4 26 模型逐包许可与 SHA-256 治理',
        '整合 sherpa_onnx 2.0.4、purelive_tinyasr 0.1.0 (TinyLID v10 + 11 TinyASR 包)、Peel Listen 1 与 Apache-2.0 Hy-MT3；单 ORT 所有者防符号冲突。',
        Icons.model_training_rounded,
        [('ASR/MT 目录', '26 清单', 26, BpTone64.success), ('TinyASR FFI', 'ABI v1·10符号', 10, BpTone64.accent), ('Hy-MT3 协议', 'Apache-2.0', 2, BpTone64.success), ('Standard AI', '0 .onnx', 0, BpTone64.success)],
        [
          ('Cat 1：Silero VAD v6.3 + X-ASR 480ms + Peel Listen 1 + TinyASR v10', 'TinyLID 3.7 MB 识别 78 语自动路由 11 个 TinyASR 语言包 (30-38 MB)', '主力已实装', BpTone64.success, Icons.graphic_eq_rounded, true, false),
          ('Cat 2：Tencent Hy-MT3 1.8B/7B/30B-A3B (Apache-2.0) + ML Kit / Apple', '1.8B 内置零配置 (102 语)，旧 HY-MT1.5 已淘汰下线可一键释放', 'Apache-2.0', BpTone64.success, Icons.translate_rounded, false, false),
          ('Cat 3/4：BYOK 9 路语音预设 + 内置桌面 Companion 主机 (18765)', '支持 OpenCode Go DeepSeek 1214、Deepgram Nova-3、局域网 TLS 指纹配对', '全栈打通', BpTone64.accent, Icons.dns_rounded, false, false),
        ],
        actionLabel: '运行 Cat 1–4 许可与哈希审计', actionToast: '26 份模型清单 SHA-256 与单 ORT 隔离校验通过', navTarget: 'translation.pinned_settings', navLabel: '顶固设置页',
      ),
      BpStageSpec64(
        'sherpa_moonshine', 'TinyASR/Sherpa', 'Rust FFI + ONNX', BpTone64.success,
        'purelive_tinyasr Rust FFI (TinyLID+11包) + Sherpa/Peel 协同矩阵',
        'Android 16KB ELF / Win / Linux / macOS Universal 均内置 purelive_tinyasr；X-ASR 480ms 与 Peel Listen 1 (44/68 MB) 覆盖中英实时流，Moonshine 仍作预留口。',
        Icons.mic_rounded,
        [('B站实测 ASR', '18 ms', 18, BpTone64.success), ('Parakeet 110M', 'P50 58 ms', 58, BpTone64.accent), ('Peel Listen 1', '44/68 MB', 44, BpTone64.success), ('TinyLID 覆盖', '78 语种', 78, BpTone64.accent)],
        [
          ('purelive_tinyasr 0.1.0 (Rust edition 2024 · Apache-2.0)', 'C ABI v1 10 符号，INT4 .tzf 16kHz PCM 解码 + 热词偏置与标点控制', 'ACTIVE', BpTone64.success, Icons.record_voice_over_rounded, true, false),
          ('Sherpa-ONNX 2.0.4 (X-ASR / Paraformer / SenseVoice / Parakeet / Nemotron)', '桌面端默认 Parakeet 0.6B v3 (25 语)，移动端默认 Parakeet 110M / Peel 44MB', 'ACTIVE', BpTone64.accent, Icons.graphic_eq_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'license_rejected', '许可拒绝', 'CC-BY-NC 拦截', BpTone64.danger,
        '逐包许可门禁拦截非商用权重（CC-BY-NC-4.0）与摘要不匹配',
        'NLLB-200-distilled 含 CC-BY-NC-4.0 非商用限制，无法与 AGPL-3.0 兼容分发；门禁同步拒绝被篡改 SHA-256 的候选模型包。',
        Icons.gpp_bad_rounded,
        [('拒绝模型', 'NLLB-200', 1, BpTone64.danger), ('冲突协议', 'CC-BY-NC', 0, BpTone64.danger), ('摘要校验', 'MISMATCH', 0, BpTone64.danger), ('安全兜底', 'Opus-MT', 1, BpTone64.success)],
        [
          ('nllb-200-distilled-600M.onnx', '协议 CC-BY-NC-4.0 禁止商业/AGPL 组合分发 -> 永久拒绝准入', 'REJECTED', BpTone64.danger, Icons.block_rounded, true, false),
          ('custom-mt-unsigned.onnx', 'SHA-256 摘要不符，拒绝移交 native/speech_ai 推理句柄', 'HASH FAIL', BpTone64.danger, Icons.no_encryption_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'single_ort_silence_gate', '单 ORT 与静音门', '60s 0 幻觉', BpTone64.success,
        '单平台唯一 ORT 所有者 + 4 层静音防幻觉门控全开',
        'ort_shared 锁定单一 libonnxruntime 1.32.0 防重复加载；60s 纯静音 WAV 经 L1 RMS -> L2 频谱平坦度 -> L3 Silero VAD -> L4 N-Gram 输出 0 误报。',
        Icons.hearing_rounded,
        [('ORT 实例数', '1 份', 1, BpTone64.success), ('60s 静音误报', '0 条', 0, BpTone64.success), ('门控层级', '4 / 4 开', 4, BpTone64.accent), ('退场状态机', 'Quiesced', 1, BpTone64.success)],
        [
          ('L1-L4 静音防幻觉流水线', 'RMS 能量 + 频谱平坦度 + Silero VAD + N-Gram 复读熔断', '0 幻觉', BpTone64.success, Icons.shield_rounded, true, false),
          ('stopRequested -> quiesced -> disposed', '同步 C++ 推理未返回 quiesced 前严禁强行 free 防 UAF', 'UAF 防护', BpTone64.accent, Icons.memory_rounded, false, false),
        ],
      ),
    ],
  ),
  'translation.multiview_lease': BpBoardSpec64(
    '多画面转写声源租约与字幕撤下',
    'MultiviewLeaseResolver · 焦点与出声解耦 · 静音自动撤下字幕 (#363)',
    [
      BpStageSpec64(
        'main', '租约总览', '格 1 持租约', BpTone64.accent,
        '多画面唯一转写声源租约（蓝框焦点与绿标出声严格解耦）',
        '2x2 多画面同一时刻仅授予当前唯一出声格（格 1）ASR 转写租约，避免 4 路音频同时推理爆内存；切焦点不抢夺出声与字幕租约。',
        Icons.grid_view_rounded,
        [('控制焦点', '格 1', 1, BpTone64.accent), ('出声租约', '格 1', 1, BpTone64.success), ('活跃 ASR', '1 / 4 路', 1, BpTone64.success), ('字幕状态', '跟随出声', 1, BpTone64.accent)],
        [
          ('格 1 · Twitch Tokyo（焦点 + 独听出声）', '持有唯一转写租约 · 实时双语字幕同步渲染', '租约持有', BpTone64.success, Icons.volume_up_rounded, true, false),
          ('格 2-4 · 静音伴随监控格', '仅保留视频解码与弹幕，不消耗 ASR/ONNX 算力', '静音待命', BpTone64.accent, Icons.volume_off_rounded, false, false),
        ],
        actionLabel: '移交独听声源至格 2', actionToast: '已移交唯一转写声源租约：格 1 -> 格 2',
      ),
      BpStageSpec64(
        'focus_audio_split', '焦点/出声分离', '蓝框格2 · 声源格1', BpTone64.accent,
        '焦点位于格 2（蓝框）· 独听与字幕租约仍锁定格 1（绿标）',
        '操作格 2 的画质/单格录制时，转写租约与实时字幕不随焦点抖动，严格绑定实际扬声器出声源（格 1）。',
        Icons.call_split_rounded,
        [('控制焦点', '格 2', 2, BpTone64.accent), ('出声租约', '格 1', 1, BpTone64.success), ('焦点抢占', '0 次', 0, BpTone64.success), ('画面轮播', '独立', 1, BpTone64.accent)],
        [
          ('格 2 · YouTube Alps（仅选中控制焦点）', '蓝框高亮可调画质/换台，未夺走格 1 的转写声源', '焦点格', BpTone64.accent, Icons.crop_free_rounded, true, false),
          ('格 1 · Twitch Tokyo（持续出声 + 字幕）', '扬声器图标独立标识真实音频与转写租约归属', '声源租约', BpTone64.success, Icons.volume_up_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'lease_transfer', '租约移交', '格1 -> 格2 移交', BpTone64.success,
        '唯一转写租约原子移交完成（Epoch #18 -> #19）',
        '点按格 2 独听按钮或触发 15s 自动轮播后，旧租约立即作废并瞬清格 1 草稿，格 2 接管唯一 ASR 管线，绝不串台混入上一房间译文。',
        Icons.swap_horizontal_circle_rounded,
        [('新声源格', '格 2', 2, BpTone64.success), ('租约代数', 'Epoch #19', 19, BpTone64.accent), ('草稿清理', '0ms 瞬清', 0, BpTone64.success), ('串台污染', '0 条', 0, BpTone64.success)],
        [
          ('格 2 · YouTube Alps 接管租约 #19', '新字幕已锁定格 2 音频轨道，首句译文已落位', '新租约', BpTone64.success, Icons.closed_caption_rounded, true, false),
          ('格 1 旧租约 #18 已排空释放', '过期回调被 epochId 拦截，不覆盖格 2 画面字幕', '已释放', BpTone64.accent, Icons.check_circle_outline_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'captions_withdrawn', '字幕撤下', '全静音 · 字幕已撤', BpTone64.warning,
        '全部画面静音 / 混音未指定 · 实时翻译字幕已自动撤下',
        '检测到当前无明确单一音频租约（全静音或混音模式），系统主动撤下悬浮字幕条并挂起 ASR 推理，避免展示过期错位字幕。',
        Icons.subtitles_off_rounded,
        [('出声格数', '0 路', 0, BpTone64.warning), ('悬浮字幕', '已自动撤下', 0, BpTone64.warning), ('ASR 算力', '0% 休眠', 0, BpTone64.success), ('恢复条件', '任选独听格', 1, BpTone64.accent)],
        [
          ('字幕撤下保护策略 (#363)', '无明确声源时绝不残留旧字幕，恢复任一格独听立即重绑租约', '已撤下', BpTone64.warning, Icons.subtitles_off_rounded, true, false),
          ('单点任一格扬声器即可恢复转写', '重新分配唯一租约并恢复实时双语字幕', '待恢复', BpTone64.accent, Icons.volume_up_rounded, false, false),
        ],
      ),
    ],
  ),
  'tv.surfaceview_lifecycle': BpBoardSpec64(
    'TV Media3 SurfaceView 底层与表面重建',
    'PR #339 Underlay · 同步 surfaceDestroyed 解绑 · surfaceGeneration 围栏',
    [
      BpStageSpec64(
        'main', 'Underlay 稳态', 'Media3 1.11.2', BpTone64.accent,
        'Android TV 原生 SurfaceView Underlay + 冷启零双初始化 libmpv',
        'ExoPlayer 方法全部序列化至单一应用 Looper；视频层置于透明 Flutter UI 下方（Underlay），冷启直走 Media3 绝不重复初始化 libmpv。',
        Icons.tv_rounded,
        [('主引擎', 'Media3 1.11.2', 1.11, BpTone64.success), ('surfaceGen', '#4', 4, BpTone64.accent), ('libmpv 冷启', '0 次双启', 0, BpTone64.success), ('Looper 串行', '100% 安全', 100, BpTone64.success)],
        [
          ('PR #339 SurfaceView Underlay 合成层', '硬件独立视频平面，10-foot 遥控 OSD 叠层 60fps 零撕裂', 'ACTIVE', BpTone64.success, Icons.layers_rounded, true, false),
          ('冷启跳过 libmpv 二次初始化', 'TV 默认直启 Media3，仅特殊流触发兜底时按需加载', '省 65MB', BpTone64.accent, Icons.bolt_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'underlay_focus', '焦点叠层', 'D-Pad 焦点层', BpTone64.accent,
        '遥控焦点切换 OSD 面板 · Underlay 视频解码零闪烁',
        '在 SurfaceView 透明叠层上打开 10-foot 设置/代理菜单时，视频平面保持原位输出，焦点框与字幕按严格单调序移动。',
        Icons.center_focus_strong_rounded,
        [('焦点所在', 'OSD 菜单', 1, BpTone64.accent), ('视频丢帧', '0 帧', 0, BpTone64.success), ('surfaceGen', '#4 稳定', 4, BpTone64.success), ('返回层级', '单步退出', 1, BpTone64.accent)],
        [
          ('透明 Flutter 叠层 + 独立硬件视频面', '遥控上下移动焦点零黑屏、零表面重建', '0 闪烁', BpTone64.success, Icons.tv_rounded, true, false),
          ('音频与解码线程不受 UI 焦点影响', '维持 ExoPlayer 主 Looper 严格单线程调度', '已串行', BpTone64.accent, Icons.verified_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'surface_recreated', '表面重建', '同步解绑 -> Gen #5', BpTone64.success,
        'surfaceDestroyed 返回前同步 clearVideoSurface -> 重建 Gen #5',
        '旋转、PiP 或系统切屏触发 surfaceDestroyed() 时在返回前同步解绑旧表面防 BufferQueue 崩溃，重建后递增 surfaceGeneration #5 秒续播。',
        Icons.refresh_rounded,
        [('旧面解绑', '同步完成', 1, BpTone64.success), ('新代数', 'Gen #5', 5, BpTone64.success), ('playbackEpoch', '独立解耦', 1, BpTone64.accent), ('死锁/ANR', '0 次', 0, BpTone64.success)],
        [
          ('clearVideoSurface(holder.surface) 同步守卫', '杜绝异步滞后解绑导致的 NativeWindow 崩溃', 'SYNC PASS', BpTone64.success, Icons.check_circle_rounded, true, false),
          ('新表面 Gen #5 无缝续播', '独立于 playbackEpoch，不重置播放器缓冲与当前音频流', '已续播', BpTone64.accent, Icons.play_circle_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'stale_generation', '过期围栏', 'Gen #3 已丢弃', BpTone64.warning,
        '单调 surfaceGeneration 围栏已拦截过期表面回调（#3 < #5）',
        '快速连按主页/PiP 产生的过期表面回调（surfaceGeneration #3）已被单调围栏直接丢弃，防止旧句柄覆盖当前活跃表面 Gen #5。',
        Icons.fence_rounded,
        [('当前活跃', 'Gen #5', 5, BpTone64.success), ('过期回调', 'Gen #3', 3, BpTone64.warning), ('围栏动作', '安全丢弃', 1, BpTone64.success), ('画面错乱', '0 次', 0, BpTone64.success)],
        [
          ('过期 surfaceChanged(Gen #3) 已拦截', '3 < currentGeneration(5) -> 静默丢弃并记录诊断计数', 'FENCED', BpTone64.warning, Icons.shield_rounded, true, false),
          ('当前 Gen #5 渲染平面完好无损', '播放器继续在最新表面稳定输出 1080P60', '受保护', BpTone64.success, Icons.tv_rounded, false, false),
        ],
      ),
    ],
  ),
  'client.desktop_host_lifecycle': BpBoardSpec64(
    '桌面宿主生命周期与音视频回退',
    'Windows JobObject/ENDSESSION · macOS 遮挡 · Linux Wayland/VAAPI/MPRIS',
    [
      BpStageSpec64(
        'main', '三桌面总览', '100x Exit=0', BpTone64.accent,
        'Windows / macOS / Linux 原生宿主退出与防孤儿全链协议',
        '交互关闭走 AppShutdownCoordinator 五阶段确定性 ExitCode=0；系统强关/崩溃由 Windows JobObject 与 Unix 独立存活监督器确保子进程清零。',
        Icons.desktop_windows_rounded,
        [('优雅退出', 'ExitCode 0', 0, BpTone64.success), ('孤儿进程', '0 残留', 0, BpTone64.success), ('纹理注销序', '6 步串行', 6, BpTone64.accent), ('覆盖桌面', 'Win/Mac/Lin', 3, BpTone64.accent)],
        [
          ('Windows：JobObject + WM_ENDSESSION + IME 隔离', '原子创建绑定防孤儿窗口，播放态屏蔽输入法干扰快捷键 (#238)', 'Win x64', BpTone64.accent, Icons.window_rounded, true, false),
          ('macOS：78px 交通灯 + NSWindowOcclusionState', '窗口被遮挡不误停播放 (#58)，退出全屏精确恢复焦点', 'macOS arm64', BpTone64.success, Icons.laptop_mac_rounded, false, false),
          ('Linux：Wayland 单 CSD + PipeWire + VAAPI + MPRIS', '消除双标题栏 (#283)，硬解异常自动平滑回退软解', 'Linux Wayland', BpTone64.accent, Icons.terminal_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'windows_jobobject', 'Win JobObject', '原子绑定 · 0 孤儿', BpTone64.success,
        'PROC_THREAD_ATTRIBUTE_JOB_LIST 创建瞬间原子绑定 JobObject',
        '启用 JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE 且禁止子进程继承 hJob；WM_ENDSESSION(TRUE) 同步窗口内收尾录制与子进程，双 GPU 异常自动回退。',
        Icons.window_rounded,
        [('100x 关闭', '100/100 绿', 100, BpTone64.success), ('父崩孤儿', '0 进程', 0, BpTone64.success), ('IME 隔离', '播放态开启', 1, BpTone64.accent), ('双 GPU 回退', '#327 就绪', 1, BpTone64.accent)],
        [
          ('WM_QUERYENDSESSION / WS_CLIPCHILDREN 冷启防白窗', '同步收尾录制与子进程，带代次标记启动帧修复冷启白窗并暴露 #365 一级切房', 'SYNC SAFE', BpTone64.success, Icons.power_settings_new_rounded, true, false),
          ('ImmAssociateContext 播放态 IME 隔离 (#238)', '空格/方向键/全屏快捷键在中文输入法开启下 100% 稳定', '已隔离', BpTone64.accent, Icons.keyboard_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'macos_occluded', 'macOS 遮挡', '78px · 遮挡续播', BpTone64.accent,
        'NSWindowOcclusionState 窗口遮挡保活 + 78px 交通灯避让 (#58/#364)',
        '其他应用遮挡 PureLive 时保持音视频与录制不误停；退出全屏后精准恢复主舞台焦点，独立监督器保障 SIGKILL 后子进程组回收。',
        Icons.laptop_mac_rounded,
        [('交通灯净空', '78 px', 78, BpTone64.accent), ('遮挡播放', '持续保活', 1, BpTone64.success), ('全屏退焦', '自动恢复', 1, BpTone64.success), ('Metal 销毁', '同队列串行', 1, BpTone64.accent)],
        [
          ('NSWindowOcclusionState 忽略误暂停 (#58)', '遮挡期间仅暂停非必要重绘，音轨、字幕与录制保持全速', '保活中', BpTone64.success, Icons.play_arrow_rounded, true, false),
          ('macos-26 Universal 原生库 + 独立进程组监督器 (#364)', '嵌入 ad-hoc 签名 libpurelive_tinyasr.dylib 与 libpurelive_singbox.dylib，codesign 全绿', '0 僵尸', BpTone64.accent, Icons.cleaning_services_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'wayland_vaapi_mpris', 'Linux Wayland', 'CSD · VAAPI · MPRIS', BpTone64.success,
        'Wayland 单 CSD 标题栏 + PipeWire/VAAPI 回退 + MPRIS D-Bus',
        '启用 PR_SET_CHILD_SUBREAPER 独立监督器收割孙进程；VAAPI 硬解异常平滑切软解，PipeWire 音频与 MPRIS 媒体键完整联动。',
        Icons.terminal_rounded,
        [('CSD 标题栏', '单栏无重', 1, BpTone64.success), ('VAAPI 回退', '自动软解', 1, BpTone64.warning), ('音频后端', 'PipeWire', 1, BpTone64.success), ('MPRIS D-Bus', '已注册', 1, BpTone64.accent)],
        [
          ('Wayland CSD 单标题栏 + Subreaper 进程组', '消除 GNOME/KDE 双标题栏 (#283)，O_CLOEXEC 生命管道防孤儿', 'PASS', BpTone64.success, Icons.verified_rounded, true, false),
          ('VAAPI -> 软件解码平滑降级 + MPRIS 同步', '向系统顶栏同步主播名，响应键盘媒体暂停与切台', '已联动', BpTone64.accent, Icons.graphic_eq_rounded, false, false),
        ],
      ),
    ],
  ),
  'replay.anchor_locked_seek': BpBoardSpec64(
    '回放章节与 PTS 锚定 ±10s 跳转',
    'Issue #360 Anchor-Locked Seek · 杜绝前跳倒退回 00:00 · 章节与边界钳位',
    [
      BpStageSpec64(
        'main', 'PTS 锚定', 'PTS 23:45', BpTone64.accent,
        'Anchor-Locked ±10s 相对跳转：严格以当前媒体 PTS 为计算锚点',
        '点按 +10s/-10s 始终基于真实媒体 PTS（23:45）递增/递减并与异步回读解耦，彻底修复旧版 #360 点按 +10s 误倒退回 00:00 的缺陷。',
        Icons.replay_10_rounded,
        [('当前 PTS', '23:45', 1425, BpTone64.accent), ('锚点基准', '23:45', 1425, BpTone64.success), ('归零异常', '0 次', 0, BpTone64.success), ('总时长', '60:00', 3600, BpTone64.accent)],
        [
          ('当前定位：23:45 / 60:00（第 2 章 · 雪山航拍）', '支持 0.5x-4.0x 倍速与拖动缩略预览，不篡改当前回读 PTS', '锚定稳态', BpTone64.accent, Icons.play_circle_filled_rounded, true, false),
          ('连续连点合并防抖', '快速连点 3 次 +10s 从同一锚点单调累加至 24:15', '单调递增', BpTone64.success, Icons.fast_forward_rounded, false, false),
        ],
        actionLabel: '模拟 +10s 锚定跳转', actionToast: 'Anchor-Locked +10s -> 23:55（绝不回跳 00:00）',
      ),
      BpStageSpec64(
        'chapters', '章节面板', '4 个章节', BpTone64.accent,
        '回放章节目录与已看进度锚点直达',
        '每个章节绑定精确起始 PTS 与缩略摘要，切换章节同步刷新 Anchor-Locked 基准，避免切章后首跳偏移。',
        Icons.list_alt_rounded,
        [('章节总数', '4 章', 4, BpTone64.accent), ('当前章节', '第 2 章', 2, BpTone64.success), ('已看进度', '39%', 39, BpTone64.accent), ('异步回读', '已同步', 1, BpTone64.success)],
        [
          ('00:00 · 开场设备调试与路线说明', '已看完 · 00:00 - 14:20', '00:00', BpTone64.accent, Icons.bookmark_border_rounded, false, false),
          ('14:20 · 日照金山航拍高光（当前播放）', '当前位于 23:45 · 点击任意章节同步刷新 PTS 锚点', '播放中', BpTone64.success, Icons.bookmark_rounded, true, false),
          ('38:10 · 观众 SC 问答与参数分享', '未观看 · 38:10 - 60:00', '38:10', BpTone64.accent, Icons.bookmark_border_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'forward10_pts', '+10s 前跳', '23:45 -> 23:55', BpTone64.success,
        '#360 修复实证：23:45 执行 +10s 精准推进至 23:55',
        '即便解码器回读尚在途，目标位置仍锁定于 anchor(1425s) + 10s = 1435s (23:55)，100% 消除前跳倒退回 00:00。',
        Icons.forward_10_rounded,
        [('起跳锚点', '23:45', 1425, BpTone64.accent), ('目标 PTS', '23:55', 1435, BpTone64.success), ('增量偏差', '+10s 精确', 10, BpTone64.success), ('误跳 00:00', '已根治', 0, BpTone64.success)],
        [
          ('VodSeekAnchorModel.seekBy(+10) == 1435s', '单调锚定前进 +10s，连点 2 次继续精准至 24:05', 'PASS #360', BpTone64.success, Icons.check_circle_rounded, true, false),
          ('异步回读期间锁住目标光标', '收到目标 PTS 关键帧后再交回实时进度条，零回弹跳变', '防回弹', BpTone64.accent, Icons.lock_clock_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'boundary_clamped', '边界钳位', '00:00 / 60:00 钳位', BpTone64.warning,
        '首尾越界安全钳位：[00:00, 60:00] 绝不触发负值或超长异常',
        '在 00:04 处点按 -10s 安全钳位至 00:00；在 59:55 处点按 +10s 安全钳位至 60:00 结束态并保持播放器稳定无报错。',
        Icons.compress_rounded,
        [('左边界钳位', '00:00', 0, BpTone64.warning), ('右边界钳位', '60:00', 3600, BpTone64.warning), ('越界异常', '0 次', 0, BpTone64.success), ('Seek 范围', 'clamp 保护', 1, BpTone64.accent)],
        [
          ('59:55 执行 +10s -> 钳位 60:00', 'clamp(0, durationSeconds) 防止向播放器发送越界 PTS', 'CLAMPED', BpTone64.warning, Icons.last_page_rounded, true, false),
          ('00:04 执行 -10s -> 钳位 00:00', '不产生负数时间戳，保持进度条与章节状态一致', 'CLAMPED', BpTone64.accent, Icons.first_page_rounded, false, false),
        ],
      ),
    ],
  ),
  'room.read_anchor_moderation': BpBoardSpec64(
    '历史阅读锚点与撤回消息审计',
    '上翻锁阅读位 · 回到最新胶囊 · ChatKind.deletion 删除线 · 可点时间戳',
    [
      BpStageSpec64(
        'main', '讨论流总览', '锚点与审计', BpTone64.accent,
        '防打断阅读锚点 + 房管撤回删除线 + 历史回放与时移时间戳',
        '上翻历史弹幕时锁定阅读位置绝不强制滚底；支持撤回消息删除线审计展开、[历史回放] 标记以及 01:24:35 / -00:30 可点击胶囊。',
        Icons.forum_rounded,
        [('阅读位置', '跟随最新', 0, BpTone64.success), ('未读缓冲', '0 条', 0, BpTone64.accent), ('撤回审计', '已支持', 1, BpTone64.warning), ('时间锚点', '可点跳转', 2, BpTone64.accent)],
        [
          ('[历史回放] 山野阿澈 · 21:04', '已接入 replayed: true 标识，与实时弹幕视觉清晰区分', '回放消息', BpTone64.accent, Icons.history_rounded, true, false),
          ('星海漫游 · 21:06（含可点击锚点 01:24:35）', '这段高光在 01:24:35 必看！点击胶囊直接跳转对应回放时刻', '01:24:35', BpTone64.success, Icons.schedule_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'history_locked', '上翻锁锚点', '已锁阅读 · +18 未读', BpTone64.accent,
        '用户已上翻阅读历史 · 滚动位已锁定，底角浮现「回到最新 +18 条」',
        '新弹幕持续涌入时保持当前视野纹丝不动，底角磨砂胶囊按拇指弧线对齐，点按一键回底并清零未读数。',
        Icons.lock_outline_rounded,
        [('滚动锁', '已锁定', 1, BpTone64.accent), ('未读新增', '18 条', 18, BpTone64.warning), ('视野跳动', '0 px', 0, BpTone64.success), ('一键清零', '就绪', 1, BpTone64.success)],
        [
          ('锁定行：北境清风 · 21:01（稳稳停在屏幕中央）', '即使每秒新增 50 条弹幕也不强行拉回底部打断阅读', '锚点锁定', BpTone64.accent, Icons.push_pin_rounded, true, false),
          ('底角浮起胶囊：回到最新 18 条', '使用 Icons.arrow_downward_rounded，点击立即回底并清零计数', '+18 未读', BpTone64.warning, Icons.arrow_downward_rounded, false, false),
        ],
        actionLabel: '回到最新（清零 18 条）', actionToast: '已回到底部最新弹幕 · 未读计数已清零',
      ),
      BpStageSpec64(
        'deletion_strike', '撤回审计', 'deletion 删除线', BpTone64.warning,
        'ChatKind.deletion 撤回消息删除线占位与房管审计展开',
        '被房管删除的消息默认显示柔和删除线占位，保护时间轴不跳行；开启房管视图可点按展开原文与操作原因。',
        Icons.gavel_rounded,
        [('撤回类型', 'deletion', 1, BpTone64.warning), ('列表跳行', '0 px', 0, BpTone64.success), ('审计展开', '已展开', 1, BpTone64.accent), ('记录留痕', '已归档', 1, BpTone64.accent)],
        [
          ('spam_bot_99 · 该消息已被房管撤回（点击收起审计）', '原消息已加删除线折叠 · 操作人：房管林风 · 原因：刷屏外链', '已撤回', BpTone64.warning, Icons.delete_sweep_rounded, true, true),
          ('正常消息时间轴保持原位不塌陷', '撤回只替换行内态，不破坏上方用户的历史阅读锚点', '稳定锚点', BpTone64.success, Icons.check_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'timestamp_seek', '时间戳跳转', '01:24:35 / -00:30', BpTone64.success,
        '富文本时间戳胶囊直连回放锚点与直播 -00:30 时移',
        '自动识别弹幕中的 HH:MM:SS 回放时间戳与相对偏移量（-00:30），点击即刻联动 Anchor-Locked 播放器定位。',
        Icons.schedule_rounded,
        [('回放锚点', '01:24:35', 5075, BpTone64.success), ('时移回看', '-00:30', 30, BpTone64.accent), ('历史重放', '已标注', 1, BpTone64.accent), ('跳转耗时', '< 120ms', 120, BpTone64.success)],
        [
          ('点击 01:24:35 -> 跳转 VOD 精准锚点', '已联动 VodSeekAnchorModel，避免回跳 00:00', '01:24:35', BpTone64.success, Icons.play_arrow_rounded, true, false),
          ('点击 -00:30 -> 直播时移回看 30 秒 (#215)', '在直播缓冲窗口内瞬间回放精彩操作后可一键回实时', '-00:30', BpTone64.accent, Icons.replay_30_rounded, false, false),
        ],
        actionLabel: '跳转 01:24:35', actionToast: '已跳转回放时间锚点 01:24:35',
      ),
    ],
  ),
  'iptv.epg_continuity': BpBoardSpec64(
    '跨午夜节目单与组播缓存恢复',
    '跨 00:00 连续 EPG · 缺档不填假时刻 · RTP 组播标 · 断网保留缓存原位重试',
    [
      BpStageSpec64(
        'main', 'EPG 总览', '3 播放列表', BpTone64.accent,
        'IPTV 多源播放列表、跨午夜 EPG 与缓存容错一体化视图',
        '频道列表与同步解耦：支持多 M3U 播放列表切换、RTP 组播源显式标注、跨午夜节目连续衔接，同步失败绝不清空缓存频道。',
        Icons.live_tv_rounded,
        [('已缓存频道', '128 台', 128, BpTone64.accent), ('RTP 组播', '24 台', 24, BpTone64.success), ('缺档伪造', '0 条', 0, BpTone64.success), ('同步状态', '已最新', 1, BpTone64.success)],
        [
          ('23:30 - 00:45 · 深夜音乐现场（跨午夜连续）', '自然跨越 00:00 边界不断档，正确归属今明双日时间轴', '跨午夜', BpTone64.accent, Icons.nights_stay_rounded, true, false),
          ('00:45 - 01:30 · 暂无节目单信息（明确留空）', '严禁填充虚假占位节目名或伪造起止时刻', '诚实缺档', BpTone64.warning, Icons.event_busy_rounded, false, false),
          ('CCTV-4K 超高清 · rtp://239.3.1.241:8000', '显式标注 RTP 组播来源，支持局域网组播代理转发', 'RTP 组播', BpTone64.success, Icons.router_rounded, false, false),
        ],
        actionLabel: '同步全部 M3U / EPG', actionToast: '已完成 3 个播放列表与跨午夜 EPG 校验',
      ),
      BpStageSpec64(
        'midnight_boundary', '跨午夜与缺档', '23:30 -> 00:45', BpTone64.accent,
        '跨 00:00 午夜连续节目衔接 + 局部缺档诚实提示',
        '23:30 开播至次日 00:45 的跨日节目按真实时间戳连续渲染；00:45-01:30 缺 EPG 数据时显式提示「暂无节目单信息」，绝不填假时刻。',
        Icons.nights_stay_rounded,
        [('当前时刻', '23:52', 2352, BpTone64.accent), ('跨日档期', '23:30-00:45', 75, BpTone64.success), ('缺档时段', '00:45-01:30', 45, BpTone64.warning), ('假时刻生成', '0 条', 0, BpTone64.success)],
        [
          ('23:30 - 00:45 (+1d) · 深夜交响音乐会（播放中）', '跨越 00:00 午夜分隔线，进度条 29% 连续无跳回', '跨日连续', BpTone64.success, Icons.schedule_rounded, true, false),
          ('00:45 - 01:30 · 暂无节目单信息', '上游 XMLTV 未返回该档期，UI 明确留白不填假时刻', '诚实缺档', BpTone64.warning, Icons.info_outline_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'rtp_channel', 'RTP 组播', 'RTP 组播源', BpTone64.success,
        '局域网 RTP 组播频道直连播放与多播放列表切换',
        '清晰区分普通 HLS/HTTP 直播源与 rtp://239.x 局域网组播流（支持 udpxy 中继），播放栏与频道卡均佩戴独立 RTP 组播标识。',
        Icons.router_rounded,
        [('协议类型', 'RTP/UDP', 1, BpTone64.success), ('当前码率', '24.8 Mbps', 24.8, BpTone64.accent), ('丢包率', '0.00%', 0, BpTone64.success), ('播放列表', '家庭 IPTV', 1, BpTone64.accent)],
        [
          ('CCTV-4K · rtp://239.3.1.241:8000', 'HEVC 50fps 10-bit · 组播直通 0 代理开销', 'RTP 直播', BpTone64.success, Icons.live_tv_rounded, true, false),
          ('备选播放列表：公共免费源 / 本地局域网组播', '一键切换列表不丢失当前收藏频道与分组顺序', '多列表', BpTone64.accent, Icons.playlist_play_rounded, false, false),
        ],
      ),
      BpStageSpec64(
        'cached_offline_retry', '断网缓存重试', '保留缓存 · 可重试', BpTone64.warning,
        '远程 EPG/M3U 同步超时 · 已保留上次成功缓存（128 台）',
        '网络异常或订阅地址 502 时，绝不把现有频道清空为空白页；顶部横幅提供原位重试按钮，当前缓存频道列表仍可即时点击播放。',
        Icons.cloud_off_rounded,
        [('同步状态', '超时 8s', 8, BpTone64.warning), ('保留缓存', '128 台可用', 128, BpTone64.success), ('白屏清空', '已禁止', 0, BpTone64.success), ('原位重试', '就绪', 1, BpTone64.accent)],
        [
          ('上次成功快照（12 分钟前）持续可用', '128 个频道与历史 EPG 完整保留，断网也能正常看局域网组播', '缓存保底', BpTone64.success, Icons.offline_pin_rounded, true, false),
          ('原位一键重试远程源同步', '重试成功自动增量合并，失败仍维持当前可用列表', '原位重试', BpTone64.warning, Icons.refresh_rounded, false, false),
        ],
        actionLabel: '原位重试同步', actionToast: '已触发原位重试同步 · 当前 128 台缓存保持可用',
      ),
    ],
  ),
};
