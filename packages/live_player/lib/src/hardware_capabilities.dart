import 'dart:async';
import 'dart:ffi';

import 'package:media_kit/media_kit.dart';
import 'package:meta/meta.dart';

/// Compiled FFmpeg device families, never a claim about a GPU or its driver.
@immutable
final class MpvHardwareCapabilities {
  /// An unavailable introspection API must preserve custom-library choices.
  const new unknown() : deviceTypes = null;

  /// A complete, finite table read from the selected native library.
  new known(Iterable<String> types) : deviceTypes = Set.unmodifiable(types);

  /// Null means unknown. A known empty set means no compiled device families.
  final Set<String>? deviceTypes;

  /// Null means unknown; true still does not prove physical device support.
  bool? supports(String family) => deviceTypes?.contains(family);

  @override
  bool operator ==(Object other) =>
      other is MpvHardwareCapabilities &&
      (deviceTypes == null
          ? other.deviceTypes == null
          : other.deviceTypes != null &&
                deviceTypes!.length == other.deviceTypes!.length &&
                deviceTypes!.containsAll(other.deviceTypes!));

  @override
  int get hashCode => deviceTypes == null ? 0 : Object.hashAll(deviceTypes!.toList()..sort());
}

/// Reads only a bounded compiled table; malformed or incomplete APIs are unknown.
MpvHardwareCapabilities enumerateMpvHardwareDevices({
  required int Function(int previous) next,
  required String? Function(int type) name,
}) {
  final seen = <int>{};
  final names = <String>{};
  var previous = 0;
  try {
    for (var count = 0; count < 64; count++) {
      final type = next(previous);
      if (type == 0) return MpvHardwareCapabilities.known(names);
      if (type < 0 || !seen.add(type)) return const MpvHardwareCapabilities.unknown();
      final value = name(type);
      if (value == null || !RegExp(r'^[a-z][a-z0-9_]{0,31}$').hasMatch(value)) {
        return const MpvHardwareCapabilities.unknown();
      }
      names.add(value);
      previous = type;
    }
  } on Object {
    // Never expose loader messages, which can contain private custom paths.
  }
  return const MpvHardwareCapabilities.unknown();
}

typedef _NativeNext = Int32 Function(Int32);
typedef _Next = int Function(int);
typedef _NativeName = Pointer<Uint8> Function(Int32);
typedef _Name = Pointer<Uint8> Function(int);

/// Probes an already selected libmpv's own FFmpeg, without creating any device.
///
/// No fallback library is searched. Both functions are looked up on the same
/// handle and invoked only during this call. Returned static strings are copied,
/// never freed; no function pointer escapes its library handle's lifetime.
MpvHardwareCapabilities readMpvHardwareCapabilities(String? libraryPath) {
  if (libraryPath == null || libraryPath.isEmpty) return const MpvHardwareCapabilities.unknown();
  try {
    final library = DynamicLibrary.open(libraryPath);
    final next = library.lookupFunction<_NativeNext, _Next>('av_hwdevice_iterate_types');
    final name = library.lookupFunction<_NativeName, _Name>('av_hwdevice_get_type_name');
    return enumerateMpvHardwareDevices(
      next: next,
      name: (type) {
        final pointer = name(type);
        if (pointer == nullptr) return null;
        final bytes = <int>[];
        for (var index = 0; index <= 32; index++) {
          final value = pointer[index];
          if (value == 0) return String.fromCharCodes(bytes);
          if (value > 127) return null;
          bytes.add(value);
        }
        return null;
      },
    );
  } on Object {
    // Libraries exporting only libmpv's public ABI are valid but unknown.
    return const MpvHardwareCapabilities.unknown();
  }
}

final _changes = StreamController<MpvHardwareCapabilities>.broadcast();
var _current = const MpvHardwareCapabilities.unknown();
String? _selectedPath;

void _publishCapabilities(String? selected, MpvHardwareCapabilities value) {
  if (_selectedPath != selected || _current != value) {
    _selectedPath = selected;
    _current = value;
    _changes.add(value);
  }
}

/// Reads exactly one instance library. Missing identity never borrows a global.
/// A delayed old instance cannot replace the current library's UI metadata.
MpvHardwareCapabilities refreshMpvHardwareCapabilitiesForLibrary(String? libraryPath) {
  final value = readMpvHardwareCapabilities(libraryPath);
  if (libraryPath != null && libraryPath.isNotEmpty && libraryPath == NativePlayer.initializedLibraryPath) {
    _publishCapabilities(libraryPath, value);
  }
  return value;
}

/// Refreshes the UI's currently selected library; never initializes a player.
MpvHardwareCapabilities refreshMpvHardwareCapabilities() {
  final selected = NativePlayer.initializedLibraryPath;
  final value = readMpvHardwareCapabilities(selected);
  _publishCapabilities(selected, value);
  return value;
}

/// Current compiled metadata plus changes when an engine selects its library.
/// There is no polling, player creation, GPU initialization, or persistent state.
Stream<MpvHardwareCapabilities> watchMpvHardwareCapabilities() => Stream.multi((controller) {
  refreshMpvHardwareCapabilities();
  final subscription = _changes.stream.listen(controller.add, onError: controller.addError);
  controller
    ..add(_current)
    ..onCancel = subscription.cancel;
});
