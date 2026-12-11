import 'dart:async';
import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/account/account_platforms.dart';
import 'package:pure_live/features/account/account_services.dart';
import 'package:pure_live/features/account/account_state.dart';
import 'package:pure_live/features/account/account_summary_card.dart';
import 'package:pure_live/features/account/account_widgets.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/settings/settings_content_navigation.dart';

/// "平台账号" (3.x `AccountPage` "三方认证", docs/A-界面设计/A12-账号和数据界面/A12.1-账号总览): every
/// platform's login state in two groups; a tap opens the platform's page,
/// the trailing button signs out after asking.
///
/// Bilibili and Douyin are asked who their cookie signs in as when the page
/// opens and whenever the cookie changes (3.x checked Bilibili in a global
/// service at start and only fetched Douyin's nickname). An expired
/// Bilibili cookie is removed with a message, as in 3.x.
class AccountListView extends ConsumerStatefulWidget {
  /// Creates the list.
  const new({this.onBack, super.key});

  /// Returns to the settings overview in the narrow form of an embedded page.
  final VoidCallback? onBack;

  @override
  ConsumerState<AccountListView> createState() => _AccountListViewState();
}

class _AccountListViewState extends ConsumerState<AccountListView> {
  late final AccountActions _actions = ref.read(accountActionsProvider);
  final Map<String, AccountCheck> _checks = {};
  final Map<String, String> _checkedCookies = {};
  StreamSubscription<String>? _changes;
  final Set<String> _signingOut = {};

