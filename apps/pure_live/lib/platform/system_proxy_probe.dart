import 'dart:io';

import 'package:live_proxy/live_proxy.dart';
import 'package:win32_registry/win32_registry.dart';

/// Reads desktop proxy settings and network interfaces for the proxy host.
abstract final class SystemProxyPlatformProbe {
  /// Prefers native settings, including SOCKS-only and unsupported TLS proxy configurations, over the environment.
  static Future<SystemProxySnapshot> readSystemProxy() async {
    if (Platform.isWindows) {
      RegistryKey? key;
      try {
        key = CURRENT_USER.open(r'Software\Microsoft\Windows\CurrentVersion\Internet Settings');
        final snapshot = SystemProxyParser.parseWindowsRegistry(
          proxyEnable: key.getInt('ProxyEnable'),
          proxyServer: key.getString('ProxyServer'),
          proxyOverride: key.getString('ProxyOverride'),
        );
        if (snapshot.hasConfiguredProxy) return snapshot;
      } on Object {
        // Internet Settings may be missing or inaccessible.
      } finally {
        key?.close();
      }
    } else if (Platform.isMacOS) {
      try {
        final result = await Process.run('scutil', const ['--proxy']).timeout(const Duration(seconds: 2));
        if (result.exitCode == 0) {
          final snapshot = SystemProxyParser.parseMacOsScutil(result.stdout as String);
          if (snapshot.hasConfiguredProxy) return snapshot;
        }
      } on Object {
        // Fall through when scutil is unavailable or times out.
      }
    }
    return SystemProxyParser.parseEnvironment(Platform.environment);
  }

  /// Checks for a tunnel managed outside the app.
  static Future<bool> detectOuterSystemVpn() => OuterVpnDetector.detectFromSystem();
}
