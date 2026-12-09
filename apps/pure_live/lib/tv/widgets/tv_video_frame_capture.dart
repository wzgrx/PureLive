import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/player/video_frame_export.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';

/// Page-owned capture/save ownership survives controls being hidden and reopened.
final class TvVideoFrameCaptureAction extends ChangeNotifier {
  final _export = VideoFrameExportAction();
  bool _busy = false;
  bool _disposed = false;

  /// The one explicit user command still owns capture or the native save dialog.
  bool get busy => _busy;

  /// Reuses original-frame PNG export, with both owner and native-input fences.
  Future<VideoFrameExportResult> run({
    required PlaybackSession session,
    required VideoFrameSaver save,
    required bool Function() current,
  }) async {
    if (_busy) return const VideoFrameExportResult(VideoFrameExportStatus.busy);
    if (_disposed || !current()) return const VideoFrameExportResult(VideoFrameExportStatus.cancelled);
    final input = session.inputGeneration;
    bool owned() => !_disposed && current() && session.inputGeneration == input;
    _busy = true;
    notifyListeners();
    try {
      final result = await _export.run(session: session, save: save, current: owned);
      return owned() ? result : const VideoFrameExportResult(VideoFrameExportStatus.cancelled);
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The same native-frame action in both TV player control bars.
class TvVideoFrameCaptureButton extends StatelessWidget {
  /// No UI capture or picker implementation lives in this button.
  const new({
    required this.action,
    required this.session,
    required this.onCapture,
    this.ready = true,
    this.small = false,
    this.focusNode,
    this.onFocusChange,
    this.buttonKey,
    super.key,
  });

  /// Page-owned single-flight command.
  final TvVideoFrameCaptureAction action;

  /// The current native playback owner.
  final PlaybackSession session;

  /// Executes the page's current-source action.
  final VoidCallback onCapture;

  /// False while the page is changing/loading a source.
  final bool ready;

  /// Matches the independent video's compact secondary controls.
  final bool small;

  /// Keeps a stable remote focus target.
  final FocusNode? focusNode;

  /// Lets the page renew its ordinary controls timeout.
  final ValueChanged<bool>? onFocusChange;

  /// Stable key on the actual TV button, not a duplicate wrapper key.
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: action,
    builder: (context, _) {
      final busy = action.busy;
      final enabled = ready && session.canCaptureVideoFrame && !busy;
      final scale = TvScale.of(context);
      return Semantics(
        button: true,
        enabled: enabled,
        liveRegion: busy,
        value: busy
            ? i18n('video_frame_capture_busy')
            : enabled
            ? null
            : i18n('video_frame_capture_unavailable'),
        child: Tooltip(
          message: i18n('video_frame_capture_hint'),
          child: TvButton(
            key: buttonKey,
            focusNode: focusNode,
            small: small,
            onFocusChange: onFocusChange,
            icon: busy ? null : AppIcons.captureVideoFrame,
            leading: busy
                ? SizedBox.square(
                    dimension: scale.px(20),
                    child: CircularProgressIndicator(strokeWidth: scale.px(2), color: TvTheme.of(context).text),
                  )
                : null,
            label: i18n(busy ? 'video_frame_capture_busy' : 'video_frame_capture'),
            onTap: enabled ? onCapture : null,
          ),
        ),
      );
    },
  );
}

/// Only a still-current page calls this; cancellation and busy are silent.
void showTvVideoFrameExportResult(VideoFrameExportResult result) {
  switch (result.status) {
    case VideoFrameExportStatus.saved:
      AppNavigator.toast(i18n('video_frame_saved', args: {'path': result.destination!.toString()}));
    case VideoFrameExportStatus.unavailable:
      AppNavigator.toast(i18n('video_frame_capture_unavailable'));
    case VideoFrameExportStatus.failed:
      AppNavigator.toast(i18n('video_frame_capture_failed'));
    case VideoFrameExportStatus.cancelled || VideoFrameExportStatus.busy:
      break;
  }
}

/// Native dialog closure may leave the page scope focused; keep deliberate
/// navigation to another control intact instead of stealing its focus.
void restoreTvVideoFrameFocus(FocusNode capture, FocusNode surface) {
  final primary = FocusManager.instance.primaryFocus;
  if (capture.context != null && (primary == null || primary == surface || primary is FocusScopeNode)) {
    capture.requestFocus();
  }
}
