// Multi-room viewing is driven by slot identity, with independent selection and audio.
function viewingData(stage=mode){
 return {layout:stage==='duo'?'duo':stage==='overlay'?'floating':'grid',active:stage==='add'?1:0,sound:0,rooms:[0,stage==='add'?null:1,2,3],full:stage==='full',source:0,query:''}
}
function viewingTiles(model){
 const {layout,active,rooms,sound}=model;
 const amount=layout==='single'?1:layout==='duo'?2:4;
 const cells=many(amount,i=>{
  const index=rooms[i],picked=i===active,audible=i===sound;
  const number=txt((i+1)+'','slotNo');
  const label=index==null?box(ic('add_circle',25)+txt('选择直播间'),'slot'):media(show(index)[0]+'.jpg','film')+row(txt(show(index)[2])+spacer+ic(audible?'volume_up':'volume_mute',16),'cellLabel');
  return '<div class="cell'+(picked?' active aim':'')+(audible?' playingAudio':'')+'" data-slot="'+i+'" aria-pressed="'+picked+'" aria-label="第 '+(i+1)+' 格，'+(index==null?'待选台':safe(show(index)[2]))+(audible?'，正在发声':'')+'">'+label+number+'</div>'
 });
 return box(cells,'viewWall '+layout)
}
function viewingList(model){
 const list=[[0,1,2,3,4,5,6,7],[7,2,4,8,9],[9,10,11,5,0,2]][model.source];
 return list.filter(i=>!model.query||[show(i)[1],show(i)[2],String(i+10001)].some(t=>t.toLowerCase().includes(model.query.toLowerCase()))).map(i=>{
  const slot=model.rooms.slice(0,model.layout==='duo'?2:model.layout==='single'?1:4).indexOf(i);
  const where=slot<0?'直播中':'第 '+(slot+1)+' 格';
  return '<div data-candidate="'+i+'" class="row mediaRow'+(slot===model.active?' nowSelected':'')+'">'+media(show(i)[0]+'.jpg','thumb')+col(show(i)[1],where+' · '+(i+10001))+ic(slot<0?'add_circle':slot===model.active?'checkbox_circle_fill':'exchange',20)+'</div>'
 }).join('')||empty('search','未找到直播间','试试主播名或房间号。','清除搜索')
}
function viewing(model=viewingData()){
 const {layout,sound,active,rooms,full}=model;
 const compact=phone&&!land;
 const audio=act(sound<0?'volume_mute':'volume_up',sound<0?'为当前格打开声音':'切换声音来源','pickAudio');
 const settings=act('equalizer','当前画面设置','viewSettings');
 const fullKey=act(full?'fullscreen_exit':'fullscreen',full?'退出全屏':'全屏','expandViewing');
 const choose=btn('第 '+(active+1)+' 格选台','add_circle','plain fullPick');
 const soundText=txt(sound<0?'已静音':'声音 · '+(sound+1)+' 号','soundAt');
 const wall=viewingTiles(model);
 if(full)return box(wall+row(choose+spacer+soundText+audio+settings+fullKey,'fullBar'),'shell multi63 isWideView'+(compact?' portraitWall':''));
 const modes=chips(compact?'单画面|上下|四格|主辅':'单画面|左右双画面|四宫格|主辅叠加', ['single','duo','grid','floating'].indexOf(layout),'modeStrip');
 const tools=row(modes+spacer+audio+act('stack','更多布局','moreLayouts'),'viewTools');
 const request=rooms[active]==null?'添加到第 '+(active+1)+' 格':'更换第 '+(active+1)+' 格';
 const heading=row(txt(request,'strong')+spacer+soundText,'pickHeading');
 const pick=box(heading+search('主播、标题或房间号',model.query)+chips('关注|历史记录|热门',model.source,'sourceChoice')+box(viewingList(model),'pickScroll'),'pickList');
 return shell(head('多画面',act('more_2','多画面设置','displayPrefs')+settings+fullKey)+tools+box(wall+pick,'multiContent '+(compact?'vertical':'horizontal')),-1,'multi63')
}
