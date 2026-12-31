part of 'multiview_controller.dart';

/// One room/connection generation. Neither messages, filters nor gift timers
/// may cross to another cell when focus or the displayed room changes.
final class _CellDanmaku {
  new(this.owner, this.cell) : filter = DanmakuMessageFilter(settings: owner._filter.settings, clock: owner._now);
  final MultiviewController owner;
  final MultiviewCell cell;
  DanmakuMessageFilter filter;
  final messages = StreamController<LiveMessage>.broadcast(sync: true);
  final retractions = StreamController<LiveRetraction>.broadcast(sync: true);
  late final Stream<LiveMessage> messagesStream = messages.stream;
  late final Stream<LiveRetraction> retractionsStream = retractions.stream;
  late final gifts = GiftFlights(clock: owner._now, emit: emit, streamer: () => cell.room?.nick ?? '');
  final Set<Future<void>> _closing = {};
  DanmakuConnection? _connection;
  StreamSubscription<DanmakuEvent>? _events;
  String? _key;
  int _epoch = 0;
  bool _closed = false;
  bool _owns(int epoch, DanmakuConnection connection) =>
      !_closed &&
      !owner._disposed &&
      epoch == _epoch &&
      identical(connection, _connection) &&
      owner._danmakuTargetFor(cell)?.identityKey == _key;
  void emit(LiveMessage message) {
    if (_closed || owner._disposed || owner._danmakuTargetFor(cell) == null) return;
    if (!messages.isClosed) messages.add(message);
    if (owner._cells.isNotEmpty && identical(cell, owner._cells[owner.selectedIndex]) && !owner._flying.isClosed) {
      owner._flying.add(message);
    }
  }

  void _track(Future<void> operation) {
    _closing.add(operation);
    unawaited(
      operation.then<void>((_) {
        _closing.remove(operation);
      }),
    );
  }

  void _stop() {
    _epoch++;
    final previous = _connection;
    final eventClose = _events?.cancel();
    _connection = null;
    _events = null;
    _key = null;
    gifts.clear();
    if (eventClose != null) _track(owner._guard(() => eventClose, 'cell danmaku events'));
    if (previous != null) _track(owner._guard(previous.close, 'cell danmaku close'));
  }

  Future<void> sync(LiveRoom? target) async {
    if (_closed) return;
    final key = target?.identityKey;
    if (key != null && key == _key && _connection != null && _connection!.status != DanmakuStatus.closed) return;
    if (target == null && _connection == null) return;
    _stop();
    if (target == null) return;
    final connection = owner.danmakuFor(target.platform);
    final epoch = ++_epoch;
    _connection = connection;
    _key = key;
    filter = DanmakuMessageFilter(settings: owner._filter.settings, clock: owner._now)
      ..shapeOf = chatTextShaper(owner.emotes, target.platform);
    _events = connection.events.listen((event) {
      if (_owns(epoch, connection)) owner._onCellDanmaku(cell, this, event);
    });
    final started = Future<void>.sync(() => connection.connect(target.danmakuData));
    // close() may run before a platform's asynchronous handshake settles.
    unawaited(
      started.then<void>((_) {
        if (!_owns(epoch, connection)) _track(owner._guard(connection.close, 'late cell danmaku close'));
      }, onError: (Object _, StackTrace _) {}),
    );
    try {
      final budget = switch (connection) {
        DanmakuStartupBudget(:final startupBudget) when startupBudget > owner.danmakuStartTimeout => startupBudget,
        _ => owner.danmakuStartTimeout,
      };
      await started.timeout(budget);
    } on Object catch (error, stack) {
      if (!_owns(epoch, connection)) return;
      developer.log('Cell danmaku start failed', name: 'Multiview', error: error, stackTrace: stack);
      _stop();
    }
  }

  Future<void> suspend() async {
    _stop();
    while (_closing.isNotEmpty) {
      await Future.wait(_closing.toList());
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    _stop();
    _closed = true;
    gifts.dispose();
    unawaited(messages.close());
    unawaited(retractions.close());
    while (_closing.isNotEmpty) {
      await Future.wait(_closing.toList());
    }
  }
}
