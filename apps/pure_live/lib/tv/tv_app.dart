import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/tv/phone/tv_phone_dialogs.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/wallpaper/tv_wallpaper_layer.dart';

/// Escape goes back one level on the TV interface (a keyboard on a box or a
/// computer); the remote's Back arrives as the system's back.
class TvBackIntent extends Intent {
  /// Creates the intent; [hardwareBack] marks Android remote `goBack`/`browserBack`.
  const new({this.hardwareBack = false});

  /// Whether triggered by a hardware/remote Back key rather than keyboard Escape.
  final bool hardwareBack;
}

/// What the whole TV interface sits in (below the app's theme, above the
/// navigator), the counterpart of pure_live_TV's app shell:
///
/// - directional navigation ([NavigationMode.directional]: disabled controls
///   stay reachable, sliders move only once selected);
/// - unified 960×540 logical TV coordinate grid via [TvScale] (14dp text floor,
///   no 720p double-scaling);
/// - the TV palette: the phone's dark colour roles from the app theme
///   ([TvTheme], docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件 c4; the app shows its dark theme on
///   the TV), whether focused items grow (`tvFocusZoom`), and the toast in
///   the TV's sizes (16, corners of 12, U.15a's toast);
/// - Escape as Back;
/// - a web address opened anywhere shows its code for a phone (most
///   televisions have no browser, A17.9 c14, c18).
class TvAppFrame extends ConsumerStatefulWidget {
  /// Wraps [child].
  const new({required this.child, super.key});

  /// The navigator.
  final Widget child;

  @override
  ConsumerState<TvAppFrame> createState() => _TvAppFrameState();
}

class _TvAppFrameState extends ConsumerState<TvAppFrame> {
  // What opened addresses before (the phone's browser), kept to put back.
  late final Future<bool> Function(Uri uri) _openExternal;

  @override
  void initState() {
    super.initState();
    _openExternal = AppNavigator.openExternal;
    AppNavigator.openExternal = _showLink;
  }

  @override
  void dispose() {
    AppNavigator.openExternal = _openExternal;
    super.dispose();
  }

  Future<bool> _showLink(Uri uri) async {
    final context = AppNavigator.navigatorContext;
    if (context == null || !context.mounted) return await _openExternal(uri);
    await showTvLink(context, title: uri.host, url: uri.toString());
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final media = MediaQuery.of(context);
    final theme = Theme.of(context);
    final palette = TvPalette.of(theme.colorScheme);
    final framed = MediaQuery(
      data: media.copyWith(navigationMode: NavigationMode.directional),
      child: Builder(
        builder: (context) {
          final scale = TvScale.of(context);
          final iconTarget = scale.px(48);
          ButtonStyle focusRing(ButtonStyle? original) => (original ?? const ButtonStyle()).copyWith(
            side: WidgetStateBorderSide.resolveWith((states) {
              if (states.contains(WidgetState.focused) && !states.contains(WidgetState.disabled)) {
                return const BorderSide(color: TvColors.focusRing, width: 2.5);
              }
              return original?.side?.resolve(states);
            }),
          );
          final baseIconStyle = iconTarget < kMinInteractiveDimension
              ? (theme.iconButtonTheme.style ?? const ButtonStyle()).copyWith(
                  minimumSize: WidgetStatePropertyAll(Size.square(iconTarget)),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                )
              : theme.iconButtonTheme.style;
          return Theme(
            data: theme.copyWith(
              colorScheme: palette.scheme,
              filledButtonTheme: FilledButtonThemeData(style: focusRing(theme.filledButtonTheme.style)),
              outlinedButtonTheme: OutlinedButtonThemeData(style: focusRing(theme.outlinedButtonTheme.style)),
              elevatedButtonTheme: ElevatedButtonThemeData(style: focusRing(theme.elevatedButtonTheme.style)),
              textButtonTheme: TextButtonThemeData(style: focusRing(theme.textButtonTheme.style)),
              iconButtonTheme: IconButtonThemeData(style: focusRing(baseIconStyle)),
              snackBarTheme: theme.snackBarTheme.copyWith(
                behavior: SnackBarBehavior.floating,
                backgroundColor: palette.scheme.inverseSurface,
                contentTextStyle: scale.font(TvTextSize.body, color: palette.scheme.onInverseSurface),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(scale.px(TvRadius.card))),
                insetPadding: EdgeInsets.fromLTRB(scale.px(240), 0, scale.px(240), scale.px(48)),
              ),
            ),
            // "扫码到手机" for every TV page (the search's "用手机输入"), not
            // only for the phone's pages shown in the TV look.
            child: TvPhoneBridge(child: child),
          );
        },
      ),
    );
    return TvTheme(
      palette: palette,
      zoom: watchSetting(ref, Settings.tvFocusZoom),
      backdrop: watchTvWallpaper(ref).active,
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): TvBackIntent(),
          SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false): TvBackIntent(hardwareBack: true),
          SingleActivator(LogicalKeyboardKey.browserBack, includeRepeats: false): TvBackIntent(hardwareBack: true),
        },
        child: Actions(
          actions: {
            TvBackIntent: CallbackAction<TvBackIntent>(
              onInvoke: (intent) {
                if (intent.hardwareBack && !RoomBackChannel.instance.claimKeyBack()) return null;
                final navigator = AppNavigator.navigatorContext;
                if (navigator != null) Navigator.maybePop(navigator);
                return null;
              },
            ),
          },
          // The background under every TV page (A17.8 h1). Hidden while a
          // native Android SurfaceView video underlay is visible so the
          // hardware video plane shines through transparent FlutterSurfaceView.
          child: Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: AndroidSurfaceViewOverlay.active,
                builder: (context, underlayActive, _) => underlayActive
                    ? const SizedBox.shrink()
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: palette.background),
                          const TvWallpaperLayer(),
                        ],
                      ),
              ),
              framed,
            ],
          ),
        ),
      ),
    );
  }
}
