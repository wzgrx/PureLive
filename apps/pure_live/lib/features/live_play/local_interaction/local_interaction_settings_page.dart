import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_scope.dart';
import 'package:pure_live/features/live_play/local_interaction/local_pack_badge.dart';
import 'package:pure_live/features/live_play/local_interaction/local_style_panel.dart';
import 'package:pure_live/features/live_play/local_interaction/logic/local_catalog.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';

/// 设置 → 本地用户与互动 (U.2k-g, Wave 3 ST-201): rebuilt on unified
/// [SettingsPageList], [SettingsGroup], [SettingsRow] / [SettingsLinkRow],
/// centered at [readableContentMaxWidth] (`820px`), with proper top clearance
/// for the profile editor and reusing the shared danmaku palette via
/// [showLocalDanmakuStyleSheet].
///
/// Routes: `RoutePath.kLocalInteraction` (opened from D6 Advanced or the live
/// room panel).
class LocalInteractionSettingsPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.route, this.onBack, super.key});

  /// How the page was opened.
  final RouteArgs? route;

  /// Returns to the overview after an embedded settings page becomes narrow.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final interaction = ref.watch(localInteractionProvider);
    return Scaffold(
      appBar: settingsPageAppBar(context, onBack: onBack, title: i18n('local_interaction_settings')),
      body: ListenableBuilder(
        listenable: interaction,
        builder: (context, _) =>
            SettingsPageList(key: const ValueKey('local-settings-list'), children: _groups(context, interaction)),
      ),
    );
  }

  List<Widget> _groups(BuildContext context, LocalInteraction local) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45);
    if (!local.enabled) return [..._first(context, local)];
    final previewPack = LocalCatalog.packFor(local.previewPlatform);
    return [
      ..._first(context, local),
      SettingsGroup(
        title: i18n('local_user_profile'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
            child: LocalProfileEditor(interaction: local),
          ),
          Column(
            key: const ValueKey('local-settings-status'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsRow(icon: AppIcons.localCoins, title: i18n('local_interaction_status')),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(56, 0, 16, 6),
                child: Text(
                  local.statusLine(LocalCatalog.genericPack),
                  style: context.textStyles.t13.tabular.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(56, 0, 16, 12),
                child: LocalLevelBar(interaction: local),
              ),
            ],
          ),
          _row(
            context,
            id: 'growth',
            icon: AppIcons.localGrowth,
            title: i18n('local_growth'),
            subtitle: i18n('local_growth_desc'),
            value: local.growthEnabled,
            onChanged: (value) => local.growthEnabled = value,
          ),
        ],
      ),
      SettingsGroup(
        title: i18n('local_group_on_video'),
        children: [
          _row(
            context,
            id: 'overlay',
            icon: AppIcons.localOverlay,
            title: i18n('local_overlay_message'),
            subtitle: i18n('local_overlay_message_desc'),
            value: local.showAsDanmaku,
            onChanged: (value) => local.showAsDanmaku = value,
          ),
          _row(
            context,
            id: 'badge',
            icon: AppIcons.localBadge,
            title: i18n('local_show_platform_badge'),
            subtitle: i18n('local_show_platform_badge_desc'),
            value: local.showPlatformBadge,
            onChanged: (value) => local.showPlatformBadge = value,
          ),
          _row(
            context,
            id: 'level',
            icon: AppIcons.localLevel,
            title: i18n('local_show_level_badge'),
            subtitle: i18n('local_show_level_badge_desc'),
            value: local.showLevelBadge,
            onChanged: (value) => local.showLevelBadge = value,
          ),
          _row(
            context,
            id: 'replay',
            icon: AppIcons.localReplay,
            title: i18n('local_replay_on_enter'),
            subtitle: i18n('local_replay_on_enter_desc'),
            value: local.replayOnEnter,
            onChanged: (value) => local.replayOnEnter = value,
          ),
          LocalGiftEffectsChoice(interaction: local, id: 'local-settings-giftEffects', icon: AppIcons.localGiftEffects),
          _row(
            context,
            id: 'style',
            icon: AppIcons.localStyle,
            title: i18n('local_danmaku_style'),
            subtitle: i18n('local_danmaku_style_desc'),
            trailing: local.presetLabel,
            onTap: () => unawaited(showLocalDanmakuStyleSheet(context)),
          ),
        ],
      ),
      SettingsGroup(
        title: i18n('local_phrases'),
        children: [LocalPhrasesEditor(interaction: local)],
      ),
      SettingsGroup(
        title: i18n('local_platform_pack'),
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(i18n('local_platform_pack_desc'), style: hint),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  key: const ValueKey('local-settings-packs'),
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    for (final pack in LocalCatalog.packs)
                      AppChip(
                        key: ValueKey('local-pack-${pack.id}'),
                        leading: LocalPackBadge(
                          pack.id,
                          fallback: pack.badge,
                          size: 18,
                          textStyle: theme.textTheme.labelSmall,
                        ),
                        label: i18n(pack.nameKey),
                        selected: local.previewPlatform == pack.id,
                        onSelected: () => local.previewPlatform = pack.id,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                _PackPreview(interaction: local, pack: previewPack),
              ],
            ),
          ),
        ],
      ),
      SettingsGroup(
        title: i18n('local_experience_economy'),
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(i18n('local_experience_economy_desc'), style: hint),
                const SizedBox(height: AppSpacing.sm),
                LocalRechargeRow(interaction: local),
                LocalHistory(interaction: local, clearLabel: i18n('local_clear_history'), exportable: true),
              ],
            ),
          ),
        ],
      ),
    ];
  }

  Iterable<Widget> _first(BuildContext context, LocalInteraction local) sync* {
    yield SettingsGroup(
      first: true,
      title: i18n('local_group_interaction'),
      footerWidget: SettingsNote(
        i18n('local_interaction_room_entry_desc'),
        key: const ValueKey('local-settings-entry-desc'),
      ),
      children: [
        _row(
          context,
          id: 'enabled',
          icon: AppIcons.localInteraction,
          title: i18n('local_interaction_enable'),
          subtitle: i18n('local_interaction_enable_desc'),
          value: local.enabled,
          onChanged: (value) => local.enabled = value,
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required String id,
    required IconData icon,
    required String title,
    required String subtitle,
    bool? value,
    ValueChanged<bool>? onChanged,
    String? trailing,
    VoidCallback? onTap,
  }) {
    final key = ValueKey('local-settings-$id');
    if (value != null) {
      if (SettingsRowStyle.tvOf(context)) {
        return SettingsSwitchRow(
          key: key,
          icon: icon,
          title: title,
          subtitle: subtitle,
          value: value,
          onChanged: onChanged,
        );
      }
      return Semantics(
        toggled: value,
        child: SettingsRow(
          key: key,
          icon: icon,
          title: title,
          subtitle: subtitle,
          stackTrailing: false,
          onTap: onChanged == null ? null : () => onChanged(!value),
          trailing: ExcludeSemantics(
            child: Switch(key: ValueKey('local-settings-switch-$id'), value: value, onChanged: onChanged),
          ),
        ),
      );
    }
    if (onTap != null) {
      return SettingsLinkRow(key: key, icon: icon, title: title, subtitle: subtitle, value: trailing, onTap: onTap);
    }
    final info = SettingsRow(key: key, icon: icon, title: title, subtitle: subtitle);
    return SettingsRowStyle.tvOf(context) ? ExcludeFocus(child: info) : info;
  }
}

/// D08.2 c4: the phrases, in the order of the composer's chips: a line on
/// what they are, then one row each (the handle to drag it elsewhere, the
/// words, a tap to change them, delete; a delete is undone from its toast
/// for 4 s, docs/specs/UI.md §7) and "添加常用语" (a dialog; at most
/// [Settings.localPhraseLimit], each a local danmaku's 40 characters, no
/// repeats). Without any it says how to save one.
class LocalPhrasesEditor extends StatelessWidget {
  /// Creates the group's content.
  const new({required this.interaction, super.key});

  /// The phrases' owner.
  final LocalInteraction interaction;

  /// Asks for a phrase, [initial] to change one ([index]).
  Future<void> _ask(BuildContext context, {int? index, String initial = ''}) async {
    final local = interaction;
    final words = await showAppInputDialog(
      context: context,
      title: i18n(index == null ? 'local_phrase_add' : 'local_phrase_edit'),
      confirmLabel: i18n('save'),
      initial: initial,
      hint: i18n('local_phrase_hint'),
      maxLength: LocalCatalog.danmakuLimit,
      fieldKey: const ValueKey('local-phrase-input'),
      confirmKey: const ValueKey('local-phrase-confirm'),
      check: (text) => switch (local.phraseProblem(text, replacing: index)) {
        final problem? => i18n(problem.messageKey, args: {'count': '${Settings.localPhraseLimit}'}),
        null => null,
      },
    );
    if (words == null) return;
    if (index == null) {
      local.addPhrase(words);
    } else {
      local.editPhrase(index, words);
    }
  }

  void _delete(BuildContext context, int index) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final local = interaction;
    final removed = local.removePhrase(index);
    if (removed == null) return;
    final toast = AppToast(
      i18n('local_phrase_deleted', args: {'text': removed}),
      key: const ValueKey('local-phrase-undo'),
      actionLabel: i18n('room_undo'),
      onAction: () => local.restorePhrase(index, removed),
    );
    if (messenger == null) {
      AppNavigator.showToast(toast);
    } else {
      showAppToastOn(messenger, toast);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45);
    final phrases = interaction.phrases;
    final full = phrases.length >= Settings.localPhraseLimit;
    return Column(
      key: const ValueKey('local-phrases'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.localPhrases, size: 22, color: scheme.primary),
              const SizedBox(width: 14),
              Expanded(child: Text(withoutOrphan(i18n('local_phrases_desc')), style: hint)),
            ],
          ),
        ),
        if (phrases.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Text(
              withoutOrphan(i18n('local_phrases_empty')),
              key: const ValueKey('local-phrases-empty'),
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          )
        else
          ReorderableListView(
            key: const ValueKey('local-phrases-list'),
            shrinkWrap: true,
            buildDefaultDragHandles: false,
            physics: const NeverScrollableScrollPhysics(),
            proxyDecorator: (child, _, _) => Material(color: scheme.surfaceContainerHigh, elevation: 2, child: child),
            onReorderItem: interaction.movePhrase,
            children: [
              for (final (index, words) in phrases.indexed)
                _PhraseRow(
                  key: ValueKey('local-phrase-$words'),
                  index: index,
                  words: words,
                  onEdit: () => unawaited(_ask(context, index: index, initial: words)),
                  onDelete: () => _delete(context, index),
                ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 16, 8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              TextButton.icon(
                key: const ValueKey('local-phrase-add'),
                onPressed: full ? null : () => unawaited(_ask(context)),
                icon: const Icon(AppIcons.add, size: 18),
                label: Text(i18n('local_phrase_add')),
              ),
              Text(
                full
                    ? i18n(LocalPhraseProblem.full.messageKey, args: {'count': '${Settings.localPhraseLimit}'})
                    : '${phrases.length} / ${Settings.localPhraseLimit}',
                key: const ValueKey('local-phrases-count'),
                style: theme.textTheme.bodySmall?.tabular.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One phrase: the handle, the words (a tap changes them), delete.
class _PhraseRow extends StatelessWidget {
  const new({required this.index, required this.words, required this.onEdit, required this.onDelete, super.key});

  final int index;
  final String words;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey('local-phrase-row-$index'),
        onTap: onEdit,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Tooltip(
                  message: i18n('settings_nav_drag'),
                  child: SizedBox(
                    key: ValueKey('local-phrase-handle-$index'),
                    width: 48,
                    height: 48,
                    child: Icon(AppIcons.dragHandle, size: 20, color: scheme.onSurfaceVariant),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(localEmojiText(words), style: localEmojiStyle(context.textStyles.t14)),
                ),
              ),
              IconButton(
                key: ValueKey('local-phrase-delete-$index'),
                tooltip: i18n('delete'),
                onPressed: onDelete,
                icon: Icon(AppIcons.delete, size: 20, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chosen pack: badge (the logo, D08.6) and name, "用户等级 Lv.1 · 1390 电池" and its gifts
/// (3.x `_buildPackPreview`).
class _PackPreview extends StatelessWidget {
  const new({required this.interaction, required this.pack});

  final LocalInteraction interaction;
  final LocalPlatformPack pack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = Color(pack.accent);
    final ink = localAccentInk(pack.accent, theme.brightness);
    return Container(
      key: const ValueKey('local-pack-preview'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [accent.withValues(alpha: 0.18), accent.withValues(alpha: 0.05)]),
        borderRadius: AppRadii.card,
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LocalPackBadge(
                pack.id,
                fallback: pack.badge,
                size: 24,
                radius: 6,
                textStyle: context.textStyles.t16.emphasis,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  i18n(pack.nameKey),
                  key: const ValueKey('local-pack-preview-name'),
                  style: context.textStyles.t16.emphasis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            interaction.statusLine(pack),
            key: const ValueKey('local-pack-status'),
            style: context.textStyles.t13.emphasis.tabular.copyWith(color: ink),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final gift in LocalCatalog.giftsFor(pack.id))
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.5),
                    borderRadius: AppRadii.sm,
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 6),
                    child: Text(
                      localEmojiText('${gift.emoji} ${i18n(gift.nameKey)} · ${gift.price}'),
                      style: localEmojiStyle(context.textStyles.t13),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
