part of 'main.dart';

/// Only process arguments from the desktop launcher reach this path.
/// A pasted URL, text share or room code is never treated as a file grant.
File? _launchFile(String raw) {
  if (raw.isEmpty || raw.startsWith('-') || raw.length>SharedText.maxLength ||
      raw.contains(RegExp(r'[\x00-\x1f]'))) return null;
  try {
    if (raw.toLowerCase().startsWith('file:')) {
      final uri=Uri.tryParse(raw);
      if (uri==null || uri.host.isNotEmpty || uri.hasPort || uri.userInfo.isNotEmpty ||
          uri.hasQuery || uri.hasFragment || !uri.hasAbsolutePath) return null;
      return File.fromUri(uri);
    }
    if (raw.contains('://') || raw.startsWith(r'\\') || raw.startsWith('//')) return null;
    return File(raw).absolute;
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  } on UnsupportedError {
    return null;
  } on FileSystemException {
    return null;
  }
}

Future<SharedDocument> _launchDocument(File file) async {
  final name=file.uri.pathSegments.lastOrNull??'';
  Future<FileStat?> snapshot() async {
    if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) return null;
    final stat=await file.stat();
    return stat.type==FileSystemEntityType.file?stat:null;
  }
  final stat=await snapshot();
  final size=stat?.size??0;
  final limit=SharedDocument.maxBytes(SharedDocument.kindOf(name));
  Future<bool> unchanged() async {
    final after=await snapshot();
    return stat!=null && after!=null && after.size==size && after.modified==stat.modified &&
        after.changed==stat.changed;
  }
  return SharedDocument(name,size,(active,progress) async {
    if (!active() || size<=0 || size>limit || !await unchanged()) {
      throw const Failure(Problem.unavailable,'无法打开所选文件');
    }
    final handle=await file.open(mode:FileMode.read);
    try {
      final bytes=Uint8List(size);
      var offset=0;
      while (offset<size) {
        if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
        final stop=(offset+SharedDocument.chunk).clamp(0,size).toInt();
        final count=await handle.readInto(bytes,offset,stop);
        if (count<=0) throw const Failure(Problem.unavailable,'无法打开所选文件');
        offset+=count;
        if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
        progress(offset);
      }
      if (!await unchanged()) throw const Failure(Problem.cancelled,'文件已变化，请重新打开');
      if (!active()) throw const Failure(Problem.cancelled,'操作已取消');
      return bytes;
    } finally {
      await handle.close();
    }
  },error:stat==null?'unavailable':null);
}

/// A desktop file manager may send several playlists in one launch.
/// Keep the first normal media argument's playback behaviour.
Future<Room?> _desktopArguments(List<String> arguments,StreamController<String> shares,
    StreamController<SharedDocument> documents) async {
  Room? initial;
  final used=<String>{};
  // Forward the first excess entry to the bounded presenter so a large
  // selection reports a full queue rather than silently losing its tail.
  for (final argument in arguments.take(SharedDocument.capacity+1)) {
    if (argument.isEmpty || argument.startsWith('-') || argument.length>SharedText.maxLength) continue;
    final file=_launchFile(argument);
    if (file!=null) {
      try {
        if (await file.exists()) {
          if (!used.add(file.path)) continue;
          if (SharedDocument.kindOf(file.uri.pathSegments.lastOrNull??'')!=null) {
            documents.add(await _launchDocument(file));
          } else if (argument==arguments.first) {
            initial=DirectSource.media(file.absolute.uri);
          }
          continue;
        }
      } on FileSystemException {
        // A share string need not be a valid file name.
      } on ArgumentError {
        // Keep looking for a supported text link below.
      }
    }
    if (SharedText.envelope(argument.trim()) || shareLinks(argument).isNotEmpty ||
        RoomShare.parse(argument).isNotEmpty) shares.add(argument);
  }
  return initial;
}
