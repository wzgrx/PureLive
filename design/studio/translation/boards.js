// Append after the frozen Neon inventory. Older canvas numbers, layer ids,
// project notes and custom copies must keep their original meaning.
const translationBoards=(()=>{
 const book=lib.translation,byScene=new Map(),pages=new Map();
 const labels=new Map(Object.values(translationScenes.groups).flatMap((rows,i)=>
   Object.entries(rows).map(([key,label])=>[i+'.'+key,label])));
 groups.translation='实时字幕与翻译';
 const sheetNames=['手机直播间与字幕三态','控制抽屉、字幕记录与聊天','iPad、桌面影院与多画面','设置中心','离线模型、主机与术语表','电视与录制中心'];
 const sheetProfiles=[[1740,1088],[1640,1020],[1740,1295],[1670,1050],[1760,1045],[1680,1325]].map(([w,h],i)=>{
   const id='sheet0'+(i+1);profiles[id]={id,w,h,name:'0'+(i+1)+' · '+sheetNames[i],dark:i<2?1:0};return id;
 });
 newScreen('translation.original','翻译原稿 · 六张全图','translation','translation',sheetNames,sheetProfiles);
 known.get('translation.original').type='page';
 for(const [i,b] of variants(known.get('translation.original')).entries()){
   lib.audit.catalog[b.key]={title:sheetNames[i],device:profiles[b.profile].name,
     reason:book.sheets[i].review,match:'原始设计稿',verdict:'原稿 HTML · 2× 参照',flags:[],translation:true};
   lib.trace.renderer['studio/translation/originals/sheet_0'+(i+1)+'.html']=book.originals[i];
 }
 const pagesList=[
   ['live','直播间 · 实时字幕','overlay','0.live 0.off 0.loading 0.draft 0.stable 0.source 0.target 0.long 0.empty','CC 双语 语音识别'],
   ['player','全屏与播放状态','page','0.vert 0.pause 0.locked 0.typing','竖屏全屏 后台 键盘'],
   ['controls','翻译控制与位置','sheet','0.controls 0.edit','抽屉 CC 字幕位置'],
   ['history','字幕记录与回看','sheet','0.history 0.replay','时移 历史 进度'],
   ['chat','弹幕和醒目留言译文','tab','0.chat','SC 聊天'],
   ['multi','多画面翻译声源','page','0.multi 1.mixed 1.muted','MultiView 焦点'],
   ['service','翻译服务与用量','dialog','1.network 1.auth 1.budget 2.permission','鉴权 费用 云端'],
   ['audio','播放与取音异常','overlay','1.cast 1.none 1.speed 1.busy','音轨 倍速 投屏 录制'],
   ['protection','本机资源保护','overlay','1.heat 1.memory 1.rtf 1.unsupported 1.fail','离线性能 降级'],
   ['settings','实时字幕与翻译设置','setting','2.settings 2.ai','Standard AI 字幕外观'],
   ['companion','局域网翻译主机','dialog','2.pair 2.lost','Companion 配对'],
   ['glossary','翻译术语表','setting','2.glossary','房间 主播 全局'],
   ['models','离线模型管理','page','3.*','PureLive AI 下载 校验'],
   ['recording','录制中心 · 双语字幕','page','4.*','SRT 录播 导出'],
   ['recovery','翻译服务 · 异常处理','dialog','1.quota 1.limited 1.pairAuth','服务商额度 限流 重新配对']
 ];
 function sceneFor(id,stage){
   const page=pages.get(id);
   return page?.get(stage)||page?.get('main');
 }
 function info(b){
   const rec=getRecord(b.id),scene=sceneFor(rec?.base||b.id,b.stage);
   if((rec?.base||b.id)==='translation.original'){
     const ref=Math.max(0,sheetProfiles.indexOf(b.profile));
     return {original:true,ref,sheet:book.sheets[ref],label:sheetNames[ref]};
   }
   if(!scene)return null;
   const {w,h}=profiles[b.profile];
   const layout=translationLayout(scene,b.profile,w,h);
   const ref=layout==='permission'?3:layout!=='tv'&&['0.controls','0.chat','0.history','0.replay'].includes(scene)?1:translationProfiles[layout][0];
   return {scene,ref,sheet:book.sheets[ref],label:labels.get(scene)};
 }
 function refs(b){
   const item=info(b);
   if(!item)return [];
   if(item.original)return book.links[item.ref];
   const page=(getRecord(b.id)?.base||b.id).split('.')[1];
   const priorities={
     live:[0,'LiveCaptionOverlay','_buildCaptionOverlayLayer','LiveControlBar'],
     player:[0,'_buildCaptionOverlayLayer','LiveControlBar'],
     controls:[1,'TranslateControlSheet','_openTranslationControlSheet'],
     history:[1,'TranscriptDrawerPanel','_transcriptView','CaptionTranscriptStore','canExportSrt','followHistory','syncCursor'],
     chat:[1,'_withTranslation','ChatTranslationNote','_measureViewport','_onChatViewport','_keepCard','retainVisibleChat','handleChatEvent','cancelInvisible','watchRow'],multi:[2,'MultiRoomPanel','_pickerTitle','_panelChange','_navigate','_captionRoom','_invalidateCaptionChoice','previousRooms','_WallCommand.transcript','final captionSlot','_openWallTranslation','_translationRoom','translationInsets','_watchCaptionSlot','_syncMultiViewTranslationLease','updateMultiViewState','leaveMultiView'],
     recovery:[3,'_translationNotice','_failSpeech','retryTranslation','translationServiceErrorKind'],
     service:[3,'_translationNotice','testConnection','TranslationSettingsPanel','TranslationBudgetGuard'],
     audio:[0,'_resolveAudioSourceForDecoder','notifyUnsupportedPlayback'],
     protection:[0,'reportOfflineTelemetry','_onTemperature','_toGuardBanner','OfflineThermalMonitor','ThermalEvents','DeviceTranslationProfile','TranslationBudgetGuard'],
     settings:[3,'TranslationSettingsPanel','_sourceLanguageLabels','_languageNotice','OfflineLanguageMatrix'],companion:[4,'CompanionPairingPanel','_CompanionPairingPageState','_phoneInput','scanCompanionHosts','BonjourDirectory','handshakeCompanion','_verifyCompanion','_scanPairing','exchangePairingCode','class Pairing:','def application(','class Engine:','cancelCompanionScan'],
     glossary:[4,'GlossaryManagerPanel'],models:[4,'_offlineModelRow','_adaptiveRow','OfflineTextProvider','_runMarian','_MarianOrt','thermalStatus','_withThermalProbe','OfflineSpeechProvider','_Pipeline','_syncLocalSpeech','performOfflineModelAction','OfflineModelRelease','OfflineModelBundle','_receiveModelFile','inspectOfflineModels','physicalMemoryBytes','offlineAdmissionNote','OfflineModelCatalog'],
     recording:[5,'RecordingSubtitleCardSection','_pauseHotRecording','RecordingSubtitleConfigDialog','startRecordingSubtitleJob','_executeRecordingJob','RecordingSubtitleExporter','RecordingSrtWriter','recordingMovieDurationUs','_FlvCaptionTrack','_LocalMovie','_remux','matchesRecordedText','RecordingSubtitleFastModeValidator','_CompanionSpeechSession','class Audio:','RecordingTranslationBudget','BilingualSrtExporter']
   };
   const [primary,...order]=priorities[page];
   if(item.scene==='1.budget')order.unshift('TranslationBudgetGuard');
   if(item.ref===5&&page!=='recording'){
     if(page==='controls')order.unshift('TvTranslationMenuDialog','_handleKey','_openTvTranslationMenu','_televisionBar');
     else if(page==='live'||page==='player')order.unshift('computeSafeRect','targetSize','_televisionBar');
   }
   const included=new Set([primary,item.ref]);
   if(page==='service'||page==='recovery')included.add(0);
   if(item.scene.startsWith('1.')){
     included.add(3);
     order.unshift('_translationNotice','_toGuardBanner');
     if(item.ref===5)order.unshift('tv-tr-row-recovery','_openTvTranslationMenu');
   }
   const links=[...included].flatMap(i=>book.links[i]);
   const preferred=order.flatMap(symbol=>links.filter(row=>row[2].includes(symbol)));
   return [...new Set([...preferred,...links])];
 }
 for(const [slug,title,type,keys,terms] of pagesList){
   const id='translation.'+slug;
   const scenes=keys.endsWith('*')?[...labels.keys()].filter(k=>k.startsWith(keys.slice(0,-1))):keys.split(' ');
   const page=new Map();pages.set(id,page);
   for(const [i,scene] of scenes.entries()){
     if(!labels.has(scene)||byScene.has(scene))throw Error('重复或未知翻译状态 '+scene);
     const stage=i?'tr_'+scene.replace('.','_'):'main';
     page.set(stage,scene);byScene.set(scene,{id,stage});
     if(i)stateName[stage]=labels.get(scene);
   }
   newScreen(id,title,'translation','translation',[terms,...scenes.map(k=>labels.get(k))],allProfiles,[...page.keys()]);
   const record=known.get(id);record.type=type;
   record.origin='Astra 6.3 · 翻译设计';
   for(const b of variants(record)){
     const {label,sheet}=info(b);
     lib.audit.catalog[b.key]={title:title+' · '+label,device:profiles[b.profile].name,
       reason:sheet.review,match:'翻译设计稿',verdict:'设计预览 · 待实机核对',flags:[],translation:true};
   }
 }
 if(byScene.size!==labels.size)throw Error('翻译状态尚未登记完整');
 const originals=variants(known.get('translation.original')).length;
 const total=originals+byScene.size*allProfiles.length;
 const baseline=boards.length-total;
 if(designs.size!==boards.length||known.size!==entries.length||Object.keys(lib.audit.catalog).length!==boards.length||
    baseline!==lib.trace.summary.allBoards||boards.some((b,i)=>!lib.audit.catalog[b.key]||
    !profiles[b.profile]||!known.get(b.id)?.variants.includes(i)))throw Error('画布目录与参照索引不一致');
 const counts={originals,baseline,adapted:total-originals,scenes:byScene.size,pages:pages.size+1};
 Object.assign(lib.catalog.stats,{variants:boards.length,total:entries.length});
 lib.audit.summary[0]=entries.length.toLocaleString()+' 个入口，共 '+boards.length.toLocaleString()+' 张内置画布。自建画布和本机复核单独记录。';
 Object.assign(lib.trace.renderer,book.renderer);
 return {info,refs,byScene,counts};
})();

function paintTranslation(info,sz){
 const client=current.profile;
 const artwork=translationArtwork(info,client,sz);
 if(artwork){
   frame.drawnBy.clear();
   const app=iframeDoc.getElementById('app');
   useCanvasStyles(artwork.css);
   iframeDoc.body.className=artwork.body;
   app.dataset.view=current.key;app.replaceChildren(artwork.root);
   $('info').textContent=info.label+' · '+(info.original?'原始 HTML 与 SVG · 可编辑':info.sheet.review);
   return [];
 }
}
function openTranslationBoards(){
 if(present)$('viewOnly').click();
 if(auditActive)toggleReview(false);
 Object.assign(search,{group:'translation',type:'',boards:'',changed:false});
 left='boards';
 const target=entry.group==='translation'?current:selectSpec(known.get('translation.live'),current.profile);
 go(target);
}
