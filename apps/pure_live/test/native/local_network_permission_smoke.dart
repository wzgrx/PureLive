import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pure_live/platform/system_access.dart';

/// Explicitly opted-in native permission probe, never the client entrypoint.
void main() {
  const enabled = bool.fromEnvironment('PURELIVE_LOCAL_NETWORK_PROBE');
  if (!enabled || !Platform.isAndroid) throw StateError('Android probe opt-in required');
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: _Probe())),
    ),
  );
}

class _Probe extends StatefulWidget {
  const new();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  String _label = '正在验证本地网络访问';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _run() async {
    const package = String.fromEnvironment('PURELIVE_PROBE_PACKAGE', defaultValue: 'com.mystyle.purelive.v4dev');
    final root = Directory('/data/user/0/$package/code_cache/purelive-local-network-probe');
    await root.create(recursive: true);
    final before = await SystemAccess.localNetworkGranted();
    final after = await SystemAccess.requestLocalNetwork();
    await File('${root.path}/result.json').writeAsString(
      jsonEncode({
        'before_granted': before,
        'after_granted': after,
        'operating_system': Platform.operatingSystem,
        'generated_data_only': true,
        'at': DateTime.now().toUtc().toIso8601String(),
      }),
      flush: true,
    );
    if (mounted) setState(() => _label = after ? '授权验证完成' : '拒绝授权验证完成');
  }

  @override
  Widget build(BuildContext context) => Text(_label);
}
