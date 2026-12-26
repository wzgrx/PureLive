import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/providers/companion_client.dart';
import 'package:live_translate/src/providers/deepl_translator.dart';
import 'package:live_translate/src/providers/openai_compatible_speech.dart';
import 'package:live_translate/src/providers/openai_compatible_translator.dart';

/// Descriptor of a registered text or speech translation provider.
final class RegisteredProviderInfo {
  /// Creates a registered provider descriptor.
  const new({
    required this.id,
    required this.displayName,
    required this.mode,
    required this.isSpeech,
    required this.isText,
  });

  /// Provider identifier.
  final String id;

  /// Human-readable display name.
  final String displayName;

  /// Inference placement mode.
  final TranslationMode mode;

  /// Whether this entry supports speech recognition / translation.
  final bool isSpeech;

  /// Whether this entry supports text translation.
  final bool isText;
}

/// Capability-driven translation provider registry.
///
/// Enforces zero ONNX/model dependency in `PureLive Standard`, non-intrusive
/// offline registration in `PureLive AI`, and `(TranslationMode, String id)` isolation.
final class TranslationProviderRegistry {
  /// Creates a registry for [buildFlavor].
  new({this.buildFlavor = TranslationBuildFlavor.standard});

  /// Active build flavor (`standard` rejects all `localOffline` registrations).
  final TranslationBuildFlavor buildFlavor;
  final Map<(TranslationMode, String), TextTranslator> _textTranslators = {};
  final Map<(TranslationMode, String), SpeechProvider> _speechProviders = {};

  /// Whether this build flavor supports registering and resolving offline backends.
  bool get supportsLocalOffline => buildFlavor == TranslationBuildFlavor.pureLiveAi;

  static bool _isNetworkBackedText(TextTranslator translator) =>
      translator is OpenAiCompatibleTextTranslator || translator is DeepLTextTranslator;

  static bool _isNetworkBackedSpeech(SpeechProvider provider) =>
      provider is OpenAiCompatibleSpeechProvider || provider is CompanionTranslationClient;

  /// Registers a text [translator].
  void registerTextTranslator(TextTranslator translator) {
    if (translator.mode == TranslationMode.localOffline) {
      if (_isNetworkBackedText(translator)) {
        throw ArgumentError.value(
          translator,
          'translator',
          'Network-backed text translators cannot register under localOffline',
        );
      }
      if (!supportsLocalOffline) {
        throw StateError('PureLive Standard does not permit localOffline text translators');
      }
    }
    _textTranslators[(translator.mode, translator.id)] = translator;
  }

  /// Registers a speech [provider].
  void registerSpeechProvider(SpeechProvider provider) {
    if (provider.mode == TranslationMode.localOffline) {
      if (_isNetworkBackedSpeech(provider)) {
        throw ArgumentError.value(
          provider,
          'provider',
          'Network-backed speech providers cannot register under localOffline',
        );
      }
      if (!supportsLocalOffline) {
        throw StateError('PureLive Standard does not permit localOffline speech providers');
      }
    }
    _speechProviders[(provider.mode, provider.id)] = provider;
  }

  /// Non-intrusive plug-in entry point exclusively for `PureLive AI` builds.
  void registerOfflineBackend({SpeechProvider? speech, TextTranslator? text}) {
    if (!supportsLocalOffline) {
      throw StateError('Cannot register offline AI backend in PureLive Standard build');
    }
    if (speech != null && (speech.mode != TranslationMode.localOffline || _isNetworkBackedSpeech(speech))) {
      throw ArgumentError.value(
        speech.mode,
        'speech.mode',
        'Offline speech backend must be a genuine localOffline implementation',
      );
    }
    if (text != null && (text.mode != TranslationMode.localOffline || _isNetworkBackedText(text))) {
      throw ArgumentError.value(
        text.mode,
        'text.mode',
        'Offline text backend must be a genuine localOffline implementation',
      );
    }
    if (speech != null) _speechProviders[(TranslationMode.localOffline, speech.id)] = speech;
    if (text != null) _textTranslators[(TranslationMode.localOffline, text.id)] = text;
  }

  /// Unregisters provider [id] from [mode], or from all modes when null.
  void unregister(String id, {TranslationMode? mode}) {
    if (mode != null) {
      _textTranslators.remove((mode, id));
      _speechProviders.remove((mode, id));
      return;
    }
    for (final m in TranslationMode.values) {
      _textTranslators.remove((m, id));
      _speechProviders.remove((m, id));
    }
  }

  /// Resolves a text translator for [mode], preferring [preferredId] when registered.
  TextTranslator? resolveTextTranslator({required TranslationMode mode, String? preferredId}) {
    if (mode == TranslationMode.localOffline && !supportsLocalOffline) return null;
    if (preferredId != null && preferredId.isNotEmpty) {
      final exact = _textTranslators[(mode, preferredId)];
      if (exact != null) return exact;
    }
    for (final entry in _textTranslators.entries) {
      if (entry.key.$1 == mode) return entry.value;
    }
    return null;
  }

  /// Resolves a speech provider for [mode], preferring [preferredId] when registered.
  SpeechProvider? resolveSpeechProvider({required TranslationMode mode, String? preferredId}) {
    if (mode == TranslationMode.localOffline && !supportsLocalOffline) return null;
    if (preferredId != null && preferredId.isNotEmpty) {
      final exact = _speechProviders[(mode, preferredId)];
      if (exact != null) return exact;
    }
    for (final entry in _speechProviders.entries) {
      if (entry.key.$1 == mode) return entry.value;
    }
    return null;
  }

  /// Lists registered providers optionally filtered by [mode].
  List<RegisteredProviderInfo> listAvailable({TranslationMode? mode}) {
    final keys = <(TranslationMode, String)>{..._textTranslators.keys, ..._speechProviders.keys};
    final out = <RegisteredProviderInfo>[];
    for (final key in keys) {
      final (itemMode, id) = key;
      if (mode != null && itemMode != mode) continue;
      if (itemMode == TranslationMode.localOffline && !supportsLocalOffline) continue;
      final t = _textTranslators[key];
      final s = _speechProviders[key];
      out.add(
        RegisteredProviderInfo(
          id: id,
          displayName: t?.displayName ?? s!.displayName,
          mode: itemMode,
          isSpeech: s != null,
          isText: t != null,
        ),
      );
    }
    return List.unmodifiable(out);
  }
}
