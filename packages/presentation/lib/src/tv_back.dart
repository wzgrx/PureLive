part of '../astra_presentation.dart';

/// The detail pane, rail order draft and full-screen wall each consume one
/// local Back before their enclosing route can close. Update disposition
/// with the state transition, even if two presses arrive before a frame.
final class _TvPaneBack extends PopEntry<Object?> {
  _TvPaneBack(this.onLocalBack);
  final VoidCallback onLocalBack;
  ModalRoute<dynamic>? _page;
  @override
  final ValueNotifier<bool> canPopNotifier=ValueNotifier<bool>(true);

  void bind(ModalRoute<dynamic>? page) {
    if (identical(page,_page)) return;
    _page?.unregisterPopEntry(this);
    _page=page;
    page?.registerPopEntry(this);
  }

  @override
  void onPopInvokedWithResult(bool didPop,Object? result) {
    if (!didPop && !canPopNotifier.value && _page?.isCurrent==true) onLocalBack();
  }

  void dispose() {
    bind(null);
    canPopNotifier.dispose();
  }
}

/// A keyboard/remote fallback outside the route's own focus tree. A focused
/// editor, panel or player gets the first opportunity to handle the key.
extension _TelevisionBack on _ClientState {
  bool get _tvEditorOwnsBack=>tv && s.operatingSystem=='android' && _TvEditor.of(s).active;

  NavigatorState _tvBackOwner(NavigatorState root) {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null || !focus.mounted) return root;
    // Focus can briefly remain in a panel behind a newly opened dialog.
    // Its whole chain of containing pages must still be current.
    var route = ModalRoute.of(focus);
    NavigatorState? owner;
    while (route != null && route.isCurrent) {
      final panel = route.navigator;
      if (panel == root) return owner ?? root;
      if (panel == null || !panel.mounted) break;
      if (owner == null && (panel.canPop() || route.popDisposition == RoutePopDisposition.doNotPop)) {
        owner = panel;
      }
      route = ModalRoute.of(panel.context);
    }
    return root;
  }

  KeyEventResult _tvFallbackBack(FocusNode node, KeyEvent event) {
    if (!tv || !mounted) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // Android's physical Back (including predictive back) stays with the
    // embedding. Do not register another handler for the same dispatch.
    if (key != LogicalKeyboardKey.escape &&
        key != LogicalKeyboardKey.browserBack &&
        key != LogicalKeyboardKey.gameButtonB &&
        !(key == LogicalKeyboardKey.goBack && s.operatingSystem != 'android')) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent || event.synthesized) return KeyEventResult.handled;
    if (_tvEditorOwnsBack || s.operatingSystem == 'android' &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      // The native editor owns a separate window. Its dismissal must not
      // release a pending keyboard Back into the Flutter route behind it.
      return KeyEventResult.handled;
    }
    final nav = navigator.currentState;
    if (nav == null || !nav.mounted || _exitInProgress) return KeyEventResult.handled;
    // Never try a second navigator after a pop or a veto.
    store.recordEvent(SystemEvent.tvBackKeyboard);
    if (!_deferBackUntilBuilt()) unawaited(_tvBackOwner(nav).maybePop());
    return KeyEventResult.handled;
  }
}
