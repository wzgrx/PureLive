part of '../astra_contracts.dart';

/// No absolute source path is accepted from a settings file or a widget.
/// Selection only refers to items in this in-memory snapshot.
typedef OlderClip=({String label,String location,int bytes,DateTime modified,bool transcript});
typedef ClipImportProgress=void Function(int complete,int count,int copied);
typedef ClipImportResult=({int copied,int failed,int skipped,bool cancelled});

final class RecordingSelection {
  RecordingSelection(Iterable<OlderClip> files,this.skipped,this.remaining,this.destination,this.copy)
      :files=List.unmodifiable(files);
  final List<OlderClip> files;
  final int skipped;
  final bool remaining;
  final String destination;
  final Future<ClipImportResult> Function(Set<int> selection,ClipImportProgress progress,
      bool Function() cancelling) copy;
}

abstract interface class OlderRecordingArchive {
  bool get canBrowseOlder;
  Future<RecordingSelection?> olderRecordings({required bool browse,required bool Function() cancelled});
}
