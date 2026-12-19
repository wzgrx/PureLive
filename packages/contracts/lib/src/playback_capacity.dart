part of '../astra_contracts.dart';

/// A wall session can change size while a stream is still opening. Existing
/// players receive the same allocation decision as newly opened slots.
abstract interface class CellAwareDecoder {
  void playbackCells(int cells);
}

final class PlaybackCapacity {
  const PlaybackCapacity._(this.forwardMiB,this.backMiB,this.cacheSeconds,this.readSeconds);
  final int forwardMiB,backMiB,cacheSeconds,readSeconds;
  int get forwardBytes=>forwardMiB<<20;
  int get backBytes=>backMiB<<20;

  /// Memory limits are per output. A zero cell count denotes a standalone
  /// room. The disk history setting is deliberately not a RAM allocation.
  static PlaybackCapacity select(int? memoryMiB,int cells,{bool rewind=false}) {
    final low=memoryMiB!=null && memoryMiB<=2048;
    final moderate=memoryMiB!=null && memoryMiB<=4096;
    if (cells>0) {
      if (low) return const PlaybackCapacity._(6,1,3,1);
      if (moderate) return const PlaybackCapacity._(10,2,4,1);
      if (cells<=2) return const PlaybackCapacity._(24,4,5,2);
      if (cells<=4) return const PlaybackCapacity._(16,2,4,2);
      if (cells<=6) return const PlaybackCapacity._(12,2,4,2);
      return const PlaybackCapacity._(8,1,3,1);
    }
    if (low) return PlaybackCapacity._(12,rewind?8:2,4,1);
    if (moderate) return PlaybackCapacity._(24,rewind?16:4,5,2);
    return PlaybackCapacity._(32,rewind?32:4,6,2);
  }
}
