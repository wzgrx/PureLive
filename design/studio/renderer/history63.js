// 本地访问记录可按房间去重。观看事件独立保存，同一房间会有多行。
function pastState63(stage=mode){
 return {stage,query:'',oldest:false,filter:false,limit:50,
  entries:stage==='empty'?[]:Array.from({length:10},(_,i)=>i),marked:null,
  log:true,start:true,stop:true,period:1,kind:0,wiped:false}
}
function seenClock63(i,end=false){
 const minutes=12*60+24-i%6*53+(end?22:0);
 return Math.floor(minutes/60)+':'+String(minutes%60).padStart(2,'0')
}
function pastHead63(title,sub,action){
 return row(act('arrow_left','返回','back')+box('<h1>'+safe(title)+'</h1>'+txt(sub,'meta'),'pastName')+action,'titlebar')
}
function pastTabs63(selected){
 return tabs(['历史记录','本地观看记录'],selected)
}
function pastScreen63(s=pastState63()){
 const log=id==='route.WatchJournal';
 if(log)return journalScreen63(s);
 const ready=s.stage!=='error'&&s.stage!=='loading',full=ready&&s.entries.length>0;
 const count=ready?(s.entries.length+' / '+s.limit+' 条'):'— / '+s.limit+' 条';
 const action=(full?act(s.filter?'close':'search','筛选记录','pastFilter'):'')+act('more_2','记录选项','pastMenu');
 const tabsBar=pastTabs63(0);
 const tools=full&&!s.marked?row(btn(s.oldest?'最早观看':'最近观看',s.oldest?'sort_asc':'sort_desc','plain pastOrder')+btn(s.marked?'取消':'批量关注','checkbox_multiple','plain pastBatch'),'pastTools'):'';
 const filter=s.filter?row(ic('search',18)+txt(s.query,'pastQuery')+act('close_circle','清空筛选','pastReset',18),'pastField'):'';
 let headBar=pastHead63('观看记录',count,action)+row(tabsBar+(W>=620?tools:''),'pastNav')+filter;
 if(s.marked)headBar+=row(txt('已选 '+s.marked.size+' 个','cut')+spacer+btn('取消','','plain pastBatch')+btn('确认关注','','pale pastConfirm'),'pastSelected');
 return shell(headBar+box(pastContent63(s),'pageInner pastBody'),-1,'past63')
}
function pastContent63(s){
 const query=s.query.trim().toLowerCase();
 const cols=W<520?2:W<820?3:W<1120?4:6;
 const wrap=(content)=>'<div class="cards" style="--cols:'+cols+'">'+content+'</div>';
 const info=(title,hint,action,c)=>box(box(ic('history',30),'halo')+txt(title,'strong')+txt(hint,'words muted')+btn(action,'','pale '+c),'pastStatus');
 if(s.stage==='error')return info('读取观看记录失败','请重试，或稍后再打开此页。','重试','pastRetry');
 if(s.stage==='loading')return label('正在读取观看记录…')+wrap(many(cols*(H<450?1:3),()=>box(box('','pastBlock')+box('','pastLine')+box('','pastLine shortLine'),'pastGhost')));
 if(!s.entries.length)return info('暂无观看记录','打开直播间后，可以在这里找到它。','去看热门','pastDiscover');
 const items=s.entries.filter(i=>(show(i)[1]+show(i)[2]+data.platforms[i%4].name).toLowerCase().includes(query));
 if(!items.length)return info('没有匹配的记录','换个关键词，或清空筛选。','清空筛选','pastReset');
 const split=[items.filter(i=>i<6),items.filter(i=>i>=6)];
 const groups=split.map((rows,d)=>{
  if(!rows.length)return '';
  const cap=txt((d?'昨天':'今天')+' · '+rows.length,'pastDate');
  const tools=W<620&&!s.marked&&split.find(a=>a.length)===rows?row(btn(s.oldest?'最早':'最近',s.oldest?'sort_asc':'sort_desc','plain pastOrder')+btn('批量关注','','plain pastBatch'),'pastTools'):'';
  const cards=(s.oldest?[...rows].reverse():rows).map(i=>{
   const [file,title,name]=show(i),selected=s.marked?.has(i);
   const caption=box(txt(name,'feedtitle')+txt(title,'meta'),'cardinfo');
   const face=media(file+'.jpg','film')+txt(data.platforms[i%4].name,'pastSource')+(s.marked?box(ic(selected?'checkbox_circle_fill':'checkbox_blank_circle',21),'pastMark'):'');
   return '<article class="card pastRoom'+(selected?' picked':'')+'" data-room="'+i+'">'+box(face,'cover')+row(avatar((i+6)%11)+caption,'identity')+row(ic('history',14)+txt(seenClock63(i)+' – '+seenClock63(i,true),'cut'),'pastRange')+'</article>'
  }).join('');
  return row(cap+spacer+tools,'pastGroup')+wrap(cards)
 });
 return (s.oldest?groups.reverse():groups).join('')
}
function journalScreen63(s){
 const top=pastHead63('观看记录','仅保存在本机',act('more_2','本地记录选项','pastMenu'))+row(pastTabs63(1),'pastNav');
 const control=list(item('history','记录观看事件','',toggle(s.log),'pastEnabled')+(s.log?item('play_circle','开始观看','',toggle(s.start),'pastStarts')+item('stop_circle','停止观看','',toggle(s.stop),'pastStops'):''),'journalSwitches');
 const settings=box(control+txt(s.log?'暂停记录会保留已有事件。':'已暂停记录，仍可查看已有事件。','words muted logHelp'),'journalPrefs');
 const choices=chips('今天|近 7 天|全部时间',s.period,'journalDate')+chips('全部事件|开始|停止',s.kind,'journalType');
 const events=[];
 for(const i of [0,1,6,7,8]){
  if(s.wiped||(!s.period&&i>=6)||(s.period===1&&i>=8))continue;
  for(const end of [true,false]){
   if(s.kind&&s.kind!==(end?2:1))continue;
   const stamp=(i===8?'11 月 21 日':i>=6?'昨天':'今天')+' '+seenClock63(i,end);
   events.push(row(box(ic(end?'stop_circle':'play_circle',21),end?'logStop':'logStart')+col(show(i)[2],data.platforms[i%4].name+' · '+(end?'停止观看':'开始观看'))+txt(stamp,'logTime'),'logEvent'))
  }
 }
 const listBody=choices+label('观看事件',events.length+' 条')+(events.length?list(events.join('')):box(txt('暂无匹配的观看事件','muted'),'pastStatus'));
 return shell(top+box(box(settings+box(listBody,'journalEvents'),'journalFlex'),'pageInner pastBody'),-1,'past63 log63')
}
