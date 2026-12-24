// Multi-room viewing is driven by slot identity, with independent selection and audio.
function wallShelfLabels63(){
 return ['关注','历史记录','轮播列表','网络电视','热门','分区','关注的分区']
}
function wallShelfTabs63(selected){
 return [0,2,selected===0||selected===2?1:selected]
}
function viewingData(stage=mode){
 return {largeWall:desktop,mixed:false,mutedRoom:null,smallCellsLowQuality:false,chatOn:false,chatRange:'active',mutedChat:[],layout:stage==='duo'?'duo':stage==='overlay'?'floating':'grid',active:stage==='add'?1:0,sound:0,rooms:[0,stage==='add'?null:1,2,3],full:stage==='full',source:0,query:''}
}
function viewCount63(layout){
 return ({single:1,duo:2,stacked:2,five:5,six:6})[layout]||4
}
function wallCaption63(model){
 return (model.full?model.fullCaption:model.regularCaption)||{titles:false,place:2,autoHide:false,keep:false}
}
function wallSources63(model){
 const sets=[[0,1,2,3,4,5,6,7],[7,2,4,8,9],[3,11,0,6,9],[7,5,2,10],
   [9,10,11,5,0,2,1,8],[2,6,3,4,9,8,10,0],[10,7,1,2,8,3]];
 const rows=[...(sets[model.source]||[])];
 const offset=model.source>=4?(model.topicIndex||0)%rows.length:0;
 if(offset)rows.push(...rows.splice(0,offset));
 if(model.source>=4)rows.splice(4*(model.more?2:1));
 const order=model.orders?.[model.source]||0;
 if(order===1)rows.reverse();
 if(order===2||order===3)rows.sort((a,b)=>compareNames63(show(a)[2],show(b)[2],order===3));
 if(order===4)rows.sort((a,b)=>a-b);
 return rows
}
function wallLabels63(i,model){return model?.linkLabels?.[i]||show(i)[2]}
function wallTitle63(i){return show(i)[1]}
function viewingTiles(model){
 const {layout,active,rooms,sound}=model;
 const style=wallCaption63(model);
 const amount=viewCount63(layout);
 const cells=many(amount,i=>{
  const index=rooms[i],picked=i===active,audible=index!=null&&sound>=0&&(model.mixed||i===sound);
  const chat=index!=null && model.chatOn && !model.mutedChat.includes(i) &&
   (model.chatRange==='all'||model.chatRange==='custom'||(model.chatRange==='active'?picked:audible));
  const comment=chat?txt('太精彩了','demoFly'):'';
  const low=layout==='focus'&&model.smallCellsLowQuality&&i>0&&index!=null;
  const number=txt((i+1)+(low?' · 流畅':''),'slotNo');
  const caption=index==null?'':wallLabels63(index,model)+(style.titles?' · '+(index>=12?'分享链接示例':show(index)[1]):'');
  const label=index==null?box(ic('add_circle',25)+txt('选择直播间'),'slot'):media(show(index)[0]+'.jpg','film')+row(txt(caption,'cut'),'cellLabel')+
   (audible?box(ic('volume_up',15),'viewSoundBadge63'):'');
  return '<div class="cell'+(picked?' active aim':'')+(audible?' playingAudio':'')+'" data-slot="'+i+'" aria-pressed="'+picked+'" aria-label="第 '+(i+1)+' 格，'+(index==null?'待选台':safe(wallLabels63(index,model)))+(chat?'，弹幕开启':'')+(low?'，优先流畅':'')+(audible?'，正在发声':'')+'">'+label+number+comment+'</div>'
 });
 return box(cells,'viewWall captionAt'+(style.place??2)+' '+(amount>4?'floating corners '+layout:layout))
}
function viewingList(model){
 const list=[...new Set(wallSources63(model))],query=(model.query||'').trim().toLowerCase();
 const placed=model.rooms.slice(0,viewCount63(model.layout));
 return list.filter(i=>!query||[show(i)[1],show(i)[2],String(i+10001)].some(t=>t.toLowerCase().includes(query))).map(i=>{
  const slot=placed.indexOf(i);
  const where=slot<0?'直播中':'第 '+(slot+1)+' 格';
  return '<div data-candidate="'+i+'" class="row mediaRow'+(slot===model.active?' nowSelected':'')+'">'+media(show(i)[0]+'.jpg','thumb')+col(show(i)[1],where+' · '+(i+10001))+ic(slot<0?'add_circle':slot===model.active?'checkbox_circle_fill':'exchange',20)+'</div>'
 }).join('')||empty('search','未找到直播间','试试主播名或房间号。','清除搜索')
}
function viewModes63(){
 const modes=['single','duo','grid','floating','stacked'];
 if(phone&&!land)modes.push('focus');
 return [...modes,'vertical']
}
function viewing(model=viewingData()){
 const {layout,sound,active,rooms,full}=model;
 const compact=phone&&!land;
 const audio=act('headphone','声音来源','pickAudio');
 const mix=act('music_2',model.mixed?'关闭混音':'同时播放各格声音','wallMix63'+(model.mixed?' mixing63':''))
   .replace('<span ','<span aria-pressed="'+!!model.mixed+'" ');
 const mute=act(sound<0?'volume_mute':'volume_up',sound<0?'取消静音':'全部静音','wallMute63');
 const settings=act('equalizer','当前画面设置','viewSettings');
 const fullKey=act(full?'fullscreen_exit':'fullscreen',full?'退出全屏':'全屏','expandViewing');
 const choose=btn('第 '+(active+1)+' 格选台','add_circle','plain fullPick');
 const soundText=txt(sound<0?'已静音':model.mixed?'多路声音':'声音 · '+(sound+1)+' 号','soundAt');
 const wall=viewingTiles(model);
 if(full)return box(wall+row(row(choose+mute+mix+audio+soundText+settings,'wallFullTools63')+fullKey,'fullBar'),'shell multi63 isWideView'+(compact?' portraitWall':''));
 const modes=chips(compact?'单屏|左右|四格|叠加|上下|主次|1×4':'单画面|左右双画面|四宫格|主辅叠加|上下双画面|1×4 竖排',
  viewCount63(layout)>4?3:viewModes63().indexOf(layout),'modeStrip');
 const audioKeys=mix+mute+audio;
 const extra=act('stack',layout==='focus'?'主次分栏 · 更多布局':'更多布局','moreLayouts'+(!compact&&layout==='focus'?' focusMode':''));
 const tools=row(modes+(compact?'':spacer+audioKeys+extra),'viewTools');
 const request=rooms[active]==null?'添加到第 '+(active+1)+' 格':'更换第 '+(active+1)+' 格';
 const heading=row(txt(request,'strong cut')+spacer+soundText+(compact?extra+audioKeys:''),'pickHeading');
 const sortable=![2,3].includes(model.source);
 const visible=wallShelfTabs63(model.source),labels=wallShelfLabels63();
 const names=chips(visible.map(i=>labels[i]).join('|'),visible.indexOf(model.source),'sourceChoice');
 const controls=row(box(names,'wallSourceRail63')+act('more_2','更多来源','wallMoreSources63')+(sortable?act('sort_desc','排序','wallSort63'):'')+
  act('shapes','选择平台','wallBrowse63'),'wallSourceLine63');
 const subtitle=model.topicName?txt(model.topicName,'wallSourceName63 cut'):'';
 const next=model.source>=4&&!model.more?btn('加载更多','arrow_down_s','plain wallNext63'):'';
 const pick=box(heading+search('主播、标题、房间号或链接',model.query)+controls+
   box(subtitle+viewingList(model)+next,'pickScroll'),'pickList');
 return shell(head('多画面',act('more_2','多画面设置','displayPrefs')+settings+fullKey)+tools+box(wall+pick,'multiContent '+(compact?'vertical':'horizontal')),-1,'multi63')
}
