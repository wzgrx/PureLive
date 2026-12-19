part of '../astra_contracts.dart';

/// Files for one logical episode. The provider owns the URLs and every
/// alternate line. Only a complete set of lengths defines a seekable clock.
final class VideoFiles {
  VideoFiles({required this.cid,required this.index,required this.count,
      required this.boundaries,required this.open}) {
    if (count<2 || count>1000 || index<0 || index>=count || cid.isEmpty ||
        boundaries.isNotEmpty && boundaries.length!=count+1) {
      throw const Failure(Problem.malformed,'视频分段信息异常');
    }
  }
  final String cid;
  final int index,count;
  final StreamInfo Function(int index) open;
  final List<int> boundaries;

  bool get last=>index+1==count;
  bool get timed=>boundaries.isNotEmpty;
  int get start=>timed?boundaries[index]:0;
  int get end=>timed?boundaries[index+1]:0;
  int get total=>timed?boundaries.last:0;

  static List<int> offsets(Iterable<int> lengths) {
    final points=<int>[0];
    for (final length in lengths) {
      if (length<1 || points.last+length>604800000 || points.length>1000) return const [];
      points.add(points.last+length);
    }
    return List.unmodifiable(points);
  }

  /// Intervals are half open. At an exact cut the next file owns the sample.
  /// Seeking to the end of the last interval is still a valid terminal seek.
  int locate(int ms) {
    if (!timed || ms<0 || ms>total) throw const Failure(Problem.unavailable,'分段时间超出范围');
    int lo=0,hi=count;
    while (lo+1<hi) {
      final mid=(lo+hi)~/2;
      if (boundaries[mid]<=ms) {
        lo=mid;
      } else {
        hi=mid;
      }
    }
    return lo;
  }
}