  @override
  void initState() {
    super.initState();
    _changes = _actions.store.secrets.cookieChanges.listen((site) {
      if (!mounted) return;
      setState(() {});
      unawaited(_check(site));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_recoverAndCheck());
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _recoverAndCheck() async {
    if (_actions.store.secrets.unreadable.isNotEmpty) {
      await _actions.store.secrets.reload();
    }
    if (!mounted) return;
    setState(() {});
    for (final platform in activeAccountPlatforms) {
      unawaited(_check(platform.id));
    }
  }

  /// Checks [site]'s cookie online once per cookie value.
  Future<void> _check(String site, {bool again = false}) async {
    final platform = accountPlatformOf(site);
    if (platform == null || (platform.check != AccountCheckKind.online && platform.check != AccountCheckKind.soop)) {
      return;
    }
    final cookie = _actions.cookieOf(site);
    if (cookie.isEmpty || (platform.check == AccountCheckKind.soop && !SoopApi.hasAuthTicket(cookie))) {
      _checkedCookies.remove(site);
      _checks.remove(site);
      return;
    }
    if (!again && _checkedCookies[site] == cookie) return;
    _checkedCookies[site] = cookie;
    setState(() => _checks[site] = const AccountChecking());
    AccountCheck result;
    try {
      final identity = await ref.read(accountVerifierProvider)(site, cookie);
      result = AccountVerified(identity.name, uid: identity.uid);
    } on Object catch (error, stack) {
      if (error is! NeedsLogin) log('Account check failed', name: 'AccountPage', error: error, stackTrace: stack);
      result = accountCheckFailure(error);
    }
    if (!mounted || _checkedCookies[site] != cookie || _actions.cookieOf(site) != cookie) return;
    if (result case AccountVerified(:final uid?, :final name) when site == SiteIds.bilibili) {
      await _actions.rememberBilibili(uid, name: name);
    }
    if (result case AccountVerified(:final name) when site == SiteIds.xiaohongshu) {
      await _actions.rememberXiaohongshu(name, verifiedCookie: cookie);
    }
    if (result is AccountRejected && site == SiteIds.bilibili) {
      // 3.x `BiliBiliAccountService`: an expired login is signed out.
      AppNavigator.toast(i18n('bilibili_login_expired'));
      await _actions.signOut(site);
      return;
    }
    if (mounted) setState(() => _checks[site] = result);
  }

  /// Opens [platform]'s page (c1; 3.x signed out on a tap of a stored
  /// login): Bilibili without a login goes straight to the QR code (K2 A).
  void _open(AccountPlatform platform, bool stored) {
    final String path;
    Object? arguments;
    if (platform.id == SiteIds.bilibili) {
      // Signed out with remembered sign-ins: the page where they switch
      // back (K01.2); with none, straight to the QR code as before.
      if (stored || _actions.bilibiliAccounts.isNotEmpty) {
        path = RoutePath.kSettingsAccount;
        arguments = SiteIds.bilibili;
      } else {
        path = RoutePath.kBiliBiliQRLogin;
      }
    } else if (platform.route case final route?) {
      path = route;
    } else {
      path = RoutePath.kSettingsAccount;
      arguments = platform.id;
    }
    unawaited(openSettingsDestination<void>(context, path, arguments: arguments));
  }

  Future<void> _signOut(AccountPlatform platform) async {
    if (_signingOut.contains(platform.id)) return;
    if (!await confirmSignOut(context, platform.name) || !mounted) return;
    setState(() => _signingOut.add(platform.id));
    try {
      await _actions.signOut(platform.id);
      AppNavigator.toast(i18n('account_signed_out', args: {'name': platform.name}));
    } on Object catch (error, stack) {
      log('Sign out failed', name: 'AccountPage', error: error, stackTrace: stack);
      AppNavigator.toast(i18n('account_save_failed'));
    } finally {
      if (mounted) setState(() => _signingOut.remove(platform.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(accountClockProvider)();
    final platforms = activeAccountPlatforms;
    final statuses = {
      for (final platform in platforms)
        platform.id: accountStatus(platform, _actions.snapshot(platform.id), now: now, check: _checks[platform.id]),
    };
    final unreadable = [
      for (final platform in platforms)
        if (_actions.unreadable(platform.id)) platform.name,
    ];
    Widget group(String title, {required bool overseas}) => SettingsGroup(
      title: title,
      first: !overseas,
      children: [
        for (final platform in platforms)
          if (platform.overseas == overseas) _tile(context, platform, statuses[platform.id]!),
      ],
    );
    final children = <Widget>[
      if (unreadable.isNotEmpty) ...[
        AccountNotice(text: i18n('account_unreadable_notice', args: {'names': unreadable.join('、')})),
        const SizedBox(height: AppSpacing.md),
      ] else
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xs, 0, AppSpacing.xs, AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [
              const PlatformAccountsStatusPill(),
              Text(
                i18n('account_intro'),
                key: const ValueKey('account-intro'),
                style: context.textStyles.t13.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
      group(i18n('account_group_domestic'), overseas: false),
      group(i18n('account_group_overseas'), overseas: true),
    ];
    return Scaffold(
      appBar: settingsPageAppBar(context, title: i18n('account_title'), onBack: widget.onBack),
      body: ListView(
        key: const ValueKey('account-list'),
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xxl),
        children: [
          for (final child in children)
            ReadableContent(
              child: SizedBox(width: double.infinity, child: child),
            ),
        ],
      ),
    );
  }

  /// One platform on unified [SettingsRow]: logo 24, name, wrapping status
  /// line, semantic status badge, and sign-out button or chevron.
  Widget _tile(BuildContext context, AccountPlatform platform, AccountStatus status) {
    final theme = Theme.of(context);
    final color = accountToneColor(theme, status.tone);
    final busy = _signingOut.contains(platform.id);
    final stored = accountStored(_actions.snapshot(platform.id));
    final multiBili = platform.id == SiteIds.bilibili && (stored || _actions.bilibiliAccounts.isNotEmpty);
    final Widget? badge = switch (status.tone) {
      AccountTone.ok => AccountStatusBadge(
        label: multiBili ? i18n('account_multi_badge') : i18n('account_badge_signed_in'),
        color: LiveSemanticColors.success(theme.brightness),
      ),
      AccountTone.error => AccountStatusBadge(label: i18n('account_badge_expired'), color: theme.colorScheme.error),
      AccountTone.warning => AccountStatusBadge(
        label: i18n('account_status_saved'),
        color: LiveSemanticColors.warning(theme.brightness),
      ),
      AccountTone.idle || AccountTone.busy =>
        multiBili ? AccountStatusBadge(label: i18n('account_multi_badge'), color: theme.colorScheme.primary) : null,
    };
    return SettingsRow(
      key: ValueKey('account-${platform.id}'),
      leading: PlatformLogo(platform.id, size: 24),
      title: platform.name,
      stackTrailing: badge != null,
      below: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          status.text,
          key: ValueKey('account-${platform.id}-status'),
          style: context.textStyles.t12.copyWith(
            color: color,
            fontWeight: status.tone == AccountTone.ok ? FontWeight.w600 : FontWeight.w400,
            height: 1.4,
          ),
        ),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (badge != null) ...[Flexible(child: badge), const SizedBox(width: AppSpacing.xxs)],
            if (busy)
              const SizedBox.square(
                dimension: 48,
                child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else if (stored)
              IconButton(
                key: ValueKey('account-${platform.id}-sign-out'),
                tooltip: i18n('logout'),
                onPressed: () => unawaited(_signOut(platform)),
                icon: Icon(AppIcons.signOut, color: theme.colorScheme.error.withValues(alpha: 0.85), size: 18),
              )
            else
              SizedBox.square(
                dimension: 48,
                child: Icon(AppIcons.navigate, color: theme.colorScheme.outline, size: 20),
              ),
          ],
        ),
      ),
      onTap: () => _open(platform, stored),
    );
  }
}
