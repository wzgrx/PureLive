import 'dart:async';
import 'dart:collection' show ListQueue, UnmodifiableSetView;
import 'routes.dart';
import 'hls_ranges.dart';
import 'hls_session.dart';
import 'live_sequence.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart' show sha256, Digest;
import 'package:pinyindart/pinyindart.dart' show getPinyin;

part 'record_storage.dart';
part 'record_messages.dart';
part 'record_transcript.dart';
part 'record_library.dart';
part 'record_parts.dart';
part 'record_tickets.dart';
part 'record_checkpoint.dart';
part 'record_hls.dart';
part 'record_direct.dart';
part 'record_aac.dart';
part 'record_codec.dart';
part 'record_boxes.dart';
part 'record_flv.dart';
part 'record_caption_log.dart';
part 'record_fragments.dart';
part 'record_fragment_pair.dart';
part 'record_paired_hls.dart';
part 'record_paired_ts.dart';
part 'record_transport.dart';
part 'mirror_clip.dart';

typedef PackageVideo = Future<void> Function(File source, File temporary);

final class DiskArchive implements PairedHlsArchive,ArchiveRetention,TranscriptArchive,OlderRecordingArchive {
  DiskArchive(Directory folder,{this.packager,this.settings,this.findOlder,this.canBrowseOlder=false,
      Future<Directory?> Function()? pick})
      :_folders=_ArchiveFolders(folder,settings,pick);
  final _ArchiveFolders _folders;
  final Future<List<Directory>?> Function(bool browse)? findOlder;
  @override final bool canBrowseOlder;
  bool _importing=false;
  @override Future<RecordingSelection?> olderRecordings({
      required bool browse,required bool Function() cancelled})=>
      this._planOlder(browse,cancelled);
  @override
  bool get canChooseFolder=>_folders.picker!=null;
  @override
  String get folderPath=>_folders.current.path;
  @override
  bool inFolder(String take,String folder)=>_folders.roots[take]==folder;
  @override
  Future<bool> changeFolder({required bool reset})=>_folders.select(reset:reset);
  int _lastKey=0;
  String allocateKey() {
    final now=DateTime.now().microsecondsSinceEpoch;
    _lastKey=now>_lastKey?now:_lastKey+1;
    // A copied library can include takes from another machine or clock.
    while (_folders.paths.containsKey(_lastKey.toString())) {
      _lastKey++;
    }
    return _lastKey.toString();
  }
  final Library? settings;
  Directory get folder=>_folders.fallback;
  final PackageVideo? packager;
  final _active = <String>{};
  final _recovery=<String,Future<void>>{};
  final _mutating=<String>{};

  /// A foreground action, background conversion and retention sweep can
  /// target different extensions of the same take. Reserve the whole take.
  Future<T> _withTake<T>(CapturedFile file,Future<T> Function() action) async {
    final key=file.id.split('.').first;
    if (_active.contains(key) || _recovery.containsKey(key) || !_mutating.add(key)) {
      throw const Failure(Problem.unavailable,'同场文件处理中，请稍后重试');
    }
    try {
      return await action();
    } finally {_mutating.remove(key);}
  }

