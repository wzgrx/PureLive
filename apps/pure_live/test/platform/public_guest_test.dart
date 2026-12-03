import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/platform/public_guest.dart';
import 'package:pure_live/platform/xiaohongshu_guest.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

import '../support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('public guest native budget and failures keep the selected platform namespace', () async {
    const channel = MethodChannel('pure_live/xiaohongshu_guest');
    final calls = <MethodCall>[];
    var refused = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'cancel') return null;
        if (refused) throw PlatformException(code: 'timeout', details: {'stage': 'script'});
        return jsonEncode({'ok': true, 'value': 'public-result'});
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final browser = InAppXiaohongshuGuestBrowser(
      site: 'kuaishou',
      capture: 'void 0;',
      requestTimeout: const Duration(seconds: 60),
    );
    final page = Uri.parse('https://www.kuaishou.com/brilliant');
    expect(await browser.androidRequest(page, 'return null;', null), 'public-result');
    final args = calls.first.arguments as Map;
    expect(args['timeoutMillis'], 60000);
    expect(args['capture'], 'void 0;');
    expect((calls.last.arguments as Map)['id'], args['id']);
    refused = true;
    await expectLater(
      browser.androidRequest(page, 'return null;', null),
      throwsA(
        isA<TransportFailure>()
            .having((e) => e.site, 'platform', 'kuaishou')
            .having((e) => e.reason, 'reason', TransportReason.timeout),
      ),
    );
  });

  test('missing optional Linux runtime has a safe actionable capability message', () async {
    const channel = MethodChannel('pure_live/xiaohongshu_guest');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cancel') return null;
        throw PlatformException(
          code: 'unsupported',
          message: 'synthetic-private-detail',
          details: {'backend': 'webkitgtk'},
        );
      });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Object? failure;
    try {
      await InAppXiaohongshuGuestBrowser(site: 'kuaishou')
          .androidRequest(Uri.parse('https://www.kuaishou.com/brilliant'), 'return 1;', null);
    } on Object catch (error) {
      failure = error;
    }
    expect(
      failure,
      isA<ApiChanged>().having((e) => e.code, 'capability', ApiFailureCode.publicBrowserRuntimeUnavailable),
    );
    await loadStrings();
    expect(describeLoadError(failure), contains('WebKitGTK'));
    expect(describeLoadError(failure), isNot(contains('synthetic-private-detail')));
  });

  test('official guest entries exclude accounts, foreign origins, ports and duplicate page tokens', () {
    final valid = {
      'tiktok': [
        'https://www.tiktok.com/explore',
        'https://www.tiktok.com/live',
        'https://www.tiktok.com/live/category/gaming',
        'https://www.tiktok.com/@creator/live',
      ],
      'douyin': ['https://www.douyin.com/jingxuan', 'https://www.douyin.com/video/1234567890123456789'],
      'kuaishou': ['https://www.kuaishou.com/brilliant', 'https://www.kuaishou.com/short-video/public123'],
      'xiaohongshu': [
        'https://www.xiaohongshu.com/livelist',
        'https://www.xiaohongshu.com/explore/1234567890abcdef12345678?xsec_token=public-qa&xsec_source=pc_feed',
      ],
    };
    for (final e in valid.entries) {
      for (final value in e.value) {
        expect(publicGuestPageAllowed(e.key, Uri.parse(value)), isTrue, reason: value);
      }
      final origin = Uri.parse(e.value.first);
      for (final invalid in [
        origin.replace(scheme: 'http'),
        origin.replace(port: 8443),
        origin.replace(userInfo: 'somebody'),
        origin.replace(fragment: 'fragment'),
        origin.replace(host: 'evil.example'),
        origin.replace(path: '/login'),
        origin.replace(path: '/account'),
        origin.replace(query: 'redirect=https://evil.example'),
      ]) {
        expect(publicGuestPageAllowed(e.key, invalid), isFalse);
      }
    }
    expect(
      publicGuestPageAllowed(
        'xiaohongshu',
        Uri.parse('https://www.xiaohongshu.com/explore?xsec_token=one&xsec_token=two'),
      ),
      isFalse,
    );
    expect(publicGuestPageAllowed('douyin', Uri.parse('https://www.kuaishou.com/brilliant')), isFalse);
    for (final path in [
      '/explore/account',
      '/explore/',
      '/explore?categoryType=104',
      '/@creator/video/1234567890123456789',
      '/api/explore/item_list/',
    ]) {
      expect(publicGuestPageAllowed('tiktok', Uri.parse('https://www.tiktok.com$path')), isFalse, reason: path);
    }
  });
}
