import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/shared/rooms/share_code.dart';

/// A text input's intent, recognized locally before any platform request.
enum TextInputKind {
  /// Ordinary words retain the search page's behavior.
  keyword,

  /// A validated PureLive room code.
  roomCode,

  /// A room link understood by a registered adapter.
  liveLink,

  /// A removed platform, reported without searching its address.
  retired,

  /// A directly playable media location.
  media,

  /// A channel-list location, with an explicit import action.
  playlist,

  /// A programme-guide location, with an explicit import action.
  guide,

  /// An unknown web address whose action must be chosen explicitly.
  web,

  /// A malformed or unsafe explicit location.
  unsupported,
}

/// The result of the application-level resource action.
enum TextResourceResult {
  /// Dispatches media through the owning input's cancellation/error fence.
  play,

  /// A destination was dispatched.
  opened,

  /// Data was imported.
  imported,

  /// The user chose ordinary text search explicitly.
  keyword,

  /// The user or owning page cancelled.
  cancelled,

  /// The action failed without changing the input's meaning.
  failed,
}

/// A locally classified text, preserving the spelling of signed URLs.
@immutable
final class TextInputIntent {
  /// Creates an immutable intent.
  const new(this.kind, this.text, {this.room, this.location});

  /// What to do with the text.
  final TextInputKind kind;

  /// Original trimmed text.
  final String text;

  /// The room supplied by a validated share code.
  final LiveRoom? room;

  /// Original resource location, never a reconstructed signed query.
  final String? location;
}

/// Shared explicit search/TV/clipboard action semantics without feature imports.
/// Consumed links never become keyword history or federated requests on failure.
final class TextInputIntake extends ChangeNotifier {
  /// Creates the handler from application-owned actions.
  new({
    required this.links,
    required this.openRoom,
    required this.notify,
    this.resource,
    this.timeout = const Duration(seconds: 12),
  });

  /// Registered room-link resolver.
  final LinkParser links;

  /// Dispatches a room; its future may finish only when the room closes.
  final Future<void> Function(LiveRoom room) openRoom;

  /// Receives translation keys, never private pasted text.
  final ValueChanged<String> notify;

  /// Application composition supplies imports and explicit unknown-link choices.
  final Future<TextResourceResult> Function(TextInputIntent intent, CancelToken cancel)? resource;

  /// Maximum room-link resolution time.
  final Duration timeout;

  static const _mediaSchemes = {'rtmp', 'rtmps', 'rtsp', 'rtsps', 'rtp', 'udp', 'srt'};
  static const _mediaExtensions = {'.mp4', '.mkv', '.webm', '.flv', '.ts', '.mov', '.m4v', '.mp3', '.aac', '.m4a'};
  CancelToken? _cancel;
  String? _activeText;
  int _epoch = 0;
  bool _busy = false;
  bool _disposed = false;

  /// Whether an input action is running.
  bool get isBusy => _busy;

  /// Recognizes without network requests or clipboard reads.
  TextInputIntent classify(String value) => classifyTextInput(links, value);

  /// Whether submitting the text is an intake action instead of a search.
  bool recognizes(String value) => classify(value).kind != TextInputKind.keyword;

