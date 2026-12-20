import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/local_exchange.dart';
import 'package:bonsoir/bonsoir.dart';

/// Each subscription owns its native operation. Creating the directory never
/// accesses the network, prompts for access or publishes a receiver.
final class BonjourDirectory implements LocalDirectory {
  const BonjourDirectory();

  @override
  Stream<List<LocalPeer>> browse(LocalService service, {String? ignoreId}) {
    final lease = _BonjourLease();
    late final StreamController<List<LocalPeer>> changes;
    final records = <String, LocalPeer>{};
    final present = <String>{};

    void update(String key, LocalPeer? peer) {
      if (records[key] == peer || changes.isClosed || lease.closed) return;
      if (peer == null) {
        records.remove(key);
      } else {
        records[key] = peer;
      }
      changes.add(List<LocalPeer>.unmodifiable({
        for (final p in records.values) p.origin: p,
      }.values));
    }

    Future<void> listen() async {
      try {
        final browser = BonsoirDiscovery(type: service.type, printLogs: false);
        await lease.start(browser, () => browser.eventStream!.listen((event) {
          if (event is BonsoirDiscoveryStoppedEvent) {
            lease.stop();
            return;
          }
          final value = event.service;
          if (value == null || lease.closed) return;
          final key = value.name;
          if (event is BonsoirDiscoveryServiceLostEvent) {
            present.remove(key);
            update(key, null);
            return;
          }
          if (event is BonsoirDiscoveryServiceFoundEvent) {
            if (present.length >= 48 && !present.contains(key)) return;
            if (present.add(key)) {
              unawaited(Future<void>.sync(() => browser.serviceResolver.resolveService(value))
                  .catchError((Object _) {}));
            }
          } else if (event is! BonsoirDiscoveryServiceResolvedEvent &&
              event is! BonsoirDiscoveryServiceUpdatedEvent) {
            return;
          }
          // A resolve can complete after the associated lost event.
          if (!present.contains(key)) return;
          final peer = advertisedPeer(service, value, ignoreId: ignoreId);
          if (peer != null || event is! BonsoirDiscoveryServiceFoundEvent) update(key, peer);
        }, onDone: lease.stop, onError: (Object _) => lease.stop()));
      } catch (_) {
        // An unavailable DNS-SD backend leaves UDP and manual entry usable.
      } finally {
        lease.stop();
        if (!changes.isClosed) unawaited(changes.close());
      }
    }

    changes = StreamController<List<LocalPeer>>(
      onListen: () => unawaited(listen()),
      onCancel: lease.stop,
    );
    return changes.stream;
  }

  @override
  void Function() publish(LocalService service, {
    required String id, required String name,
    required InternetAddress address, required int port,
  }) {
    if (service == LocalService.companion || !LocalExchange.private(address)) return () {};
    final lease = _BonjourLease();
    Future<void> announce() async {
      try {
        final publisher = BonsoirBroadcast(
          service: BonsoirService(
            name: name, type: service.type, port: port,
            attributes: {
              'id': id, 'name': name, 'ip': address.address,
              'platform': Platform.operatingSystem, 'version': '6.3.0',
            },
          ),
          printLogs: false,
        );
        await lease.start(publisher);
      } catch (_) {
        // Discovery is optional. The receiver still owns its existing server.
      }
    }
    unawaited(announce());
    return lease.stop;
  }

  static final _invalidLabel = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
  static final _localName = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.local$');

  /// Only accept a resolved address. A TXT record alone is not an endpoint.
  static LocalPeer? advertisedPeer(LocalService kind, BonsoirService service, {String? ignoreId}) {
    if (service.port < 1 || service.port > 65535) return null;
    final type = service.type.toLowerCase().replaceFirst(RegExp(r'(?:\.local)?\.?$'), '');
    if (type != kind.type) return null;
    final companion = kind == LocalService.companion;
    final id = service.attributes['id']?.trim() ?? '';
    if (!companion && (id.isEmpty || id == ignoreId)) return null;
    final label = (service.attributes['name'] ?? service.name).trim();
    if (label.isEmpty || label.length > 80 || _invalidLabel.hasMatch(label)) return null;
    final addresses = service.hostAddresses.map(InternetAddress.tryParse)
        .whereType<InternetAddress>().where(LocalExchange.private).map((ip) => ip.address).toSet();
    final preferred = service.attributes['ip'];
    final hostname = service.hostname?.toLowerCase().replaceFirst(RegExp(r'\.$'), '') ?? '';
    final host = companion && _localName.hasMatch(hostname) ? hostname
        : preferred != null && addresses.contains(preferred) ? preferred : addresses.firstOrNull;
    if (host == null) return null;
    final origin = Uri(scheme: companion ? 'https' : 'http', host: host, port: service.port);
    return (name: label, origin: origin);
  }
}

/// Serializes stop with a pending native initialization. A late completion
/// must not resurrect an operation retired by a route change.
final class _BonjourLease {
  final _done = Completer<void>();
  bool get closed => _done.isCompleted;
  void stop() {
    if (!closed) _done.complete();
  }

  Future<void> start<T extends BonsoirEvent>(BonsoirActionHandler<T> action,
      [StreamSubscription<T> Function()? subscribe]) async {
    StreamSubscription<T>? events;
    try {
      await action.initialize();
      if (closed) return;
      events = subscribe?.call();
      await Future.any<void>([action.start(), _done.future]);
      await _done.future;
    } finally {
      stop();
      try {
        if (action.isReady && !action.isStopped) {
          await action.stop().timeout(const Duration(seconds: 2));
        }
      } finally {
        await events?.cancel();
      }
    }
  }
}

/// A user-initiated, bounded snapshot. Cancelling completes the caller too,
/// even if the OS has not returned from its initial service query.
final class NearbyLookup {
  StreamSubscription<List<LocalPeer>>? _listen;
  Timer? _timer;
  Completer<List<LocalPeer>>? _result;

  Future<List<LocalPeer>> find(LocalDirectory directory, LocalService service) {
    cancel();
    final result = _result = Completer<List<LocalPeer>>();
    var peers = const <LocalPeer>[];
    void finish() {
      if (!identical(_result, result)) return;
      result.complete(peers);
      cancel();
    }
    _timer = Timer(const Duration(seconds: 3), finish);
    try {
      final subscription = directory.browse(service).listen((items) {
        peers = items;
      }, onError: (Object _) => finish(), onDone: finish);
      if (identical(_result, result)) {
        _listen = subscription;
      } else {
        unawaited(subscription.cancel());
      }
    } catch (_) {
      finish();
    }
    return result.future;
  }

  void cancel() {
    final result = _result;
    _result = null;
    _timer?.cancel();
    _timer = null;
    unawaited(_listen?.cancel());
    _listen = null;
    if (result != null && !result.isCompleted) result.complete(const []);
  }
}