  Future<bool> _sameMedia(File target,CapturedFile file) async {
    if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.file ||
        await target.parent.resolveSymbolicLinks()!=_archivePath(target.parent)) return false;
    final stat=await target.stat();
    return stat.type==FileSystemEntityType.file && stat.size==file.size &&
        (file.modified==null || file.modified==stat.modified);
  }
  final _scannedParts=<String>{};
  final _interruptedJoins=<String>{};
  Future<void> _recover(String key,File file) async {
    final id=file.uri.pathSegments.last;
    _interruptedJoins.remove(id);
    final metadata=_side(key,'json');
    if(await FileSystemEntity.type(metadata.path,followLinks:false)!=FileSystemEntityType.file ||
        await metadata.length()>32768) return;
    final data=jsonDecode(await metadata.readAsString());
    if(data is! Map || data['archive']!='astra-1' || data['id']!=key) return;
    if (await this._hasRecoveredPrefix(file,key+'.mp4')) {
      _scannedParts.add(id);
      return;
    }
    try {
      await _CaptureWriter.join(file);
    } on Failure {
      _interruptedJoins.add(id);
      rethrow;
    } on FileSystemException {
      _interruptedJoins.add(id);
      rethrow;
    }
    if (await this._publishSealed(file)) _scannedParts.add(id);
  }
  static final _valid = RegExp(
    r'^[0-9]+\.(?:flv|mp4|ts|mkv|aac|webm|m4a|mp3)(?:\.part)?$',
  );
  File _path(String id) {
    if (!_valid.hasMatch(id)) throw const FormatException('文件标识错误');
    return File(_under(_folders.paths[id.split('.').first]??folder,id));
  }

  File _side(String base, String ext) =>
      File(_under(_folders.paths[base]??folder,base+'.'+ext));
  @override
  CaptureHandle begin(
    Room room,
    Line line, {
    required int limit,
    Stream<ChatEvent>? messages,
    required bool gifts,
  }) {
    if (!['http', 'https'].contains(line.uri.scheme) ||
        line.uri.userInfo.isNotEmpty)
      throw const Failure(Problem.unsupported, '仅支持 HTTP 和 HTTPS 直播流录制');
    final id=allocateKey();
    _active.add(id);
    final job = _Capture(this, id, room, line, limit);
    job.result = job
        .run(messages, gifts)
        .whenComplete(() => _active.remove(id));
    return job;
  }

  Future<CapturedFile> info(String id) => _info(id, recoverText: false);

  Future<CapturedFile> _info(String id, {required bool recoverText}) async {
    final f = _path(id);
    final key = id.split('.').first;
    String identity = '', name = '本地录制';
    var probeAudio=false;
    TranscriptInfo? transcript;
    String? origin;
    var importOrder='';
    DateTime? recorded;
    try {
      final metadata=_side(key,'json');
      if (await FileSystemEntity.type(metadata.path,followLinks:false)==FileSystemEntityType.file &&
          await metadata.length()<=32768) {
        final data=jsonDecode(await metadata.readAsString());
        if (data is Map) {
          identity=data['key'] as String;
          name=data['host'] as String;
          probeAudio=data['archive']=='astra-1' && data['id']==key && data['probeAudio']==true;
          if (data['archive']=='astra-1' && data['id']==key &&
              data['origin'] is String && RegExp(r'^[a-f0-9]{64}$').hasMatch(data['origin'] as String)) {
            origin=data['origin'] as String;
            importOrder=_OlderClips.checkedOrder(data['originalOrder']);
            final time=data['recorded'];
            if (time is int && time>0 && time<32503680000000) {
              recorded=DateTime.fromMillisecondsSinceEpoch(time);
            }
          }
          transcript=await this._inspectTranscript(key,data);
        }
      }
    } catch (_) {}
    final snapshot=await f.stat();
    if(snapshot.type!=FileSystemEntityType.file) throw const Failure(Problem.unavailable,'录制文件已移动');
    final size=snapshot.size;
    final partial=id.endsWith('.part');
    final checkpoint=partial && origin==null && !_active.contains(key)
        ? await _CaptureJournal(this,id).confirmed(f,size) : 0;
    // An existing MP4 may be unrelated. Only a matching export receipt
    // can acknowledge a checkpoint after an interrupted conversion.
    final pending=checkpoint>0 && this._wantsRemux;
    return CapturedFile(
      id,
      identity,
      name,
      recorded??DateTime.fromMicrosecondsSinceEpoch(int.parse(key)),
      size,
      incomplete: partial,
      probeAudio:probeAudio,modified:snapshot.modified,
      recoveryBytes:checkpoint,
      recovered:await this._readMovieState(f,id,size,recoverText:recoverText),
      pendingRemux: partial?pending:await this._matchesExport(f,id,size),
      transcript:transcript,importIdentity:origin,importOrder:importOrder,
    );
  }

  @override
  Future<Uri> transcriptFor(CapturedFile file) async {
    final media=_path(file.id);
    final key=file.id.split('.').first;
    final expected=file.transcript;
    if (expected==null || _active.contains(key) || _recovery.containsKey(key) ||
        await FileSystemEntity.type(media.path,followLinks:false)!=FileSystemEntityType.file ||
        await media.length()!=file.size || await this._currentTranscript(key)!=expected) {
      throw const Failure(Problem.unavailable,'录制或弹幕文件已变化，请刷新后重试');
    }
    return _side(key,expected.format.extension).absolute.uri;
  }

  @override
  Future<List<CapturedFile>> list()=>_list(recover:true);

  Future<List<CapturedFile>> _list({required bool recover,String? only}) async {
    final files=<CapturedFile>[];
    final visited=<String>{};
    await for(final f in _folders.scan(only:only)) {
      var name = f.uri.pathSegments.last;
      if (!_valid.hasMatch(name) || _active.contains(name.split('.').first))
        continue;
      try {
        final key=name.split('.').first;
        if(recover && name.endsWith('.part') && !_scannedParts.contains(name) && !_mutating.contains(key) &&
            f.parent.path!=folder.path) {
          try {
            await (_recovery[key]??=_recover(key,f).whenComplete(() {_recovery.remove(key);}));
          } catch (_) {
            // Keep the readable prefix available for export even when a
            // damaged or missing piece prevents full recovery.
          }
        }
        // The directory iterator may observe either or both names if a
        // sealed partial was published by this scan or by a concurrent one.
        if (recover && name.endsWith('.part') && !await f.exists()) {
          name=name.substring(0,name.length-5);
          if (await FileSystemEntity.type(_path(name).path,followLinks:false)!=FileSystemEntityType.file) continue;
        }
        if (visited.contains(name)) continue;
        final clip = await _info(name, recoverText: recover);
        if (clip.size > 0 && visited.add(name)) files.add(clip);
      } catch (_) {}
    }
    return files..sort((a, b) => b.created.compareTo(a.created));
  }

  @override
  Room open(CapturedFile file) {
    final media = _path(file.id);
    if (FileSystemEntity.typeSync(media.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw const Failure(Problem.unavailable, '录制文件已移动');
    return Room(
      CapturedFile.playbackId(file.id),
      name: file.name,
      title: '本地录制',
      // Older mixed-media recordings predate the probe flag. Never assume
      // every recording by the same presenter contains the same tracks.
      probeRecordedAudio:file.probeAudio || const {'aac','m4a','mp3'}.contains(file.id.split('.')[1]) ||
          file.roomKey.startsWith('kilakila:') ||
          file.roomKey.startsWith('looklive:') || file.roomKey.startsWith('missevan:'),
      link: media.absolute.uri,
      status: Broadcast.replay,
    );
  }

  @override
  Future<void> remove(CapturedFile file)=>_withTake(file,()=>_deleteMedia(file));

  Future<void> _deleteMedia(CapturedFile file,{bool Function()? permitted,
      void Function(String id)? removed}) async {
    final key = file.id.split('.').first;
    final target = _path(file.id);
    if(file.incomplete) {
      await for(final item in target.parent.list(followLinks:false)) {
        if(item is File && item.path.startsWith(target.path+'.chunk-')) {
          throw const Failure(Problem.unavailable,'仍有分段等待合并，请保留原片');
        }
      }
    }
    final transcript=file.transcript;
    if (await this._currentTranscript(key)!=transcript) {
      throw const Failure(Problem.unavailable,'录制弹幕已经变化，请刷新后再删除');
    }
    final ownedText = file.id.endsWith('.mp4') ? await this._ownedText(key, target) : null;
    final clearNote=file.recovered && await this._matchesRecoveryNote(target,file.id,file.size);
    // Removing an unrelated namesake must not invalidate a staged export.
    final clearPair=!file.id.endsWith('.mp4') || await this._matchesBytes(
        await this._receipt(this._pair(file.id),'astra-pair-1',file.id),target,file.id,file.size);
    if (!await _sameMedia(target,file)) {
      throw const Failure(Problem.unavailable,'录制文件已变化，请刷新后再删除');
    }
    // Re-read consent, player holds and the capacity setting synchronously
    // after all I/O. The take reservation belongs to this call.
    if (permitted!=null && !permitted()) {
      throw const Failure(Problem.unavailable,'同场文件处理中，请稍后重试');
    }
    await target.delete();
    removed?.call(file.id);
    if (ownedText != null) await this._retireText(key, ownedText);
    if (clearNote) {
      try {await this._notice(file.id).delete();} on FileSystemException {}
    }
    if (clearPair) await this._forgetPair(file.id);
    if (file.incomplete) {
      _scannedParts.remove(file.id);
      _interruptedJoins.remove(file.id);
      await _CaptureJournal(this,file.id).retire();
      final source=file.id.substring(0,file.id.length-5);
      await this._clearSeal(source);
      if (!await _path(source).exists()) await this._clearTicket(source);
    } else {
      final partial=file.id+'.part';
      if (await _path(partial).exists()) {
        // A conflicting sibling can be removed while the private publication
        // receipt still identifies the sealed partial. Let the next scan retry.
        _scannedParts.remove(partial);
      } else {
        await this._clearSeal(file.id);
        await this._clearTicket(file.id);
      }
    }
    await for(final sibling in target.parent.list(followLinks:false)) {
      final name=sibling.uri.pathSegments.last;
      if(sibling is File && _valid.hasMatch(name) && name.split('.').first==key) return;
    }
    if (transcript!=null && await this._currentTranscript(key)==transcript) {
      await _side(key,transcript.format.extension).delete();
    }
    final meta=_side(key,'json');
    if (await FileSystemEntity.type(meta.path,followLinks:false)==FileSystemEntityType.file) {
      await meta.delete();
    }
  }

  @override
  Future<int> prune(int targetBytes,bool Function(String id) protect) async {
    final preview=await prepareRetention(targetBytes,protect);
    return preview.apply();
  }

  @override
  Future<ArchiveCleanup> prepareRetention(int targetBytes,bool Function(String id) protect) async {
    if (targetBytes<=0) return ArchiveCleanup(folderPath,0,0,() async=>0);
    return _prepare(protect,ceiling:targetBytes);
  }

  @override
  Future<ArchiveCleanup> previewCleanup(bool Function(String id) protect)=>
      _prepare(protect);

  /// A confirmation covers only the exact files enumerated in this visit.
  /// Never include previous roots, unfinished joins or unmarked imports.
  Future<ArchiveCleanup> _prepare(bool Function(String id) protect,{int? ceiling}) async {
    final selected=folderPath;
    final root=_archivePath(Directory(selected));
    final prefix=root.endsWith(Platform.pathSeparator)?root:root+Platform.pathSeparator;
    final groups=<String,List<CapturedFile>>{};
    var total=0;
    for(final file in await _list(recover:false,only:selected)) {
      final key=file.id.split('.').first;
      final location=_folders.paths[key];
      if(!inFolder(key,selected) || location==null || !_archivePath(location).startsWith(prefix)) continue;
      final group=groups[key]??=[];
      if (group.isEmpty) total+=file.transcript?.bytes??0;
      group.add(file);
      total+=file.size;
    }
    bool current()=>_archivePath(_folders.current)==root;
    bool protected(String key,List<CapturedFile> group)=>!current() || _active.contains(key) ||
        _recovery.containsKey(key) || group.any((f)=>f.incomplete || f.pendingRemux || protect(f.id));
    bool busy(String key,List<CapturedFile> group)=>_mutating.contains(key) || protected(key,group);
    Future<bool> intact(String key,List<CapturedFile> group) async {
      if(busy(key,group)) return false;
      try {
        final meta=_side(key,'json');
        if(await FileSystemEntity.type(meta.path,followLinks:false)!=FileSystemEntityType.file ||
            await meta.length()>32768) return false;
        final real=await meta.resolveSymbolicLinks();
        if(!real.startsWith(prefix) || real!=_archivePath(meta)) return false;
        final tag=jsonDecode(await meta.readAsString());
        if(tag is! Map || tag['archive']!='astra-1' || tag['id']!=key) return false;
        final log=await this._inspectTranscript(key,tag);
        if (group.any((item)=>item.transcript!=log)) return false;
        final expected={for(final item in group) item.id};
        await for(final sibling in meta.parent.list(followLinks:false)) {
          final name=sibling.uri.pathSegments.last;
          if(!name.startsWith(key+'.')) continue;
          if(name.contains('.chunk-') || name.endsWith('.part') ||
              name.startsWith(key+'.repack-') || name.startsWith(key+'.recover-')) return false;
          if(_valid.hasMatch(name) && (sibling is! File || !expected.remove(name))) return false;
        }
        // Never treat two files as one disposable take merely because
        // someone placed an unrelated MP4 next to an original.
        if (group.length>1) {
          final mp4=group.where((f)=>f.id.endsWith('.mp4')).firstOrNull;
          if (group.length!=2 || mp4==null) return false;
          final source=group.firstWhere((f)=>f.id!=mp4.id);
          final original=_path(source.id),output=_path(mp4.id);
          if (!await this._matchesPair(source,original,output,mp4.id)) return false;
          // An old export receipt proves the files belong together, not that
          // the previous exporter preserved every declared stream.
          final expectedTracks=await _expectedTracks(original,source.id.split('.')[1],source.size);
          if (!await _looksPlayable(output,tracks:expectedTracks)) return false;
        }
        return expected.isEmpty && !busy(key,group);
      } on FileSystemException {return false;}
      on FormatException {return false;}
      on Failure {return false;}
    }
    final planned=<String,List<CapturedFile>>{};
    final timestamps=<String,DateTime>{};
    var bytes=0,count=0;
    // Automatic retention keeps the latest take, even if larger than the budget.
    final candidates=groups.entries.skip(ceiling==null?0:1).toList().reversed;
    for(final entry in candidates) {
      if(!current() || ceiling!=null && total-bytes<=ceiling) break;
      if(!await intact(entry.key,entry.value)) continue;
      var valid=true;
      for(final file in entry.value) {
        final stat=await _path(file.id).stat();
        if(stat.type!=FileSystemEntityType.file || stat.size!=file.size ||
            stat.modified!=file.modified) { valid=false; break; }
        timestamps[file.id]=stat.modified;
      }
      if(!valid) continue;
      planned[entry.key]=entry.value;
      count+=entry.value.length;
      bytes+=entry.value.fold<int>(0,(n,f)=>n+f.size)+(entry.value.first.transcript?.bytes??0);
    }
    bool consumed=false;
    final removed=<String>{};
    Future<int> apply() async {
      if(consumed || !current()) return 0;
      consumed=true;
      for(final entry in planned.entries) {
        if(!current()) break;
        if(!await intact(entry.key,entry.value)) continue;
        // Revalidate all siblings before deleting the first. An unchanged
        // MP4 must never authorize removal of a replaced original (or vice versa).
        var unchanged=true;
        for(final file in entry.value) {
          try {
            if (!await _sameMedia(_path(file.id),file)) {unchanged=false;break;}
          } on FileSystemException {unchanged=false;break;}
        }
        if(!unchanged || busy(entry.key,entry.value)) continue;
        // Remove the derivative first. On a partial failure the source stays.
        final ordered=entry.value.toList()..sort((a,b)=>
            (a.id.endsWith('.mp4')?0:1).compareTo(b.id.endsWith('.mp4')?0:1));
        for(final file in ordered) {
          try {
            final target=_path(file.id);
            if(await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.file) break;
            final stat=await target.stat();
            if(stat.size!=file.size || stat.modified!=timestamps[file.id] ||
                busy(entry.key,entry.value)) break;
            await _withTake(file,()=>_deleteMedia(file,
                permitted:()=>!protected(entry.key,entry.value),removed:removed.add));
          } on FileSystemException {break;}
          on FormatException {break;}
          on Failure {break;}
        }
      }
      return removed.length;
    }
    return ArchiveCleanup(root,count,bytes,apply,removedIds:UnmodifiableSetView(removed));
  }

  @override
  Future<CapturedFile> remux(CapturedFile file)=>_withTake(file,()=>_remux(file));

  Future<CapturedFile> _remux(CapturedFile file) async {
    final key = file.id.split('.').first;
    final id = key + '.mp4';
    final target = _path(id);
    final partial=file.id.endsWith('.part');
    final point=file.recoveryBytes;
    final journal=point==0?null:_CaptureJournal(this,file.id);
    if (_active.contains(key) || _recovery.containsKey(key) || point<0 || point>file.size ||
        partial!=file.incomplete || point>0 && !partial || partial && file.pendingRemux && point==0) {
      throw const Failure(Problem.unavailable,'原片已发生变化，已取消自动转封装');
    }
    final original = _path(file.id);
    if (await FileSystemEntity.type(original.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw const Failure(Problem.unavailable, '录制文件已变化，请刷新后再试');
    final modified=await original.lastModified();
    Future<void> confirm() async {
      if (_active.contains(key) || _recovery.containsKey(key) ||
          !await _sameMedia(original,file) || await original.lastModified()!=modified ||
          journal!=null && await journal.confirmed(original,file.size)!=point ||
          !partial && file.pendingRemux && !await this._matchesExport(original,file.id,file.size)) {
        throw const Failure(Problem.unavailable,'原片已发生变化，已取消自动转封装');
      }
    }
    await confirm();
    final format=file.id.split('.')[1];
    // A paired fMP4 is already muxed. After a restart its file suffix
    // alone cannot tell us whether a missing audio track is an error.
    final tracks=journal?.confirmedPair==true ? _movieBoth :
        await _expectedTracks(original,format,point>0?point:file.size);
    // A removable volume can disappear after rename or while reading the
    // sidecar. Keep the retry receipt until the published file itself has
    // been identified, both after a fresh export and after an interruption.
    Future<CapturedFile> acknowledge(int size,{required bool paired}) async {
      if (partial && !paired) await this._noteRecovery(target,id);
      final output=await info(id);
      if (size<=0 || output.size!=size || point>0 && !output.recovered ||
          file.roomKey.isNotEmpty && output.roomKey!=file.roomKey ||
          !await _sameMedia(target,output) ||
          paired && !await this._matchesPair(file,original,target,id)) {
        throw const Failure(Problem.unavailable,'录制文件已变化，请刷新后再试');
      }
      if (partial && paired) await this._noteRecovery(target,id);
      await journal?.retire();
      await this._clearTicket(file.id);
      return output;
    }
    final existing=await FileSystemEntity.type(target.path,followLinks:false);
    if (existing!=FileSystemEntityType.notFound) {
      if (existing!=FileSystemEntityType.file ||
          file.id!=id && !await this._matchesPair(file,original,target,id)) {
        throw const Failure(Problem.unavailable,'同名 MP4 已存在，请移走后重试。原片已保留');
      }
      if (!await _looksPlayable(target,tracks:tracks)) {
        throw const Failure(Problem.decoder,'同名 MP4 未通过完整性检查，已保留原文件');
      }
      await confirm();
      if (file.id!=id && format=='flv') await this._finishText(key);
      return acknowledge(await target.length(),paired:file.id!=id);
    }
    File? retainedCandidate;
    _TextStage? textStage;
    Future<CapturedFile> publish(File candidate,{required bool resumed}) async {
      const collision=Failure(Problem.unavailable,'同名 MP4 已存在，请移走后重试。原片已保留');
      final before=await candidate.stat();
      await confirm();
      final paired=resumed || await this._rememberPair(file,original,candidate,id,text:textStage);
      // Once the receipt is durable, a temporary loss of the volume during
      // the final checks must not discard a completed, retryable stage.
      if (paired) retainedCandidate=candidate;
      await confirm();
      if (paired && !await this._matchesPair(file,original,candidate,id)) {
        throw const Failure(Problem.unavailable,'原片已发生变化，已取消自动转封装');
      }
      if (!paired && point>0) {
        throw const Failure(Problem.unavailable,'转封装失败，原片已保留，可稍后重试');
      }
      final after=await candidate.stat();
      if (await FileSystemEntity.type(candidate.path,followLinks:false)!=FileSystemEntityType.file ||
          before.type!=FileSystemEntityType.file || before.size<=0 ||
          after.size!=before.size || after.modified!=before.modified) {
        throw const Failure(Problem.decoder,'MP4 转封装未完成，已保留原片');
      }
      if (await FileSystemEntity.type(target.path,followLinks:false)!=FileSystemEntityType.notFound) {
        throw collision;
      }
      await candidate.rename(target.path);
      retainedCandidate=candidate;
      if (textStage!=null || resumed && format=='flv') {
        await this._finishText(key,prepared:paired ? null : textStage);
      }
      return acknowledge(after.size,paired:paired);
    }
    final staged=await this._stagedPair(file,original,id,tracks);
    if (staged!=null) return publish(staged,resumed:true);
    final stamp=DateTime.now().microsecondsSinceEpoch.toString();
    final temp=_side(key,'repack-'+stamp+'.mp4');
    final portable=_side(key,'repack-'+stamp+'-local.mp4');
    final adts=format=='aac';
    _MappedCaptions? captions;
    bool ownsLocal=false,localTried=false;
    File? bounded;
    bool ownsTemp=false;
    Future<bool> locally() async {
      if (localTried || !const {'flv','aac','ts'}.contains(format)) return false;
      localTried=true;
      final packed=await _portableMp4(original.absolute.path,portable.absolute.path,
          partial && point==0,format:format,limit:point>0?point:null);
      ownsLocal=packed.saved;
      // A verified journal offset is the last whole unit across joined
      // chunks. Never publish text from a guessed, potentially torn tail.
      if (format=='flv' && (!partial || point>0)) captions=packed.text;
      return ownsLocal && await _looksPlayable(portable,tracks:tracks);
    }

    // Native exporters accept a path, not a byte range. Only stage a
    // separate prefix when there is an unconfirmed tail. Never truncate
    // or rename an interrupted source, even after a successful recovery.
    Future<File> prefix() async {
      if (point==0 || point==file.size) return original;
      final target=_side(key,'recover-'+stamp+'.'+file.id.split('.')[1]);
      await target.create(exclusive:true);
      bounded=target;
      await _copyPrefix(original,target,point);
      return target;
    }
    // External encoders may leave a large partial even if they throw. Use
    // a unique sibling directory, then move only a validated MP4 into the
    // flat staging name understood by crash recovery and private receipts.
    Future<void> exportOnce(File source) async {
      final stage=await original.parent.createTemp('.mux-');
      final item=File(_under(stage,temp.uri.pathSegments.last));
      try {
        await _systemExport(source,item);
        if (!await _looksPlayable(item,tracks:tracks)) {
          throw const Failure(Problem.decoder,'MP4 转封装未完成，已保留原片');
        }
        if (await FileSystemEntity.type(temp.path,followLinks:false)!=FileSystemEntityType.notFound) {
          throw const Failure(Problem.unavailable,'转封装临时文件已存在，请稍后重试');
        }
        await item.rename(temp.path);
        ownsTemp=true;
      } finally {
        try {
          if (await FileSystemEntity.type(stage.path,followLinks:false)==FileSystemEntityType.directory) {
            if (!ownsTemp && await FileSystemEntity.type(item.path,followLinks:false)==FileSystemEntityType.file) {
              await item.delete();
            }
            // Never recurse into a changed or unexpected directory.
            await stage.delete();
          }
        } on FileSystemException {
          // A disconnected volume or still-open handle preserves the stage.
        }
      }
    }
    if (await FileSystemEntity.type(temp.path,followLinks:false)!=FileSystemEntityType.notFound) {
      throw const Failure(Problem.unavailable,'转封装临时文件已存在，请稍后重试');
    }
    try {
      final File candidate;
      // Keep Android's four live outputs running without opening another
      // Media3 pipeline for supported FLV or TS. The isolate copies
      // encoded samples and spills indexes to disk. Unsupported streams still
      // get one platform attempt. iOS passthrough rarely accepts FLV.
      if (point>0 && file.id.endsWith('.mp4.part')) {
        // HLS with an initialization segment is already fragmented MP4.
        await temp.create(exclusive:true);
        ownsTemp=true;
        await _copyPrefix(original,temp,point);
        if (!await _looksPlayable(temp,tracks:tracks)) {
          throw const Failure(Problem.decoder,'MP4 尾段或索引不完整，已保留原片');
        }
        candidate=temp;
      } else if ((adts || Platform.isAndroid || Platform.isIOS || point>0 ||
          format=='flv' && packager==null) && await locally()) {
        candidate=portable;
      } else {
        var local=false;
        try {
          await exportOnce(await prefix());
        } catch (e) {
          if (Platform.isIOS || e is FileSystemException || !await locally()) rethrow;
          local=true;
        }
        candidate=local?portable:temp;
      }
      final text = candidate == portable ? captions : null;
      if (text!=null) {
        textStage=await this._prepareText(key,candidate,text,stamp,await candidate.stat());
      }
      return await publish(candidate,resumed:false);
    } on ProcessException {
      throw const Failure(Problem.unavailable, '未找到 FFmpeg，原片已保留，可安装后重试');
    } finally {
      if (retainedCandidate==null) await textStage?.discard();
      // A failed external exporter may not have created its target at all.
      // Never unlink a namesake after a rejected create or successful rename.
      for (final part in [if (ownsTemp) temp,if (ownsLocal) portable,?bounded]) {
        if (part==retainedCandidate) continue;
        try {
          if (await FileSystemEntity.type(part.path,followLinks:false)==FileSystemEntityType.file) {
            await part.delete();
          }
        } on FileSystemException {
          // Ignore an unavailable external volume during cleanup.
        }
      }
    }
  }

  static Future<void> _copyPrefix(File source,File target,int count) async {
    final sink=await target.open(mode:FileMode.writeOnly);
    try {
      var remaining=count;
      await for (final block in source.openRead(0,count)) {
        if (block.length>remaining) throw const Failure(Problem.decoder,'原片长度发生变化，请重新确认');
        await sink.writeFrom(block);
        remaining-=block.length;
      }
      await sink.flush();
      if (remaining!=0 || await sink.length()!=count) {
        throw const Failure(Problem.decoder,'原片长度发生变化，请重新确认');
      }
    } finally {
      await sink.close();
    }
  }

  Future<void> _systemExport(File original,File temp) async {
    if (packager != null) {
      await packager!(original, temp);
    } else if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final process = await Process.start('ffmpeg', [
        '-nostdin',
        '-hide_banner',
        '-loglevel',
        'error',
        '-n',
        '-protocol_whitelist',
        'file,crypto',
        '-fflags',
        '+genpts',
        '-thread_queue_size',
        preferenceRules['recorder_thread_queue_size']!
            .normalize(settings?.preference('recorder_thread_queue_size')).toString(),
        '-i',
        original.absolute.path,
        '-map',
        '0:v:0?',
        '-map',
        '0:a:0?',
        '-c',
        'copy',
        '-movflags',
        '+faststart',
        temp.absolute.path,
      ], runInShell: false);
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      final code = await process.exitCode.timeout(
        const Duration(minutes: 15),
        onTimeout: () async {
          process.kill();
          // Wait for FFmpeg to relinquish the output handle on Windows.
          await process.exitCode.timeout(const Duration(seconds:5),onTimeout:()=>-1);
          return -1;
        },
      );
      if (code != 0) throw const Failure(Problem.decoder, 'MP4 转封装未完成，已保留原片');
    } else {
      throw const Failure(Problem.unsupported, '当前系统暂未接入转封装，原片可继续使用');
    }
  }

  // Shared by direct MP4, HLS, mirror video and remux jobs. Validate the
  // top-level boxes, including extended sizes. Decoding is a separate check.
  static Future<bool> _looksPlayable(File file,{int tracks=0}) async {
    if (await FileSystemEntity.type(file.path,followLinks:false)!=FileSystemEntityType.file) {
      return false;
    }
    final source=await file.open();
    try {
      final length=await source.length();
      var pos=0,boxes=0;
      bool media=false,index=false,type=false;
      while (pos+8<=length && boxes++<1000000) {
        await source.setPosition(pos);
        final head=await source.read(16);
        if (head.length<8) return false;
        final fields=ByteData.sublistView(head);
        final kind=fields.getUint32(4);
        var size=fields.getUint32(0);
        var header=8;
        if (size==1) {
          if (head.length<16) return false;
          header=16;
          size=fields.getUint64(8);
        } else if (size==0) {
          size=length-pos;
        }
        if (size<header || size>length-pos) return false;
        if (kind==0x66747970 && size>=header+8) type=true; // ftyp
        if (kind==0x6d646174 && size>header) media=true; // mdat
        if (kind==0x6d6f6f76 && size>header) { // moov
          final present=await _movieHandlers(source,pos+header,pos+size);
          if (index || present==0 || (present&tracks)!=tracks) return false;
          index=true;
        }
        pos+=size;
      }
      return pos==length && type && media && index && await source.length()==length;
    } on FormatException {
      return false;
    } finally {
      await source.close();
    }
  }
}

final class _Capture implements CaptureHandle,CaptureFinalization,CaptureOutcome,CaptureChatStatus,CaptureIdentity,RenewableCapture,CaptureAudioStatus {
  ({Line line,bool Function() current})? _offered;
  @override
  void offerRecording(Line next,bool Function() current) {
    if (!stopped && current() && next.canContinueCapture(input)) _offered=(line:next,current:current);
  }
  @override String get takeKey=>key;
  @override double? get joinProgress=>_joinProgress;
  double? _joinProgress;
  _Capture(this.archive, this.key, this.room, this.input, this.limit);
  final DiskArchive archive;
  final String key;
  final Room room;
  final Line input;
  final int limit;
  late final timeout=Duration(seconds:preferenceRules['recorder_rw_timeout']!
      .normalize(archive.settings?.preference('recorder_rw_timeout')) as int);
  HttpClient? _connection;
  late final _session=TwitCastingSession.open(room.id.source,input.uri);
  bool _networkClosed=false;

  void _closeNetwork() {
    if (_networkClosed) return;
    _networkClosed=true;
    for (final wait in _readWaits) {
      if (!wait.isCompleted) wait.complete();
    }
    _session?.clear();
    final connection=_connection;
    _connection=null;
    // A stop can arrive while the output directory is being prepared.
    // It must not create a client, consult preferences or close it twice.
    connection?.close(force:true);
  }
  @override
  bool limited=false;
  @override
  bool unexpectedEnd=false;
  @override
  Failure? failure;
  bool _stopped=false;
  final _readWaits=<Completer<void>>{};
  bool _writingSegment=false,_hasSegments=false,_readingPair=false;
  String? _automaticTrack;
  @override
  String? get recordedTrack=>_hasSegments && _readingPair ? input.hlsPair?.name??_automaticTrack : null;
  _DirectFrames? _framing;
  bool get stopped => _stopped;
  @override
  void stop() {
    if (stopped) return;
    _stopped=true;
    _offered=null;
    _closeNetwork();
  }

  @override
  int bytes = 0;
  @override
  late final Future<CapturedFile> result;
  _CaptureWriter? _output;
  _CaptureJournal? _journal;
  Stream<ChatEvent>? _pendingChat;
  bool _paid=false;
  _TranscriptWriter? _log;
  @override int get chatEntries=>_log?.entries??(_pendingChat==null?-1:0);
  @override String? get chatWarning=>_log?.warning;
  late final _span=Duration(seconds:preferenceRules['segmentTime']!
      .normalize(archive.settings?.preference('segmentTime')) as int);
  late final _packets=preferenceRules['recorder_thread_queue_size']!
      .normalize(archive.settings?.preference('recorder_thread_queue_size')) as int;
  String? _openId;
  Future<void> _write(List<int> chunk, String ext) async {
    if (chunk.isEmpty) return;
    if (_output == null) {
      // Wait until the actual byte stream is known. The shared metadata
      // stays with its MP4 derivative even if the user removes the original.
      final voice=ext=='aac' || ext=='flv' && chunk.length>=5 && (chunk[4]&5)==4;
      final metadata=archive._side(key,'json');
      await metadata.create(exclusive:true);
      await metadata.writeAsString(jsonEncode({'key':room.id.key,'host':room.name,
          'archive':'astra-1','id':key,if (_pendingChat!=null) 'transcript':'xml-1',
          if (voice || input.mayBeVoice || input.audioOnly) 'probeAudio':true}),flush:true);
      _openId = key + '.' + ext + '.part';
      final path = archive._path(_openId!);
      _output=_CaptureWriter(path,_span,_packets);
    }
    await _output!.add(chunk);
    final pending=_pendingChat;
    if (pending!=null && !stopped) {
      _pendingChat=null;
      final log=_TranscriptWriter(archive._side(key,'xml'),key,room.id.source,_paid);
      _log=log;
      log.start(pending);
    }
    bytes += chunk.length;
    if(limit>0 && bytes>=limit) {
      limited=true;
      stop();
    }
  }

  Future<_MediaReply> get(Uri uri, {HlsSlice? range,int redirects=0,bool trial=false}) async {
    if (redirects>4 || _session?.allows(uri)==false || _readingPair && !HlsPair.permits(room.id.source,uri,master:input.uri) ||
        !['http','https'].contains(uri.scheme) ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const Failure(Problem.malformed,'录制地址无效');
    }
    if (stopped || _networkClosed) throw const Failure(Problem.cancelled,'录制已停止');
    final client=_connection??=(routed(archive.settings)..connectionTimeout=timeout);
    var expired=false;
    final wait=trial?const Duration(seconds:3):timeout;
    final opening=client.getUrl(uri).then((pending) {
      if (expired || stopped || _networkClosed) {
        pending.abort();
        throw const Failure(Problem.cancelled,'录制请求已结束');
      }
      return pending;
    });
    final request=await opening.timeout(wait,onTimeout:(){
      expired=true;
      throw TimeoutException('录制连接超时',timeout);
    });
    if (stopped || _networkClosed) {
      request.abort();
      throw const Failure(Problem.cancelled,'录制已停止');
    }
    request.followRedirects=false;
    for (final e in input.headers.entries) {
      if (const {'referer','user-agent','accept','origin'}.contains(e.key.toLowerCase())) {
        request.headers.set(e.key,e.value);
      }
    }
    if (range!=null) {
      request.headers.set('Accept-Encoding','identity');
      request.headers.set('Range',HlsReferences.header(range));
    }
    _session?.apply(uri,request);
    final response=await request.close().timeout(wait,onTimeout:(){
      request.abort();
      throw TimeoutException('录制响应超时',timeout);
    });
    if (stopped || _networkClosed) {
      await response.listen(null).cancel();
      throw const Failure(Problem.cancelled,'录制已停止');
    }
    _session?.observe(uri,response);
    if (!trial && response.isRedirect) {
      // A redirect body can itself be a long-lived stream. Its bytes
      // never belong to the capture or the next playlist request.
      final targets=response.headers[HttpHeaders.locationHeader];
      await response.listen(null).cancel();
      final target=targets?.singleOrNull?.trim();
      if (target==null || target.isEmpty || target.length>8192) {
        throw const Failure(Problem.malformed,'录制地址无效');
      }
      return get(uri.resolve(target),range:range,redirects:redirects+1);
    }
    if (response.statusCode!=(range==null?200:206)) {
      // Do not retain an unread response (or buffer its error body) on a
      // persistent connection when a staged read is retried.
      await response.listen(null).cancel();
      if (range!=null && response.statusCode==200) {
        throw const Failure(Problem.unsupported,'服务器未按请求返回录制分片的字节范围');
      }
      if (_session!=null && response.statusCode==HttpStatus.unauthorized) {
        throw const Failure(Problem.login,'当前场次限制观看',httpStatus:401);
      }
      throw Failure(Problem.transport,'录制返回 HTTP '+response.statusCode.toString(),httpStatus:response.statusCode);
    }
    if (range!=null && !HlsReferences.matches(range,response)) {
      await response.listen(null).cancel();
      throw const Failure(Problem.transport,'录制分片的字节范围与请求不一致');
    }
    return (uri:uri,response:response);
  }

  Future<String> _manifest(HttpClientResponse response) async {
    final data = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      if (data.length + chunk.length > 2097152)
        throw const FormatException('播放清单过大');
      data.add(chunk);
    }
    return utf8.decode(data.takeBytes());
  }

  Future<void> copy() async {
    final pair=input.hlsPair;
    if(pair!=null) {
      await this._pairedHls(pair.video,pair.audio);
      return;
    }
    // Only retry the handshake. Never replay the first bytes after direct
    // streaming has handed even one chunk to its decoder or writer.
    final reply=await this._readBeforeCommit(()=>get(input.uri));
    final response=reply.response;
    final type=response.headers.contentType?.mimeType.toLowerCase()??'';
    final expectedPlaylist=reply.uri.path.toLowerCase().endsWith('.m3u8') || type.contains('mpegurl');
    final head=BytesBuilder(copy:false);
    String? ext;
    var playlist=false;
    await for (final part in response.timeout(timeout)) {
      if (stopped) break;
      if (ext!=null) {
        await this._direct(part,ext);
        continue;
      }
      if (head.length+part.length>2097152 && (playlist || head.length>=12)) {
        throw const FormatException('播放清单过大');
      }
      head.add(part);
      if (playlist || head.length<12) continue;
      final data=head.takeBytes();
      final audio=_AdtsHeader.starts(data,0) || _AdtsFrames.tag(data,0)
          ? _AdtsFrames.probe(data) : false;
      if (audio==null) {
        head.add(data);
        continue;
      }
      // A provider's "ts" label may mean direct MPEG-TS or a TS playlist.
      // Inspect the response before committing to either streaming strategy.
      ext=String.fromCharCodes(data.take(3))=='FLV'?'flv':
          data[0]==0x47?'ts':
          audio?'aac':
          String.fromCharCodes(data.sublist(4,8))=='ftyp'?'mp4':
          data[0]==0x1a && data[1]==0x45?'mkv':null;
      if (ext!=null) {
        _framing=switch (ext) {
          'flv'=>_FlvFrames(), 'ts'=>_TransportFrames(), 'aac'=>_AdtsFrames(), _=>null,
        };
        await this._direct(data,ext);
        continue;
      }
      final signature=utf8.decode(data.take(128).toList(),allowMalformed:true).trimLeft();
      if (!expectedPlaylist && !signature.startsWith('#EXTM3U') &&
          !(data.length<128 && '#EXTM3U'.startsWith(signature))) {
        throw const Failure(Problem.unsupported,'未识别到有效媒体流');
      }
      if (data.length>2097152) throw const FormatException('播放清单过大');
      playlist=true;
      head.add(data);
    }
    if (stopped) return;
    if (playlist) {
      await this._hls(reply.uri,utf8.decode(head.takeBytes()));
      return;
    }
    if (_framing?.hasTail==true) {
      throw const Failure(Problem.transport,'来源在最后一个数据单元结束前断开，已保留完整部分');
    }
    unexpectedEnd=response.contentLength<0 && room.status!=Broadcast.replay &&
        room.id.source!='direct' && room.timeshift==null;
  }

  Future<CapturedFile> run(Stream<ChatEvent>? messages, bool gifts) async {
    _pendingChat=messages;
    _paid=gifts;
    bool incomplete = false;
    Object? error;
    try {
      await archive._folders.allocate(key,room);
      if (!stopped) await copy();
    } catch (e) {
      error=e;
      // Buffering isolates transport failures from the last fully written
      // media unit. Keep that prefix eligible for export and report the gap.
      final intact=_hasSegments && !_writingSegment && e is! FileSystemException;
      incomplete=_writingSegment || e is FileSystemException || !stopped && !intact;
      // An expired playlist request recovered by a verified replacement
      // is not a recording failure. Classify only the terminal exception.
      if (!stopped && (intact ||
          e is Failure && const {403,404,410}.contains(e.httpStatus))) {
        unexpectedEnd=true;
      }
      if(!stopped || incomplete) {
        failure=e is Failure?e:e is FileSystemException?
            const Failure(Problem.unsupported,'原片已保留，请检查目录权限与磁盘空间'):
            e is FormatException?const Failure(Problem.malformed,'来源清单格式不支持录制'):
            const Failure(Problem.transport,'直播流中断，已保留现有内容');
      }
    } finally {
      _offered=null;
      _closeNetwork();
      // A partial FLV tag can pin a key frame while chunks are joined.
      // The writer already owns every completed unit.
      _framing=null;
      _pendingChat=null;
      final endChat=_log?.close();
      try {
        try {
          // Persist the last *whole* unit before joining potentially large
          // files. A kill during this join should not cost a full interval.
          if (_hasSegments && !_writingSegment && _output?._broken==false &&
              error is! FileSystemException) {
            await this._checkpoint(segmented:false,force:true);
          }
        } finally {
          await _output?.close(onProgress:(ratio)=>_joinProgress=ratio);
        }
      } on FileSystemException {
        throw const Failure(Problem.decoder,'分段合并未完成，已保留原片，请检查磁盘空间');
      } finally {
        await endChat;
      }
    }
    final id = _openId;
    if (id == null || bytes == 0) {
      if(failure!=null) throw failure!;
      if (error is Failure) throw error;
      if(stopped) throw const Failure(Problem.cancelled,'录制在收到首帧前结束');
      throw const Failure(Problem.transport,'没有收到视频数据');
    }
    if (!incomplete && id.endsWith('.mp4.part') &&
        !await DiskArchive._looksPlayable(archive._path(id),tracks:_readingPair?_movieBoth:0)) {
      incomplete=true;
      failure=const Failure(Problem.decoder,'MP4 尾段或索引不完整，已保留原片');
    }
    if (incomplete) return archive.info(id);
    if(await archive._path(id).length()!=bytes) {
      throw const Failure(Problem.decoder,'原片长度发生变化，请检查录制目录');
    }
    final finalId = id.substring(0, id.length - 5);
    if(await archive._path(finalId).exists()) {
      throw const Failure(Problem.decoder,'同名原片已存在，当前录制已单独保留');
    }
    await archive._publishCapture(archive._path(id),finalId,bytes,paired:_readingPair);
    if (_joinProgress!=null) _joinProgress=1.0;
    await _journal?.retire();
    return archive.info(finalId);
  }
}
