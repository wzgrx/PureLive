part of 'recordings.dart';

String _logStart(String key)=>'<?xml version="1.0" encoding="UTF-8"?>\n<i>\n'
    '<chatserver>pure_live</chatserver>\n<!-- PureLive '+key+' -->\n';

/// Finish every batch as a readable XML document. The previous footer can
/// be put back after a failed append without copying the entire recording.
final class _TranscriptWriter {
  _TranscriptWriter(this.file,this.key,String platform,this.paid):rows=_TranscriptRows(platform);
  final File file;
  final String key;
  final bool paid;
  final _TranscriptRows rows;
  final _time=Stopwatch();
  StreamSubscription<ChatEvent>? _sub;
  RandomAccessFile? _sink;
  Timer? _timer;
  Future<void>? _busy;
  Future<void>? _cancel;
  bool _closing=false,_failed=false;
  int _end=0,_messages=0,_gifts=0,_highlights=0;
  int get entries=>_messages+_gifts+_highlights;
  String? warning;
  Uint8List _footer=Uint8List(0);

  Uint8List _tail(int messages,int gifts,int highlights,bool complete)=>utf8.encode(
    '<!-- PureLive '+messages.toString()+' '+gifts.toString()+' '+highlights.toString()+
    ' '+(complete?'1':'0')+' -->\n</i>\n');

  void start(Stream<ChatEvent> messages) {
    _time.start();
    _busy=_create();
    _timer=Timer.periodic(const Duration(seconds:2),(_)=>_schedule());
    try {
      _sub=messages.listen((e) {
        if (_failed || _closing || e.bulletin!=null || e.replayed ||
            !paid && (e.kind==ChatKind.gift || e.kind==ChatKind.highlight)) return;
        if (rows.full && e.kind!=ChatKind.deletion && e.gift?.detailsOnly!=true) {
          warning='弹幕写入过慢，部分消息未保存';
          return;
        }
        try {
          rows.add(e,_time.elapsedMilliseconds,DateTime.now());
          if (rows.heavy) _schedule();
        } catch (_) {
          warning='部分弹幕未能保存';
        }
      },onError:(Object e) {
        if (!_closing) warning=e is Failure?e.description:'弹幕连接中断，部分消息可能缺失';
      });
    } catch (_) {
      warning='弹幕连接失败，视频继续录制';
    }
  }

  Future<void> _disconnect() async {
    _timer?.cancel();
    final subscription=_sub;
    _sub=null;
    try {await subscription?.cancel().timeout(const Duration(seconds:3));} catch (_) {}
  }

  void _fail() {
    _failed=true;
    warning='弹幕文件写入失败，请检查存储空间';
    _cancel??=_disconnect();
  }

  Future<void> _create() async {
    try {
      await file.create(exclusive:true);
      final sink=await file.open(mode:FileMode.write);
      _sink=sink;
      final head=utf8.encode(_logStart(key));
      _footer=_tail(0,0,0,false);
      await sink.writeFrom(head);
      await sink.writeFrom(_footer);
      await sink.flush();
      _end=head.length;
    } catch (_) {
      _fail();
    } finally {
      _busy=null;
    }
  }

  void _schedule() {
    if (_closing || _failed || _busy!=null || rows.empty) return;
    // A busy append never queues a second copy of the same batch.
    _busy=_commit(false).whenComplete((){_busy=null;});
  }

  Future<void> _commit(bool finish) async {
    final sink=_sink;
    if (_failed || sink==null) return;
    var positioned=false;
    try {
      final batch=rows.take(_time.elapsedMilliseconds,finish:finish);
      if (batch.xml.isEmpty && !finish) return;
      final data=utf8.encode(batch.xml);
      final text=_messages+batch.messages;
      final gifts=_gifts+batch.gifts;
      final cards=_highlights+batch.highlights;
      final footer=_tail(text,gifts,cards,finish && warning==null);
      if (await sink.length()!=_end+_footer.length) {
        _fail();
        return;
      }
      await sink.setPosition(_end);
      positioned=true;
      await sink.writeFrom(data);
      await sink.writeFrom(footer);
      await sink.flush();
      _end+=data.length;
      _messages=text;
      _gifts=gifts;
      _highlights=cards;
      _footer=footer;
    } catch (_) {
      _fail();
      if (positioned) {
        try {
          await sink.setPosition(_end);
          await sink.writeFrom(_footer);
          await sink.truncate(_end+_footer.length);
          await sink.flush();
        } catch (_) { /* The scanner reports an interrupted XML file. */ }
      }
    }
  }

  Future<void> close() async {
    _closing=true;
    _time.stop();
    _cancel??=_disconnect();
    await _cancel;
    await _busy;
    await _commit(true);
    try {await _sink?.close();} catch (_) {_fail();}
  }
}

/// Validate both the recording owner and the sibling. A file with the
/// right extension alone is never enough to export or remove user data.
extension _TranscriptIndex on DiskArchive {
  Future<TranscriptInfo?> _inspectTranscript(String key,Map<dynamic,dynamic> metadata) async {
    if (metadata['archive']!='astra-1' || metadata['id']!=key) return null;
    final previous=metadata['transcript']=='legacy-xml';
    final format=previous || metadata['transcript']=='xml-1'?TranscriptFormat.xml:TranscriptFormat.jsonLines;
    final side=_side(key,format.extension);
    if (await FileSystemEntity.type(side.path,followLinks:false)!=FileSystemEntityType.file) return null;
    final stat=await side.stat();
    if (stat.size<=0) return null;
    int? messages,gifts,highlights;
    var partial=false;
    final input=await side.open();
    try {
      if (previous) {
        if (!await _oldXml(input,stat.size)) return null;
      } else if (format==TranscriptFormat.xml) {
        final head=_logStart(key);
        if (utf8.decode(await input.read(head.length),allowMalformed:true)!=head) return null;
        final size=stat.size.clamp(0,144);
        await input.setPosition(stat.size-size);
        final last=utf8.decode(await input.read(size),allowMalformed:true);
        final match=RegExp(r'<!-- PureLive (\d{1,18}) (\d{1,18}) (\d{1,18}) ([01]) -->\n</i>\n$').firstMatch(last);
        if (match!=null) {
          messages=int.tryParse(match[1]!);
          gifts=int.tryParse(match[2]!);
          highlights=int.tryParse(match[3]!);
        }
        partial=match==null || match[4]!='1';
      } else {
        // Previous Astra builds wrote one JSON object per line, starting
        // with the relative time. Keep that original available unchanged.
        final lead=utf8.decode(await input.read(128),allowMalformed:true);
        if (!RegExp(r'^\{"ms":-?\d+,"type":"(text|highlight|gift)"').hasMatch(lead)) return null;
      }
    } finally {
      await input.close();
    }
    return (format:format,bytes:stat.size,modified:stat.modified,messages:messages,
        gifts:gifts,highlights:highlights,partial:partial);
  }

  Future<TranscriptInfo?> _currentTranscript(String key) async {
    final meta=_side(key,'json');
    if (await FileSystemEntity.type(meta.path,followLinks:false)!=FileSystemEntityType.file ||
        await meta.length()>32768) return null;
    final raw=jsonDecode(await meta.readAsString());
    if (raw is! Map) return null;
    return _inspectTranscript(key,raw);
  }
}
