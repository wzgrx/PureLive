import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show MethodChannel;

bool get offlineArm64Process => switch (Abi.current()) {
  Abi.androidArm64 || Abi.iosArm64 || Abi.iosArm64e ||
  Abi.macosArm64 || Abi.macosArm64e || Abi.linuxArm64 ||
  Abi.windowsArm64 => true,
  _ => false,
};

/// Physical bytes, never the playback budget, free memory or a guessed tier.
Future<int> physicalMemoryBytes() async {
  if (Platform.isAndroid) {
    try {
      final total = await const MethodChannel('astra/controls')
          .invokeMethod<int>('physicalMemoryBytes')
          .timeout(const Duration(milliseconds: 500));
      if (total != null && total > 0) return total;
    } catch (_) {
      // Older hosts can still expose MemTotal.
    }
  }
  if (Platform.isAndroid || Platform.isLinux) {
    try {
      final text = await File('/proc/meminfo').readAsString();
      final match = RegExp(r'^MemTotal:\s+(\d+)\s+kB', multiLine: true).firstMatch(text);
      final kib = int.tryParse(match?.group(1) ?? '');
      return kib != null && kib > 0 ? kib * 1024 : 0;
    } on FileSystemException {
      return 0;
    }
  }
  try {
    return using<int>((arena) {
      final value = arena<Uint64>();
      if (Platform.isIOS || Platform.isMacOS) {
        final query = DynamicLibrary.process().lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Void>, Pointer<Size>, Pointer<Void>, Size),
            int Function(Pointer<Utf8>, Pointer<Void>, Pointer<Size>, Pointer<Void>, int)
        >('sysctlbyname');
        final length = arena<Size>()..value = sizeOf<Uint64>();
        final name = 'hw.memsize'.toNativeUtf8(allocator: arena);
        final code = query(name, value.cast<Void>(), length, nullptr, 0);
        if (code == 0 && length.value == sizeOf<Uint64>()) return value.value;
      } else if (Platform.isWindows) {
        final library = DynamicLibrary.open('kernel32.dll');
        try {
          final query = library.lookupFunction<
              Int32 Function(Pointer<Uint64>), int Function(Pointer<Uint64>)
          >('GetPhysicallyInstalledSystemMemory');
          if (query(value) != 0) return value.value * 1024;
        } finally {
          library.close();
        }
      }
      return 0;
    });
  } catch (_) {
    // An unavailable OS metric must never admit local inference.
    return 0;
  }
}

/// Query the volume containing the actual staging directory. Capacity is
/// used only for local admission and is never persisted or sent to a server.
Future<int?> modelVolumeFreeBytes(Directory directory) async {
  final path = directory.absolute.path;
  try {
    if (Platform.isWindows) {
      return using<int?>((arena) {
        final library = DynamicLibrary.open('kernel32.dll');
        try {
          final query = library.lookupFunction<
              Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
              int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)
          >('GetDiskFreeSpaceExW');
          final free = arena<Uint64>();
          final location = path.endsWith('\\') ? path : '$path\\';
          if (query(location.toNativeUtf16(allocator: arena), free, nullptr, nullptr) != 0) {
            return free.value;
          }
          return null;
        } finally {
          library.close();
        }
      });
    }
    return await const MethodChannel('astra/controls')
        .invokeMethod<int>('availableModelBytes', path)
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    return null;
  }
}
