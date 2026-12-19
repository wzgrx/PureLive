part of '../astra_contracts.dart';

/// A complete, finite recording, delivered as contiguous muxed MPEG-TS.
/// A source retains its compact timing runs and expands only the selected
/// rendition. Neither the temporary addresses nor the local playlist belong
/// in a bookmark.
abstract interface class VodSequence {
  static const limit=12000;
  static const byteLimit=4*1024*1024;
  Uri get first;
  int get number;
  int get count;
  int get durationUs;
  Iterable<({Uri source,int endUs})> get pieces;
}
