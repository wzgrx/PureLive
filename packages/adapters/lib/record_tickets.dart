part of 'recordings.dart';

/// A pending conversion belongs to this installation. Never accept a request
/// for automatic processing from a sidecar on a removable recording volume.
extension _ExportTickets on DiskArchive {
  File _ticket(String id) {
    if (!DiskArchive._valid.hasMatch(id) || id.endsWith('.part') || id.endsWith('.mp4')) {
      throw const FormatException('无效的转封装任务');
    }
    return File(_under(folder,'.pending-'+id+'.json'));
  }

  // Bounded IO even for multi-hour recordings. A sample is a file identity
  // check, not a claim that the whole stream is decodable.
  Future<String?> _sample(File source,String id,int length) =>
      _movieIdentity(source, id, length, bindPath: true);

  static Future<String?> _movieIdentity(File source, String id, int length,
      {required bool bindPath}) async {
    if (length<=0 || await FileSystemEntity.type(source.path,followLinks:false)!=FileSystemEntityType.file) {
      return null;
    }
    final handle=await source.open();
    try {
      if (await handle.length()!=length) return null;
      final data=BytesBuilder(copy:false);
      data.add(utf8.encode(id+'|'+length.toString()+'|'));
      // Private tickets stay tied to their archive. Caption logs move with
      // their movie and must still match its first, middle and last bytes.
      if (bindPath) {
        final parts=source.parent.uri.pathSegments.where((p)=>p.isNotEmpty).toList();
        if (parts.length<4) return null;
        data.add(utf8.encode(jsonEncode(parts.sublist(parts.length-4))));
      }
      const step=8192;
      for (final (start,size) in length<=3*step ? [(0,length)] : [
        (0,step),((length-step)~/2,step),(length-step,step)
      ]) {
        await handle.setPosition(start);
        final bytes=await handle.read(size);
        if (bytes.length!=size) return null;
        data.add(bytes);
      }
      if (await handle.length()!=length) return null;
      return sha256.convert(data.takeBytes()).toString();
    } finally {
      await handle.close();
    }
  }

  // This receipt only authorizes publication of bytes that already passed
  // the writer's final checks. It is never an instruction to run an encoder.
  File _seal(String id) {
    if (!DiskArchive._valid.hasMatch(id) || id.endsWith('.part')) {
      throw const FormatException('文件标识错误');
    }
    return File(_under(folder,'.sealed-'+id+'.json'));
  }

