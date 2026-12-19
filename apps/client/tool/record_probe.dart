import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_adapters/recordings.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart' show Line;
import 'package:astra_providers/astra_providers.dart';

Future<void> main(List<String> args) async {
  final directory = await Directory.systemTemp.createTemp('astra-record-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final store = RoomStore.open(':memory:');
  final archive = DiskArchive(directory,settings:store);
  final flv = File.fromUri(directory.uri.resolve('capture.flv'));
  final r = Recorder(Catalog([const DirectSource()]), store, archive, {});
  try {
    final input = await File(args.single).readAsBytes();
    int rounds = 0,ongoing=0;
    final savedSegment=Completer<void>();
    server.listen((req) async {
      if (req.uri.path == '/capture.flv') {
        await req.response.addStream(flv.openRead());
      } else if (req.uri.path == '/live.m3u8' || req.uri.path=='/unfinished.m3u8') {
        final open=req.uri.path=='/unfinished.m3u8';
        if (open && ongoing++==1) savedSegment.complete();
        final finalList = !open && rounds++ > 0;
        req.response.write(
          '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:4\n#EXTINF:1,\nclip.ts\n' +
              (finalList ? '#EXT-X-ENDLIST\n' : ''),
        );
      } else {
        req.response.add(input);
      }
      await req.response.close();
    });
    final room = DirectSource.media(
      Uri.http('127.0.0.1:' + server.port.toString(), '/live.m3u8'),
    );
    r.automatic(room, true);
    await r.changes
        .firstWhere((_) => r.files.isNotEmpty && r.converting.isEmpty)
        .timeout(const Duration(seconds: 30));
    r.automatic(room, false);
    final original = r.files.singleWhere((e) => e.id.endsWith('.ts'));
    if (r.tasks.single.automatic || original.size != input.length || r.needsExport(original)) {
      throw StateError('task state, repeated segment or incomplete automatic export');
    }
    final target = r.files.singleWhere((e) => e.id.endsWith('.mp4'));
    final probe = await Process.run('ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'stream=codec_name,width,height',
      '-of',
      'compact',
      archive.open(target).link!.toFilePath(),
    ]);
    if (probe.exitCode != 0 ||
        !probe.stdout.toString().contains('h264') ||
        !probe.stdout.toString().contains('aac'))
      throw StateError('invalid mp4');
    // Keep the same media fixture. Exercise the local path and a process
    // restart between sealing the complete original and its final rename.
    final fixture = await Process.run('ffmpeg', [
      '-nostdin','-v','error','-n','-protocol_whitelist','file',
      '-i',archive.open(target).link!.toFilePath(),'-c','copy',flv.path,
    ]);
    if (fixture.exitCode!=0) throw StateError('could not package local FLV fixture');
    DiskArchive portable()=>DiskArchive(
      Directory.fromUri(directory.uri.resolve('portable/')),settings:store,
      packager:(_,_)=>throw UnsupportedError('exercise local muxer'),
    );
    final writer=portable();
    final url=Uri.http('127.0.0.1:'+server.port.toString(),'/capture.flv');
    final source=await writer.begin(DirectSource.media(url),Line(url),limit:0,gifts:false).result;
    if (!source.pendingRemux || source.size!=await flv.length()) throw StateError('unsealed FLV');
    final published=File.fromUri(writer.open(source).link!);
    await published.rename(published.path+'.part');
    final reopened=portable();
    final after = Recorder(Catalog([]), store, reopened, {})..restore();
    try {
      if (after.tasks.single.automatic) throw StateError('auto restored');
      await after.changes.firstWhere((_)=>after.files.any((f)=>f.id.endsWith('.mp4')))
          .timeout(const Duration(seconds:30));
      final recovered=after.files.singleWhere((f)=>f.id==source.id);
      if (after.needsExport(recovered) || !await published.exists() ||
          await published.length()!=source.size) throw StateError('original missing or queued twice');
      final mp4=after.files.singleWhere((e)=>e.id.endsWith('.mp4'));
      final decode=await Process.run('ffmpeg',[
        '-nostdin','-v','error','-xerror','-protocol_whitelist','file',
        '-i',reopened.open(mp4).link!.toFilePath(),
        '-map','0:v:0','-map','0:a:0','-f','null','-',
      ]);
      if(decode.exitCode!=0) throw StateError('local FLV export failed to decode');
    } finally {
      await after.dispose();
    }

    // Use a detached copy of a live capture. The poll following the first
    // segment is the barrier: the writer has committed, not merely received it.
    final probeStore=RoomStore.open(':memory:');
    final live=Directory.fromUri(directory.uri.resolve('live/'));
    final snapshot=Directory.fromUri(directory.uri.resolve('interrupted/'));
    final running=Recorder(Catalog([const DirectSource()]),probeStore,
        DiskArchive(live,settings:probeStore),{});
    final inflight=Uri.http('127.0.0.1:'+server.port.toString(),'/unfinished.m3u8');
    try {
      await running.start(DirectSource.media(inflight));
      await savedSegment.future.timeout(const Duration(seconds:20));
      await snapshot.create();
      File? piece;
      await for (final entry in live.list(recursive:true,followLinks:false)) {
        if (entry is! File) continue;
        final relative=entry.path.substring(live.path.length);
        final copy=File(snapshot.path+relative);
        await copy.parent.create(recursive:true);
        await entry.copy(copy.path);
        if (copy.path.endsWith('.ts.part')) piece=copy;
      }
      if (piece==null || await piece.length()!=input.length) throw StateError('missing HLS prefix');
      final state=probeStore.preference('recordJobs');
      running.stop(running.tasks.single);
      final stopped=probeStore.preference('recordJobs') as List;
      if ((stopped.single as Map)['open']!=false) throw StateError('user stop queued a restart');
      await running.prepareExit();
      probeStore.setPreference('recordJobs',state);
      // A torn suffix must never enter the media given to the packager.
      const tail=[71,1,2,3,4];
      await piece.writeAsBytes(tail,mode:FileMode.append,flush:true);
      final disk=DiskArchive(snapshot,settings:probeStore);
      final restored=Recorder(Catalog([const DirectSource()]),probeStore,disk,{})..restore();
      try {
        await restored.changes.firstWhere((_)=>restored.files.any((item)=>item.recovered))
            .timeout(const Duration(seconds:30));
        final result=restored.files.singleWhere((item)=>item.recovered);
        final raw=restored.files.singleWhere((item)=>item.incomplete);
        if (raw.pendingRemux || raw.size!=input.length+tail.length ||
            await piece.length()!=raw.size || restored.tasks.single.lastFile!=result.id ||
            restored.tasks.single.running) throw StateError('interrupted take or original changed');
        final decode=await Process.run('ffmpeg',[
          '-nostdin','-v','error','-xerror','-protocol_whitelist','file',
          '-i',disk.open(result).link!.toFilePath(),'-map','0:v:0','-map','0:a:0','-f','null','-',
        ]);
        if (decode.exitCode!=0) throw StateError('recovered prefix failed to decode');
      } finally {await restored.dispose();}
    } finally {
      await running.dispose();
      probeStore.close();
    }
    print(
      'Automatic capture off, task retained. HLS bytes ' +
          input.length.toString() +
          ', MP4 ' +
          target.size.toString() +
          ' bytes.',
    );
    print(probe.stdout);
  } finally {
    await r.dispose();
    await server.close(force: true);
    store.close();
    await directory.delete(recursive: true);
  }
}
