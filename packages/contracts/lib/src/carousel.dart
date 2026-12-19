part of '../astra_contracts.dart';

/// Media position for a broadcast made up of rotating on-demand files.
/// Kept on the short-lived line, never in favorites, resume data or backups.
/// Time advances while a player is being allocated and during CDN failover.
final class CarouselSlot {
  CarouselSlot(this.programme,this.part,this.offset,this.length,this._age) {
    if (programme.isEmpty || part<1 || offset.isNegative ||
        length!=null && (length!<=Duration.zero || offset>=length!)) {
      throw const Failure(Problem.unavailable,'轮播节目已切换，请刷新');
    }
  }
  final String programme;
  final int part;
  final Duration offset;
  final Duration? length;
  final Stopwatch _age;

  Duration get position=>offset+_age.elapsed;
  bool get expired=>length!=null && position>=length!;
  Duration get start {
    final value=position;
    final end=length;
    if (end!=null && value>=end) {
      throw const Failure(Problem.unavailable,'轮播节目已切换，请刷新');
    }
    return value;
  }

  bool sameFile(CarouselSlot other)=>programme==other.programme && part==other.part;
}