  Future<Map<String,dynamic>?> _receipt(File file,String format,String id) async {
    try {
      if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file ||
          await file.length()>1024) return null;
      final data=jsonDecode(await file.readAsString());
      if (data is Map<String,dynamic> && data['format']==format && data['file']==id) return data;
    } on FileSystemException {return null;}
      on FormatException {return null;}
    return null;
  }

  Future<void> _retireReceipt(File file,String format,String id) async {
    try {
      if (await _receipt(file,format,id)!=null) await file.delete();
    } on FileSystemException {
      // An obsolete receipt cannot publish anything without matching bytes.
    }
  }

  // Capture can complete while the library is closing. The preference
  // read must not prevent publication of an otherwise complete recording.
  bool get _wantsRemux {
    try {return settings?.remuxOnFinish==true;} catch (_) {return false;}
  }

  // Keep the final receipt name free until the whole file is durable.
  // A short write or an interrupted close previously left an empty ticket
  // on disk that looked occupied on the next exclusive create.
  Future<bool> _commitReceipt(File target,Map<String,Object> payload,{String? replacePair}) async {
    await folder.create(recursive:true);
    final next=File(target.path+'.tmp-'+DateTime.now().microsecondsSinceEpoch.toString());
    await next.create(exclusive:true);
    var published=false;
    try {
      await next.writeAsString(jsonEncode(payload),flush:true);
      if (replacePair!=null) await _retireReceipt(target,'astra-pair-1',replacePair);
      if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound) return false;
      await next.rename(target.path);
      published=true;
      return true;
    } finally {
      if (!published) {
        try {
          if (await FileSystemEntity.type(next.path,followLinks:false)==FileSystemEntityType.file) await next.delete();
        } on FileSystemException {}
      }
    }
  }

  // Both encoders publish through the same receipt and recovery protocol.
  // A completed take blocked by a collision can be retried on the next scan.
  Future<void> _publishCapture(File partial,String id,int length,{required bool paired}) async {
    final target=_path(id);
    await _sealExport(partial,id,length,paired:paired);
    if (await FileSystemEntity.type(partial.path,followLinks:false)!=FileSystemEntityType.file ||
        await partial.length()!=length) {
      throw const Failure(Problem.decoder,'原片已发生变化，已保留录制文件');
    }
    if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound) {
      throw const Failure(Problem.decoder,'同名原片已存在，当前录制已单独保留');
    }
    await partial.rename(target.path);
    await _clearSeal(id);
  }

  Future<void> _sealExport(File source,String id,int length,{required bool paired}) async {
    final pending=!id.endsWith('.mp4') && _wantsRemux;
    try {
      final hash=await _sample(source,id,length);
      if (hash==null) return;
      await _commitReceipt(pending?_ticket(id):_seal(id),{
        'format':pending?'astra-export-1':'astra-sealed-1',
        'file':id,'size':length,'sample':hash,if (paired) 'paired':true,
      });
    } on FileSystemException {
      // A failure here must never suppress normal publication. The recorder
      // also maintains a preference-backed queue for pending conversions.
    }
  }

  Future<bool> _matchesExport(File source,String id,int length) async {
    if (id.endsWith('.mp4') || id.endsWith('.part')) return false;
    final row=await _receipt(_ticket(id),'astra-export-1',id);
    return _matchesBytes(row,source,id,length);
  }

  Future<bool> _matchesBytes(Map<String,dynamic>? row,File source,String id,int length) async {
    if (row==null || row['size']!=length || row['sample'] is! String) return false;
    try {
      return row['sample']==await _sample(source,id,length);
    } on FileSystemException {return false;}
  }

  Future<void> _clearSeal(String id)=>_retireReceipt(_seal(id),'astra-sealed-1',id);

  Future<void> _clearTicket(String id) async {
    if (id.endsWith('.part') || id.endsWith('.mp4')) return;
    try {
      final ticket=_ticket(id);
      if(await FileSystemEntity.type(ticket.path,followLinks:false)==FileSystemEntityType.file) {
        await ticket.delete();
      }
    } on FileSystemException {
      // The target already exists. A subsequent retry will recognize that
      // completed MP4 and can retire the receipt without converting twice.
    }
  }

  // A playable sibling is not proof of a completed export. Record both
  // identities in the private archive before the atomic, same-folder rename.
  // A restart after rename can then finish the queue without encoding again.
  File _pair(String id) {
    if (!DiskArchive._valid.hasMatch(id)) throw const FormatException('文件标识错误');
    return File(_under(folder,'.paired-'+id.split('.').first+'.mp4.json'));
  }

  // A restored prefix does not consume the rest of its source. After a
  // restart keep even newly accessible chunks untouched while the paired
  // recovery output still exists.
  Future<bool> _hasRecoveredPrefix(File original,String id) async {
    final row=await _receipt(_pair(id),'astra-pair-1',id);
    final source=original.uri.pathSegments.last;
    if (row==null || row['source']!=source || !source.endsWith('.part')) return false;
    final length=row['sourceSize'],prefix=row['prefix'],size=row['size'];
    if (length is! int || prefix is! int || prefix<=0 || prefix>length || size is! int ||
        row['sourceSample'] is! String) return false;
    return await _matchesBytes(row,_path(id),id,size) && row['sourceSample']==await _sample(original,source,length);
  }

  Future<bool> _rememberPair(CapturedFile file,File original,File candidate,String id,
      {_TextStage? text}) async {
    try {
      final bytes=await candidate.length();
      final input=await _sample(original,file.id,file.size);
      final output=await _sample(candidate,id,bytes);
      if (input==null || output==null) return false;
      return await _commitReceipt(_pair(id),{
        'format':'astra-pair-1','file':id,'size':bytes,'sample':output,
        'source':file.id,'sourceSize':file.size,'sourceSample':input,
        'prefix':file.recoveryBytes,'staged':candidate.uri.pathSegments.last,
        if (text != null) 'text':text.receipt,
      },replacePair:id);
    } on FileSystemException {
      // Normal exports may still publish. A recovered prefix requires
      // durable evidence that it came from an interrupted source.
      return false;
    }
  }

  Future<bool> _matchesPair(CapturedFile file,File original,File output,String id) async {
    final row=await _receipt(_pair(id),'astra-pair-1',id);
    if (row==null || row['source']!=file.id || row['sourceSize']!=file.size ||
        row['sourceSample'] is! String || row['size'] is! int ||
        file.recoveryBytes>0 && row['prefix']!=file.recoveryBytes) return false;
    try {
      if (row['sourceSample']!=await _sample(original,file.id,file.size)) return false;
      return await _matchesBytes(row,output,id,row['size'] as int);
    } on FileSystemException {return false;}
  }

  /// Only the private receipt may identify a finalized file stranded before
  /// publication. Never infer consent from a directory glob or accept a path
  /// from the receipt. Use the original take's directory and a strict leaf.
  Future<File?> _stagedPair(CapturedFile file,File original,String id,int tracks) async {
    final row=await _receipt(_pair(id),'astra-pair-1',id);
    final leaf=row?['staged'];
    if (leaf is! String || row?['prefix']!=file.recoveryBytes ||
        !leaf.startsWith(id.split('.').first+'.repack-') ||
        !RegExp(r'^[0-9]+\.repack-[0-9]{1,20}(?:-local)?\.mp4$').hasMatch(leaf)) return null;
    final candidate=File(_under(original.parent,leaf));
    if (!await _matchesPair(file,original,candidate,id) ||
        !await DiskArchive._looksPlayable(candidate,tracks:tracks)) return null;
    return candidate;
  }

  Future<void> _forgetPair(String source) async {
    final id=source.split('.').first+'.mp4';
    final receipt=_pair(id);
    final row=await _receipt(receipt,'astra-pair-1',id);
    if (row!=null && (source==id || row['source']==source)) {
      final stage=_TextStage.restore(_path(id),id.split('.').first,row);
      if (stage!=null) await stage.discard();
      await _retireReceipt(receipt,'astra-pair-1',id);
    }
  }

  // False keeps publication eligible for a later scan, e.g. after the user
  // has moved a conflicting target. Never replace an existing file.
  Future<bool> _publishSealed(File partial) async {
    final path=partial.uri.pathSegments.last;
    if (!path.endsWith('.part')) return true;
    final id=path.substring(0,path.length-5);
    final target=_path(id);
    final size=await partial.length();
    final row=await _receipt(_seal(id),'astra-sealed-1',id);
    final ready=await _matchesBytes(row,partial,id,size);
    if (!ready && !await _matchesExport(partial,id,size)) return true;
    if (id.endsWith('.mp4') &&
        !await DiskArchive._looksPlayable(partial,tracks:row?['paired']==true?_movieBoth:0)) return true;
    if (await FileSystemEntity.type(partial.path,followLinks:false)!=FileSystemEntityType.file ||
        await partial.length()!=size ||
        await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound) return false;
    await partial.rename(target.path);
    if (ready) await _clearSeal(id);
    await _CaptureJournal(this,path).retire();
    return true;
  }
}
