import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool _registered = false;

/// Retains the protocol reference notice in the bundled open-source notices.
void registerProtocolNotices() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/licenses/catbus-MIT.txt');
    yield LicenseEntryWithLineBreaks(const ['Catbus 协议参考'], text);
  });
}
