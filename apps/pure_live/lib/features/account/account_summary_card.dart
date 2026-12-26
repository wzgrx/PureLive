import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/account/account_platforms.dart';
import 'package:pure_live/features/account/account_services.dart';
import 'package:pure_live/features/account/account_state.dart';
import 'package:pure_live/features/account/account_widgets.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_path.dart';

/// Reusable D2 top summary card for Platform Accounts (v6.0 Sheet 10, `ST-208`).
///
/// Exported from `account_page.dart` so `features/settings` can embed it at the
/// top of D2 (`平台、来源与账号`) without importing `account` internals.
class PlatformAccountsSummaryCard extends ConsumerStatefulWidget {
  /// Creates the inline platform accounts summary card.
  const new({this.onOpenAccounts, this.onOpenPlatform, super.key});

  /// Optional handler for opening the full platform accounts overview; defaults
  /// to navigating to `RoutePath.kSettingsAccount`.
  final VoidCallback? onOpenAccounts;

  /// Optional handler for opening a specific platform's login/cookie view;
  /// defaults to navigating to that platform's account route.
  final void Function(String siteId)? onOpenPlatform;

  @override
  ConsumerState<PlatformAccountsSummaryCard> createState() => _PlatformAccountsSummaryCardState();
}

class _PlatformAccountsSummaryCardState extends ConsumerState<PlatformAccountsSummaryCard> {
  late final AccountActions _actions = ref.read(accountActionsProvider);
  StreamSubscription<String>? _changes;

  @override
  void initState() {
    super.initState();
    _changes = _actions.store.secrets.cookieChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  void _openAll() {
    final override = widget.onOpenAccounts;
    if (override != null) {
      override();
      return;
    }
    unawaited(AppNavigator.toNamed<void>(RoutePath.kSettingsAccount));
  }

  void _openPlatform(AccountPlatform platform) {
    final override = widget.onOpenPlatform;
    if (override != null) {
      override(platform.id);
      return;
    }
    final stored = accountStored(_actions.snapshot(platform.id));
    final String path;
    Object? arguments;
    if (platform.id == SiteIds.bilibili) {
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
    unawaited(AppNavigator.toNamed<void>(path, arguments: arguments));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = ref.watch(accountClockProvider)();
    final platforms = activeAccountPlatforms;
    final snapshots = {for (final p in platforms) p.id: _actions.snapshot(p.id)};
    final signed = platforms.where((p) => accountStored(snapshots[p.id]!)).length;
    final total = platforms.length;
    final summaryText = i18n('account_summary_signed_count', args: {'signed': '$signed', 'total': '$total'});
    final summaryColor = signed > 0 ? LiveSemanticColors.success(theme.brightness) : colors.onSurfaceVariant;

    // Highlight Bilibili and Douyu first (matching Sheet 10 D2 card) plus up to
    // one additional signed-in platform when present.
    final featured = <AccountPlatform>[];
    for (final id in const [SiteIds.bilibili, SiteIds.douyu]) {
      final found = accountPlatformOf(id);
      if (found != null && found.usedByRequests) featured.add(found);
    }
    for (final platform in platforms) {
      if (featured.length >= 3) break;
      if (featured.any((entry) => entry.id == platform.id)) continue;
      if (accountStored(snapshots[platform.id]!)) featured.add(platform);
    }

    return SettingsGroup(
      key: const ValueKey('platform-accounts-summary-card'),
      first: true,
      title: i18n('account_title'),
      children: [
        SettingsLinkRow(
          key: const ValueKey('platform-accounts-summary-row'),
          icon: AppIcons.platformAccounts,
          title: i18n('account_title'),
          subtitle: i18n('account_intro'),
          subtitleMaxLines: 2,
          valueWidget: AccountStatusBadge(label: summaryText, color: summaryColor),
          onTap: _openAll,
        ),
        for (final platform in featured) _featuredRow(context, platform, snapshots[platform.id]!, now),
      ],
    );
  }

  Widget _featuredRow(BuildContext context, AccountPlatform platform, AccountSnapshot snapshot, DateTime now) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = accountStatus(platform, snapshot, now: now);
    final stored = accountStored(snapshot);
    final multiBili = platform.id == SiteIds.bilibili && (stored || _actions.bilibiliAccounts.isNotEmpty);
    final (String badgeLabel, Color badgeColor) = switch (status.tone) {
      AccountTone.ok => (
        multiBili
            ? '${i18n('account_multi_badge')} · ${i18n('account_badge_signed_in')}'
            : i18n('account_badge_signed_in'),
        LiveSemanticColors.success(theme.brightness),
      ),
      AccountTone.warning => (i18n('account_status_saved'), LiveSemanticColors.warning(theme.brightness)),
      AccountTone.error => (i18n('account_badge_expired'), colors.error),
      AccountTone.idle || AccountTone.busy => (
        multiBili ? i18n('account_multi_badge') : i18n('account_status_none'),
        colors.onSurfaceVariant,
      ),
    };
    return SettingsLinkRow(
      key: ValueKey('platform-accounts-summary-${platform.id}'),
      leading: PlatformLogo(platform.id, size: 22),
      title: platform.name,
      subtitle: status.text,
      subtitleColor: accountToneColor(theme, status.tone),
      subtitleMaxLines: 1,
      valueWidget: AccountStatusBadge(label: badgeLabel, color: badgeColor),
      onTap: () => _openPlatform(platform),
    );
  }
}

/// Compact live login status pill (`已登录 X/Y`) for the 4×12 Settings overview
/// row and the AccountListView header; updates reactively on cookie changes.
class PlatformAccountsStatusPill extends ConsumerStatefulWidget {
  /// Creates the reactive status pill.
  const new({super.key});

  @override
  ConsumerState<PlatformAccountsStatusPill> createState() => _PlatformAccountsStatusPillState();
}

class _PlatformAccountsStatusPillState extends ConsumerState<PlatformAccountsStatusPill> {
  late final AccountActions _actions = ref.read(accountActionsProvider);
  StreamSubscription<String>? _changes;

  @override
  void initState() {
    super.initState();
    _changes = _actions.store.secrets.cookieChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final platforms = activeAccountPlatforms;
    final signed = platforms.where((p) => accountStored(_actions.snapshot(p.id))).length;
    final total = platforms.length;
    final label = i18n('account_summary_signed_count', args: {'signed': '$signed', 'total': '$total'});
    final color = signed > 0 ? LiveSemanticColors.success(theme.brightness) : theme.colorScheme.onSurfaceVariant;
    return AccountStatusBadge(key: const ValueKey('platform-accounts-status-pill'), label: label, color: color);
  }
}
