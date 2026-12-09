import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';

import '../support.dart';

void main() {
  group('tvEngineConfig native SurfaceView policy', () {
    late LiveStore store;

    setUp(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      store = await LiveStore.memory(cipher: FakeCipher());
    });

    tearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      await store.close();
    });

    test('upgrade defaults keep the existing texture path', () {
      expect(store.settings.get(Settings.tvNativeSurfaceView), isFalse);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);
      expect(tvEngineConfig(store.settings).useAndroidSurfaceView, isFalse);
    });

    test('enables native SurfaceView only after explicit Android TV opt-in', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, true);
      final config = tvEngineConfig(store.settings, television: true);
      expect(config.useAndroidSurfaceView, isTrue);
      expect(config.videoOutput, 'mediacodec_embed');
      expect(config.preferredHardwareDecoder, 'mediacodec');
    });

    test('disables native SurfaceView on non-TV devices or when disallowed', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, true);
      expect(tvEngineConfig(store.settings).useAndroidSurfaceView, isFalse);
      expect(
        tvEngineConfig(store.settings, allowNativeSurfaceView: false, television: true).useAndroidSurfaceView,
        isFalse,
      );
    });

    test('falls back when tvNativeSurfaceView, hardware decode, mirror or custom vo conflicts', () async {
      await store.settings.set(Settings.tvNativeSurfaceView, false);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.tvNativeSurfaceView, true);
      await store.settings.set(Settings.videoMirror, true);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.videoMirror, false);
      await store.settings.set(Settings.enableCodec, false);
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.enableCodec, true);
      await store.settings.set(Settings.customPlayerOutput, true);
      await store.settings.set(Settings.videoOutputDriver, 'gpu');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);

      await store.settings.set(Settings.videoOutputDriver, 'mediacodec_embed');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isTrue);
      await store.settings.set(Settings.videoHardwareDecoder, 'no');
      expect(tvEngineConfig(store.settings, television: true).useAndroidSurfaceView, isFalse);
    });
  });
}
