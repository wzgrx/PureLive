part of 'recordings.dart';

/// A capture has two alternating receipts on this installation, outside the
/// chosen recording volume. Never trust a length found beside a video on an
/// external drive. No addresses, room data or sample bytes are persisted.
final class _CaptureJournal {
  _CaptureJournal(this.archive,this.id,{this.requiredForPlayback=false});
  // A desktop mirror is captured as tags and always packaged as a movie.
  // Keep recovery possible even when automatic conversion is turned off.
  final bool requiredForPlayback;
  final DiskArchive archive;
  final String id;
  final _age=Stopwatch();
  final _created=<int>{};
  int _revision=0,_markedLength=0;
  bool confirmedPair=false;

  File _slot(int n)=>File(_under(archive.folder,'.capture-'+id+'.'+n.toString()+'.json'));

  static Future<Uint8List> _window(File file,int offset,int length) async {
    if (offset<0 || length<=0 || length>4096 ||
        await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) {
      throw const FormatException('无效的录制位置');
    }
    final handle=await file.open();
    try {
      await handle.setPosition(offset);
      final bytes=await handle.read(length);
      if (bytes.length!=length) throw const FormatException('录制分段长度不一致');
      return bytes;
    } finally {
      await handle.close();
    }
  }

  // Before joining, the first and last ranges may belong to different
  // pieces. Both use absolute offsets after joining. The suffix of the
  // directory survives relocation of an iOS application container.
  Future<String> _fingerprint(File first,File last,int length,int origin,int head,int tail,{required bool paired}) async {
    final names=first.parent.uri.pathSegments.where((p)=>p.isNotEmpty).toList();
    if (names.length<4) throw const FormatException('无效的录制目录');
    final input=BytesBuilder(copy:false)
      ..add(utf8.encode(jsonEncode([id,names.sublist(names.length-4),length,head,tail,if(paired) 'pair'])));
    input.add(await _window(first,0,head));
    input.add(await _window(last,length-origin-tail,tail));
    return sha256.convert(input.takeBytes()).toString();
  }

  // Invoked at a complete FLV tag, transport packet or staged HLS segment.
  // Never flush once per frame. A failed data flush is fatal to the writer,
  // whereas a failed receipt must leave the recording itself running.
  Future<void> mark(_CaptureWriter writer,int length,{required bool segmented,required bool force,required bool paired}) async {
    // A forced close immediately after a completed segment must not
    // overwrite the only earlier recovery point with a duplicate.
    if (length<=0 || length==_markedLength) return;
    final interval=segmented?2000:_revision<=1?4000:15000;
    if (!force && _age.isRunning && _age.elapsedMilliseconds<interval) return;
    _age..reset()..start();
    // A user may enable MP4 after recording starts. The forced final
    // checkpoint must still precede a potentially lengthy segment join.
    if (_revision==0 && !requiredForPlayback && !archive._wantsRemux) return;
    await writer.checkpoint(length);
    try {
      final base=writer.base,offset=writer._pieceStart;
      final last=offset==0?base:File(base.path+'.chunk-'+offset.toString());
      final head=(await base.length()).clamp(1,4096);
      final tail=(length-offset).clamp(1,4096);
      if (await last.length()!=length-offset) return;
      final digest=await _fingerprint(base,last,length,offset,head,tail,paired:paired);
      final next=_revision+1;
      final index=next%2;
      final slot=_slot(index);
      if (!_created.contains(index)) {
        await archive.folder.create(recursive:true);
        await slot.create(exclusive:true);
        _created.add(index);
      }
      if (await FileSystemEntity.type(slot.path,followLinks:false)!=FileSystemEntityType.file) return;
      await slot.writeAsString(jsonEncode({
        'format':'astra-capture-1','file':id,'revision':next,'length':length,
        'head':head,'tail':tail,'sample':digest,if (paired) 'paired':true,
      }),flush:true);
      _revision=next;
      _markedLength=length;
    } on FileSystemException {
      // The other slot is still intact when the metadata volume is full.
    } on FormatException {
      // Keep the previous durable position.
    }
  }

  Future<Json?> _read(int index) async {
    try {
      final slot=_slot(index);
      if (await FileSystemEntity.type(slot.path,followLinks:false)!=FileSystemEntityType.file ||
          await slot.length()>1024) return null;
      final row=jsonDecode(await slot.readAsString());
      if (row is! Json || row['format']!='astra-capture-1' || row['file']!=id) return null;
      final order=row['revision'],count=row['length'];
      if (order is! int || order<=0 || order%2!=index || count is! int || count<=0 ||
          row['sample'] is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(row['sample'] as String)) return null;
      for (final name in const ['head','tail']) {
        final n=row[name];
        if (n is! int || n<=0 || n>4096 || n>count) return null;
      }
      return row;
    } on FileSystemException {return null;}
      on FormatException {return null;}
  }

  // A journal position beyond the joined file is useful only when the
  // complete final sample still exists in one identifiable surviving part.
  // Verify that position against both pieces before considering its predecessor.
  Future<bool> _matchesSplitEnd(File original,Json row) async {
    final length=row['length'] as int,tail=row['tail'] as int;
    final prefix=original.path+'.chunk-';
    File? last;
    var offset=0;
    await for (final part in original.parent.list(followLinks:false)) {
      if (!part.path.startsWith(prefix)) continue;
      final raw=part.path.substring(prefix.length);
      final start=int.tryParse(raw);
      if (part is! File || start==null || start<=0 || start.toString()!=raw) return false;
      if (start>length-tail || await part.length()<length-start) continue;
      if (last!=null) return false;
      last=part;
      offset=start;
    }
    if (last==null) return false;
    final value=await _fingerprint(original,last,length,offset,row['head'] as int,tail,paired:row['paired']==true);
    return value==row['sample'];
  }

