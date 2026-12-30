import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';

import 'atlas.dart';
import 'studio_theme.dart';

/// Right Inspector Panel driving all 20 client variants, page stages, 6.4
/// Design OS knobs, ZONES & RoomPlan editing, review marks, and JSON import/export.
class StudioInspectorPanel extends StatelessWidget {
  const StudioInspectorPanel({
    super.key,
    required this.state,
    required this.onOpenOverlays,
    required this.onEditNote,
    required this.onImportLayout,
    required this.onImportReviews,
  });

  final StudioDeskState state;
  final VoidCallback onOpenOverlays;
  final VoidCallback onEditNote;
  final VoidCallback onImportLayout;
  final VoidCallback onImportReviews;

  @override
  Widget build(BuildContext context) {
    final chrome = state.chrome;
    final b = state.board;
    final variants = state.variants;
    final profileItems = <String, String>{
      for (final v in variants)
        v.profile:
            '${clients64[v.profile] ?? v.profile} · ${v.width.toInt()}×${v.height.toInt()}',
    };
    final stageItems = <String, String>{
      for (final v in variants)
        if (v.profile == b.profile) v.stage: v.label,
    };

    return Container(
      width: 296,
      decoration: BoxDecoration(
        color: chrome.panel,
        border: Border(left: BorderSide(color: chrome.border)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (supportsIndividual64(b))
                _InspectorBtn(
                  key: const ValueKey('inspector-zones-btn'),
                  chrome: chrome,
                  icon: Icons.dashboard_customize_outlined,
                  label: '区域布局',
                  primary: true,
                  onTap: state.triggerZoneEditor,
                ),
              if (state.supportsRoomEditor)
                _InspectorBtn(
                  key: const ValueKey('inspector-room-btn'),
                  chrome: chrome,
                  icon: Icons.tune_rounded,
                  label: '直播间 6 区',
                  primary: true,
                  onTap: state.triggerRoomEditor,
                ),
              _InspectorBtn(
                key: const ValueKey('inspector-overlays-btn'),
                chrome: chrome,
                icon: Icons.layers_outlined,
                label: '${tools64.length} 浮层与编辑',
                onTap: onOpenOverlays,
              ),
            ],
          ),
          _Divider(chrome: chrome),

          _SectionLabel(chrome: chrome, title: '客户端与尺寸 (${profileItems.length} 端)'),
          const SizedBox(height: 6),
          _SelectDropdown(
            chrome: chrome,
            value: b.profile,
            items: profileItems,
            onSelect: (k) {
              final next =
                  variants
                      .where((v) => v.profile == k && v.stage == b.stage)
                      .firstOrNull ??
                  variants.firstWhere((v) => v.profile == k);
              state.select(next);
            },
          ),
          const SizedBox(height: 12),

          _SectionLabel(chrome: chrome, title: '页面状态 (${stageItems.length} 态)'),
          const SizedBox(height: 6),
          _SelectDropdown(
            chrome: chrome,
            value: b.stage,
            items: stageItems,
            onSelect: (k) {
              final next = variants.firstWhere(
                (v) => v.profile == b.profile && v.stage == k,
              );
              state.select(next);
            },
          ),
          const SizedBox(height: 8),
          _SwitchRow(
            key: const ValueKey('inspector-ime-toggle'),
            chrome: chrome,
            label: '模拟输入法键盘',
            value: state.simulateIme,
            onChanged: state.setSimulateIme,
          ),
          _Divider(chrome: chrome),

          _SectionLabel(chrome: chrome, title: '主题极性与强调色'),
          const SizedBox(height: 8),
          _SegmentedRow<StudioTone>(
            chrome: chrome,
            values: StudioTone.values,
            selected: state.tone,
            labelOf: (t) => t.label,
            keyPrefix: 'tone-',
            keyNameOf: (t) => t.name,
            onSelect: state.setTone,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final preset in StudioAccentPreset.all) ...[
                _AccentDot(
                  chrome: chrome,
                  preset: preset,
                  selected:
                      state.effectiveAccent.toARGB32() ==
                      preset.color.toARGB32(),
                  onTap: () => state.setCustomAccent(preset.color),
                ),
                const SizedBox(width: 7),
              ],
              const Spacer(),
              if (state.customAccent != null) ...[
                _MiniChip(
                  chrome: chrome,
                  label: '默认',
                  active: false,
                  onTap: () => state.setCustomAccent(null),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                state.hexOf(state.effectiveAccent),
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: chrome.inkMuted,
                ),
              ),
            ],
          ),
          _Divider(chrome: chrome),

