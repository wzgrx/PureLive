// 本地访问记录可按房间去重。观看事件独立保存，同一房间会有多行。
function pastState63(stage=mode){
 return {stage,query:'',oldest:false,filter:false,limit:50,
  entries:stage==='empty'?[]:Array.from({length:10},(_,i)=>i),marked:null,
  log:id!=='detail.journal',start:true,stop:true,period:1,kind:0,
  days:id==='detail.journalRange'?[journalDay63(21),journalDay63(14)]:null,roomOnly:null,wiped:stage==='empty',removed:new Set()}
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
 const log=id!=='route.History';
 if(log)return journalScreen63(s);
 const ready=s.stage!=='error'&&s.stage!=='loading',full=ready&&s.entries.length>0;
 const count=ready?(s.entries.length+' / '+s.limit+' 条'):'— / '+s.limit+' 条';
 const action=(full?btn('统计','','plain pastStats'):'')+(full?act(s.filter?'close':'search','筛选记录','pastFilter'):'')+act('more_2','记录选项','pastMenu');
 const tabsBar=pastTabs63(0);
 const tools=full&&!s.marked?row((s.entries.length>1?act('repeat','本页轮播与换台','pagePlay63',18):'')+btn(s.oldest?'最早观看':'最近观看',s.oldest?'sort_asc':'sort_desc','plain pastOrder')+btn(s.marked?'取消':'批量管理','checkbox_multiple','plain pastBatch'),'pastTools'):'';
 const filter=s.filter?row(ic('search',18)+txt(s.query,'pastQuery')+act('close_circle','清空筛选','pastReset',18),'pastField'):'';
 let headBar=pastHead63('观看记录',count,action)+row(tabsBar+(W>=620?tools:''),'pastNav')+filter;
 if(s.marked)headBar+=row(txt('已选 '+s.marked.size+' 个','cut')+spacer+btn('取消','','plain pastBatch')+btn('移除','','plain pastRemove')+btn('确认关注','','pale pastConfirm'),'pastSelected');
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
  const tools=W<620&&!s.marked&&split.find(a=>a.length)===rows?row((items.length>1?act('repeat','本页轮播与换台','pagePlay63',18):'')+btn(s.oldest?'最早':'最近',s.oldest?'sort_asc':'sort_desc','plain pastOrder')+btn('批量管理','','plain pastBatch'),'pastTools'):'';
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
function journalDay63(ago){
 const now=new Date();
 const day=new Date(Date.UTC(now.getFullYear(),now.getMonth(),now.getDate()-ago));
 return day.toISOString().slice(0,10)
}
function journalSample63(s){
 const events=[],term=s.query.trim().toLowerCase(),now=new Date();
 const month=now.getMonth();
 const first=[0,6,(now.getDay()+6)%7,now.getDate()-1,
   (Date.UTC(now.getFullYear(),month,now.getDate())-Date.UTC(now.getFullYear(),month-month%3,1))/86400000,366][s.period];
 const dates=[0,1,2,3,6,7,8];
 for(const i of dates){
  const day=i===8?10:i>=6?1:0;
  const local=journalDay63(day);
  if(s.wiped||s.fixedRoom!=null&&i!==s.fixedRoom||s.roomOnly!=null&&i!==s.roomOnly||
     (s.days?local<s.days[0]||local>s.days[1]:day>first))continue;
  for(const end of [true,false]){
   const id=2*i+Number(end);
   if(s.removed.has(id)||s.kind&&s.kind!==(end?2:1))continue;
   const stamp=(i===8?local:i>=6?'昨天':'今天')+' '+seenClock63(i,end);
   const video=i===2?101:i===3?102:0;
   const name=show(i)[2],title=show(i)[1],site=video===101?'Kwai':video===102?'Instagram':data.platforms[i%4].name;
   const number=video?'':'63'+String(2910+i),handle=!video&&i%4===3?'studio_hill':'';
   if(![name,title,site,stamp,number,handle].some(x=>x.toLowerCase().includes(term)))continue;
   events.push({id,i,end,stamp,name,title,site,number,handle,video,source:video?site.toLowerCase():data.platforms[i%4].source_id,local:local+'T'+seenClock63(i,end).padStart(5,'0')+':00'})
  }
 }
 return s.oldest?events.reverse():events
}
function journalScreen63(s){
 const menu=act('more_2','本地记录选项','pastMenu');
 const top=s.fixedRoom!=null?pastHead63('本房间观看日志',show(s.fixedRoom)[2],menu):
  pastHead63('观看记录','仅保存在本机',menu)+row(pastTabs63(1),'pastNav');
 const control=list(item('history','记录观看事件','',toggle(s.log),'pastEnabled')+(s.log?item('play_circle','开始观看','',toggle(s.start),'pastStarts')+item('stop_circle','停止观看','',toggle(s.stop),'pastStops'):''),'journalSwitches');
 const settings=box(control+txt(s.log?'暂停记录会保留已有事件。':'已暂停记录，仍可查看已有事件。','words muted logHelp'),'journalPrefs');
 const dates=['今天','近 7 天','本周','本月','本季','全部时间'].map(k=>uiText63(k));
 dates.push(s.days?s.days.join(' – '):uiText63('自定义日期范围'));
 const choices=chips(dates,s.days?6:s.period,'journalDate')+
  (s.roomOnly!=null?btn(show(s.roomOnly)[2],'close','pale logEveryRoom'):'')+
  chips('全部事件|开始|停止',s.kind,'journalType');
 const events=journalSample63(s),selecting=s.marked!=null;
 const controls=box(btn(s.query?'查找 · '+s.query:'查找本地事件','search','plain logSearch')+
  (s.query?act('close','清除搜索','logClear'):'')+btn('按平台统计','','plain pastStats')+
  btn(s.oldest?'最早在前':'最近在前','','plain pastOrder')+
  (selecting?btn('全选','','plain logAll')+btn('反选','','plain logInvert')+
    btn('删除 '+s.marked.size,'','plain logDelete')+btn('取消','','plain pastBatch'):btn('批量选择','','plain pastBatch'))+
  btn(selecting?'导出已选':'导出当前结果','','pale logExport'),'journalTools');
 const items=events.map(e=>{
  const selected=s.marked?.has(e.id),symbol=selecting?(selected?'checkbox_circle_fill':'checkbox_blank_circle'):(e.end?'stop_circle':'play_circle');
  return '<div data-log="'+e.id+'" class="row logEvent'+(selected?' logPicked':'')+'">'+box(ic(symbol,21),e.end?'logStop':'logStart')+col(e.name,e.site+' · '+(e.end?'停止观看':'开始观看'))+txt(e.stamp,'logTime')+'</div>'
 });
 const listBody=choices+controls+label('观看事件',items.length+' 条')+(items.length?list(items.join('')):box(txt('暂无匹配的观看事件','muted')+(s.wiped?'':btn('查看全部事件','','plain logReset')),'pastStatus'));
 const panel=box(listBody,'journalEvents');
 return shell(top+box(s.fixedRoom!=null?box(panel,'journalFlex journalSingle'):box(settings+panel,'journalFlex'),'pageInner pastBody'),-1,'past63 log63')
}