  Future<int> confirmed(File original,int size) async {
    confirmedPair=false;
    if (size<=0 || !DiskArchive._valid.hasMatch(id) ||
        !const {'flv','ts','mp4','aac'}.contains(id.split('.')[1]) || !id.endsWith('.part')) return 0;
    final key=id.split('.').first;
    if (archive._active.contains(key) || archive._recovery.containsKey(key)) return 0;
    final joined=archive._scannedParts.contains(id);
    if (!joined && !archive._interruptedJoins.contains(id)) return 0;
    final a=await _read(0),b=await _read(1);
    final latest=a==null?b:b==null || (a['revision'] as int)>(b['revision'] as int)?a:b;
    if (latest==null) return 0;
    try {
      if (await original.length()!=size) return 0;
      var row=latest;
      if ((latest['length'] as int)>size) {
        final previous=identical(latest,a)?b:a;
        if (joined || previous==null || (previous['length'] as int)>size ||
            (previous['revision'] as int)+1!=latest['revision'] || previous['paired']!=latest['paired'] ||
            !await _matchesSplitEnd(original,latest)) return 0;
        row=previous;
      }
      final length=row['length'] as int;
      if (!joined && !await _CaptureWriter.prefixBeforePieces(original,length)) return 0;
      final paired=row['paired']==true;
      final value=await _fingerprint(original,original,length,0,row['head'] as int,row['tail'] as int,
          paired:paired);
      if (value!=row['sample'] || await original.length()!=size) return 0;
      confirmedPair=paired;
      return length;
    } on FileSystemException {return 0;}
      on FormatException {return 0;}
  }

  Future<void> retire() async {
    if (!DiskArchive._valid.hasMatch(id) || !id.endsWith('.part')) return;
    for (var n=0;n<2;n++) {
      try {
        if (!_created.contains(n) && await _read(n)==null) continue;
        final slot=_slot(n);
        if (await FileSystemEntity.type(slot.path,followLinks:false)==FileSystemEntityType.file) {
          await slot.delete();
        }
      } on FileSystemException {
        // No conversion is dispatched in the absence of a matching partial.
      }
    }
  }
}

extension _MarkCompleteMedia on _Capture {
  Future<void> _checkpoint({required bool segmented,bool force=false}) async {
    final id=_openId,writer=_output;
    if (id==null || writer==null || !_hasSegments || _writingSegment) return;
    final journal=_journal??=_CaptureJournal(archive,id);
    // On direct video this path is visited once per input block at most.
    await journal.mark(writer,bytes,segmented:segmented,force:force,paired:_readingPair);
  }
}

/// Keep the interruption badge if the user exports or removes the source.
/// This is informational only and never grants permission to start a job.
extension _RecoveryNotice on DiskArchive {
  File _notice(String id) => File(_under(folder,'.recovered-'+id+'.json'));

  Future<void> _noteRecovery(File video,String id) async {
    try {
      final file=_notice(id);
      final size=await video.length();
      final hash=await this._sample(video,id,size);
      if (hash==null) return;
      await folder.create(recursive:true);
      await file.create(exclusive:true);
      await file.writeAsString(jsonEncode({
        'format':'astra-recovered-1','id':id,'size':size,'sample':hash,
      }),flush:true);
    } on FileSystemException {
      // The MP4 is already published. A note must not turn this into a failure.
    }
  }

  Future<bool> _matchesRecoveryNote(File video,String id,int size) async {
    if (!id.endsWith('.mp4') || !DiskArchive._valid.hasMatch(id)) return false;
    try {
      final file=_notice(id);
      if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
          await file.length()>1024) return false;
      final row=jsonDecode(await file.readAsString());
      return row is Json && row['format']=='astra-recovered-1' && row['id']==id &&
          row['size']==size && row['sample'] is String &&
          row['sample']==await this._sample(video,id,size);
    } on FileSystemException {return false;}
      on FormatException {return false;}
  }

  Future<bool> _readMovieState(File video,String id,int size,{required bool recoverText}) async {
    if (!id.endsWith('.mp4') || !DiskArchive._valid.hasMatch(id)) return false;
    final noted=await _matchesRecoveryNote(video,id,size);
    if (noted && !recoverText) return true;
    // A power loss immediately after rename can precede the interruption
    // note. The earlier private pair still identifies this exact output.
    final row=await this._receipt(this._pair(id),'astra-pair-1',id);
    // Reuse the existing pair lookup. Only an interrupted text publication
    // should reserve the take, never a routine refresh of the library.
    if (recoverText && row?['text'] is Map && size>0) {
      final key=id.split('.').first;
      try {
        if (await FileSystemEntity.type(_side(key,'timeline.json').path,followLinks:false)==FileSystemEntityType.notFound &&
            !_active.contains(key) && !_recovery.containsKey(key) && _mutating.add(key)) {
          try {
            await this._finishText(key);
          } finally {
            _mutating.remove(key);
          }
        }
      } on FileSystemException {
        // The movie remains available even when sidecar storage is offline.
      }
    }
    if (noted) return true;
    final source=row?['source'];
    if (source is! String || !DiskArchive._valid.hasMatch(source) || !source.endsWith('.part') ||
        source.split('.').first!=id.split('.').first) return false;
    return this._matchesBytes(row,video,id,size);
  }
}
