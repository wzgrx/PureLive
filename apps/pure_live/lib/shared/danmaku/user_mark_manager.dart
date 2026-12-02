import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/user_marks.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Opens the same cached mark list from a room or the global moderation page.
Future<void> showUserMarkManager(BuildContext context) => showAppDialog<void>(
  context: context,
  builder: (dialog) => AppDialog(
    key: const ValueKey('user-mark-manager-dialog'),
    title: i18n('user_mark_manager'),
    wide: true,
    scrollable: false,
    content: SizedBox(height: MediaQuery.sizeOf(dialog).height * 0.6, child: const UserMarkManager()),
    actions: [DialogCancelButton(label: i18n('close'))],
  ),
);

enum _MarkAction { note, style, remove }

/// Bounded, virtualized mark management; account credentials are not involved.
class UserMarkManager extends ConsumerStatefulWidget {
  /// Creates the list over the window's existing store.
  const new({super.key});
  @override
  ConsumerState<UserMarkManager> createState() => _UserMarkManagerState();
}

class _UserMarkManagerState extends ConsumerState<UserMarkManager> {
  String _query = '';
  String? _error;
  final Set<String> _busy = {};
  Future<void> _write(MarkedChatUser user, Future<bool> Function() action) async {
    if (!_busy.add(user.key)) return;
    setState(() => _error = null);
    try {
      if (!await action() && mounted) setState(() => _error = i18n('user_mark_save_failed'));
    } on Object {
      if (mounted) setState(() => _error = i18n('user_mark_save_failed'));
    } finally {
      if (mounted) setState(() => _busy.remove(user.key));
    }
  }

  Future<void> _act(MarkedChatUser user, _MarkAction action) async {
    final tools = ref.read(storeProvider).roomTools;
    switch (action) {
      case _MarkAction.remove:
        await _write(user, () async {
          await tools.removeUserMark(user.platform, user.userId);
          return true;
        });
      case _MarkAction.style:
        final selected = await showAppOptionDialog<UserMarkStyle>(
          context: context,
          key: const ValueKey('user-mark-style-dialog'),
          title: i18n('user_mark_style'),
          selected: user.style,
          options: [
            for (final style in UserMarkStyle.values)
              AppDialogOption(
                value: style,
                key: ValueKey('user-mark-style-${style.name}'),
                label: i18n('user_mark_style_${style.name}'),
              ),
          ],
        );
        if (!mounted || selected == null) return;
        await _write(
          user,
          () => tools.setUserMark(
            MarkedChatUser(platform: user.platform, userId: user.userId, name: user.name, style: selected),
          ),
        );
      case _MarkAction.note:
        await showAppInputDialog(
          context: context,
          title: i18n('user_mark_note'),
          initial: user.name,
          maxLength: 120,
          allowEmpty: true,
          confirmLabel: i18n('save'),
          fieldKey: const ValueKey('user-mark-note-input'),
          confirmKey: const ValueKey('user-mark-note-save'),
          save: (text) async {
            try {
              return await tools.setUserMark(
                    MarkedChatUser(platform: user.platform, userId: user.userId, name: text, style: user.style),
                  )
                  ? null
                  : i18n('user_mark_save_failed');
            } on Object {
              return i18n('user_mark_save_failed');
            }
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(markedChatUsersProvider);
    final scheme = Theme.of(context).colorScheme;
    final users =
        (state.value ?? const <String, MarkedChatUser>{}).values
            .where(
              (user) =>
                  _query.trim().isEmpty ||
                  '${user.name} ${user.userId} ${platformName(user.platform)}'.toLowerCase().contains(
                    _query.trim().toLowerCase(),
                  ),
            )
            .toList()
          ..sort((a, b) {
            final platform = a.platform.compareTo(b.platform);
            return platform != 0
                ? platform
                : (a.name.isEmpty ? a.userId : a.name).compareTo(b.name.isEmpty ? b.userId : b.name);
          });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('user-mark-filter'),
          maxLength: 120,
          onChanged: (value) => setState(() => _query = value),
          decoration: dialogFieldDecoration(context, hint: i18n('user_mark_filter')),
        ),
        if (_error != null) Text(_error!, style: TextStyle(color: scheme.error)),
        Expanded(
          child: state.isLoading && !state.hasValue
              ? const Center(child: CircularProgressIndicator())
              : state.hasError && !state.hasValue
              ? AppStatusView(
                  type: AppStatusType.error,
                  title: i18n('user_mark_read_failed'),
                  buttonText: i18n('retry'),
                  onButtonPressed: () => ref.invalidate(markedChatUsersProvider),
                )
              : users.isEmpty
              ? AppStatusView(
                  type: AppStatusType.empty,
                  title: i18n('user_mark_empty'),
                  subtitle: i18n('user_mark_empty_hint'),
                )
              : ListView.builder(
                  key: const ValueKey('user-mark-list'),
                  itemCount: users.length,
                  itemBuilder: (context, index) {
                    final user = users[index];
                    return ListTile(
                      key: ValueKey('user-mark-${user.key}'),
                      leading: PlatformLogo(user.platform, size: 28),
                      title: Text(
                        user.name.isEmpty ? user.userId : user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${platformName(user.platform)} · ${user.userId}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: _busy.contains(user.key)
                          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : AppMenuButton<_MarkAction>(
                              key: ValueKey('user-mark-actions-${user.key}'),
                              tooltip: i18n('more'),
                              icon: Text(
                                '★',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(color: userMarkColor(user, scheme)),
                              ),
                              entries: () => [
                                AppMenuEntry(
                                  value: _MarkAction.note,
                                  icon: AppIcons.edit,
                                  label: i18n('user_mark_note'),
                                ),
                                AppMenuEntry(
                                  value: _MarkAction.style,
                                  icon: AppIcons.settings,
                                  label: i18n('user_mark_style'),
                                ),
                                AppMenuEntry(
                                  value: _MarkAction.remove,
                                  icon: AppIcons.close,
                                  label: i18n('user_mark_remove'),
                                ),
                              ],
                              onSelected: (action) => unawaited(_act(user, action)),
                            ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
