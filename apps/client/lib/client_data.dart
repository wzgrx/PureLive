import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Resolve once per launch so the updater and every window use the same profile.
/// A regular build or an installed copy keeps its existing support directory.
final class ClientData {
  const ClientData._(this.root, this.portable);
  final Directory root;
  final bool portable;

  static Future<ClientData> open({
    Directory? windowsBundle,
    Future<Directory> Function() support = getApplicationSupportDirectory,
  }) async {
    final portable = windowsBundle != null &&
        !await File('${windowsBundle.path}/.purelive-astra-install').exists() &&
        await File('${windowsBundle.path}/PureLive-Astra-Portable.txt').exists();
    // Never silently replace an unwritable portable profile with the account
    // from another installation. Let the user move the folder and retry.
    final base = portable
        ? Directory('${windowsBundle.path}/UserData')
        : await support();
    final root = Directory('${base.path}/astra-v1');
    await root.create(recursive: true);
    return ClientData._(root, portable);
  }
}