  /// Cancels parsing, prompts and uncommitted resource work after an edit.
  void cancel() {
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    if (_busy) {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Returns false only for ordinary words or an explicit search-as-text choice.
  Future<bool> submit(String value) async {
    final intent = classify(value);
    if (intent.kind == TextInputKind.keyword) return false;
    if (_disposed) return true;
    if (_busy && _activeText == intent.text) return true;
    this.cancel();
    final epoch = _epoch;
    final cancel = _cancel = CancelToken();
    _activeText = intent.text;
    _busy = true;
    notifyListeners();
    bool active() => !_disposed && epoch == _epoch && !cancel.isCancelled;
    void dispatch(LiveRoom room, {String failure = 'search_link_not_found'}) {
      if (!active()) return;
      unawaited(
        Future<void>.sync(() => openRoom(room)).catchError((Object _) {
          if (active()) notify(failure);
        }),
      );
    }

    try {
      switch (intent.kind) {
        case TextInputKind.roomCode:
          final room = intent.room!;
          if (SiteIds.isSupported(room.platform)) {
            dispatch(room);
          } else {
            notify('platform_retired');
          }
        case TextInputKind.liveLink:
          final link = await links.parse(intent.text, cancel: cancel, timeout: timeout);
          if (!active()) return true;
          if (link == null || link.roomId.trim().isEmpty) {
            notify('search_link_not_found');
          } else {
            dispatch(LiveRoom(platform: link.platform, roomId: link.roomId));
          }
        case TextInputKind.media:
          final location = intent.location!;
          dispatch(
            LiveRoom(platform: SiteIds.iptv, roomId: location, link: location, title: Uri.parse(location).host),
            failure: 'input_link_failed',
          );
        case TextInputKind.playlist || TextInputKind.guide || TextInputKind.web:
          final action = resource;
          if (action == null) {
            notify('input_link_unsupported');
            return true;
          }
          final result = await Future.any<TextResourceResult>([
            action(intent, cancel),
            cancel.whenCancelled.then((_) => TextResourceResult.cancelled),
          ]);
          if (!active()) return true;
          if (intent.location case final location? when result == TextResourceResult.play) {
            dispatch(
              LiveRoom(platform: SiteIds.iptv, roomId: location, link: location, title: Uri.parse(location).host),
              failure: 'input_link_failed',
            );
          }
          if (result == TextResourceResult.keyword) return false;
          if (result == TextResourceResult.imported) notify('input_link_imported');
          if (result == TextResourceResult.failed) notify('input_link_failed');
        case TextInputKind.retired:
          notify('platform_retired');
        case TextInputKind.unsupported:
          notify('input_link_unsupported');
        case TextInputKind.keyword:
          return false;
      }
      return true;
    } on Object {
      if (active()) notify('input_link_failed');
      return true;
    } finally {
      if (epoch == _epoch && !_disposed) {
        _busy = false;
        _cancel = null;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

/// Pure classification shared by navigation and preview-only input surfaces.
TextInputIntent classifyTextInput(LinkParser links, String value) {
  try {
    return _classifyTextInput(links, value.trim(), 0);
  } on FormatException {
    return TextInputIntent(TextInputKind.unsupported, value.trim());
  }
}

TextInputIntent _classifyTextInput(LinkParser links, String text, int depth) {
  if (text.isEmpty) return TextInputIntent(TextInputKind.keyword, text);
  if (text.length > 8192) return TextInputIntent(TextInputKind.unsupported, text);
  final room = decodeRoomShareCode(text);
  if (room != null) return TextInputIntent(TextInputKind.roomCode, text, room: room);
  final own = Uri.tryParse(text);
  if (own != null && {'purelive', 'purelive-share', 'mystyle'}.contains(own.scheme.toLowerCase())) {
    final nested = own.queryParameters['text'];
    if (depth < 2 && nested != null) return _classifyTextInput(links, nested.trim(), depth + 1);
    return TextInputIntent(TextInputKind.unsupported, text);
  }
  if (SiteIds.isRetiredLink(text)) return TextInputIntent(TextInputKind.retired, text);
  final urls = LinkParser.sharedHttpUrls(text);
  final location = urls.firstOrNull;
  if (location != null) {
    final uri = Uri.tryParse(location)!;
    final path = uri.path.toLowerCase();
    if (['.m3u', '.m3u8', '.txt'].any(path.endsWith)) {
      return TextInputIntent(TextInputKind.playlist, text, location: location);
    }
    if (['.xml', '.gz', '.json'].any(path.endsWith)) {
      return TextInputIntent(TextInputKind.guide, text, location: location);
    }
    if (links.containsSupportedLink(text)) return TextInputIntent(TextInputKind.liveLink, text);
    if (TextInputIntake._mediaExtensions.any(path.endsWith)) {
      return TextInputIntent(TextInputKind.media, text, location: location);
    }
    return TextInputIntent(TextInputKind.web, text, location: location);
  }
  if (links.containsSupportedLink(text)) return TextInputIntent(TextInputKind.liveLink, text);
  if (own != null &&
      TextInputIntake._mediaSchemes.contains(own.scheme.toLowerCase()) &&
      own.host.isNotEmpty &&
      own.userInfo.isEmpty) {
    return TextInputIntent(TextInputKind.media, text, location: text);
  }
  if (RegExp('^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(text) || text.contains('://')) {
    return TextInputIntent(TextInputKind.unsupported, text);
  }
  return TextInputIntent(TextInputKind.keyword, text);
}

/// Resolves only a room identity without navigation, imports or clipboard reads.
/// Pickers can preview it and obtain confirmation before mutating local data.
Future<LiveRoom?> resolveRoomText(
  LinkParser links,
  String value, {
  CancelToken? cancel,
  Duration timeout = const Duration(seconds: 12),
}) async {
  if (cancel?.isCancelled ?? false) return null;
  final intent = classifyTextInput(links, value);
  if (intent.kind == TextInputKind.roomCode) {
    final room = intent.room!;
    return SiteIds.isSupported(room.platform) ? room : null;
  }
  if (intent.kind != TextInputKind.liveLink) return null;
  final link = await links.parse(intent.text, cancel: cancel, timeout: timeout);
  return link == null || (cancel?.isCancelled ?? false) ? null : LiveRoom(platform: link.platform, roomId: link.roomId);
}