          _SectionLabel(chrome: chrome, title: '材质层级 · Materiality'),
          const SizedBox(height: 8),
          _SegmentedRow<MaterialityTier64>(
            chrome: chrome,
            values: MaterialityTier64.values,
            selected: state.materiality,
            labelOf: (m) => switch (m) {
              MaterialityTier64.liquidGlass => '液体玻璃',
              MaterialityTier64.frostedStatic => '静态磨砂',
              MaterialityTier64.solidContrast => '纯色高对',
            },
            keyPrefix: 'materiality-',
            keyNameOf: (m) => m.key,
            onSelect: state.setMateriality,
          ),
          const SizedBox(height: 12),

          _SectionLabel(chrome: chrome, title: '信息密度 · Density'),
          const SizedBox(height: 8),
          _SegmentedRow<DensityMode64>(
            chrome: chrome,
            values: DensityMode64.values,
            selected: state.density,
            labelOf: (d) => d.label,
            keyPrefix: 'density-',
            keyNameOf: (d) => d.key,
            onSelect: state.setDensity,
          ),
          const SizedBox(height: 12),

          _SectionLabel(chrome: chrome, title: '动效曲线 · Motion'),
          const SizedBox(height: 8),
          _SegmentedRow<MotionProfile64>(
            chrome: chrome,
            values: MotionProfile64.values,
            selected: state.motionProfile,
            labelOf: (m) => switch (m) {
              MotionProfile64.spring => '灵动弹簧',
              MotionProfile64.crisp => '利落轻快',
              MotionProfile64.ink => '瞬切',
            },
            keyPrefix: 'motion-',
            keyNameOf: (m) => m.key,
            onSelect: state.setMotionProfile,
          ),
          const SizedBox(height: 8),
          _SwitchRow(
            key: const ValueKey('inspector-lefthand-toggle'),
            chrome: chrome,
            label: '左手拇指弧',
            value: state.leftHandArc,
            onChanged: state.setLeftHandArc,
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '文字大小',
                style: TextStyle(fontSize: 12, color: chrome.inkMuted),
              ),
              const Spacer(),
              _MiniChip(
                chrome: chrome,
                label: '1.0x',
                active: (state.fontScale - 1.0).abs() < 0.01,
                onTap: () => state.setFontScale(1.0),
              ),
              const SizedBox(width: 5),
              _MiniChip(
                key: const ValueKey('text-scale-135'),
                chrome: chrome,
                label: '1.35x',
                active: (state.fontScale - 1.35).abs() < 0.01,
                onTap: () => state.setFontScale(1.35),
              ),
              const SizedBox(width: 6),
              Text(
                '${(state.fontScale * 100).round()}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: chrome.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: state.fontScale,
              min: 0.85,
              max: 2.0,
              divisions: 23,
              onChanged: state.setFontScale,
            ),
          ),
          _Divider(chrome: chrome),

          Row(
            children: [
              _SectionLabel(chrome: chrome, title: '我的设计标记'),
              const Spacer(),
              Text(
                '${state.serverSaveFailed ? "本机保存失败 · " : state.serverReviewsSynced ? "本机同步 · " : ""}已审 ${state.reviewedCount} 张',
                style: TextStyle(
                  fontSize: 11,
                  color: (state.storageSaveFailed || state.serverSaveFailed)
                      ? chrome.statusRefactor
                      : chrome.statusWired,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (state.embeddedChild)
            Text(
              '沿用上页尺寸的临时子页，不计入画布复核',
              style: TextStyle(fontSize: 11.5, color: chrome.inkMuted),
            )
          else ...[
            _SegmentedRow<String>(
              chrome: chrome,
              values: const ['待审', '需调整', '已审'],
              selected: state.reviewStatus,
              labelOf: (v) => v,
              keyPrefix: 'review-',
              keyNameOf: (v) => v,
              onSelect: state.setReviewStatus,
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: onEditNote,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: chrome.panelElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: chrome.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.edit_note_rounded,
                      size: 16,
                      color: chrome.accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        state.notes[b.key] ?? '点击记录本画布复核意见...',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: state.notes[b.key] != null
                              ? chrome.ink
                              : chrome.inkSubtle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          _Divider(chrome: chrome),

          _SectionLabel(chrome: chrome, title: '布局配置与源码'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _MiniChip(
                chrome: chrome,
                label: '复制布局 JSON',
                active: false,
                onTap: () => Clipboard.setData(
                  ClipboardData(text: state.exportLayoutJson()),
                ),
              ),
              _MiniChip(
                chrome: chrome,
                label: '导入布局',
                active: false,
                onTap: onImportLayout,
              ),
              _MiniChip(
                chrome: chrome,
                label: '恢复默认',
                active: false,
                onTap: state.resetCurrentPlan,
              ),
              _MiniChip(
                key: const ValueKey('inspector-export-reviews'),
                chrome: chrome,
                label: '导出审阅 JSON',
                active: false,
                onTap: () => Clipboard.setData(
                  ClipboardData(text: state.exportReviewsJson()),
                ),
              ),
              _MiniChip(
                key: const ValueKey('inspector-import-reviews'),
                chrome: chrome,
                label: '导入审阅进度',
                active: false,
                onTap: onImportReviews,
              ),
            ],
          ),
          const SizedBox(height: 10),
          SelectableText(
            b.key,
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.2,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: chrome.accent,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'native/astra_ui/lib/src/${b.studioSource}',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.2,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: chrome.inkSubtle,
            ),
          ),
        ],
      ),
    );
  }
}

