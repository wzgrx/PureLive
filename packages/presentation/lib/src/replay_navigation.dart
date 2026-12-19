part of '../astra_presentation.dart';

/// Only playback views that register against their own Navigator route are
/// controllable. A dialog above a panel must never inherit its commands.
final _playbackPanels=Expando<_PlaybackPanel<StatefulWidget>>('PureLive playback panels');
const _panelCommands=['up','down','left','right','ok','back'];
const _remoteDirection={
  'up':TraversalDirection.up,'down':TraversalDirection.down,
  'left':TraversalDirection.left,'right':TraversalDirection.right,
};

mixin _PlaybackPanel<W extends StatefulWidget> on State<W> {
  ModalRoute<dynamic>? _panelRoute;
  int _panelRevision=0;
  String get panelTitle;
  // An inline episode list shares the player's route. It participates in
  // navigation only while focused, never as a modal covering the player.
  bool get inlinePanel=>false;
  List<String> get panelCommands=>_panelCommands;
  int? get panelField=>null;
  bool panelText(int field,String text)=>false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route=ModalRoute.of(context);
    if (identical(route,_panelRoute)) return;
    _unbindPanel();
    _panelRoute=route;
    if (route!=null && !inlinePanel) _playbackPanels[route]=this;
  }

  void _unbindPanel() {
    final route=_panelRoute;
    _panelRoute=null;
    if (route!=null && identical(_playbackPanels[route],this)) _playbackPanels[route]=null;
  }

  @override
  void dispose() {
    _unbindPanel();
    super.dispose();
  }

  bool get panelVisible {
    final active=_panelRoute;
    return mounted && active!=null && active.isActive && active.isCurrent &&
        (inlinePanel || identical(_playbackPanels[active],this));
  }

  void panelChanged()=>_panelRevision++;

  (String,Json) panelState() {
    final input=panelField;
    return ('picker-'+identityHashCode(this).toString()+'-'+_panelRevision.toString(),
        <String,Object?>{'title':panelTitle,'commands':panelCommands,'canPush':false,
          if (input!=null) 'inputId':input});
  }

  /// Do not dispatch arbitrary keys or activate a control outside this sheet.
  /// Local confirmation dialogs have no registration and remain local.
  Future<bool> panelPress(String action) async {
    if (!panelVisible || !panelCommands.contains(action)) return false;
    if (action=='back') return Navigator.of(context).maybePop();
    final focused=FocusManager.instance.primaryFocus;
    final location=focused?.context;
    if (focused==null || focused is FocusScopeNode || location==null || !location.mounted ||
        !identical(ModalRoute.of(location),_panelRoute)) return focusPanel();
    final direction=_remoteDirection[action];
    if (direction!=null) return focused.focusInDirection(direction);
    if (action!='ok' || location.findAncestorWidgetOfExactType<EditableText>()!=null) return false;
    const activate=ActivateIntent();
    final handler=Actions.maybeFind<ActivateIntent>(location);
    if (handler==null || !handler.isEnabled(activate)) return false;
    Actions.maybeInvoke(location,activate);
    return true;
  }

  bool focusPanel() {
    if (!panelVisible) return false;
    final scope=FocusScope.of(context);
    final first=scope.traversalDescendants.where((node) {
      final ctx=node.context;
      return ctx!=null && ctx.mounted && node.canRequestFocus &&
          identical(ModalRoute.of(ctx),_panelRoute);
    }).firstOrNull;
    if (first==null) return false;
    first.requestFocus();
    return true;
  }
}

extension _RemotePanelLookup on _ClientState {
  _PlaybackPanel<StatefulWidget>? get _visiblePanel {
    final route=_dock._top;
    if (route==null || route.navigator!=navigator.currentState || _dock._moving) return null;
    final panel=_playbackPanels[route];
    return panel!=null && panel.panelVisible?panel:null;
  }
}

/// Opt in for lists of media choices only. Never wrap permission, account,
/// transfer, purchase, file or deletion dialogs.
class _PlaybackChoices extends StatefulWidget {
  const _PlaybackChoices(this.title,this.child,{this.input,this.editor,this.onSubmit});
  final VoidCallback? onSubmit;
  final FocusNode? input;
  final TextEditingController? editor;
  final String title;
  final Widget child;
  @override
  State<_PlaybackChoices> createState()=>_PlaybackChoicesState();
}

class _PlaybackChoicesState extends State<_PlaybackChoices> with _PlaybackPanel<_PlaybackChoices> {
  @override
  String get panelTitle=>widget.title;

  @override
  void initState() {
    super.initState();
    widget.input?.addListener(panelChanged);
  }

  @override
  void didUpdateWidget(_PlaybackChoices old) {
    super.didUpdateWidget(old);
    if (!identical(old.input,widget.input)) {
      old.input?.removeListener(panelChanged);
      widget.input?.addListener(panelChanged);
      panelChanged();
    }
  }

  @override
  void dispose() {
    widget.input?.removeListener(panelChanged);
    super.dispose();
  }

  @override
  int? get panelField=>widget.input?.hasPrimaryFocus==true && widget.editor!=null?
      identityHashCode(widget.input):null;

  @override
  bool panelText(int field,String text) {
    final editor=widget.editor;
    if (!panelVisible || panelField!=field || editor==null || text.length>512 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)) return false;
    editor.value=TextEditingValue(text:text,selection:TextSelection.collapsed(offset:text.length));
    return true;
  }

  @override
  Future<bool> panelPress(String action) async {
    if (!panelVisible) return false;
    if (action=='ok' && panelField!=null && widget.onSubmit!=null) {
      widget.onSubmit!();
      return true;
    }
    return super.panelPress(action);
  }

  @override
  Widget build(BuildContext context)=>widget.child;
}
