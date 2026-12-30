import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:live_net/live_net.dart';
import 'package:live_proxy/live_proxy.dart';

typedef _Start = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32);

/// Owns the single process-wide sing-box instance and its loopback listeners.
class EmbeddedSingBoxController {
  static final _Bindings? _native = _Bindings.load();
  static final _lifecycle = ProxyCoreLifecycle();

  /// True only when the packaged core and its complete ABI are available.
  bool get isSupported => _native != null;

  /// Starts a new session and returns its authenticated, bucket-aware bridge.
  Future<ClashApiBridgeDriver> start(
    List<ProxyNode> nodes, {
    Map<SiteRoutingBucket, String> initialSelections = const {},
  }) async {
    final native = _native;
    if (native == null) throw UnsupportedError('sing-box');
    return await _lifecycle.start((session) => _open(native, session, nodes, initialSelections), native.stop);
  }

  /// Stops the active core after any pending startup or readiness check.
  Future<void> stop() => _lifecycle.stop();

  Future<ClashApiBridgeDriver> _open(
    _Bindings native,
    Object session,
    List<ProxyNode> nodes,
    Map<SiteRoutingBucket, String> initialSelections,
  ) async {
    final listeners = <ServerSocket>[];
    Future<int> reserve() async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      listeners.add(socket);
      return socket.port;
    }

    final ports = <SiteRoutingBucket, int>{};
    final int probePort;
    final int apiPort;
    try {
      for (final bucket in SiteRoutingBucket.values) {
        if (bucket != SiteRoutingBucket.domesticDirect) ports[bucket] = await reserve();
      }
      probePort = await reserve();
      apiPort = await reserve();
    } finally {
      await Future.wait(listeners.map((socket) => socket.close()));
    }

    final random = Random.secure();
    final secret = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    final config = SingBoxConfigBuilder.buildLoopbackConfig(
      nodes: nodes,
      bucketPorts: ports,
      initialSelections: initialSelections,
      probePort: probePort,
      clashApiPort: apiPort,
      clashApiSecret: secret,
    );
    native.start(jsonEncode(config));
    final routes = {for (final e in ports.entries) e.key: HttpProxyRoute('127.0.0.1', e.value)};
    final apiBaseUrl = 'http://127.0.0.1:$apiPort';
    await _waitUntilReady(apiBaseUrl, secret);
    return _EmbeddedDriver(
      session: session,
      apiBaseUrl: apiBaseUrl,
      secret: secret,
      proxyRoute: routes[SiteRoutingBucket.overseasGlobal]!,
      bucketRoutes: routes,
      bucketSelectors: {for (final bucket in ports.keys) bucket: 'sel-${bucket.name}'},
      probeRoute: HttpProxyRoute('127.0.0.1', probePort),
    );
  }

  Future<void> _waitUntilReady(String apiBaseUrl, String secret) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    var cancelled = false;
    Future<void> poll() async {
      while (!cancelled) {
        try {
          final req = await client.getUrl(Uri.parse('$apiBaseUrl/version'));
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
          final res = await req.close();
          await res.drain<void>();
          if (res.statusCode == HttpStatus.ok) return;
        } on SocketException {
          // The controller may still be binding its listener.
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      throw StateError('sing-box stopped during startup');
    }

    try {
      await poll().timeout(const Duration(seconds: 2));
    } finally {
      cancelled = true;
      client.close(force: true);
    }
  }
}

final class _EmbeddedDriver extends ClashApiBridgeDriver {
  new({
    required this.session,
    required super.apiBaseUrl,
    required super.secret,
    required super.proxyRoute,
    required super.bucketRoutes,
    required super.bucketSelectors,
    required super.probeRoute,
  }) : super(probeSelector: 'sel-probe', selectorGroup: 'sel-overseasGlobal');

  final Object session;

  // YAML subscriptions retain a source Clash label, but this core uses stable IDs.
  @override
  String targetNameFor(ProxyNode node) => node.id;

  @override
  ProxyDriverKind get kind => ProxyDriverKind.singBoxLoopback;

  @override
  bool get isRunning =>
      super.isRunning &&
      EmbeddedSingBoxController._lifecycle.owns(session) &&
      EmbeddedSingBoxController._native!.running() == 1;

  @override
  Future<void> dispose() async {
    final stopping = EmbeddedSingBoxController._lifecycle.stop(session);
    await super.dispose();
    await stopping;
  }
}

final class _Bindings {
  new(DynamicLibrary lib)
    : _start = lib.lookupFunction<_Start, int Function(Pointer<Utf8>, Pointer<Utf8>, int)>('pl_box_start'),
      stop = lib.lookupFunction<Void Function(), void Function()>('pl_box_stop'),
      running = lib.lookupFunction<Int32 Function(), int Function()>('pl_box_is_running');

  static _Bindings? load() {
    if ((!Platform.isAndroid && !Platform.isLinux && !Platform.isWindows && !Platform.isMacOS) ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    // On desktop, use explicit app paths to avoid loading libraries from the working directory.
    final candidates = Platform.isWindows
        ? <String>['$exeDir${sep}purelive_singbox.dll']
        : Platform.isLinux
        ? <String>['$exeDir${sep}lib${sep}libpurelive_singbox.so', '$exeDir${sep}libpurelive_singbox.so']
        : Platform.isMacOS
        ? <String>[
            '$exeDir$sep..${sep}Frameworks${sep}libpurelive_singbox.dylib',
            '$exeDir${sep}libpurelive_singbox.dylib',
          ]
        : const <String>['libpurelive_singbox.so'];
    for (final path in candidates) {
      try {
        return _Bindings(DynamicLibrary.open(path));
      } on Object {
        // Try next candidate path.
      }
    }
    return null;
  }

  final int Function(Pointer<Utf8>, Pointer<Utf8>, int) _start;
  final void Function() stop;
  final int Function() running;

  void start(String config) {
    using((arena) {
      const capacity = 1024;
      final error = arena<Uint8>(capacity).cast<Utf8>();
      final result = _start(config.toNativeUtf8(allocator: arena), error, capacity);
      // Native parse errors may include credentials. Only expose the stage code.
      if (result != 0) throw StateError('sing-box startup failed ($result)');
    });
  }
}
