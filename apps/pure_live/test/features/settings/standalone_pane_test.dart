import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/app_log.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/about/about_page.dart';
import 'package:pure_live/features/account/account_page.dart';
import 'package:pure_live/features/backup/backup_page.dart';
import 'package:pure_live/features/backup/log_page.dart';
import 'package:pure_live/features/iptv/iptv_data.dart';
import 'package:pure_live/features/iptv/iptv_page.dart';
import 'package:pure_live/features/live_play/local_interaction/local_interaction_settings_page.dart';
import 'package:pure_live/features/record_settings/record_settings_page.dart';
import 'package:pure_live/features/remote_receiver/playback_remote_page.dart';
import 'package:pure_live/features/settings/settings_model.dart';
import 'package:pure_live/features/settings/settings_page.dart';
import 'package:pure_live/features/web_dav/web_dav_page.dart';

import 'settings_harness.dart';

void main() {
  testWidgets('Wave 3: D4 recording and route-backed pages stay inside the centered 820px right SettingsPane', (
    tester,
  ) async {
    await withPlatform(TargetPlatform.windows, () async {
      final directory = (await tester.runAsync(() => Directory.systemTemp.createTemp('purelive516-pane-')))!;
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });
      final h = await pumpSettings(
        tester,
        width: 1400,
        height: 1400,
        overrides: [
          backupDefaultFolderProvider.overrideWithValue(() async => directory),
          iptvImporterProvider.overrideWithValue(null),
          recordingProvider.overrideWithValue(null),
        ],
      );

      // D4 Recording opens directly inside the right pane.
      await tapSettings(tester, settingsDomain(SettingsDomain.recording));
      expect(h.opened, isEmpty);
      expect(find.byType(RecordSettingsPage), findsOneWidget);
      expect(tester.getTopLeft(find.byType(RecordSettingsPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));

      // D2 Sources -> IPTV & Accounts stay inside the right pane.
      await tapSettings(tester, settingsDomain(SettingsDomain.sources));
      await tapSettings(tester, settingsRow('iptv_sources_link'));
      expect(h.opened, isEmpty);
      expect(find.byType(IptvPage), findsOneWidget);
      expect(tester.getTopLeft(find.byType(IptvPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));
      await tester.binding.handlePopRoute();
      await settleSettings(tester);

      await tapSettings(tester, find.byKey(const ValueKey('platform-accounts-summary-row')));
      expect(h.opened, isEmpty);
      expect(find.byType(AccountPage), findsOneWidget);
      expect(tester.getTopLeft(find.byType(AccountPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));

      // D5 Connect -> WebDAV & PlaybackRemote stay inside the right pane.
      await tapSettings(tester, settingsDomain(SettingsDomain.connect));
      await tapSettings(tester, find.byKey(const ValueKey('settings-connect-playback-remote')));
      expect(h.opened, isEmpty);
      expect(find.byType(PlaybackRemotePage), findsOneWidget);
      final remoteRow = find.byKey(const ValueKey('remote-control-enable'));
      expect(tester.getRect(remoteRow).width, lessThanOrEqualTo(readableContentMaxWidth));
      await tester.binding.handlePopRoute();
      await settleSettings(tester);

      await tester.tap(find.byKey(const ValueKey('settings-connect-webdav')));
      await settleSettingsFiles(tester);
      expect(h.opened, isEmpty);
      expect(find.byType(WebDavPage), findsOneWidget);
      expect(tester.getTopLeft(find.byType(WebDavPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));

      // D6 General -> Backup, About, LocalInteraction & Diagnostics Logs stay inside the centered right pane.
      await tapSettings(tester, settingsDomain(SettingsDomain.general));
      await tester.ensureVisible(settingsRow('local_backup_entry'));
      await tester.pumpAndSettle();
      await tester.tap(settingsRow('local_backup_entry'));
      await settleSettingsFiles(tester);
      expect(h.opened, isEmpty);
      expect(find.byType(BackupPage), findsOneWidget);
      final backupGroup = find.descendant(of: find.byType(BackupPage), matching: find.byType(SettingsGroup)).first;
      expect(tester.getRect(backupGroup).width, readableContentMaxWidth);
      final appBar = find.descendant(of: find.byType(BackupPage), matching: find.byType(AppBar)).first;
      expect(
        tester.widget<Text>(find.descendant(of: appBar, matching: find.byType(Text)).first).style?.fontSize,
        18,
        reason: 'canonical 18px AppBar heading across all embedded pages',
      );
      await tester.binding.handlePopRoute();
      await settleSettings(tester);

      await tapSettings(tester, settingsRow('about_entry'));
      expect(h.opened, isEmpty);
      expect(find.byType(AboutPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleSettings(tester);

      await expandSettingsAdvanced(tester, 'settings-advanced-general');
      await tapSettings(tester, settingsRow('local_interaction_entry'));
      expect(h.opened, isEmpty);
      expect(find.byType(LocalInteractionSettingsPage), findsOneWidget);
      final localCard = find
          .descendant(of: find.byType(LocalInteractionSettingsPage), matching: find.byType(SettingsGroup))
          .first;
      expect(tester.getRect(localCard).width, readableContentMaxWidth);
    });
  });

  testWidgets('issue56: an embedded LogPage survives resize and its back button returns to the narrow overview', (
    tester,
  ) async {
    await withPlatform(TargetPlatform.windows, () async {
      final h = await pumpSettings(tester, width: 1280, height: 1400, arguments: 'log');
      expect(h.opened, isEmpty);
      expect(find.byType(LogPage), findsOneWidget);
      expect(tester.getTopLeft(find.byType(LogPage)).dx, greaterThanOrEqualTo(settingsOverviewWidth));

      await tester.tap(find.descendant(of: find.byKey(const ValueKey('log-filter')), matching: find.text('警告')));
      await tester.pump();
      tester.view.physicalSize = const Size(600, 1000);
      await settleSettings(tester);
      expect(find.byType(LogPage), findsOneWidget);
      expect(tester.widget<SegmentedButton<LogLevel>>(find.byKey(const ValueKey('log-filter'))).selected, {
        LogLevel.warning,
      });
      expect(find.byKey(const ValueKey('settings-overview')), findsNothing);

      tester.view.physicalSize = const Size(1280, 1400);
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
      expect(tester.widget<SegmentedButton<LogLevel>>(find.byKey(const ValueKey('log-filter'))).selected, {
        LogLevel.warning,
      });

      tester.view.physicalSize = const Size(600, 1000);
      await settleSettings(tester);
      await tester.tap(find.byType(BackButton));
      await settleSettings(tester);
      // Returns to D6 General; one more back returns to the 6-domain overview.
      expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settleSettings(tester);
      expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
      expect(find.byType(LogPage), findsNothing);
    });
  });

  testWidgets('issue56: narrow Backup & Log deep links use the immediate content stack and pop to overview', (
    tester,
  ) async {
    final h = await pumpSettings(tester);
    await tapSettings(tester, settingsDomain(SettingsDomain.general));
    await expandSettingsAdvanced(tester, 'settings-advanced-general');
    await tapSettings(tester, settingsRow('local_interaction_entry'));
    expect(h.opened, isEmpty);
    expect(find.byType(LocalInteractionSettingsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleSettings(tester);
    expect(find.byKey(const ValueKey('settings-page-general')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleSettings(tester);
    expect(find.byKey(const ValueKey('settings-overview')), findsOneWidget);
  });
}
