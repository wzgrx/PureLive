// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

import 'support/layout_path.dart';

String readDigest()=>File("inventory.sha256").readAsStringSync();
void main()=>batch(0,1);
void batch(int shard,int shards){
 testWidgets('one real layout per declared Studio surface', (t)async{
  final env=Platform.environment;
  final walk=env['PL64_WALK']=='1';
  final toolbarCheck=walk||env['PL64_TOOLBAR']=='1';
  final path=env['PL64_OUT'];
  final root=Directory(path??'build/catalog-review')..createSync(recursive:true);
  final frames=Directory('${root.path}/frames')..createSync(recursive:true);
  final previews=env['PL64_PREVIEWS']=='1'
      ? (Directory('${root.path}/thumb/frames')..createSync(recursive:true)) : null;
  final book=(await t.runAsync(()=>Atlas64.load()))!;
  final req=env['PL64_KEYS']==null?null:File(env['PL64_KEYS']!).readAsLinesSync().toSet();
  final count=int.tryParse(env['PL64_LIMIT']??'')??book.boards.length;
  final scale=double.tryParse(env['PL64_SCALE']??'')??.4;
  // A 1:1 review must decode original assets, including the 2x reference boards.
  // Hold them for this shard so later boards cannot paint a cold placeholder.
  final cache=PaintingBinding.instance.imageCache;
  final priorBudget=cache.maximumSizeBytes;
  if(scale>=1)cache.maximumSizeBytes=512<<20;
  addTearDown(()=>cache.maximumSizeBytes=priorBudget);
  final plan=book.boards.where((b)=>req==null||req.contains(b.key)).take(count).indexed.where((a)=>a.$1%shards==shard).map((a)=>a.$2).toList();
  if(req!=null&&shards==1)expect(plan.length,req.length);
  expect(plan,isNotEmpty);
  final report=File('${root.path}/run-$shard.jsonl').openSync(mode:FileMode.write);
  final images=<String,ImageProvider>{};
  final problems=<String>[];
  final tic=Stopwatch()..start();
  final prior=FlutterError.onError;
  final renderKey=File('${root.path}/catalog.sha256');
  if(renderKey.existsSync()&&readDigest()!=renderKey.readAsStringSync())throw StateError('wrong catalog');
  if (shard == 0) {
    renderKey.writeAsStringSync(readDigest());
    // A single shared renderer can change the source of many unmodified boards.
    File('${root.path}/locations.json').writeAsStringSync(jsonEncode({
      for (final page in book.boards) page.key: page.studioSource,
    }));
  }
  final recent=<String>[];
  // The test binding normally paints hard grey outlines instead of shadows.
  final shadows = debugDisableShadows;
  debugDisableShadows = false;
  final target=GlobalKey();
  t.view.devicePixelRatio=1;
  try{
   await t.pumpWidget(const MaterialApp(home:Scaffold(body:SizedBox())));
   final here=t.element(find.byType(Scaffold));
   await t.runAsync(()async{
    for(final (family,path) in [('StudioSans','samples/NotoSansSC.ttf'),('StudioHangul','fonts/HangulSample.ttf'),('packages/purelive_astra_ui/PureLiveMedia','packages/purelive_astra_ui/assets/PureLiveMedia.ttf'),('MaterialIcons','fonts/MaterialIcons-Regular.otf')]){
     final data=await rootBundle.load(path);
     await (FontLoader(family)..addFont(Future.value(data))).load();
    }
    for(final file in Directory('samples').listSync().whereType<File>()){
     final f=file.uri.pathSegments.last;
     if(f.endsWith('ttf'))continue;
     if(f.startsWith('sheet')&&!plan.any((p)=>p.profile+'.png'==f))continue;
     final ImageProvider image=scale>=1 ? FileImage(file) : ResizeImage(FileImage(file),width:f.startsWith('sheet')?1400:f.startsWith('avatar')?100:f.endsWith('jpg')?660:80);
     await precacheImage(image,here,onError:(err,st)=>throw err);
     images[f]=image;
    }
   });
   FlutterError.onError=(details){recent.add(details.exceptionAsString().split('\n').take(2).join(' '));};
   for(final (i,s) in plan.indexed){
     recent.clear();
     final visited=<String>[];
     String? entry;
     var inventory=<String,String>{};var areas=<String>[];
     try{
      t.view.physicalSize=Size(s.width,s.height);
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner:false,home:RepaintBoundary(key:target,
        child:SurfaceFrame64(key:ValueKey(s.key),spec:s,onInventory:(entries)=>inventory=entries,onFunctionalAreas:(names)=>areas=names,fontFamily:'StudioSans',reduce:Atlas64.freezeEffects(s),onAction:(_){},image:(id)=>images[id]!))));
      await t.pump(const Duration(milliseconds:240));
      final box=target.currentContext!.findRenderObject() as RenderRepaintBoundary;
      if(box.size!=Size(s.width,s.height))recent.add('unexpected size ${box.size}');
      if(scale>0){
       await t.runAsync(()async{
         Future<void> capturePng(Directory folder,double ratio) async {
          final img=await box.toImage(pixelRatio:ratio);
          try{
           final bytes=(await img.toByteData(format:ui.ImageByteFormat.png))!.buffer.asUint8List();
           if(ratio==1&&(img.width!=s.width||img.height!=s.height))recent.add('native size mismatch');
           if(bytes.length<180)recent.add('empty output');
           File('${folder.path}/${s.key}.png').writeAsBytesSync(bytes);
          }finally{img.dispose();}
         }
         await capturePng(frames,scale);
         if(previews!=null)await capturePng(previews,.35);
       });
      }
      // This exercises the actual per-page button, not a preview deep link.
      if(toolbarCheck){
       final button=find.byTooltip(RegExp(r'^(?:编辑工具栏?|区域布局)$'));
       final visible=button.hitTestable();
       if(button.evaluate().isEmpty) {
        if(inventory.containsKey('button:tools')){
         entry='missing';
         recent.add('editor missing');
        }
       }else if(visible.evaluate().isEmpty){
        // An inert parent page is often painted behind a menu. Only exclude
        // buttons inside a second, pointer-disabled and focus-disabled frame.
        final inert=button.evaluate().every((element){
         var frames=0, ignored=false, hidden=false, unfocusable=false;
         element.visitAncestorElements((a){
          final w=a.widget;
          if(w is SurfaceFrame64) frames++;
          if(frames==1){
           if(w is IgnorePointer && w.ignoring) ignored=true;
           if(w is ExcludeFocus && w.excluding) unfocusable=true;
           if(w is ExcludeSemantics && w.excluding) hidden=true;
          }
          return frames<2;
         });
         return frames==2 && ignored && hidden && unfocusable;
        });
        if(inert && !inventory.containsKey('button:tools')){
         entry='disabled-backdrop';
        }else{
         entry='obscured';
         recent.add('editor obscured');
        }
       }else{
        await t.tap(visible.first);
        await t.pump();
        await t.pump(const Duration(milliseconds:600));
        final overview=find.byKey(const ValueKey('area-panel-null'));
        final rows=find.descendant(of:overview,matching:find.textContaining(RegExp(r'^0[1-6]  '),findRichText:true));
        final room=areas.length==6 && inventory.keys.any((k)=>k.startsWith('room:'));
        final recording=s.id=='route.RecordPage'||s.id=='route.Recorder';
        final functional=room
          ? find.byKey(const ValueKey('room64-save')).evaluate().length==1 &&
            [1,2,3,4,5,6].every((i)=>find.byKey(ValueKey('room64-zone-$i')).evaluate().length==1)
          : overview.evaluate().length==1 && rows.evaluate().isNotEmpty &&
            (!recording || areas.join('/')=='录制页头/管理与筛选/录制清单/主导航');
        if(!functional || ['固定到主导航','工具库','上 · 左','移除快捷入口'].any((s)=>find.text(s,findRichText:true).evaluate().isNotEmpty)){
         entry='unexpected';
         recent.add('expected functional areas on tap: $areas');
        }else{
         entry=room?'six-areas':'opened';
         if(walk) await walkLayoutEditor(t,visited,room:room);
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(milliseconds:480));
       }
      }
     }catch(e){recent.add(e.toString().split('\n').first);}
     if(recent.isNotEmpty)problems.add(s.key);
     report.writeStringSync(jsonEncode({'key':s.key,if(toolbarCheck)'toolbar':entry,if(walk)'visited':visited,'enabled':supportsIndividual64(s),'items':inventory,'areas':areas,'location':s.studioSource,'issues':recent.take(3).toList(),'ms':tic.elapsedMilliseconds})+'\n');
     if((i+1)%250==0){report.flushSync();print('${i+1}/${plan.length} · ${problems.length} issues · ${tic.elapsed.inSeconds}s');}
   }
   await t.pumpWidget(const SizedBox());await t.pump(const Duration(seconds:2));
  }finally{
   debugDisableShadows = shadows;
   report.closeSync();FlutterError.onError=prior;t.view.resetPhysicalSize();t.view.resetDevicePixelRatio();
  }
  expect(problems.length,0,reason:problems.take(6).join(','));
 },timeout:const Timeout(Duration(hours:3)));
}
