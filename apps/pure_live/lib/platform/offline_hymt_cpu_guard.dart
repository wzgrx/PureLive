import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

/// Whether every flags line in Linux x64 `/proc/cpuinfo` lists AVX2, FMA and F16C.
bool hasLinuxX64Avx2Support(String cpuInfo) {
  var foundFlags = false;
  final whitespace = RegExp(r'\s+');
  for (final line in LineSplitter.split(cpuInfo)) {
    final colon = line.indexOf(':');
    if (colon < 0 || line.substring(0, colon).trim() != 'flags') continue;
    foundFlags = true;
    final flags = line.substring(colon + 1).split(whitespace);
    if (!flags.contains('avx2') || !flags.contains('fma') || !flags.contains('f16c')) return false;
  }
  return foundFlags;
}

/// Throws a [StateError] before loading llama on unsupported x64 desktop CPUs.
void ensureNativeLlamaCpuSupported() {
  final abi = Abi.current();
  if (abi == Abi.linuxX64) {
    if (!hasLinuxX64Avx2Support(File('/proc/cpuinfo').readAsStringSync())) {
      throw StateError('The Linux x64 llama library requires AVX2, FMA and F16C.');
    }
  } else if (abi == Abi.windowsX64) {
    const pfAvx2InstructionsAvailable = 40;
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final isProcessorFeaturePresent = kernel32.lookupFunction<Int32 Function(Uint32), int Function(int)>(
      'IsProcessorFeaturePresent',
    );
    final supported = isProcessorFeaturePresent(pfAvx2InstructionsAvailable) != 0;
    kernel32.close();
    if (!supported) throw StateError('The Windows x64 llama library requires AVX2.');
  }
}