class _InspectorBtn extends StatelessWidget {
  const _InspectorBtn({
    super.key,
    required this.chrome,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final StudioChromeColors chrome;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary ? chrome.accentSoft : chrome.panelElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: primary
              ? chrome.accent.withValues(alpha: 0.55)
              : chrome.borderStrong,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: primary ? chrome.accent : chrome.inkMuted,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: primary ? chrome.accent : chrome.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectDropdown extends StatelessWidget {
  const _SelectDropdown({
    required this.chrome,
    required this.value,
    required this.items,
    required this.onSelect,
  });

  final StudioChromeColors chrome;
  final String value;
  final Map<String, String> items;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '选择',
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final e in items.entries)
          PopupMenuItem<String>(
            value: e.key,
            child: Text(e.value, style: const TextStyle(fontSize: 13)),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: chrome.panelElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: chrome.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                items[value] ?? value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: chrome.ink,
                ),
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 17, color: chrome.inkMuted),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.chrome, required this.title});
  final StudioChromeColors chrome;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: chrome.inkSubtle,
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider({required this.chrome});
  final StudioChromeColors chrome;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Divider(height: 1, color: chrome.border),
    );
  }
}

class _SegmentedRow<T> extends StatelessWidget {
  const _SegmentedRow({
    required this.chrome,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.keyPrefix,
    required this.keyNameOf,
    required this.onSelect,
  });

  final StudioChromeColors chrome;
  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final String keyPrefix;
  final String Function(T) keyNameOf;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: chrome.panelElevated,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: chrome.border),
      ),
      child: Row(
        children: [
          for (final item in values)
            Expanded(
              child: GestureDetector(
                key: ValueKey('$keyPrefix${keyNameOf(item)}'),
                onTap: () => onSelect(item),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  decoration: BoxDecoration(
                    color: item == selected ? chrome.panel : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: item == selected
                        ? Border.all(color: chrome.borderStrong)
                        : null,
                  ),
                  child: Text(
                    labelOf(item),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight:
                          item == selected ? FontWeight.w700 : FontWeight.w500,
                      color: item == selected ? chrome.ink : chrome.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.chrome,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final StudioAccentPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${preset.name} (${preset.hex})',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 21,
          height: 21,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? chrome.ink : Colors.transparent,
              width: 1.8,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: preset.color,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    super.key,
    required this.chrome,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final StudioChromeColors chrome;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 12.5, color: chrome.ink),
              ),
            ),
            Transform.scale(
              scale: 0.78,
              alignment: Alignment.centerRight,
              child: Switch(value: value, onChanged: onChanged),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({
    super.key,
    required this.chrome,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final StudioChromeColors chrome;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? chrome.accentSoft : chrome.panelElevated,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: active ? chrome.accent : chrome.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}
