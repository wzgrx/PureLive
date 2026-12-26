import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/account/account_widgets.dart';
import 'package:pure_live/i18n/i18n.dart';

/// The name a remembered sign-in shows: its account name, or its uid when
/// the name is not known.
String savedAccountName(SavedAccount account) =>
    account.name.isEmpty ? i18n('account_uid', args: {'uid': '${account.uid}'}) : account.name;

/// "已记住的账号" on Bilibili's page (docs/K-账号和登录/K01-账号和登录方式/K01.2-哔哩哔哩多账号, V01.2
/// S6): every remembered sign-in on unified [SettingsRow] with active badge,
/// switch button and confirmed destructive delete button; the last row adds an
/// account (the QR login).
class BilibiliAccountsGroup extends StatelessWidget {
  /// Creates the group.
  const new({
    required this.accounts,
    required this.isCurrent,
    required this.onSwitch,
    required this.onForget,
    required this.onAdd,
    this.busy = false,
    super.key,
  });

  /// The remembered sign-ins, most recently used first.
  final List<SavedAccount> accounts;

  /// Whether a sign-in is the current one.
  final bool Function(SavedAccount account) isCurrent;

  /// Switches to a sign-in (asks first).
  final void Function(SavedAccount account) onSwitch;

  /// Forgets a sign-in (asks first).
  final void Function(SavedAccount account) onForget;

  /// Opens the QR login for another account.
  final VoidCallback onAdd;

  /// A switch or a delete is running: the buttons wait.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final full = accounts.length >= AccountRoster.limit;
    return SettingsGroup(
      key: const ValueKey('bilibili-accounts'),
      title: i18n('account_saved_accounts'),
      footer: i18n('account_saved_accounts_note', args: {'count': '${AccountRoster.limit}'}),
      children: [
        for (final account in accounts) _row(context, account, current: isCurrent(account)),
        SettingsRow(
          key: const ValueKey('bilibili-account-add'),
          enabled: !busy,
          leading: SizedBox.square(
            dimension: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary.withValues(alpha: 0.12)),
              child: Icon(AppIcons.add, size: AppIconSizes.md, color: scheme.primary),
            ),
          ),
          title: i18n('account_add'),
          below: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              full ? i18n('account_add_full', args: {'count': '${AccountRoster.limit}'}) : i18n('account_add_hint'),
              style: context.textStyles.t12.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
            ),
          ),
          onTap: onAdd,
        ),
      ],
    );
  }

  Widget _row(BuildContext context, SavedAccount account, {required bool current}) {
    final scheme = Theme.of(context).colorScheme;
    final name = savedAccountName(account);
    final uid = i18n('account_uid', args: {'uid': '${account.uid}'});
    final key = 'bilibili-account-${account.uid}';
    return SettingsRow(
      key: ValueKey(key),
      leading: CommonAvatar(avatarUrl: null, fallbackName: account.name.isEmpty ? null : account.name, radius: 18),
      title: name,
      stackTrailing: false,
      below: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          current ? '$uid · ${i18n('account_current')}' : uid,
          key: ValueKey('$key-state'),
          style: context.textStyles.t12.copyWith(
            color: current ? scheme.primary : scheme.onSurfaceVariant,
            fontWeight: current ? FontWeight.w600 : FontWeight.w400,
            height: 1.4,
          ),
        ),
      ),
      trailing: current
          ? AccountStatusBadge(label: i18n('account_current'), color: scheme.primary)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  key: ValueKey('$key-switch'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    shape: const RoundedRectangleBorder(borderRadius: AppRadii.button),
                  ),
                  onPressed: busy ? null : () => onSwitch(account),
                  child: Text(i18n('account_switch')),
                ),
                IconButton(
                  key: ValueKey('$key-forget'),
                  tooltip: i18n('account_forget'),
                  onPressed: busy ? null : () => onForget(account),
                  icon: Icon(AppIcons.delete, size: 18, color: scheme.error),
                ),
              ],
            ),
      onTap: current || busy ? null : () => onSwitch(account),
    );
  }
}
