import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/pillars/pillar_preferences.dart';

/// Real-time 120Hz `FrameTiming` frame-budget diagnostics card mounted inside
/// Settings -> Advanced Diagnostics (`SettingsSubpage.diagnostics`).
class LiveFrameBudgetDiagnosticsCard extends StatefulWidget {
  /// Creates the 120Hz frame-budget monitoring card.
  const new({super.key});

  @override
  State<LiveFrameBudgetDiagnosticsCard> createState() => _LiveFrameBudgetDiagnosticsCardState();
}

class _LiveFrameBudgetDiagnosticsCardState extends State<LiveFrameBudgetDiagnosticsCard> {
  @override
  void initState() {
    super.initState();
    LiveFrameTelemetry.ensureAttached();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final zh = i18nChinese;
    return ValueListenableBuilder<int>(
      valueListenable: LiveFrameTelemetry.revisionListenable,
      builder: (context, _, _) {
        final snap = LiveFrameTelemetry.snapshot();
        final ok = snap.meets120HzBudget;
        final statusColor = ok ? tokens.success : tokens.warning;
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Material(
            key: const ValueKey('pillar-frame-budget-card'),
            color: tokens.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: tokens.borderSubtle),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(AppIcons.playbackInfo, size: 18, color: tokens.brand),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          zh ? '120Hz 帧预算监控（≤ 8.33ms）' : '120Hz Frame Budget (<= 8.33ms)',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600, color: tokens.ink),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${snap.pass120HzPct.toStringAsFixed(1)}%',
                          key: const ValueKey('pillar-frame-budget-pass-rate'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: statusColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _MetricTile(
                        key: const ValueKey('pillar-metric-ui-p50'),
                        label: 'UI P50',
                        value: '${snap.uiP50Ms.toStringAsFixed(2)} ms',
                      ),
                      _MetricTile(
                        key: const ValueKey('pillar-metric-gpu-p50'),
                        label: 'GPU P50',
                        value: '${snap.gpuP50Ms.toStringAsFixed(2)} ms',
                      ),
                      _MetricTile(
                        key: const ValueKey('pillar-metric-gpu-p95'),
                        label: 'GPU P95',
                        value: '${snap.gpuP95Ms.toStringAsFixed(2)} ms',
                      ),
                      _MetricTile(
                        key: const ValueKey('pillar-metric-samples'),
                        label: zh ? '采样帧' : 'Samples',
                        value: '${snap.sampleCount}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LiveEditorialMetaLine(
                    segments: zh
                        ? const ['半屏透视 ≤60%', '单壳多页子托盘', '58dp 浮岛净空', '0–220ms 静默门控']
                        : const ['<=60% Clear Sheet', 'Single-Shell Tray', '58dp Island Safe', '220ms Quiet Gate'],
                    alertLabel: LiveTransitionQuietGate.isQuietWindowActive
                        ? (zh ? '静默门控中' : 'Quiet Gate')
                        : (ok ? (zh ? '120Hz 达标' : '120Hz OK') : (zh ? '帧耗偏高' : 'Over Budget')),
                    alertColor: statusColor,
                  ),
                  const SizedBox(height: 8),
                  LiveBalancedDockRow(
                    secondarySlots: Text(
                      zh ? '实时订阅 SchedulerBinding FrameTiming' : 'Live SchedulerBinding FrameTiming',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tokens.inkMuted),
                    ),
                    primaryAction: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        key: const ValueKey('pillar-frame-budget-reset'),
                        onPressed: LiveFrameTelemetry.reset,
                        child: Text(zh ? '重置采样' : 'Reset'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const new({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 74),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: tokens.surface2,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontWeight: FontWeight.w600, color: tokens.inkMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: tokens.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Live-room quick-slot ordering and three-tier browse density preferences card
/// mounted inside Playback settings (`SettingsCategory.playback`).
class LiveRoomPillarsPreferencesCard extends ConsumerWidget {
  /// Creates the quick-slot & browse-density preferences card.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = LiveColorTokens.of(context);
    final settings = ref.read(storeProvider).settings;
    final density = watchBrowseDensity(ref);
    final slots = watchQuickSlotState(ref);
    final zh = i18nChinese;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        key: const ValueKey('pillar-room-preferences-card'),
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                zh ? '浏览列表密度与直播间快捷槽' : 'Browse Density & Room Quick Slots',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, color: tokens.ink),
              ),
              const SizedBox(height: 4),
              Text(
                zh
                    ? '沉浸大图 / 均衡网格 / 极客密表三档扫台密度，以及 4–5 槽直播间快捷工具顺序'
                    : 'Switch between Gallery, Balanced, and Compact Table views and order 4–5 quick tools.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: tokens.inkSecondary),
              ),
              const SizedBox(height: 12),
              LiveBrowseDensityPicker(
                key: const ValueKey('pillar-browse-density-picker'),
                selected: density,
                chinese: zh,
                onChanged: (next) => unawaited(saveBrowseDensity(settings, next)),
              ),
              const SizedBox(height: 12),
              LiveQuickSlotBar(
                state: slots,
                chinese: zh,
                onSlotTap: (_) => _openSlotEditor(context, ref),
                onCustomize: () => _openSlotEditor(context, ref),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton(
                  key: const ValueKey('pillar-quick-slots-configure'),
                  onPressed: () => _openSlotEditor(context, ref),
                  child: Text(zh ? '排序与开关快捷槽' : 'Customize Quick Slots'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSlotEditor(BuildContext context, WidgetRef ref) {
    final zh = i18nChinese;
    final settings = ref.read(storeProvider).settings;
    unawaited(
      showLiveFluidSheet<void>(
        context,
        title: zh ? '直播间快捷槽排序' : 'Live Room Quick Slots',
        subtitle: zh ? '上下排序并开关 4–5 个高频工具' : 'Reorder and toggle 4–5 quick tools',
        body: (sheetContext) => Consumer(
          builder: (ctx, sheetRef, _) => LiveQuickSlotEditor(
            state: watchQuickSlotState(sheetRef),
            chinese: zh,
            onChanged: (next) => unawaited(saveQuickSlotState(settings, next)),
          ),
        ),
        footer: LiveBalancedDockRow(
          secondarySlots: Text(
            zh ? '改动即时生效' : 'Applied immediately',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: LiveColorTokens.of(context).inkSecondary),
          ),
          primaryAction: FilledButton(
            key: const ValueKey('pillar-quick-slots-done'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(zh ? '完成' : 'Done'),
          ),
        ),
      ),
    );
  }
}
