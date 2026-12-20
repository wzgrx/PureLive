part of '../astra_contracts.dart';

/// No absolute source path is accepted from a settings file or a widget.
/// Selection only refers to items in this in-memory snapshot.
typedef OlderClip=({String label,String location,int bytes,DateTime modified,bool transcript});
typedef ClipImportProgress=void Function(int complete,int count,int copied);
typedef ClipImportResult=({int copied,int failed,int skipped,int positions,int missedPositions,bool cancelled});

final class RecordingSelection {
  RecordingSelection(Iterable<OlderClip> files,this.skipped,this.remaining,this.destination,this.copy,
      {Map<String,int> positionKeys=const {}})
      :files=List.unmodifiable(files),positionKeys=Map.unmodifiable(positionKeys);
  /// In-memory Neon lookup keys mapped to unambiguous preview rows.
  /// Never serialize these or interpret any database value as a path.
  final Map<String,int> positionKeys;
  final List<OlderClip> files;
  final int skipped;
  final bool remaining;
  final String destination;
  final Future<ClipImportResult> Function(Set<int> selection,ClipImportProgress progress,
      bool Function() cancelling,Map<int,int> positions) copy;
}

abstract interface class OlderRecordingArchive {
  bool get canBrowseOlder;
  Future<RecordingSelection?> olderRecordings({required bool browse,required bool Function() cancelled});
}
