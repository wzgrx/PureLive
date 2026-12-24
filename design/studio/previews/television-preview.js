// Navigation sessions only survive within interactive preview.
function enterTvAppointment63(s){
 const n=s.page.num;
 if(n<158||n>163)return false;
 const model=scheduleDemo63(true),item=model.current;
 const title=s.nodes.find(node=>node.k==='text'&&(node.t===s.page.title||node.clockTitle));
 if(title)title.clockTitle=true;
 if(n===158||n===160){
  const delay=n===160&&item?!!item.minutes:model.countdown;
  s.index=delay?1:0;
  s.interactive.forEach((entry,j)=>{entry.selected=j===s.index;entry.value=entry.selected?'✓':''})
 }else if((n===159||n===161)&&s.planVersion!==model.serial){
  const row=s.interactive[0],edit=n===161,delay=model.countdown;
  if(title)title.t=(edit?'修改':'设置')+(delay?'倒计时打开':'每天定时打开');
  row.t=row.action=delay?'分钟数':'每天时间（24 小时）';
  row.value=delay?String(edit&&item?.minutes||30):(edit&&item?.clock||'08:00');
  s.planVersion=model.serial
 }else if(n===162){
  if(title)title.t=item?clockCaption63(item)+(item.enabled?' · 已启用':' · 已暂停'):'当前计划已取消';
  const row=s.interactive[1];
  row.t=row.action=item?.enabled?'暂停任务':'启用任务'
 }else if(n===163&&title&&item)title.t='取消'+clockCaption63(item)+'的定时任务？';
 return true
}
function tvAppointmentAction63(s,a,draw){
 const n=s.page.num;
 if(n<158||n>163)return false;
 const model=scheduleDemo63(true),item=model.current;
 if((n===158||n===160)&&['每天','倒计时'].includes(a)){
  model.countdown=a==='倒计时';model.editing=n===160;model.serial++;
  tvTo63(model.editing?'ui.tv.edit-time@main':'ui.tv.appointment-time@main');return true
 }
 if((n===159||n===161)&&a==='保存'){
  model.editing=n===161;
  const field=s.interactive[0];
  if(saveSample63(model,String(field.value??'').trim(),field.action==='分钟数')){
   tvTo63('ui.tv.appointment-actions@main');
   say('已更新本次预览的计划，不会触发实际播放。')
  }
  return true
 }
 if(n===162){
  if(!item){tvTo63('ui.tv.appointment@main');return true}
  if(a==='暂停任务'||a==='启用任务'){
   item.enabled=!item.enabled;enterTvAppointment63(s);draw();return true
  }
 }
 if(n===163&&a==='取消定时'){
  model.items=model.items.filter(row=>row!==item);model.current=null;
  model.editing=false;tvTo63('ui.tv.automation@main');say('已取消选中的示例计划。');return true
 }
 return false
}

const tvDrafts=new Map();

// Bind menus to the preview that opened them. Leaving a board while a
// chooser is visible must not update the next board's settings or focus.
function tvLocalMenu63(s,title,choices,apply){
 const key=current.key;
 modal(title,...choices.map(title=>B(title,()=>{
  closeModal();
  if(present&&current.key===key&&tvDrafts.get(key)===s)apply(title)
 },'wide')))
}
const tvRailIcons63=new Map([
 ['默认图标',''],['爱心','heart_3'],['星标','star'],['热门','fire'],['分类','shapes'],['应用','layout_grid'],
 ['发现','compass'],['历史','history'],['时间','time'],['搜索','search'],['电视','tv'],['直播','live'],['链接','link'],
 ['电影','film'],['音乐','music_2'],['图片','image'],['首页','home'],['书签','bookmark'],['游戏','gamepad'],
 ['个人','user'],['文件','folder'],['火箭','rocket'],['树叶','leaf'],['太阳','sun'],['月亮','moon']
]);
function tvPaintRail63(s){
 frame.tvRailBoard63(s);paintTv63(s)
}
function tvRailIcon63(s,row){
 tvLocalMenu63(s,row.title+' · 选择图标',[...tvRailIcons63.keys()],name=>{
  row.icon=tvRailIcons63.get(name);tvPaintRail63(s)
 })
}
function tvRailEdit63(s){
 const r=s.rail,group=r.groups[r.group],at=r.at,row=group[at];
 const choices=[...(at>0?['上移']:[]),...(at+1<group.length?['下移']:[]),...(at>1?['移至顶部']:[]),
    '更换图标',...(row.icon?['恢复图标']:[])];
 tvLocalMenu63(s,row.title,choices,name=>{
  if(name==='更换图标'){tvRailIcon63(s,row);return}
  if(name==='恢复图标')row.icon='';
  else{
   r.at=name==='移至顶部'?0:at+(name==='上移'?-1:1);
   group.splice(r.at,0,...group.splice(at,1))
  }
  tvPaintRail63(s)
 })
}
function tvRailLift63(s){
 const r=s.rail,node=s.interactive[s.index];
 if(!node?.action.startsWith('railPane:')||r.draft)return;
 r.at=Number(node.action.split(':')[1]);r.tab=null;r.origin=r.at;
 r.draft=r.groups[r.group].slice();tvPaintRail63(s)
}
function tvRailActivate63(s,node){
 const r=s.rail,group=r.groups[r.group],n=Number(node.action.split(':')[1]);
 if(r.draft){
  if(node.action==='railPane:'+r.at){r.groups[r.group]=r.draft;r.draft=null}
 }else if(node.action.startsWith('railTab:')){
  r.tab=n;
  if(n===3){
   tvLocalMenu63(s,'导航图标',group.map(p=>p.title),name=>tvRailIcon63(s,group.find(p=>p.title===name)));
   return
  }
  if(n===4){
   tvLocalMenu63(s,'重置显示、图标和顺序？',['取消','恢复默认'],choice=>{
    if(choice==='恢复默认'){
     r.groups[r.group]=frame.tvRailRows63(r.group);r.at=r.top=0;r.tab=null
    }
    tvPaintRail63(s)
   });
   return
  }
  r.group=n;r.at=r.top=0;r.tab=null
 }else{
  r.tab=null;r.at=n;
  const row=group[n];
  if(row.shown&&row.page&&!group.some(other=>other!==row&&other.page&&other.shown)){
   say('请至少保留一个内容页')
  }else row.shown=!row.shown
 }
 tvPaintRail63(s)
}
function tvRailKey63(e,s,node){
 const r=s.rail,k=e.key;
 if(['Escape','BrowserBack','GoBack'].includes(k)){
  if(!r.draft)return false;
  if(!e.repeat){r.at=r.origin;r.draft=null;tvPaintRail63(s)}
  return true
 }
 const tab=node.action.startsWith('railTab:'),n=Number(node.action.split(':')[1]);
 if(['ContextMenu','m','M'].includes(k)){
  if(!e.repeat&&!tab)tvRailLift63(s);
  return true
 }
 if(['Enter','Select',' '].includes(k)){
  if(!tab&&!r.draft)return tvPressCard63(e,s,node);
  if(!e.repeat)tvRailActivate63(s,node);
  return true
 }
 if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(k))return false;
 const v=k==='ArrowUp'||k==='ArrowDown',d=k==='ArrowUp'||k==='ArrowLeft'?-1:1;
 if(tab){
  if(!v)r.tab=Math.max(0,Math.min(4,n+d));
  else if(d>0){r.tab=null;r.at=r.top}
 }else{
  r.tab=null;r.at=n;
  if(!v){
   if(!r.draft&&!e.repeat&&d>0)tvRailEdit63(s);
   return true
  }
  const rows=r.draft??r.groups[r.group],next=n+d;
  if(next<0&&!r.draft)r.tab=r.group;
  if(next>=0&&next<rows.length){
   if(r.draft)rows.splice(next,0,...rows.splice(n,1));
   r.at=next
  }
 }
 tvPaintRail63(s);return true
}

// The sample queue is local to Studio. No account, stream or lyrics API is used.
const tvSongs63=[
 ['夏日海岸','北辰',263,2],['云朵的形状','云上乐团',252,1],['沿河慢行','日落放映社',228,6],
 ['在路上','林间的风',196,3],['城市晚风','东岸街道',248,8],['入夜','蓝调放映厅',231,10]
];
const tvTune63={at:0,sec:73,paused:false,mode:0,quality:0,words:true,likes:new Set(),
 order:[0,1,2,3,4,5],last:0,stride:10,dir:0,mini:true};
function tvSongTime63(n){
 return String(Math.floor(n/60)).padStart(2,'0')+':'+String(Math.floor(n%60)).padStart(2,'0')
}
// Album art and all actions below are local fixtures, unrelated to the
// signed-in account. Folder selection never edits the user's playlists.
const tvSampleTracks63=[...tvSongs63,
 ['晨光','北辰',210,7],['逆流','云上乐团',188,8],['岛屿','山野',232,9],
 ['遥望','东岸街道',264,4],['车窗外','阿海',192,1],['一盏灯','小鹿',250,5]];
const tvMusicCopies63={
 folders:['音乐现场','稍后欣赏'],saved:new Set([0]),source:2,batch:1,
 daily:[1,2,3,4,5,6],records:[4,5,6,7,8,9],recent:[0,2,3,1,5,4],favorite:false,list:''
};
// This state lives only in the preview. No account or watch history is read.
const tvHistoryOpt63={music:false,video:false};
function tvHistorySync63(s,kind){
 const on=tvHistoryOpt63[kind],label=kind==='music'?'音乐记录同步':'视频进度同步';
 const text=on?'关闭后停止回传，已同步的记录会保留。':kind==='music'?
  '开启后，从下一首开始，将歌曲编号与分集编号记入哔哩哔哩云历史。':
  '开启后，从下次播放开始，将视频编号、分集编号和播放位置同步到哔哩哔哩。';
 modal(label,E('p','','示例账号 · 此预览不连接平台。'+text),B('取消',closeModal),
   B(on?'关闭同步':'开启同步',()=>{tvHistoryOpt63[kind]=!on;closeModal();paintTv63(s)},'solid'))
}
function tvStartHistory63(s,row,reset=false){
 if(row.choosePart){
  const list=frame.tvState63('ui.tv.video-parts@main');
  list.parent=s;list.pendingArchive=row;list.partsPanel.episode=0;
  tvDrafts.set(current.key,list);tvRefreshParts63(list,1);return
 }
 if(row.season){
  const child=frame.tvState63('ui.tv.video-season@main');
  child.seasonProgress={1:row.done||row.seconds<=5?null:{episode:row.episode,seconds:row.seconds}};
  child.parent=s;tvDrafts.set(current.key,child);paintTv63(child);return
 }
 const child=frame.tvState63('ui.tv.video-player@main');
 child.parent=s;child.historyTitle=row.t;
 child.sampleEpisode=Number(/^P([1-9]\d*)$/.exec(row.part||'')?.[1]||1);
 child.nodes[2].t=row.t+(row.part?' · '+row.part:'');
 child.nodes.at(-1).t='左右选择　　 确定  操作　　 返回  '+(s.pendingArchive?'选集':'历史记录');
 const bar=child.nodes.find(n=>n.k==='progress');
 bar.elapsed=reset||row.done?0:row.seconds;bar.total=726;bar.t=tvSongTime63(bar.elapsed);
 tvTextLine63(child);tvDrafts.set(current.key,child);paintTv63(child)
}
function tvHistoryMenu63(s){
 const item=s.interactive[s.index];
 if(!s.historyPage||!item?.action.startsWith('historyItem:'))return false;
 const h=s.historyPage,rows=h.cloud?h.records.cloud:h.records.local;
 const index=Number(item.action.split(':')[1]),row=rows[index];
 if(!row)return false;
 const restore=()=>{tvDrafts.set(current.key,s);frame.tvHistoryBoard63(s);paintTv63(s)};
 const options=[[row.season||row.choosePart?'打开':!row.done&&row.seconds>5?'继续播放':'播放',()=>tvStartHistory63(s,row)]];
 if(!row.season&&!row.choosePart&&!row.done&&row.seconds>5)options.push(['从头播放',()=>tvStartHistory63(s,row,true)]);
 const remove=h.cloud?'从云历史移除':'从本机历史移除';
 options.push([remove,()=>{
  tvMusicPanel63(s,remove+' · '+row.t,[['取消',restore],['移除示例记录',()=>{
   if(rows[index]===row)rows.splice(index,1);restore()
  },h.cloud?'保留本机记录':'保留云历史']])
 }]);
 tvMusicPanel63(s,row.t,options);return true
}
function tvHistoryAction63(s,b){
 const a=b.action;
 if(s.page.num===232&&a==='音乐记录同步'){tvHistorySync63(s,'music');return true}
 if(!s.historyPage)return false;
 if(a==='视频进度同步'){tvHistorySync63(s,'video');return true}
 if(a==='本机历史'||a==='云历史'){
  s.historyPage.cloud=a==='云历史';frame.tvHistoryBoard63(s);paintTv63(s);return true
 }
 if(a==='刷新'){paintTv63(s);say('已刷新示例记录');return true}
 if(a.startsWith('historyItem:')){
  const rows=s.historyPage.cloud?s.historyPage.records.cloud:s.historyPage.records.local;
  tvStartHistory63(s,rows[Number(a.split(':')[1])]);return true
 }
 return false
}
const tvProfileChoices63={series:new Set(),video:true,artist:true};
// Each visit has its own episode clock. Seeking in this preview must not
// rewrite the cloud history sample or bring back a completed episode.
function tvSeasonPoint63(s){
 if(!s?.season)return null;
 s.seasonProgress??={1:{episode:3,seconds:197}};
 return s.seasonProgress[s.season]??null
}
function tvProfileState63(s){
 if(![203,204,206,207,219].includes(s.page.num))return;
 const series=!!s.season,artist=s.page.num===219;
 const button=s.interactive.find(n=>n.action===(series?'追番':'已关注'));
 if(!button)return;
 const yes=series?tvProfileChoices63.series.has(s.season):artist?tvProfileChoices63.artist:tvProfileChoices63.video;
 button.selected=yes;button.t=series?yes?'取消追番':'追番':artist?yes?'取消关注歌手':'关注歌手':yes?'取消关注':'关注';
 if(!series)return;
 const first=s.season===1;
 s.nodes[0].t=first?'穿越山海 · 第一季':'穿越山海 · 第二季';
 const point=tvSeasonPoint63(s);
 s.interactive[0].t=point?'继续 · '+tvSongTime63(point.seconds):'播放第一集';
 for(const b of s.interactive){
  if(!b.action.startsWith('episode:'))continue;
  const n=Number(b.action.slice(8));b.selected=n===point?.episode;
  b.hint=b.selected?tvSongTime63(point.seconds)+' / 12:06':n%4===0?'会员 · 12:06':'12:06'
 }
 if(s.page.num===203){
  s.nodes[3].t=first?'评分 9.2　·　自然　纪实　·　2026 年':'评分 9.4　·　自然　人文　·　2026 年';
  s.nodes[4].t=first?'从雪山到海岸，记录四季间迁徙的生命。':'沿着潮汐的方向，走访海岸线上的村庄。'
 }
}
function tvEpisodeOpen63(s,episode,reset=false){
 const child=frame.tvState63('ui.tv.video-player@main');
 child.parent=s;child.seriesName=s.nodes[0].t;child.sampleEpisode=episode;
 child.nodes[2].t=child.seriesName+' · 第 '+episode+' 集';
 child.nodes.at(-1).t='左右选择　　 确定  操作　　 返回  选集';
 const bar=child.nodes.find(n=>n.k==='progress');
 const point=tvSeasonPoint63(s);
 bar.elapsed=point?.episode===episode&&!reset?point.seconds:0;bar.total=726;bar.t=tvSongTime63(bar.elapsed);
 tvTextLine63(child);tvDrafts.set(current.key,child);paintTv63(child)
}
function tvEpisodeMenu63(s){
 if(!s.season)return false;
 const b=s.interactive[s.index];
 if(!b?.action.startsWith('episode:'))return false;
 const n=Number(b.action.slice(8));
 if(!b.selected)return false;
 tvMusicPanel63(s,b.t,[['继续播放',()=>tvEpisodeOpen63(s,n)],['从头播放',()=>tvEpisodeOpen63(s,n,true)]]);
 return true
}
let tvPlayNext63=true;
function tvRefreshParts63(s,target){
 const p=s.partsPanel;
 if(target>0){
  p.first=Math.max(1,Math.min(p.count-4,Math.min(target,Math.max(p.first,target-4))));
  s.index=target-p.first+1
 }else s.index=0;
 p.auto=tvPlayNext63;frame.tvPartsBoard63(s);paintTv63(s)
}
function tvSelectParts63(player){
 const s=frame.tvState63('ui.tv.video-parts@main');
 s.parent=player;
 const p=s.partsPanel;
 p.count=player.seriesName?36:7;p.episode=player.sampleEpisode??1;
 const point=tvSeasonPoint63(player.parent);
 p.mark=player.parent?.page.num===200?3:(point?.episode??0);
 p.seconds=point?.seconds??197;p.time=tvSongTime63(p.seconds);
 tvDrafts.set(current.key,s);tvRefreshParts63(s,p.episode)
}
function tvMovePart63(s,direction){
 const p=s.partsPanel;
 const row=s.interactive[s.index],index=row.action==='autoEpisode'?0:Number(row.action.split(':')[1]);
 const next=Math.max(0,Math.min(p.count,index+direction));
 tvRefreshParts63(s,next)
}
function tvSetPlaybackPart63(s,n,pos){
 const bar=s.nodes.find(row=>row.k==='progress');
 s.sampleEpisode=n;
 s.nodes[2].t=(s.seriesName||s.historyTitle||'夏日海岸')+' · 第 '+n+' 集';
 bar.elapsed=pos;bar.total=726;bar.t=tvSongTime63(pos);
 tvTextLine63(s)
}
// The preview clock is separate from the committed episode, including
// during a hold at the end of a file. Only release or OK advances a part.
let tvScrub63=null;
function tvDropSeek63(){
 clearTimeout(tvScrub63?.timer);
 tvScrub63=null
}
function tvSeekOwner63(v){
 return v&&present&&current?.key===v.key&&tvDrafts.get(v.key)===v.s&&
  v.doc===iframeDoc&&v.screen?.isConnected&&v.episode===v.s.sampleEpisode&&
  !v.s.textPanel&&!v.s.partsPanel
}
function tvFinishSeek63(commit){
 const v=tvScrub63;
 tvDropSeek63();
 if(!tvSeekOwner63(v))return false;
 const s=v.s;
 if(commit&&v.pos!==v.origin)tvCommitPosition63(s,s.sampleEpisode??1,v.pos);
 paintTv63(s);
 return true
}
function tvReleaseSeek63(e){
 const v=tvScrub63;
 if(!v||e.key!==v.button||v.code&&e.code!==v.code)return;
 tvFinishSeek63(true)
}
function tvPreviewSeek63(s,e,sign){
 if(tvScrub63&&!tvSeekOwner63(tvScrub63))tvDropSeek63();
 const held=tvScrub63;
 if(e.repeat&&(!held||e.key!==held.button||held.code&&e.code!==held.code))return true;
 const bar=s.nodes.find(n=>n.k==='progress');
 if(!bar||!(bar.total>0))return false;
 const v=(tvScrub63??={s,key:current.key,doc:iframeDoc,episode:s.sampleEpisode,
  pos:bar.elapsed,origin:bar.elapsed,count:0,sign:0});
 v.button=e.key;v.code=e.code;
 v.count=sign===v.sign?v.count+1:1;v.sign=sign;
 v.step=[10,20,30,60][Math.min(3,Math.floor((v.count-1)/4))];
 v.pos=Math.max(0,Math.min(bar.total,v.pos+sign*v.step));
 const delta=v.pos-v.origin;
 const text='定位至 '+tvSongTime63(v.pos)+(delta?' · '+(delta>0?'+':'−')+tvSongTime63(Math.abs(delta)):'')+
  ' · 每次 '+v.step+' 秒';
 paintTv63(s,true,{pos:v.pos,stamp:tvSongTime63(v.pos),text});
 v.screen=iframeDoc.querySelector('.television63');
 clearTimeout(v.timer);
 v.timer=setTimeout(()=>{if(tvScrub63===v)tvFinishSeek63(document.hasFocus())},1000);
 return true
}
function tvCommitPosition63(s,dest,pos){
 const total=s.seriesName?36:7;
 const parent=s.parent,point=tvSeasonPoint63(parent);
 if(parent?.season){
  if(726-pos<=5||pos*100>=726*98){
   if(point?.episode===dest)parent.seasonProgress[parent.season]=null
  }else if(pos>5)parent.seasonProgress[parent.season]={episode:dest,seconds:pos}
 }
 if(pos===726&&tvPlayNext63&&dest<total){dest++;pos=0}
 tvSetPlaybackPart63(s,dest,pos);
 if(pos===726){
  const button=s.interactive.find(n=>n.action==='暂停');
  if(button){button.icon='play_fill';button.t='播放'}
  say('已播放完毕')
 }
}
function tvPartAction63(s,b){
 const a=b.action;
 if(s.page.num===200&&['继续播放','播放','选择分集'].includes(a)){
  const player=frame.tvState63('ui.tv.video-player@main');
  player.parent=s;player.historyTitle='夏日海岸';
  tvSetPlaybackPart63(player,3,a==='播放'?0:197);
  if(a==='选择分集'){
   const list=frame.tvState63('ui.tv.video-parts@main');
   list.parent=s;list.detailPlayer=player;list.partsPanel.count=7;
   list.partsPanel.mark=3;list.partsPanel.episode=3;
   tvDrafts.set(current.key,list);tvRefreshParts63(list,3);return true
  }
  tvDrafts.set(current.key,player);paintTv63(player);return true
 }
 if(s.partsPanel){
  if(a==='autoEpisode'){
   tvPlayNext63=!tvPlayNext63;
   tvRefreshParts63(s,0);return true
  }
  const n=Number(a.split(':')[1]);
  if(s.pendingArchive){
   tvStartHistory63(s,{...s.pendingArchive,choosePart:false,part:'P'+n},true);return true
  }
  const player=s.detailPlayer??s.parent??frame.tvState63('ui.tv.video-player@main');
  const pos=n===s.partsPanel.mark?(s.partsPanel.seconds??197):0;
  if(s.detailPlayer||!s.parent||n!==s.partsPanel.episode)tvSetPlaybackPart63(player,n,pos);
  if(!s.parent)player.parent=s;
  tvDrafts.set(current.key,player);paintTv63(player);return true
 }
 if(s.page.num!==212||s.textPanel)return false;
 if(a==='选集'){tvSelectParts63(s);return true}
 if(a==='整集进度'){say('用左右方向键调整整集进度，单集内的文件切换不改变集号。');return true}
 if(!['上一集','下一集','后退 10 秒','快进 10 秒'].includes(a))return false;
 const bar=s.nodes.find(row=>row.k==='progress');
 const active=s.sampleEpisode??1,total=s.seriesName?36:7;
 let dest=active,pos=bar.elapsed??197;
 if(a.endsWith('集')){
  dest=active+(a==='上一集'?-1:1);
  if(dest<1||dest>total){say(dest<1?'已是第一集':'已是最后一集');return true}
  pos=0
 }else{
  pos=Math.min(726,Math.max(0,pos+(a.startsWith('后退')?-10:10)));
 }
 tvCommitPosition63(s,dest,pos);
 paintTv63(s);return true
}
function tvProfileAction63(s,b){
 const a=b.action,num=s.page.num;
 if(![203,204,206,207,219].includes(num))return false;
 const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
 if(a==='追番'||a==='已关注'){
  const apply=()=>{
   if(s.season){
    if(b.selected)tvProfileChoices63.series.delete(s.season);else tvProfileChoices63.series.add(s.season)
   }else if(num===219)tvProfileChoices63.artist=!b.selected;
   else tvProfileChoices63.video=!b.selected;
   restore()
  };
  if(num===219)apply();
  else tvMusicPanel63(s,b.t+' · '+s.nodes[0].t,[['取消',restore],[b.t,apply,'仅演示']]);
  return true
 }
 if(a==='剧集简介'||a==='作者资料'){
  const info=s.season?s.season===1?'从雪山到海岸，记录四季间迁徙的生命。':'沿着潮汐的方向，走访海岸线上的村庄。':
     num===219?'北辰 · 音乐人。分享巡演现场和创作手记。':'山野阿澈 · 12.6 万粉丝。记录山野、海岸与城市。';
  modal(s.nodes[0].t,E('p','',info),B('返回',closeModal));return true
 }
 if(!s.season)return false;
 if(a==='其他季度'||a==='上一页'||a==='下一页'){
  const open=(season,stage)=>{
   const child=frame.tvState63('ui.tv.video-season@'+stage);
   child.season=season;child.parent=s.parent;child.seasonProgress=s.seasonProgress;
   if(season!==1&&stage==='main')child.index=5;
   tvDrafts.set(current.key,child);paintTv63(child)
  };
  if(a==='其他季度'){
   const season=s.season===1?2:1;
   tvMusicPanel63(s,a,[[season===2?'第二季':'第一季',()=>open(season,'main')],['返回',restore]])
  }else open(s.season,a==='上一页'?'main':'scroll1');
  return true
 }
 if(a==='继续播放'){tvEpisodeOpen63(s,tvSeasonPoint63(s)?.episode??1);return true}
 if(a.startsWith('episode:')){tvEpisodeOpen63(s,Number(a.slice(8)));return true}
 return false
}
function tvLookupPaint63(s,focus){
 frame.tvLookup63(s);
 const i=s.interactive.findIndex(n=>n.t===focus);
 if(i>=0)s.index=i;
 tvDrafts.set(current.key,s);paintTv63(s)
}
function tvLookupBack63(s){
 s.term='';s.slice=0;s.index=0;
 tvLookupPaint63(s,s.recent[0])
}
function tvLookupSubmit63(s,word){
 const key=word.toLowerCase();
 s.recent=[word,...s.recent.filter(w=>w.toLowerCase()!==key)].slice(0,s.page.num===57?20:15);
 s.term=word;s.index=0;
 tvLookupPaint63(s,s.scope)
}
// Metric changes remain in this Studio rehearsal only. Both scroll
// positions use the same values and the same step sizes as the TV panel.
const tvChatMetrics63=new Map();
// Session-only copies of the TV controls. A single preset covers both
// scroll positions. The editor never touches the installation's settings.
const tvChatDefaults63={'显示区域':100,'弹幕速度':95,'弹幕字号':20,'描边宽度':1.5,'透明度':100};
let tvChatSaved63=null;
function tvChatTemplate63(s){
 const names=Object.keys(tvChatDefaults63),key=current.key;
 const options=new Map([
  ['精简 · 20% 区域 · 16 号字',[20,118,16,1.5,92]],
  ['舒适 · 35% 区域 · 17 号字',[35,105,17,1.5,90]],
  ['密集 · 55% 区域 · 15 号字',[55,138,15,1.2,88]],
  ['恢复默认 · 100% 区域 · 20 号字',Object.values(tvChatDefaults63)]
 ]);
 const save='保存当前样式为我的模板';
 const currentPage=()=>present&&key===current.key&&tvDrafts.get(key)===s;
 const capture=()=>{
  if(!currentPage())return;
  tvChatSaved63=names.map(name=>tvChatMetrics63.get(name)??tvChatDefaults63[name]);
  say('已保存当前弹幕样式 · Studio 本地示例')
 };
 if(tvChatSaved63)options.set('应用我的模板',tvChatSaved63);
 tvLocalMenu63(s,'弹幕样式模板',[...options.keys(),save],choice=>{
  if(!currentPage())return;
  if(choice===save){
   if(!tvChatSaved63)capture();
   else tvLocalMenu63(s,'覆盖我的模板？',['取消','覆盖'],answer=>{if(answer==='覆盖')capture()});
   return
  }
  const values=options.get(choice);
  if(!values)return;
  names.forEach((name,i)=>tvChatMetrics63.set(name,values[i]));
  paintTv63(s);say('已应用弹幕样式')
 })
}
function tvChatMeasure63(n,step=0){
 const m=n.metric;
 if(!m)return;
 const old=tvChatMetrics63.get(n.action)??m.now;
 m.now=Math.max(m.min,Math.min(m.max,old+step*m.step));
 n.value=(m.step<1?m.now.toFixed(2):m.now)+m.unit;
 if(step)tvChatMetrics63.set(n.action,m.now)
}
function tvChatHold63(s,hold){
 s.held=hold;
 const back=s.interactive.find(n=>n.action==='回到最新');
 if(!hold&&s.arrivals63?.length){
  const lines=s.interactive.filter(n=>n.action.startsWith('message:'));
  const rows=[...s.arrivals63,...lines.map(n=>({t:n.t,hint:n.hint,giftDemo:n.giftDemo,removed63:n.removed63}))];
  lines.forEach((line,i)=>Object.assign(line,rows[i]));s.arrivals63=[]
 }
 if(back)back.t=hold&&s.arrivals63?.length?s.arrivals63.length+' 条新消息':'回到最新';
 const title=s.nodes.find(n=>n.k==='text'&&n.t.startsWith('弹幕列表'));
 if(title)title.t=hold?'弹幕列表 · 已暂停滚动':'弹幕列表';
 const toggle=s.interactive.find(n=>n.action==='暂停滚动');
 if(toggle){toggle.t=hold?'继续滚动':'暂停滚动';toggle.selected=hold}
}
// Video comments have a separate cursor and selection from live chat.
// Only local examples are changed. Never send a reaction from the editor.
function tvDiscussion63(s){
 if(s.discussion63)return s.discussion63;
 const slots=s.interactive.filter(n=>n.action.startsWith('message:'));
 const rows=slots.map((n,i)=>({title:n.t,text:n.hint,likes:98-i*13,replies:6-i,liked:false}));
 for(const [title,text,likes,replies] of [
  ['海风　12:32','想知道录音用的是什么设备。',33,2],
  ['小晴　12:31','最后一段的光线很好。',29,1],
  ['月白　12:30','这片沙滩适合带小朋友去吗？',17,0],
  ['夏树　12:29','下一集见！',8,0],
 ])rows.push({title,text,likes,replies,liked:false});
 const footer=s.interactive.find(n=>n.action==='加载更多');
 return s.discussion63={slots,rows,footer,latest:false,second:false,loaded:false}
}
function tvDiscussionPaint63(s,focus){
 const {slots,rows,footer,latest,second,loaded}=tvDiscussion63(s);
 const ordered=latest?[rows[0],...rows.slice(4),...rows.slice(1,4)]:rows;
 slots.forEach((node,i)=>{
  const row=ordered[i+(second?slots.length:0)];
  node.comment63=row;node.t=row.title;node.hint=row.text;
  node.value=(row.likes+Number(row.liked))+(row.liked?' 已赞':' 赞')+(row.replies?' · '+row.replies+' 回复':'')
 });
 for(const n of s.interactive){
  if(n.action==='热门'||n.action==='最新')n.selected=n.action===(latest?'最新':'热门')
 }
 footer.t=second?'返回顶部':loaded?'下一页':'加载更多';
 const tip=s.nodes.find(n=>n.tone==='tip');
 if(tip)tip.t=second?'第 2 页　首条按上键返回上一页':'第 1 页　确定查看评论和回复';
 s.index=focus.index;paintTv63(s)
}
function tvDiscussionAction63(s,b){
 if(s.page.num!==215||b.action==='返回')return false;
 const board=tvDiscussion63(s),{slots,footer}=board;
 if(b.action==='热门'||b.action==='最新'){
  const latest=b.action==='最新';
  if(board.latest!==latest){board.latest=latest;board.loaded=false}
  board.second=false;tvDiscussionPaint63(s,b);return true
 }
 if(b===footer){
  board.loaded=true;board.second=!board.second;
  tvDiscussionPaint63(s,board.second?slots[0]:s.interactive.find(n=>n.selected));return true
 }
 const pos=slots.indexOf(b);
 if(pos<0)return false;
 const row=b.comment63||board.rows[pos],key=current.key;
 const active=()=>present&&current.key===key&&tvDrafts.get(key)===s&&s.interactive[s.index]===b;
 const finish=()=>{closeModal();if(active())tvDiscussionPaint63(s,b)};
 const detail=()=>{
  if(!active())return;
  const buttons=[B('返回',finish)];
  if(row.replies)buttons.push(B('查看回复（'+row.replies+'）',()=>{
   if(!active())return;
   const replies=['我也想知道。','在片尾有说明。','谢谢分享！','可以看一下置顶。','已经收藏了。','期待下一集。'];
   modal('评论回复',E('p','wide',row.text),
    ...replies.slice(0,row.replies).map((line,i)=>E('p','wide','观众 '+(i+1)+' · '+line)),B('返回评论',detail))
  }));
  const action=row.liked?'取消评论点赞':'点赞评论';
  buttons.push(B(action,()=>{
   if(!active())return;
   modal(action,E('p','wide','仅修改本次预览，不会提交到平台。'),B('取消',detail),B('确认',()=>{
    if(!active())return;
    row.liked=!row.liked;finish()
   },'solid'))
  }));
  modal(row.title,E('p','wide',row.text),...buttons)
 };
 detail();return true
}
function tvTranscriptAction63(s,b){
 if(s.page.num!==131)return false;
 const a=b.action;
 if(a==='回到最新'||a==='暂停滚动'){
  tvChatHold63(s,a!=='回到最新'&&!s.held);
  if(!s.held)s.index=0;
  paintTv63(s);return true
 }
 if(!a.startsWith('message:'))return false;
 tvChatHold63(s,true);paintTv63(s);
 if(b.removed63){say('这条消息已经撤回');return true}
 const text=E('p','wide',b.hint);
 const update=B(s.namedGift?'重置礼物示例':'模拟补全礼物名称',()=>{
  closeModal();
  if(!present||tvDrafts.get(current.key)!==s)return;
  s.namedGift=!s.namedGift;
  b.hint='送出 '+(s.namedGift?'星光':'礼物 708')+' ×3';
  paintTv63(s);say('同一笔礼物留在原位，数量不变。')
 });
 const act=(label,run)=>B(label,()=>{
  closeModal();
  if(!present||tvDrafts.get(current.key)!==s||!s.held)return;
  run();tvChatHold63(s,true);paintTv63(s)
 });
 const incoming=act('模拟收到 3 条新消息',()=>{
  s.arrivals63=[['溪流','收到，谢谢！'],['山间听风','好像看见灯塔了'],['小满','那片云散开了']]
   .map(([t,hint])=>({t,hint,giftDemo:false,removed63:false}))
 });
 const withdraw=act('模拟撤回当前留言',()=>{
  Object.assign(b,{t:'消息已移除',hint:'',giftDemo:false,removed63:true})
 });
 modal(b.t,text,...(b.giftDemo?[update]:[]),...(!s.arrivals63?.length?[incoming]:[]),withdraw,
  B('关闭',()=>{closeModal();if(tvDrafts.get(current.key)===s)paintTv63(s)}));
 return true
}
// Keep editor ownership separate from the page key. A callback from a
// covered or replaced TV view cannot submit text to the next draft.
let tvTextTicket63=0;
function tvLiveEntry63(s,phone){
 const key=current.key,ticket=++tvTextTicket63;
 const active=()=>present&&current.key===key&&tvDrafts.get(key)===s&&ticket===tvTextTicket63;
 const field=E('input','wide'),help=E('p','wide','按确认键输入，按返回键收起键盘');
 const label=phone?'电视搜索输入':'搜索直播间';
 field.setAttribute('aria-label',label);field.maxLength=phone?512:16384;
 field.placeholder='输入关键词、房间号或直播链接';field.value=s.liveTerm||'';
 help.setAttribute('aria-live','polite');
 const dismiss=()=>{
  if(!active())return;
  tvTextTicket63++;closeModal();paintTv63(s)
 };
 function accept(){
  if(!active())return;
  const word=field.value.trim();
  if(!word||/[\x00-\x1f\x7f]/.test(word)){help.textContent='请输入有效的搜索内容';field.focus();return}
  const link=/:\//.test(word)||(findRoomLinks(word)||[]).length>0;
  if(phone&&link){help.textContent='此处只接收手机发送的搜索词，链接请使用链接播放。';field.focus();return}
  s.liveTerm=word;dismiss();
  if(!phone&&studioAddresses63(word,()=>s.liveTerm===word&&tvDrafts.get(key)===s,
    label=>say('打开 · '+label+' · 离线预览'),()=>say('搜索已提交 · 仅本地示例')))return;
  say(link?'已识别分享内容 · 预览不打开真实网址':'搜索已提交 · 仅本地示例')
 }
 const repeat=B('模拟输入窗口返回后收到同一按键',()=>{
  if(!active())return;
  dismiss();say('同一次按键只收起输入窗口。再次按返回才离开搜索页。')
 });
 const change=B('模拟切换页面',()=>{if(!active())return;dismiss();say('旧输入窗口已关闭，迟到的内容不会提交')});
 field.onkeydown=e=>{
  if(e.isComposing||e.key!=='Enter')return;
  e.preventDefault();e.stopPropagation();if(!e.repeat)accept()
 };
 modal(label+' · Studio',field,help,repeat,change,B('取消',dismiss),B('搜索',accept,'solid'));
 field.focus();field.select()
}
function tvLookupInput63(s,initial,phone=false){
 const origin=current.key,input=E('input'),error=E('p','');
 const title=phone?'手机输入 · 本地模拟':'输入关键词';
 input.setAttribute('aria-label',title);input.maxLength=128;input.value=initial;
 function submit(){
  const word=input.value.trim();
  if(!word||/[\x00-\x1f\x7f]|:\/\//.test(word)){error.textContent='请输入搜索词，直播链接请使用直播搜索。';input.focus();return}
  closeModal();
  if(present&&origin===current.key&&tvDrafts.get(origin)===s)tvLookupSubmit63(s,word)
 }
 input.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.preventDefault();submit()}};
 modal(title,input,error,B('取消',closeModal),B('搜索',submit,'solid'));input.focus();input.select()
}
function tvLookupMenu63(s){
 const b=s.interactive[s.index];
 if(!s.chrome||!b?.action.startsWith('word:'))return false;
 const options=[
  ['搜索',()=>tvLookupSubmit63(s,b.t)],
  ['编辑搜索词',()=>{tvLookupPaint63(s,b.t);tvLookupInput63(s,b.t)}]
 ];
 if(b.recent)options.push(['删除这条记录',()=>{
  s.recent=s.recent.filter(w=>w!==b.t);tvLookupPaint63(s)
 }]);
 tvMusicPanel63(s,b.t,options);return true
}
function tvLookupAction63(s,b){
 const a=b.action,num=s.page.num;
 if(a==='作者合集'&&[206,207,219].includes(num)){
  const music=num===219;
  const open=(title,index)=>{
   const parent=tvDrafts.get(current.key);
   const child=frame.tvState63((music?'ui.tv.music-author':'ui.tv.video-space')+'@main');
   child.nodes[0].t=title;
   const rows=child.nodes.filter(n=>n.k===(music?'item':'tile')).slice(index*3,index*3+3);
   child.nodes=[...child.nodes.slice(0,2),...rows.map((n,i)=>({...n,
     b:music?[54,115+i*85,1172,73]:[54+i*395,115,376,266],
     action:music?'setSong:'+(i+index*3):n.action})),child.nodes.at(-1)];
   child.interactive=child.nodes.filter(n=>n.action);child.interactive.forEach((n,i)=>n.index=i);
   child.index=0;child.parent=parent;tvDrafts.set(current.key,child);paintTv63(child)
  };
  const titles=music?['夏日现场','创作手记']:['山野徒步','旅行日记'];
  tvMusicPanel63(s,'作者合集',titles.map((t,i)=>[t,()=>open(t,i),i?'系列':'合集']));return true
 }
 if(a.startsWith('setSong:')){tvStartMusic63(s,Number(a.split(':')[1]));return true}
 if(num===66&&a==='歌手动态'){previewTo('ui.tv.music-dynamics');return true}
 if(num===66&&a==='音乐排行'){previewTo('ui.tv.music-ranking');return true}
 if(num===66&&a==='账号动态'){
  const shared=frame.tvState63('ui.tv.music-dynamics@main');
  shared.nodes[0].t='账号动态 · 示例账号';
  shared.nodes=shared.nodes.filter(n=>n.action!=='下一组歌手'&&n.action!=='关注的音乐人');
  shared.interactive=shared.nodes.filter(n=>n.action);shared.interactive.forEach((n,i)=>n.index=i);
  shared.index=0;shared.parent=s;tvDrafts.set(current.key,shared);paintTv63(shared);return true
 }
 if(num===225&&a==='下一组歌手'){
  s.batch=!s.batch;
  s.nodes[0].t=s.batch?'歌手动态 · 更多投稿':'歌手动态 · 本机关注';
  const offset=s.batch?0:4;
  s.nodes.filter(n=>n.k==='tile').forEach((n,i)=>{
   const song=tvSampleTracks63[i+offset];n.pic=song[3];n.t=song[0];n.hint=song[1];n.action='album:'+(i+offset)
  });
  b.t=s.batch?'上一组歌手':'下一组歌手';paintTv63(s);return true
 }
 if(!s.chrome)return false;
 if(a==='输入关键词'||a==='手机输入'){tvLookupInput63(s,s.term,a==='手机输入');return true}
 if(a==='清空历史'){
  tvMusicPanel63(s,num===57?'清空视频搜索历史？':'清空音乐搜索历史？',[
   ['保留',()=>tvLookupPaint63(s)],['清空',()=>{s.recent=[];s.index=0;tvLookupPaint63(s)}]
  ]);return true
 }
 if(a==='翻页'){s.slice=1-s.slice;tvLookupPaint63(s);return true}
 if(a==='热搜'||a==='最近搜索'){tvLookupBack63(s);return true}
 if(a.startsWith('word:')){tvLookupSubmit63(s,b.t);return true}
 if(a.startsWith('result:')){
  if(s.scope==='歌手'||s.scope==='用户')previewTo(num===57?'ui.tv.video-space':'ui.tv.music-author');
  else if(num!==57)tvStartMusic63(s,Number(a.split(':')[1]));
  else previewTo(s.scope==='视频'?'ui.tv.video-detail':'ui.tv.video-season');
  return true
 }
 if(a!=='刷新')s.scope=a;
 tvLookupPaint63(s);return true
}
function tvMusicList63(s){
 const f=tvMusicCopies63;
 return s.page.num===232?f.records:s.page.num===230?f.recent:s.page.num===224?f.daily:[0,1,2,3,4,5]
}
function tvMusicRows63(s){
 if(s.copyMenu)return;
 const f=tvMusicCopies63,num=s.page.num;
 if(num===227){
  for(const item of s.interactive){
   const j=item.index;
   item.selected=f.source===j;
   item.value=item.selected?'✓':j===2||j===3?f.saved.has(j-2)?'已同步':'未同步':''
  }
 }
 if(num===224){
  s.nodes[0].t='每日音乐推荐 · '+(['平台推荐','最近播放',...f.folders][f.source]);
  const reload=s.interactive.find(n=>n.action==='换一批');
  reload.t=f.source<2?'选择来源':'换一批'
 }
 if(num===218){
  const button=s.interactive.find(n=>n.action==='收藏专辑');
  if(button){button.selected=f.favorite;button.t=f.favorite?'已收藏':'收藏专辑'}
 }
 if(![218,224,230,232].includes(num))return;
 const entries=tvMusicList63(s);
 const rows=s.nodes.filter(n=>n.k==='item');
 rows.forEach((item,i)=>{
  const sample=tvSampleTracks63[entries[i]];
  item.hidden=!sample;
  if(!sample)return;
  item.action='song:'+i;item.pic=sample[3];item.hint=sample[1];
  item.t=String(i+1).padStart(2,'0')+'　 '+sample[0];item.value=tvSongTime63(sample[2])
 });
 if(num===232||num===230){
  s.interactive=s.nodes.filter(n=>n.action&&!n.hidden);
  s.interactive.forEach((n,i)=>n.index=i);
  s.index=Math.max(0,Math.min(s.index,s.interactive.length-1));
  s.nodes[0].t=(num===232?'云端音乐记录':'最近播放')+' · '+entries.length+' 首'
 }
}
function tvStartMusic63(s,index){
 const rows=tvMusicList63(s);
 if(!rows.length||index>=rows.length)return;
 const item=rows[index];
 tvSongs63.splice(0,tvSongs63.length,...rows.map(i=>tvSampleTracks63[i]));
 tvMusicCopies63.recent=[item,...tvMusicCopies63.recent.filter(id=>item!==id)].slice(0,6);
 tvTune63.at=index;tvTune63.sec=0;tvTune63.paused=false;tvShuffle63(true);
 previewTo('ui.tv.music-player')
}
function tvMusicPanel63(parent,title,options,index=0,settings=false){
 const s=frame.tvState63('ui.tv.music-source@main');
 const y=360-(110+options.length*70)/2;
 s.copyMenu=options;s.parent=parent;s.index=index;s.settingsPanel=settings;
 s.nodes=s.nodes.filter(n=>!n.action);
 s.nodes.find(n=>n.k==='panel').b=[305,y,670,110+options.length*70];
 const heading=s.nodes.find(n=>n.t==='选择每日推荐来源');
 heading.t=title;heading.b=[341,y+18,598,50];
 s.interactive=options.map(([t,,value],i)=>({
  k:'item',b:[341,y+79+i*70,598,60],t,value,index:i,action:'copyItem:'+i
 }));
 s.nodes.push(...s.interactive);tvDrafts.set(current.key,s);paintTv63(s)
}
function tvShowCopies63(s,local){
 const f=tvMusicCopies63;
 const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
 const close=message=>{restore();if(message)say(message)};
 const sync=ids=>tvMusicPanel63(tvDrafts.get(current.key),'只同步曲目清单，不下载音频',[
  ['取消',restore],['开始同步',()=>{ids.forEach(i=>f.saved.add(i));close('已同步 '+ids.length+' 个示例收藏夹')}]
 ]);
 const action=i=>tvMusicPanel63(tvDrafts.get(current.key),f.folders[i],[
  ['播放全部',()=>{restore();tvStartMusic63(s,0)}],
  ['设为推荐来源',()=>{f.source=i+2;restore();previewTo('ui.tv.music-daily')}],
  ['更新本机副本',()=>sync([i])],
  ['移除本机副本',()=>tvMusicPanel63(tvDrafts.get(current.key),'仅移除本机副本，保留云收藏夹',[
    ['取消',restore],['移除本机副本',()=>{f.saved.delete(i);if(f.source===i+2)f.source=0;close('仅移除了本地示例副本')}]
  ])],
  ['返回',restore]
 ]);
 const rows=f.folders.flatMap((name,i)=>local&&!f.saved.has(i)?[]:[
   [name,()=>local?action(i):sync([i]),f.saved.has(i)?'已同步 · 6 首':'同步到本机']
 ]);
 rows.push(['同步全部收藏夹',()=>sync([0,1])],['返回',restore]);
 tvMusicPanel63(s,(local?'已同步':'云收藏夹')+' · 本地示例',rows)
}
function tvRecentAction63(s){
 const b=s.interactive[s.index];
 if(s.page.num!==230||!b?.action.startsWith('song:'))return false;
 const at=Number(b.action.slice(5));
 const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
 tvMusicPanel63(s,'最近播放 · '+b.t,[
  ['移出最近播放',()=>{tvMusicCopies63.recent.splice(at,1);restore()}],
  ['取消',restore]
 ]);
 return true
}
function tvReplaceSong63(s){
 const b=s.interactive[s.index],f=tvMusicCopies63;
 if(s.page.num!==224||!b?.action.startsWith('song:')||s.copyMenu)return false;
 if(f.source<2){say('选择已同步收藏夹后可以换一首');return true}
 const i=Number(b.action.slice(5));
 const next=tvSampleTracks63.findIndex((_,j)=>!f.daily.includes(j));
 if(next>=0){f.daily[i]=next;paintTv63(s);say('已替换第 '+(i+1)+' 首示例歌曲')}
 return true
}
// Only local sample rows enter the review. No address or account is contacted.
function tvImportReview63(parent){
 const origin=current.key,choices=[null,null,null,null],done=new Set();
 const restore=()=>{tvDrafts.set(origin,parent);paintTv63(parent)};
 const selected=()=>choices.filter(id=>id!=null);
 const review=(index=0,run=false)=>{
  const next=choices.findIndex((_,i)=>!done.has(i)),count=selected().length;
  const save=()=>{
   if(!count){say('先选择要加入的曲目');return}
   const list=parent.localSongs??=new Set(),before=list.size;
   selected().forEach(id=>list.add(id));restore();say('示例歌单已新增 '+(list.size-before)+' 首')
  };
  const pick=i=>{
   const choose=id=>{choices[i]=id;done.add(i);review(i+2)};
   const previous=tvDrafts.get(origin);
   tvMusicPanel63(previous,tvSampleTracks63[i][0]+' · 手动选择',[
    [tvSampleTracks63[i][0],()=>choose(i),'原曲'],
    [tvSampleTracks63[i+4][0],()=>choose(i+4),'备选'],
    ['调整关键词重新搜索',()=>{
     const field=E('input'),panel=tvDrafts.get(origin);field.maxLength=200;
     field.value=tvSampleTracks63[i][0];field.setAttribute('aria-label','歌曲和歌手');
     modal('手动匹配 · 本地示例',field,B('取消',closeModal),B('搜索',()=>{
      const term=field.value.trim().toLowerCase();if(!term)return;
      closeModal();if(!present||current.key!==origin||tvDrafts.get(origin)!==panel)return;
      const matches=tvSampleTracks63.flatMap(([name,artist],j)=>
       (name+' '+artist).toLowerCase().includes(term)?[[name,()=>choose(j),artist]]:[]);
      tvMusicPanel63(panel,matches.length?'选择曲目':'没有匹配结果',[
       ...matches.slice(0,6),['取消',()=>review(i+2)]])
     },'solid'));field.focus();field.select()
    }],
    ['跳过',()=>choose(null)],['取消',()=>review(i+2)]
   ])
  };
  tvMusicPanel63(parent,'已处理 '+done.size+' / 4 · 已选择 '+count+' · 本地示例',[
   [run?'暂停':next<0?'保存选择':done.size?'继续匹配':'开始匹配',()=>next<0?save():review(0,!run)],
   [next<0?'退出':'保存选择',next<0?restore:save],
   ...choices.map((id,i)=>[tvSampleTracks63[i][0],()=>pick(i),id==null?(done.has(i)?'已跳过':'待匹配'):tvSampleTracks63[id][0]]),
   ...(next<0?[]:[['退出',restore]])
  ],index);
  const shown=tvDrafts.get(origin);
  if(run&&next>=0)setTimeout(()=>{
   if(!present||current.key!==origin||tvDrafts.get(origin)!==shown)return;
   choices[next]=next;done.add(next);review(0,done.size<choices.length)
  },1200)
 };
 tvMusicPanel63(parent,'外部歌单 · Studio 离线示例',[['读取歌单',()=>review()],['取消',restore]])
}
function tvFolderAction63(s,a,back){
 const f=tvMusicCopies63,num=s.page.num;
 if(s.copyMenu){s.copyMenu[s.index][1]();return true}
 if(num===235&&(a==='手机输入'||a==='识别歌单')){
  const field=s.interactive.find(n=>n.icon==='edit')??s.interactive[0];
  if(a==='手机输入'||!field.value||field.value.startsWith('粘贴'))tvEntry63(s,field);
  else tvImportReview63(s);
  return true
 }
 if(num===218){
  if(a==='收藏专辑'){
   f.favorite=!f.favorite;paintTv63(s);
   say(f.favorite?'已收藏示例专辑':'已移除收藏，保留歌单中的曲目');return true
  }
  if(a==='加入歌单'){
   const save=label=>{f.list=label;tvDrafts.set(current.key,s);paintTv63(s);say('6 首示例曲目已加入「'+label+'」')};
   tvMusicPanel63(s,'整张专辑加入歌单 · 6 首',[
    ['通勤歌单',()=>save('通勤歌单')],['海边散步',()=>save('海边散步')],
    ['取消',()=>{tvDrafts.set(current.key,s);paintTv63(s)}]
   ]);return true
  }
  if(a==='作者主页'){previewTo('ui.tv.music-author');return true}
 }
 if(num===67&&a==='收藏的专辑'){
  if(f.favorite)previewTo('ui.tv.music-album');else say('暂无收藏。可在专辑页选择“收藏专辑”。');
  return true
 }
 if(num===67&&a==='最近播放'){previewTo('ui.tv.music-recent');return true}
 if(num===230&&a==='清空最近播放'){
  const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
  tvMusicPanel63(s,'清空示例最近播放？',[
   ['取消',restore],['清空最近播放',()=>{f.recent=[];restore()}]
  ]);return true
 }

 if(num===227){
  const i=s.index;
  if(i===4||i>=2&&!f.saved.has(i-2)){tvShowCopies63(s,false);return true}
  f.source=i;f.daily=Array.from({length:6},(_,j)=>(i*3+j)%tvSampleTracks63.length);
  if(trail.length)back();else paintTv63(s);return true
 }
 if(num===65&&['同步收藏夹','已同步'].includes(a)){tvShowCopies63(s,a==='已同步');return true}
 if(num===67&&a==='云端记录'){previewTo('ui.tv.music-cloud');return true}
 if(num===66&&a==='每日推荐'){previewTo('ui.tv.music-daily');return true}
 if([66,224].includes(num)&&(a==='选择推荐来源'||a==='选择来源'||a==='换一批'&&f.source<2)){previewTo('ui.tv.music-source');return true}
 if(num===224&&a==='换一批'){
  f.batch=(f.batch+6)%tvSampleTracks63.length;f.daily=Array.from({length:6},(_,j)=>(f.batch+j)%tvSampleTracks63.length);
  paintTv63(s);return true
 }
 if(num===232&&a==='删除记录'){
  if(!f.records.length){say('没有可移除的示例记录');return true}
  const index=s.historyFocus??0;
  const at=Math.min(index,f.records.length-1);
  const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
  tvMusicPanel63(s,'移除记录 · '+tvSampleTracks63[f.records[at]][0],[
   ['取消',restore],['移除示例记录',()=>{f.records.splice(at,1);restore()}]
  ]);return true
 }
 if([218,224,230,232,66,67].includes(num)&&(a.startsWith('song:')||a==='播放全部')){
  tvStartMusic63(s,a==='播放全部'?0:s.interactive.filter(item=>item.action.startsWith('song:')).indexOf(s.interactive[s.index]));
  return true
 }
 return false
}

function tvMusicState63(s){
 tvMusicRows63(s);
 if(s.copyMenu)return;
 const m=tvTune63,num=s.page.num;
 if(![239,240,241,242,236].includes(num))return;
 if(num===239||num===242){
  const tracks=s.nodes.filter(n=>num===242?n.k==='item':n.action?.startsWith('song:'));
  tracks.forEach((n,i)=>{
   const track=tvSongs63[i];n.hidden=!track;
   if(track){n.t=track[0];if(n.hint)n.hint=track[1];if(n.pic!=null)n.pic=track[3]}
  });
  s.interactive=s.nodes.filter(n=>n.action&&!n.hidden);
  s.interactive.forEach((n,i)=>n.index=i);
  s.index=Math.min(s.index,s.interactive.length-1);
  if(num===242)s.nodes[5].t='播放队列 · '+tvSongs63.length+' 首'
 }
 if(num===241||num===236||num===242){
  const pick=num===241?m.quality:num===236?m.mode:m.at;
  s.interactive.forEach((n,i)=>{
   n.selected=i===pick;
   n.value=num===242?(n.selected?(m.paused?'已暂停':'播放中'):tvSongTime63(tvSongs63[i][2])):n.selected?'✓':''
  });
  if(num===242){
   const [name,artist,,pic]=tvSongs63[m.at];
   s.nodes[0].pic=pic;s.nodes[1].t=name;s.nodes[2].t=artist
  }
  return
 }
 const [label,artist,length,pic]=tvSongs63[m.at];
 for(const n of s.nodes){
  if(n.k==='img')n.pic=pic;
  if(n.k==='text'&&n.b[0]===(num===239?194:578)){
   if(n.b[1]===119||n.b[1]===587)n.t=label+' · '+artist;
   if(n.b[1]===205)n.t=(m.quality?'优先无损':'标准音质')+' · '+['顺序循环','单曲循环','随机播放'][m.mode];
   if(n.b[1]===277)n.t=m.words?(m.sample?'音乐试听 · 第 '+(Math.floor(m.sec/15)+1)+' 段':'暂无歌词'):'';
  }
  if(n.k==='slab'&&n.b[1]===659){
   n.hidden=!m.mini;
   if(n.tone==='accent')n.b=[194,659,1009*m.sec/length,4]
  }
  if(n.k==='progress'){
   n.t=tvSongTime63(m.sec);n.value=tvSongTime63(length);n.elapsed=m.sec;n.total=length
  }
  if(n.action==='暂停'){n.t=m.paused?'播放':'暂停';n.icon=m.paused?'play_fill':'pause_fill'}
  if(n.action==='喜欢'){n.selected=m.likes.has(tvSongs63[m.at][0]);n.t=n.selected?'已喜欢':'喜欢'}
  if(n.action==='歌词')n.selected=m.words;
  if(n.action?.startsWith('song:')){
   const j=Number(n.action.slice(5)),sample=tvSongs63[j];
   if(sample){n.pic=sample[3];n.selected=m.at===j;n.value=tvSongTime63(sample[2])}
  }
 }
}
function tvMusicSpin63(dir,automatic=false){
 const m=tvTune63;
 if(dir<0&&m.sec>5){m.sec=0;m.paused=false;return}
 if(!(automatic&&m.mode===1)){
  let i=m.order.indexOf(m.at)+dir;
  if(i>=m.order.length&&m.mode===2){
   tvShuffle63(false);i=0
  }
  m.at=m.order[(i+m.order.length)%m.order.length]
 }
 m.sec=0;m.paused=false;m.dir=0
}
function tvShuffle63(keep){
 const m=tvTune63;
 m.order=tvSongs63.map((_,i)=>i);
 if(m.mode!==2)return;
 for(let i=m.order.length-1;i>0;i--){
  const j=Math.floor(Math.random()*(i+1));[m.order[i],m.order[j]]=[m.order[j],m.order[i]]
 }
 if(keep)m.order.unshift(...m.order.splice(m.order.indexOf(m.at),1));
 else if(m.order[0]===m.at)m.order.push(m.order.shift())
}
function tvMusicSeek63(s,dir){
 const m=tvTune63,now=performance.now(),length=tvSongs63[m.at][2];
 m.stride=dir===m.dir&&now-m.last<200?Math.min(60,m.stride+5):10;
 m.dir=dir;m.last=now;m.sec=Math.min(length,Math.max(0,m.sec+dir*m.stride));
 if(m.sec>=length&&!m.paused)tvMusicSpin63(1,true);
 paintTv63(s)
}
function tvMusicAction63(s,a,back){
 if(tvFolderAction63(s,a,back))return true;
 const m=tvTune63,n=s.page.num;
 if(n===242||n===236||n===241){
  if(n===242){m.at=s.index;m.sec=0;m.paused=false;m.dir=0}
  else if(n===236){if(m.mode!==s.index){m.mode=s.index;tvShuffle63(true)}}
  else m.quality=s.index;
  if(trail.length)back();else paintTv63(s);
  return true
 }
 if(n!==239&&n!==240)return false;
 if(a==='上一首'||a==='下一首')tvMusicSpin63(a==='上一首'?-1:1);
 else if(a==='暂停'||a==='歌曲进度'){
  if(m.paused&&m.sec===tvSongs63[m.at][2])m.sec=0;
  m.paused=!m.paused
 }
 else if(a==='歌词')m.words=!m.words;
 else if(a==='喜欢'){if(!m.likes.delete(tvSongs63[m.at][0]))m.likes.add(tvSongs63[m.at][0])}
 else if(a==='查找歌词'||a==='播放设置'){
  const setting=a==='播放设置';
  const content=E('p','',setting?'控制音乐列表底部的进度线。':'使用内置示例查看同步效果。');
  const cache=()=>{
   closeModal();
   const panel=()=>tvMusicPanel63(s,'音频缓存 · '+(m.cacheEmpty?'0 首 · 0 MB':'3 首 · 24 MB')+' · 示例',[
    ...[256,512,1024,2048].map(n=>[n+' MB',()=>{m.cacheLimit=n;panel()},n===(m.cacheLimit??512)?'✓':'']),
    ...['关闭并清空缓存','仅清空缓存'].map((label,i)=>[label,()=>tvMusicPanel63(tvDrafts.get(current.key),'清空本机音频缓存？',[
     ['取消',panel],['清空',()=>{m.cacheEmpty=true;if(!i)m.cacheLimit=0;panel()}]
    ])]),
    ['返回',()=>{tvDrafts.set(current.key,s);paintTv63(s)}]
   ]);
   panel()
  };
  modal(a,content,...(setting?[B('音频缓存',cache)]:[]),B('取消',closeModal),
    B(setting?(m.mini?'隐藏进度线':'显示进度线'):(m.sample?'移除示例':'使用本地示例'),()=>{
     if(setting)m.mini=!m.mini;else{m.words=true;m.sample=!m.sample}
     closeModal();paintTv63(s)
    },'solid'));return true
 }
 else if(a.startsWith('song:')){
  m.at=Number(a.slice(5));m.sec=0;m.paused=false;previewTo('ui.tv.music-player');return true
 }else return false;
 paintTv63(s);return true
}

// Per-preview wall. A slot keeps its remote focus when the toolbar sleeps.
function tvWall63(){
 return demoRoom.wall63??={rooms:[0,1,2,3],active:0,full:false,orders:{},
  captions:[{titles:false,place:2},{titles:false,place:2}]}
}
function tvWallPaint63(s){
 const id=s.page.num;
 if(![56,114,115,118].includes(id))return;
 const wall=tvWall63();
 if(id===56||id===114)wall.full=id===114;
 const style=wall.captions[wall.full?1:0];
 for(const node of s.nodes){
  if(node.k==='painting'&&node.action?.startsWith('slot:')){
   const j=Number(node.action.split(':')[1]),i=wall.rooms[j];
   const title=frame.wallLabels63(i);
   node.pic=i;
   node.t=(j+1)+'  '+title+(style.titles?' · '+frame.wallTitle63(i):'')+(j===0?' · 有声':'');
   node.captionPlace=style.place
  }
 }
}
function tvWallChoose63(s){
 const wall=tvWall63(),at=wall.active;
 const choices=['关注','历史记录','轮播列表','网络电视','热门','分区','关注的分区'];
 const rows=(parent,index,topic=0,page=0)=>{
  const options=[];
  const ids=frame.wallSources63({source:index,topicIndex:topic,orders:wall.orders,more:true});
  for(const i of ids.slice(4*page,4*page+4)){
   const old=wall.rooms.indexOf(i),name=frame.wallLabels63(i);
   options.push([name,()=>{
    const here=tvDrafts.get(current.key);
    const confirm=()=>{
     if(old<0)wall.rooms[at]=i;
     else wall.active=old;
     tvDrafts.set(current.key,s);
     if(['ui.tv.multi','ui.tv.multi-full'].includes(trail.length?lookup(trail.at(-1).key)?.id:'')){
      const board=tvDrafts.get(trail.at(-1).key);
      if(board)board.restoreWallSlot=wall.active;
      backPreview()
     }else tvTo63('ui.tv.multi@main')
    };
    tvWallPanel63(here,old<0?'将 '+name+' 加入画面 '+(at+1)+'？':'转到画面 '+(old+1)+'？',[
      ['取消',()=>{tvDrafts.set(current.key,here);paintTv63(here)}],['确认',confirm]
    ])
   },old<0?frame.wallTitle63(i):'画面 '+(old+1)])
  }
  if(ids.length>4||page)options.push([page?'上一页':'加载更多',()=>rows(parent,index,topic,1-page)]);
  if(index!==2&&index!==3)options.push(['排序',()=>{
   tvWallPanel63(tvDrafts.get(current.key),'排序 · '+choices[index],
    ['默认顺序','反向排列','主播名升序','主播名降序','在线人数从多到少'].map((name,k)=>
     [name,()=>{wall.orders[index]=k;rows(parent,index,topic)},k===(wall.orders[index]||0)?'✓':'']))
  }]);
  tvWallPanel63(parent,choices[index]+' · 第 '+(at+1)+' 格',options)
 };
 tvWallPanel63(s,'为画面 '+(at+1)+' 选台',choices.map((name,i)=>[name,()=>{
  const parent=tvDrafts.get(current.key);
  if(i<4){rows(parent,i);return}
  const labels=i===4?['哔哩哔哩','虎牙','YouTube']:i===5?
    ['哔哩哔哩 · 绘画','虎牙 · 音乐','YouTube · 新闻直播','YouTube · 体育直播']:['虎牙 · 音乐','哔哩哔哩 · 绘画'];
  tvWallPanel63(parent,name+' · 本地示例',labels.map((label,k)=>[label,()=>rows(tvDrafts.get(current.key),i,k)]))
 }]))
}
function tvWallPanel63(parent,title,options,index=0){
 const s=frame.tvState63('ui.tv.multi-layout@main');
 const y=360-(110+options.length*70)/2;
 s.copyMenu=options;s.parent=parent;s.index=index;
 s.nodes=s.nodes.filter(n=>!n.action);
 s.nodes.find(n=>n.k==='panel').b=[305,y,670,110+options.length*70];
 const heading=s.nodes.find(n=>n.k==='text');
 heading.t=title;heading.b=[341,y+18,598,50];
 s.interactive=options.map(([t,,value],i)=>({
  k:'item',b:[341,y+79+i*70,598,60],t,value,index:i,action:'wallChoice:'+i
 }));
 s.nodes.push(...s.interactive);tvDrafts.set(current.key,s);paintTv63(s)
}
function tvWallOptions63(s){
 const wall=tvWall63();
 const draft=wall.captions.map(v=>({...v}));
 const paint=(mode,idx=0)=>{
  const style=draft[mode];
  const flag=(name,key,i)=>[name,()=>{
   style[key]=!style[key];
   if(key==='keep'&&style.keep)style.autoHide=false;
   if(key==='autoHide'&&style.autoHide)style.keep=false;
   paint(mode,i)
  },style[key]?'开':'关'];
  tvWallPanel63(s,'标题设置',[
   ['编辑模式',()=>paint(1-mode),mode?'全屏模式':'常规模式'],
   flag('显示直播间标题','titles',1),
   ['画面文字位置',()=>{style.place=(style.place+1)%4;paint(mode,2)},['左上角','右上角','左下角','右下角'][style.place]],
   flag('自动收起直播间标题','autoHide',3),flag('收起控件后保留画面文字','keep',4),
   ['应用',()=>{wall.captions=draft;tvDrafts.set(current.key,s);paintTv63(s)}]
  ],idx)
 };
 paint(wall.full?1:0)
}
function tvWallCommand63(s,a){
 if(a.startsWith('wallChoice:')&&s.copyMenu){s.copyMenu[s.index][1]();return true}
 const num=s.page.num;
 if([56,114].includes(num)&&a.startsWith('slot:')){
  tvWall63().active=Number(a.split(':')[1]);tvTo63('ui.tv.multi-actions@main');return true
 }
 if(num===115&&a==='更换房间'){
  tvWallPanel63(s,'换台',[
   ['选择直播间',()=>tvWallChoose63(s)],
   ['房间链接或分享码',()=>{tvDrafts.set(current.key,s);tvTo63('ui.tv.multi-link@main')}]
  ]);return true
 }
 if(num===56&&a==='画面布局'||num===115&&a==='画面设置'){
  tvWallPanel63(s,a,[[a,()=>{
   tvDrafts.set(current.key,s);tvTo63(num===56?'ui.tv.multi-layout@main':'ui.tv.multi-options@main')
  }],['标题设置',()=>tvWallOptions63(s)]]);return true
 }
 return false
}
function playbackPanel63(parent,trial=false,at=0){
 const s=frame.tvState63('ui.tv.room-tools@main',false);
 const labels=[
   ['线路',trial?'线路 3 · H.264 · FLV':'线路 1 · H.264 · HLS'],
   ['播放速度','1 ×'],
   ['实测播放进度',trial?'0.94 × → 1 ×':'0.94 ×'],
   ['解码输出帧率',trial?'42 fps → 60 fps':'42 fps'],
   ['区间丢帧',trial?'0 / 5 s':'90 / 5 s'],
   ['区间丢帧率',trial?'30 % → 0 %':'30 %'],
   ['缓冲','4.8 s'],
   [trial?'恢复原线路':'试用其他线路',trial?'线路 1':'线路 3'],
   ['关闭','']
 ];
 const title=s.nodes.find(n=>n.t==='播放工具');
 if(title)title.t=trial?'原线路 → 试用线路 · 模拟数据':'播放信息 · 小红书 · 模拟数据';
 s.nodes=s.nodes.filter(n=>!n.action);
 s.parent=parent;s.index=at;s.trialSample=trial;
 s.interactive=labels.map(([t,value],i)=>({k:'item',t,value,b:[762,104+i*59,482,54],
   action:'sampleRow:'+i,index:i,sz:19}));
 s.nodes.push(...s.interactive);
 tvDrafts.set(current.key,s);paintTv63(s)
}
function playbackKey63(s,a){
 if(a==='visitDecoder'){
  demoRoom.softForRoom63=!demoRoom.softForRoom63;
  paintTv63(s);say((demoRoom.softForRoom63?'本次使用软件解码':'恢复默认解码')+' · Studio 本地示例');return true
 }
 if(a==='playbackSample'){playbackPanel63(s);return true}
 if(!a.startsWith('sampleRow:'))return false;
 if(s.index===7)playbackPanel63(s.parent,!s.trialSample,7);
 else if(s.index===8){tvDrafts.set(current.key,s.parent);paintTv63(s.parent)}
 else {
  const item=s.interactive[s.index];
  say(item.t+' · '+item.value+' · Studio 本地示例')
 }
 return true
}
function enterTv63(){
 if(!present||!iframeDoc.querySelector('.television63'))return;
 if(current.id==='ui.tv.music-import-url'&&demoRoom.pendingListInput){
  const form=frame.tvState63(),edit=form.interactive.find(item=>item.icon==='edit')??form.interactive[0];
  edit.value=demoRoom.pendingListInput;delete demoRoom.pendingListInput;
  tvDrafts.set(current.key,form)
 }
 const old=tvDrafts.has(current.key);
 if(!old)tvDrafts.set(current.key,frame.tvState63(undefined,prefDraft()['setting.live_play_rewind']===true));
 const s=tvDrafts.get(current.key);
 if(s.stations){
  const currentHost=demoRoom.tvStation63?.host;
  const picked=s.stations.rooms.findIndex(item=>item.host===currentHost);
  if(picked>=0)s.stations.playing=picked;
  else if(demoRoom.tvSelected!=null)s.stations.playing=s.stations.rooms.findIndex(r=>r.source===demoRoom.tvSelected);
  frame.tvStations63(s,!old&&s.page.num===246?s.stations.playing:s.stations.at);
  paintTv63(s);return
 }
 if((s.page.num===128&&!s.parent)||s.page.num===245){
  const rewind=prefDraft()['setting.live_play_rewind']===true;
  if(s.interactive.some(n=>n.action==='缓存回看')!==rewind){
   const next=frame.tvState63(undefined,rewind);
   s.nodes=next.nodes;s.interactive=next.interactive;s.index=next.index
  }
  paintTv63(s);return
 }
 if(s.page.num===56||s.page.num===114){
  if(old&&s.restoreWallSlot!=null){s.index=s.restoreWallSlot;delete s.restoreWallSlot}
  paintTv63(s);return
 }
 if(s.page.num===2){
  const enabled=prefDraft()['setting.live_play_rewind']===true;
  if(s.interactive.some(n=>n.action==='缓存回看')!==enabled){
   const next=frame.tvState63(undefined,enabled);
   s.nodes=next.nodes;s.interactive=next.interactive;s.index=next.index
  }
  if(enabled||old){if(demoRoom.tvSelected!=null)frame.tvUseRoom63(s,demoRoom.tvSelected,demoRoom.tvStation63);paintTv63(s);return}
 }
 if([65,66,67,218,224,227,230,232].includes(s.page.num)){
  if(s.page.num===227&&!s.copyMenu)s.index=tvMusicCopies63.source;
  paintTv63(s);return
 }
 if([236,239,240,241,242].includes(s.page.num)){
  if(s.page.num===242)s.index=tvTune63.at;
  if(s.page.num===236)s.index=tvTune63.mode;
  if(s.page.num===241)s.index=tvTune63.quality;
  paintTv63(s);return
 }
 if(enterTvAppointment63(s)){paintTv63(s);return}
 if(s.page.num===138){
  tvRewind63(s,demoRoom.tvCacheSecond??60);paintTv63(s);return
 }
 if(s.page.num===139&&!old&&demoRoom.tvCacheSecond!=null){
  s.interactive[0].value=String(demoRoom.tvCacheSecond);paintTv63(s);return
 }
 if(['tv.route.LivePlay','ui.tv.controls'].includes(current.id)&&demoRoom.tvSelected!=null){
  frame.tvUseRoom63(s,demoRoom.tvSelected,demoRoom.tvStation63);paintTv63(s,true)
 }else paintTv63(s,old)
}
function paintTv63(s,rebuild=true,preview=null){
 const decoder=s.interactive.find(n=>n.action==='visitDecoder');
 if(decoder)decoder.t=demoRoom.softForRoom63?'恢复默认解码':'本次使用软件解码';
 if(!preview&&tvScrub63)tvDropSeek63();
 if([124,125].includes(s.page.num))for(const n of s.interactive)tvChatMeasure63(n);
 tvWallPaint63(s);
 const sync=s.interactive.find(n=>n.action==='音乐记录同步'||n.action==='视频进度同步');
 if(sync)sync.selected=tvHistoryOpt63[s.page.num===232?'music':'video'];
 if(s.partsPanel&&s.partsPanel.auto!==tvPlayNext63){
  s.partsPanel.auto=tvPlayNext63;frame.tvPartsBoard63(s)
 }
 tvProfileState63(s);
 tvMusicState63(s);
 const app=iframeDoc.querySelector('#app');
 if(rebuild){
  app.innerHTML=frame.television63(s,preview);
  for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media)
 }
 const picture=app.querySelector('.telRestore');
 if(picture){
  picture.onclick=e=>{e.stopPropagation();if(tvFinishSeek63(false))return;s.pictureOnly=false;paintTv63(s)};
  picture.focus({preventScroll:true});return
 }
 const controls=app.querySelectorAll('[data-tel]');
 if(s.page.num===56||s.page.num===114){
  const wall=tvWall63(),style=wall.captions[wall.full?1:0];
  const reveal=()=>{
   clearTimeout(s.hideWallLabels);app.classList.remove('tvHideWallLabels63');
   if(style.autoHide)s.hideWallLabels=setTimeout(()=>{
    if(app.isConnected&&tvDrafts.get(current.key)===s)app.classList.add('tvHideWallLabels63')
   },3000)
  };
  reveal();for(const n of controls)n.onkeydown=n.onpointerdown=reveal
 }
 for(const n of controls){
  if(s.rail?.draft&&Number(n.dataset.tel)!==s.index){
   n.tabIndex=-1;n.setAttribute('aria-disabled','true');continue
  }
  n.tabIndex=0;
  n.onfocus=()=>{s.index=Number(n.dataset.tel);
   if(s.page.num===131&&!s.held&&s.interactive[s.index]?.action.startsWith('message:')){
    tvChatHold63(s,true);paintTv63(s);return
   }
   if(s.page.num===232&&s.interactive[s.index]?.action.startsWith('song:'))s.historyFocus=Number(s.interactive[s.index].action.slice(5));
   app.querySelector('.tvfocus')?.classList.remove('tvfocus');n.classList.add('tvfocus')};
  n.oncontextmenu=e=>{e.preventDefault();n.focus();if(s.stations)tvStationQueue63(s);else tvLift63(s)}
 }
 if(controls[s.index])demoFocus(controls[s.index])
}
function tvTo63(route){
 if(!route)return false;
 const [page,stage]=route.split('@');previewTo(page,stage);return true
}
function localBackup63(s,a,showMenu){
 const file=s.page.num===37&&s.interactive.find(v=>v.action==='localPreview:'+a.split(':')[1]);
 if(!file)return false;
 const title=E('p','',file.t),text=E('p','','仅演示本机操作。此处不会访问或删除设备上的文件。');
 const open=page=>{closeModal();previewTo(page)};
 if(showMenu)modal('备份操作',title,text,B('取消',closeModal),B('删除本机备份',()=>open('ui.data.backup-delete')),B('导出副本',()=>{closeModal();say('本地预览不生成备份')}),B('预览并恢复',()=>open('ui.data.preview'),'solid'));
 else open('ui.data.preview');
 return true
}
let tvCardHold63=null;
function tvCancelCard63(){
 const pending=tvCardHold63;
 if(pending)clearTimeout(pending.timer);
 tvCardHold63=null
}
function tvOwnsCard63(pending){
 return present&&current.key===pending.key&&tvDrafts.get(current.key)===pending.s&&
  pending.s.interactive[pending.s.index]===pending.tile&&pending.node.isConnected&&
  iframeDoc.activeElement===pending.node
}
function tvReleaseCard63(e){
 const pending=tvCardHold63;
 if(!pending||pending.button!==e.key)return;
 tvCancelCard63();
 if(!pending.open&&tvOwnsCard63(pending))pending.node.click()
}
function tvPressCard63(e,s,tile){
 if(e.repeat)return true;
 tvCancelCard63();
 const node=iframeDoc.querySelector('[data-tel="'+s.index+'"]');
 if(!node||iframeDoc.activeElement!==node)return false;
 const pending=tvCardHold63={s,tile,node,button:e.key,key:current.key,open:false};
 pending.timer=setTimeout(()=>{
  if(tvCardHold63!==pending||!tvOwnsCard63(pending))return;
  if(s.stations){pending.open=true;tvStationQueue63(s);return}
  if(s.rail){pending.open=true;tvRailLift63(s)}else pending.open=tvReplayOptions63(s)
 },550);
 return true
}
function tvReplayOptions63(s){
 const tile=s.interactive[s.index];
 if(![1,47].includes(s.page.num)||!tile?.action?.startsWith('room:'))return false;
 const restore=()=>{tvDrafts.set(current.key,s);paintTv63(s)};
 const index=Number(tile.action.split(':')[1]);
 tvMusicPanel63(s,tile.t+' · 关注的主播',[
  ['查看回放',()=>{
   tvDrafts.set(current.key,s);
   arTvShelf63(s,index,tile.t)
  },'斗鱼 · 本地示例'],
  ['取消',restore],
 ],0,true);
 return true
}
function tvGuideChoices63(parent,label,choices,value,set){
 const restore=()=>{tvDrafts.set(current.key,parent);paintTv63(parent)};
 const rows=choices.map((option,index)=>[option,()=>{
  set(index);restore()
 },index===value?'✓':'']);
 rows.push(['取消',restore]);
 tvMusicPanel63(parent,label,rows,Math.max(0,value),true)
}
function tvSyncInterval63(s){
 const row=s.interactive.find(n=>n.action==='同步间隔');
 const hours=[2,6,12,24,48,72],current=s.syncHours??12;
 tvGuideChoices63(s,'自动同步间隔',hours.map(h=>h+' 小时'),hours.indexOf(current),index=>{
  s.syncHours=hours[index];row.value=s.syncHours+' 小时'
 })
}
function tvFeedMenu63(s,a){
 if(!a||![31,32].includes(s.page.num)||!/^(playlist|feedMenu):/.test(a))return false;
 const idx=a.split(':')[1],row=s.interactive.find(v=>v.action==='playlist:'+idx);
 if(!row)return false;
 const title=row.t,net=idx!=='2';
 const show=()=>{
  const choice=(name,act)=>B(frame.uiText63(name),()=>{closeModal();act()});
  const options=[
   choice('热门页显示',()=>{
    const feeds=s.interactive.filter(n=>n.action.startsWith('playlist:'));
    tvGuideChoices63(s,'热门页显示',feeds.map(n=>n.t),Number(s.popularFeed??0),
     index=>{s.popularFeed=String(index)})
   }),
   choice('从文件添加节目源',()=>sharedDocumentDemo63(true)),
   choice('默认节目源',()=>tvGuideChoices63(s,'默认节目源',['全国节目单','家庭节目单'],
     s.defaultGuide??0,index=>{s.defaultGuide=index})),
   choice('当前列表的节目源',()=>tvGuideChoices63(s,'节目单优先顺序',
     ['跟随默认节目源','优先使用本列表节目单','全国节目单','家庭节目单'],
     row.guideChoice??0,index=>{row.guideChoice=index})),
   choice('管理频道',()=>previewTo('ui.iptv.channels')),
   ...(net?[
    choice('立即同步',()=>{row.feedSynced=true;say('仅更新示例状态，未访问网络。')}),
    B(frame.uiText63('自动同步')+' · '+frame.uiText63(row.feedAuto?'开':'关'),()=>{row.feedAuto=!row.feedAuto;closeModal();show()}),
    choice('复制地址',()=>say('预览保留原剪贴板内容。'))
   ]:[]),
   choice('移除',()=>modal(title,E('p','',frame.uiText63('移除此列表和其中的频道，保留其他列表。')),
    B(frame.uiText63('取消'),()=>{closeModal();show()}),B(frame.uiText63('移除'),()=>{closeModal();say('仅演示确认步骤，保留示例数据。')}))),
   B(frame.uiText63('取消'),closeModal)
  ];
  const context=[frame.uiText63(idx==='0'?'内置':net?'网络订阅':'本地文件'),
    row.selected?frame.uiText63('当前列表'):'',s.popularFeed===idx?frame.uiText63('热门'):'',row.feedSynced?frame.uiText63('已同步'):''];
  modal(title,E('p','',context.filter(Boolean).join(' · ')),...options)
 };
 show();return true
}
function tvLift63(s){
 if(s.rail){tvRailLift63(s);return}
 if(tvReplayOptions63(s))return;
 if(tvFeedMenu63(s,s.interactive[s.index]?.action))return;
 if(tvHistoryMenu63(s)||tvEpisodeMenu63(s)||tvLookupMenu63(s)||tvRecentAction63(s)||tvReplaceSong63(s))return;
 if(s.page.num===37&&localBackup63(s,s.interactive[s.index]?.action||'',true))return;
 if(!['order','platform'].includes(s.page.type)||s.interactive[s.index]?.action==='保存顺序')return;
 if(s.moving==null)s.moving=s.index;else s.moving=null;
 paintTv63(s);say(s.moving!=null?'上下移动，确定放下，返回撤销。':'已放下')
}
function tvReorder63(s,d){
 const next=s.index+d,items=s.interactive;
 if(!items[next]||items[next].action==='保存顺序')return false;
 for(const attr of ['action','icon','hint','t','value']){
  if(attr==='value'&&s.page.type==='order')continue;
  const a=items[s.index],b=items[next];[a[attr],b[attr]]=[b[attr],a[attr]]
 }
 s.index=next;return true
}
function tvStationQueue63(s){
 const index=s.interactive[s.index]?.station;
 if(!Number.isInteger(index))return;
 frame.tvStations63(s,index);
 tvTo63('ui.tv.queue@main')
}
function tvKey63(e){
 const s=tvDrafts.get(current.key);if(!s||!iframeDoc.querySelector('.television63'))return false;
 if(tvCardHold63){
  if(e.repeat&&tvCardHold63.button===e.key)return true;
  tvCancelCard63()
 }
 const b=s.interactive[s.index],k=e.key,h=k==='ArrowLeft'||k==='ArrowRight',v=k==='ArrowDown'||k==='ArrowUp',d=k==='ArrowDown'||k==='ArrowRight'?1:-1;
 if(s.page.num===42&&s.page.history?.length&&(h||v)){
  const count=s.page.history.length,detail=s.index>=count;
  if(v)s.index=Math.max(detail?count:0,Math.min((detail?s.interactive.length:count)-1,s.index+d));
  else if(detail&&d<0)s.index=s.releaseIndex||0;
  else if(!detail&&d>0)return tvReleaseAction63(s,b.action);
  paintTv63(s);return true
 }
 if(s.releaseFolder&&h&&s.index<2){
  s.index=d<0?0:1;paintTv63(s);return true
 }
 if(s.stations&&b){
  if(k==='Enter'||k==='Select')return tvPressCard63(e,s,b);
  if(v||k==='PageUp'||k==='PageDown'||k==='Home'||k==='End'){
   const index=k==='Home'?0:k==='End'?s.stations.rooms.length-1:
    b.station+(v?d:k==='PageUp'?-5:5);
   frame.tvStations63(s,index);paintTv63(s);return true
  }
  if(k==='ArrowLeft'){if(!e.repeat)backPreview();return true}
  if(k==='ArrowRight'||k==='ContextMenu'){if(!e.repeat)tvStationQueue63(s);return true}
 }
 if(s.page.num===215&&b){
  const board=tvDiscussion63(s),{slots,footer}=board;
  if((k==='Enter'||k==='Select')&&e.repeat)return true;
  if((k==='ArrowUp'&&b===slots[0]||k==='PageUp')&&board.second){
   board.second=false;tvDiscussionPaint63(s,slots[slots.length-1]);return true
  }
  if((k==='ArrowDown'&&b===slots[slots.length-1]&&board.loaded||k==='PageDown')&&!board.second){
   if(!e.repeat)tvDiscussionAction63(s,footer);
   return true
  }
 }
 if(s.rail&&b&&tvRailKey63(e,s,b))return true;
 if(s.page.num===253&&(h||v)){
  if(v){
   if(s.index<3)s.emptyLane=s.index;
   s.index=d>0?3:s.emptyLane
  }else if(d<0&&(s.index===0||s.index===3)){
   if(!e.repeat)previewTo('tv.route.Initial');
   return true
  }else if(s.index<3){
   s.index=Math.max(0,Math.min(2,s.index+d));s.emptyLane=s.index
  }
  paintTv63(s);return true
 }
 if(h&&b?.metric){tvChatMeasure63(b,d);paintTv63(s);return true}
 if([1,47].includes(s.page.num)&&b?.action?.startsWith('room:')&&['Enter','Select'].includes(k))
  return tvPressCard63(e,s,b);
 if(s.page.num===212&&!s.textPanel&&!s.partsPanel){
  if(tvScrub63&&!tvSeekOwner63(tvScrub63))tvDropSeek63();
  const media=k==='MediaRewind'||k==='MediaFastForward';
  if(media||h&&(s.pictureOnly||b?.action==='整集进度'||tvScrub63)){
   return tvPreviewSeek63(s,e,media?k==='MediaRewind'?-1:1:d)
  }
  if(tvScrub63){
   if(['Escape','GoBack','BrowserBack'].includes(k)){tvFinishSeek63(false);return true}
   if(['Enter','Select',' '].includes(k)){if(!e.repeat)tvFinishSeek63(true);return true}
   if(v||['MediaTrackNext','MediaTrackPrevious','ContextMenu','m','M'].includes(k))tvFinishSeek63(false)
  }
 }
 if([224,230].includes(s.page.num)&&['m','M','ContextMenu'].includes(k)){
  if(!e.repeat&&(tvRecentAction63(s)||tvReplaceSong63(s)))return true
 }
 if(['m','M','ContextMenu'].includes(k)&&!e.repeat&&tvReplayOptions63(s))return true;
 if(['m','M','ContextMenu'].includes(k)&&!e.repeat&&(tvHistoryMenu63(s)||tvEpisodeMenu63(s)||tvLookupMenu63(s)))return true;
 if(s.partsPanel&&(v||h||['PageDown','PageUp'].includes(k))){
  tvMovePart63(s,k==='PageDown'?5:k==='PageUp'?-5:h?d*5:d);return true
 }
 if(s.page.num===212&&!s.textPanel){
  const back=['Escape','BrowserBack','GoBack'].includes(k);
  if(back&&!s.pictureOnly){
   if(!e.repeat){s.pictureOnly=true;paintTv63(s)}
   return true
  }
  if(s.pictureOnly){
   if(k==='ArrowUp'||k==='ContextMenu'){
    if(!e.repeat)tvSelectParts63(s);
    return true
   }
   if(['ArrowDown','Enter','Select',' '].includes(k)){
    if(!e.repeat){s.pictureOnly=false;paintTv63(s)}
    return true
   }
  }
  if(b?.action==='整集进度'&&['Enter','Select',' ','ArrowDown','ArrowUp'].includes(k)){
   if(!e.repeat){
    if(k==='ArrowUp')s.pictureOnly=true;
    else s.index=Math.max(0,s.interactive.findIndex(n=>n.action==='暂停'));
    paintTv63(s)
   }
   return true
  }
  if(['MediaTrackNext','MediaTrackPrevious'].includes(k)){
   if(!e.repeat)tvPartAction63(s,{action:k==='MediaTrackNext'?'下一集':'上一集'});
   return true
  }
  if(k==='ContextMenu'){if(!e.repeat)tvSelectParts63(s);return true}
 }
 if((s.copyMenu||s.textPanel)&&(v||h)){
  if(v){s.index=Math.max(0,Math.min(s.interactive.length-1,s.index+d));paintTv63(s)}
  return true
 }
 if(s.page.num===242&&b){
  if(v||['Home','End','PageUp','PageDown'].includes(k)){
   const end=s.interactive.length-1;
   const next=k==='Home'?0:k==='End'?end:s.index+(v?d:k==='PageUp'?-5:5);
   s.index=Math.max(0,Math.min(next,end));paintTv63(s);return true
  }
  if(k==='ArrowLeft'){if(!e.repeat)backPreview();return true}
  if(['MediaTrackNext','MediaTrackPrevious','MediaPlayPause'].includes(k)){
   if(!e.repeat){
    if(k==='MediaPlayPause')tvTune63.paused=!tvTune63.paused;
    else tvMusicSpin63(k==='MediaTrackNext'?1:-1);
    paintTv63(s)
   }
   return true
  }
 }
 if(s.page.num===240||s.page.num===239){
  if(s.page.num===240&&(k==='m'||k==='M'||k==='ContextMenu')){previewTo('ui.tv.music-queue');return true}
  if(b?.action==='歌曲进度'&&h||['MediaFastForward','MediaRewind'].includes(k)){
   tvMusicSeek63(s,k==='MediaRewind'||k==='ArrowLeft'?-1:1);return true
  }
  if(['MediaTrackNext','MediaTrackPrevious','MediaPlayPause'].includes(k)){
   if(!e.repeat)tvMusicAction63(s,({MediaTrackNext:'下一首',MediaTrackPrevious:'上一首',MediaPlayPause:'暂停'})[k]);
   return true
  }
 }
 if(s.page.num===37&&b&&['ContextMenu','m','M'].includes(k))return localBackup63(s,b.action,true);
 // Left and Back have the same owner in the settings pane. Letting
 // spatial search choose the closest rail row can change the group.
 const toGroup=s.page.type==='settings'&&s.index>=6;
 if(k==='Escape'||k==='BrowserBack'||k==='GoBack'||(toGroup&&k==='ArrowLeft')){
  if(e.repeat)return true;
  if(toGroup){
   s.lastMenuRow=s.index;
   s.index=Math.max(0,s.interactive.slice(0,6).findIndex(n=>n.selected));
   paintTv63(s);return true
  }
  if(s.chrome&&s.term){tvLookupBack63(s);return true}
  if(s.parent){
   tvDrafts.set(current.key,s.parent);paintTv63(s.parent);return true
  }
  if(s.page.num===2||s.page.num===245){
   const b=selectSpec(getRecord('tv.route.LivePlay'),current.profile,'clean');
   Promise.resolve(go(b)).then(()=>frame.focus());return true
  }
  if(s.moving!=null){
   while(s.index!==s.moving&&tvReorder63(s,Math.sign(s.moving-s.index))){}
   s.moving=null;paintTv63(s);return true
  }
  if(s.page.type==='order'){
   if(s.lastSaved)s.lastSaved.forEach((row,j)=>Object.assign(s.interactive[j],row));
   else tvDrafts.delete(current.key)
  }
  if(s.page.num===1&&s.index>=10){s.index=0;paintTv63(s);return true}
  if(!trail.length&&s.page.num===1){previewTo('ui.tv.exit');return true}
  if(k!=='Escape'){backPreview();return true}
  return false
 }
 if(!b){
  if(k==='Enter'||k===' '){go(selectSpec(getRecord('tv.route.LivePlay'),current.profile,'main'));return true}
  if(h||v){previewTo(h?'ui.tv.room-list':'ui.tv.channel');return true}
  return false
 }
 if(k==='ContextMenu'||k==='Enter'&&e.repeat){if(s.moving==null)tvLift63(s);return true}
 if(v||h){
  if(s.moving!=null){if(v&&tvReorder63(s,d))paintTv63(s);return true}
  if(s.page.type==='settings'&&s.interactive.length>6){
   if(s.index<6){
    if(v){s.index=Math.max(0,Math.min(5,s.index+d));paintTv63(s)}
    else if(d>0&&!e.repeat){
     if(b.selected){s.index=Math.max(6,Math.min(s.interactive.length-1,s.lastMenuRow??6));paintTv63(s)}
     else iframeDoc.querySelector('[data-tel="'+s.index+'"]')?.click()
    }
    return true
   }
   if(v){s.index=Math.max(6,Math.min(s.interactive.length-1,s.index+d));paintTv63(s);return true}
  }
  if(s.page.num===1&&s.index<10){
   if(h&&d<0)return true;
   s.index=h?10:(s.index+d+10)%10;paintTv63(s);return true
  }
  const match=String(b.value||'').match(/^(-?\d+(?:\.\d+)?)(%|dB)?$/);
  if(h&&match&&b.icon!=='edit'){
   const unit=match[2]||'',step=match[1].includes('.')?.5:unit==='%'?5:1;
   const blur=b.action==='模糊程度',limit=blur?48:unit==='dB'?12:unit==='%'?100:240;
   const next=Math.max(unit==='dB'?-12:0,Math.min(limit,Number(match[1])+d*(blur?2:step)));
   if(s.page.num===144&&unit==='%'){
    if(next>0)s.lastVolume=next;
    s.interactive[1].value=next===0?'开':'关'
   }
   b.value=next+unit;paintTv63(s);return true
  }
  if(v&&current.id==='tv.route.LivePlay'&&current.stage!=='lock'){previewTo('ui.tv.channel');return true}
 }
 return false
}
function tvEntry63(s,b){
 const origin=current.key,a=b.action,input=E('input'),error=E('p','');
 input.setAttribute('aria-label',a);input.maxLength=a==='标签名称'?15:2048;
 input.value=/^(输入|填写|主演|主播、|粘贴)/.test(b.value)?'':b.value;input.placeholder=b.value;
 function valid(t){
  if(!t)return false;
  const range={'播放秒数':[5,86400],'分钟数':[1,525600],'位置秒数':[0,100],'间隔分钟':[1,525600],'倒计时秒数':[1,31536000],'保留数量':[1,9999999]}[a];
  if(range)return /^\d+$/.test(t)&&Number(t)>=range[0]&&Number(t)<=range[1];
  if(['每天时间','每天时间（24 小时）','时分'].includes(a))return /^(?:[01]?\d|2[0-3]):?[0-5]\d$/.test(t.replace(/[：∶]/g,':'));
  if(a==='本地日期')return /^\d{4}-\d\d-\d\d$/.test(t)&&Number.isFinite(Date.parse(t))&&new Date(t).toISOString().slice(0,10)===t;
  if(a==='标签名称'&&['户外','音乐','旅行','赛事'].includes(t))return false;
  if(['视频地址','直播间链接'].includes(a)){try{const url=new URL(t);return ['https:','http:'].includes(url.protocol)&&!url.username&&!url.password}catch{return false}}
  return true
 }
 const save=()=>{
  const value=input.value.trim();if(!valid(value)){error.textContent='请核对名称、格式和允许范围。';input.focus();return}
  closeModal();if(!present||origin!==current.key||tvDrafts.get(origin)!==s)return;
  b.value=value;paintTv63(s)
 };
 input.onkeydown=e=>{if(!e.isComposing&&e.key==='Enter'){e.preventDefault();save()}};
 modal(a,input,error,B('取消',closeModal),B('确定',save,'solid'));input.focus();input.select()
}
// This is a 100 second sample timeline shared by the two TV boards.
function tvRewind63(s,seconds){
 demoRoom.tvCacheSecond=seconds;
 const lag=100-seconds;
 const time=[Math.floor(lag/60),lag%60].map(v=>String(v).padStart(2,'0')).join(':');
 s.nodes.find(n=>n.k==='text').t='直播回退 · 缓存 01:40 · 距直播 '+time;
 for(const row of s.interactive){
  const step=Number(/^后退 (\d+) 秒$/.exec(row.action)?.[1]||0);
  row.selected=false;
  row.value=step>seconds?'不足 '+step+' 秒':''
 }
}
function tvTextLine63(player){
 const at=player.nodes.find(row=>row.k==='progress').elapsed??197;
 const line=at<60?0:at<=197?1:2;
 const lines=player.textLanguage==='trackEn'?
  ['First light on the coast.','A breeze follows us along the shore.','The lighthouse comes into view.']:
  ['清晨，海岸渐渐亮起来。','沿着海岸走，风从远处吹来。','远处的灯塔已经清晰可见。'];
 player.nodes.find(row=>row.tone==='videoCaption').t=lines[line]
}
function tvTextPanel63(player,action){
 const sub=player.interactive.find(n=>n.action==='字幕');
 const dan=player.interactive.find(n=>n.action==='弹幕');
 player.textLanguage??='trackZh';
 if(action==='videoCaptions')sub.selected=!sub.selected;
 if(action==='videoDan')dan.selected=!dan.selected;
 if(action==='trackEn'||action==='trackZh'){sub.selected=true;player.textLanguage=action}
 player.nodes.find(n=>n.tone==='videoCaption').hidden=!sub.selected;
 player.nodes.find(n=>n.tone==='videoComment').hidden=!dan.selected;
 tvTextLine63(player);
 const rows=[];
 for(const n of player.nodes){
  if(n.k==='img'||n.k==='shade')rows.push(n);
  if(n.tone==='videoCaption')rows.push({...n,b:[40,536,780,60]});
  if(n.tone==='videoComment')rows.push({...n,b:[356,122,430,43]})
 }
 const options=[];
 for(const raw of player.page.textPanel){
  const n={...raw},key=n.action;
  if(n.tone==='trackHint'||key==='trackZh'||key==='trackEn'){
   if(!sub.selected)continue;
   if(key){n.selected=player.textLanguage===key;n.value=n.selected?'已选择':''}
  }
  if(key==='closeText'&&!sub.selected)n.b=[879,303,382,64];
  if(key==='videoCaptions'||key==='videoDan'){
   n.selected=key==='videoCaptions'?sub.selected:dan.selected;
   n.value=n.selected?'开':'关'
  }
  if(key){n.index=options.length;options.push(n)}
  rows.push(n)
 }
 const index=Math.max(0,options.findIndex(n=>n.action===action));
 const panel={page:player.page,parent:player,nodes:rows,interactive:options,index,moving:null,textPanel:true};
 tvDrafts.set(current.key,panel);
 paintTv63(panel)
}
// This overlay is local to the area page. It never changes search scope.
function tvAreaSelect63(s,name){
 const labels=s.page.areaPanel.examples[name];
 if(!labels?.length)return;
 const base=frame.tvState63('ui.tv.areas@main');
 let shown=0;
 s.nodes=base.nodes.filter(n=>{
  if(n.k==='tile'){
   if(shown>=labels.length)return false;
   n.t=labels[shown++];n.hint=name
  }else if(n.k==='chip')n.selected=n.action===name;
  else if(n.t==='直播分区')n.t='直播分区 · '+name;
  return true
 });
 s.siteFilter=name;
 s.interactive=s.nodes.filter(n=>n.action);
 s.interactive.forEach((n,j)=>n.index=j);
 s.index=s.interactive.findIndex(n=>n.action===name);
 if(s.index<0)s.index=s.interactive.findIndex(n=>n.action==='全部平台');
 s.interactive[s.index].selected=true;
 tvDrafts.set(current.key,s);paintTv63(s)
}
function tvAreaCommand63(s,a){
 if(s.parent&&s.areaMenu){
  if(a==='closeSites'){tvDrafts.set(current.key,s.parent);paintTv63(s.parent)}
  else if(a==='sectionSite:网络电视'){
   tvDrafts.set(current.key,s.parent);
   previewTo('ui.tv.iptv')
  }
  else if(a.startsWith('sectionSite:'))tvAreaSelect63(s.parent,a.slice('sectionSite:'.length));
  return true
 }
 const panel=s.page.areaPanel;
 if(!panel)return false;
 if(a==='全部平台'){
  const nodes=panel.nodes.map(n=>({...n}));
  const interactive=nodes.filter(n=>n.action);
  let index=interactive.findIndex(n=>n.t===s.siteFilter);
  if(index>=0)interactive[index].selected=true;
  else index=0;
  const overlay={page:s.page,parent:s,areaMenu:true,nodes,interactive,index,moving:null,chosen:new Set()};
  tvDrafts.set(current.key,overlay);paintTv63(overlay);return true
 }
 if(Object.hasOwn(panel.examples,a)){tvAreaSelect63(s,a);return true}
 return false
}
function tvReleaseAction63(s,a){
 const num=s.page.num;
 if(num===41){
  if(a==='检查更新'){
   s.nodes[2].t='上次检查结果 · 5.8.0 · 5152　　仅展示离线归档';
   paintTv63(s);return true
  }
  if(a==='下载来源'||a==='下载目录'){
   const restore=message=>{
    tvDrafts.set(current.key,s);paintTv63(s);
    if(message)say(message)
   };
   const folder=download=>{
    const choose=value=>{
     s.interactive.find(n=>n.action==='下载目录').value=value;
     restore(download?'预览不下载或安装文件。':'仅在此预览中生效。')
    };
    tvMusicPanel63(s,'选择下载目录',[
     ['使用默认目录',()=>choose('应用目录')],
     ['每次选择副本位置',()=>choose('每次选择副本位置')],
     ['取消',()=>restore()]
    ],1,true);
    tvDrafts.get(current.key).releaseFolder=true
   };
   if(a==='下载目录')folder(false);
   else tvMusicPanel63(s,'下载来源 · GitHub 官方源',[
    ['在应用内下载并校验',()=>folder(true)],
    ['在浏览器中下载',()=>restore('本地预览不会打开浏览器。')],
    ['复制下载链接',()=>restore('本地预览不会修改剪贴板。')],
    ['取消',()=>restore()]
   ],0,true);
   return true
  }
  if(a==='打开发布页'){say('本地演示不会打开浏览器');return true}
 }
 if(num!==42||!s.page.history)return false;
 const data=s.page.history,i=data.findIndex(r=>r.version===a);
 if(i>=0){
  s.releaseIndex=i;
  for(const [j,node] of s.interactive.slice(0,data.length).entries())node.selected=i===j;
  const panel=s.nodes.findIndex(n=>n.k==='panel');
  s.nodes[panel+1].t='v'+a+'  ·  '+data[i].date;
  s.nodes[panel+2].t=data[i].summary;
  s.index=data.length;paintTv63(s);return true
 }
 const r=data[s.releaseIndex||0];
 if(a==='更新说明'){
  const actual=typeof frame.archiveMatches==='function'?frame.archiveMatches('').find(row=>row.version===r.version):null;
  bigModal('v'+r.version,E('p','readRelease',actual?.notes||r.summary));return true
 }
 if(a==='下载文件'){
  modal('v'+r.version+' · 下载文件',...r.files.map(file=>B(file,()=>{
   closeModal();modal('下载历史版本？',E('p','',file),E('p','','历史版本仅保存文件，不会自动安装。'),
    B('取消',closeModal),B('下载并校验',()=>{closeModal();say('预览不会下载或安装文件。')}))
  })),B('关闭',closeModal));return true
 }
 if(a==='打开发布页'){say('v'+r.version+' · 本地预览不连接 GitHub');return true}
 return false
}
// Studio examples only. Use the TV log list and its native focus geometry,
// without opening a device, exporting records or changing its preferences.
function tvBackLog63(s,button){
 const a=button.action;
 if(s.backLog){
  if(a==='tvTraceClose'){tvDrafts.set(current.key,s.parent);paintTv63(s.parent)}
  else if(a==='tvTraceNext')tvBackExample63(s.parent,s.nextTrace);
  else say(button.t+' · 本地示例');
  return true
 }
 const row=key=>s.interactive.find(item=>item.action===key);
 if(a==='记录级别'){
  tvLocalMenu63(s,'记录级别',['调试','信息','警告','错误'],choice=>{button.value=choice;paintTv63(s)});
  return true
 }
 if(a!=='刷新')return false;
 if(row('启用本地日志')?.value!=='开'){
  say('先开启本地日志再刷新。调试级别演示遥控器返回和回放跳转，其他级别演示播放失败。');return true
 }
 if(row('记录级别')?.value==='调试')tvBackExample63(s,0);
 else playbackLogSample63(0);
 return true
}
function tvBackExample63(parent,mode){
 const child=frame.tvState63('tv.shell.Logs@main');
 const examples=[
  ['普通短按','普通短按打开确认，再按一次关闭确认。',3,
    ['遥控器按下','抬起触发返回','显示退出确认','遥控器按下','抬起触发返回','关闭退出确认']],
  ['系统回调与抬起重叠','按住时收到系统回调，随后抬起不重复返回。',4,
    ['遥控器按下','按下期间收到系统返回','显示退出确认','忽略抬起']],
  ['输入窗口按键重投','旧版电视 · 同一次按键跨窗口重投，第二次短按仍有效。',4,
    ['输入窗口按下','收起输入窗口','原按键转交主窗口','拦截同一次抬起','第二次按下','正常返回上一级']],
  ['手柄 B 键重复投递','同一设备与按下时间的重复按键不会再次返回。',4,
    ['按下手柄 B 键','关闭菜单','接到相同按键副本','丢弃重复动作','再次独立按下','正常返回上一级']],
  ['进入内容前返回','内容区还没获得焦点，返回只撤销待执行的聚焦。',4,
    ['选择侧栏页面','内容区等待布局','按下返回','保留侧栏焦点','再次独立按下','显示退出确认']],
  ['设置页快速返回','右键选择分组后立刻返回，取消待执行的转焦。',4,
    ['右键选择分组','等待内容布局','立即按返回','保留当前分组','再次独立按下','关闭设置']],
  ['录制弹窗交接','重投给新窗口的同一次按键只处理一遍。',4,
    ['选择录制位置','按键关闭弹窗','新窗口接到同一按键','不再触发返回','再次独立按下','正常返回上一级']],
  ['回放快进后仍在原处','检测到旧进度继续前进后，按原目标重新打开分片窗口。',2,
    ['向前快进','在当前媒体定位','仍沿旧时间轴播放','回放时钟连续异常，重新定位','重新打开分片窗口','确认实际落点'],'replay-seek']
 ];
 child.parent=parent;child.backLog=true;child.traceMode=mode;child.nextTrace=(mode+1)%examples.length;
 const [,hint,split,steps,kind='tv-back']=examples[mode];
 child.nodes[0].t=kind==='tv-back'?'返回键事件 · Studio 示例':'回放跳转 · Studio 示例';
 child.nodes[2].t=hint;
 const rows=child.interactive;
 const entries=steps.map((word,i)=>[kind==='replay-seek'&&i===3?word:kind+' · '+word,'12:28:0'+(i<split?0:2),'tvTraceStep']);
 entries.push(['查看'+examples[child.nextTrace][0],'示例','tvTraceNext'],['返回日志管理','','tvTraceClose']);
 const unused=new Set(rows.slice(entries.length));
 child.nodes=child.nodes.filter(n=>!unused.has(n));
 child.interactive=rows.slice(0,entries.length);
 child.interactive.forEach((n,i)=>{
  [n.t,n.value,n.action]=entries[i];n.index=i;n.selected=false
 });
 child.index=0;
 tvDrafts.set(current.key,child);paintTv63(child)
}

function tvAction63(n){
 const target=n.closest('[data-tel]'),s=tvDrafts.get(current.key);
 if(!target||!s)return false;
 if(tvScrub63?.s===s){tvFinishSeek63(false);return true}
 const items=s.interactive,{type,num}=s.page;
 if(s.rail){
  if(target.getAttribute('aria-disabled')!=='true')tvRailActivate63(s,items[Number(target.dataset.tel)]);
  return true
 }
 s.index=Number(target.dataset.tel);
 const b=items[s.index],a=b.action,stem=a.split(':')[0];
 if(num===140&&(a==='批量添加'||a==='批量移出')){
  previewQueueBatch63(a==='批量移出',s);return true
 }
 if(a==='queueEmpty'){say('请先批量添加房间');return true}
 if(num===152){
  for(const item of items){item.selected=item===b;item.value=item===b?'✓':''}
  paintTv63(s);say('已选择来源 · '+a);return true
 }
 if(num===153){say(a+' · 仅影响当前筛选结果');return true}
 if(stem==='station'&&s.stations){
  const station=s.stations.rooms[b.station];
  s.stations.playing=b.station;frame.tvStations63(s,b.station);
  demoRoom.softForRoom63=false;demoRoom.tvCacheSecond=60;
  demoRoom.tvSelected=station.pic;demoRoom.tvStation63=station;
  tvDrafts.delete('tv.route.LivePlay--'+current.profile);
  tvTo63('tv.route.LivePlay@main');return true
 }
 if(type==='iptv'&&a==='播放列表'){
  const labels=['热门频道（内置）','家庭电视','本地频道'];
  tvGuideChoices63(s,'IPTV 播放列表',labels,s.tvPlaylist??0,index=>{
   if(index===(s.tvPlaylist??0))return;
   s.tvPlaylist=index;
   s.nodes[0].t='网络电视 · '+labels[index];
   const tiles=items.filter(item=>item.action.startsWith('channel:'));
   tiles.forEach((item,i)=>{
    item.t=['频道','家庭频道','本地频道'][index]+' '+(i+(num===55?45:1));
    item.pic=(i+(num===55?6:0)+4*index)%12;
    item.action='channel:'+item.pic
   });
   for(const item of items)if(item.k==='chip')item.selected=item.action==='热门频道'
  });
  return true
 }
 if([124,125].includes(num)&&a==='弹幕模板'){tvChatTemplate63(s);return true}
 if(a==='读取旧版数据库或 Hive 文件'){installedImport63();return true}
 if(num===253){
  if(a==='emptySearch'){previewTo('ui.tv.search');return true}
  s.emptyLane=s.index;
  for(const item of items)if(item.action.startsWith('emptyLane:'))item.selected=item===b;
  paintTv63(s);return true
 }
 if(num===52&&(a==='输入关键词'||a==='手机输入')){tvLiveEntry63(s,a==='手机输入');return true}
 if(num===38&&tvBackLog63(s,b))return true;
 if(tvDiscussionAction63(s,b)||tvTranscriptAction63(s,b))return true;
 if(b.metric){paintTv63(s);say(b.t+' · '+b.value+' · 按左右键调整');return true}
 if(playbackKey63(s,a)||tvWallCommand63(s,a))return true;
 if(tvReleaseAction63(s,a)||tvPartAction63(s,b)||tvHistoryAction63(s,b)||tvProfileAction63(s,b)||tvLookupAction63(s,b))return true;
 if(num===49&&tvAreaCommand63(s,a))return true;
 if(stem==='localMenu'||stem==='localPreview')return localBackup63(s,a,stem==='localMenu');
 const draw=()=>paintTv63(s);
 const back=()=>trail.length?backPreview():$('viewOnly').click();
 if(a==='导入旧版录制'){previewOldClips63();return true}
 if(tvMusicAction63(s,a,back))return true;
 if(num===197&&a==='清除续播进度'){
  modal('清除本机视频续播进度？',E('p','','预览会保留观看历史、歌单和云端记录。'),
   B('取消',closeModal),B('清除进度',()=>{
    for(const item of s.historyPage.records.local)item.seconds=0;
    frame.tvHistoryBoard63(s);
    closeModal();draw();say('已清除示例进度，未修改设备资料。')
   },'solid'));
  return true
 }
 if(num===212){
  if(s.textPanel){
   if(a==='closeText'){tvDrafts.set(current.key,s.parent);paintTv63(s.parent)}
   else tvTextPanel63(s.parent,a);
   return true
  }
  if(a==='字幕'){tvTextPanel63(s,'videoCaptionsOpen');return true}
  if(a==='弹幕'){
   b.selected=!b.selected;
   s.nodes.find(row=>row.tone==='videoComment').hidden=!b.selected;
   draw();return true
  }
  if(a==='暂停'){
   b.t=b.t==='暂停'?'播放':'暂停';b.icon=b.t==='暂停'?'pause_fill':'play_fill';
   draw();return true
  }

 }
 if(stem==='playlist'){
  for(const row of items.filter(i=>i.action.startsWith('playlist:'))){
   row.selected=row===b;row.value=row===b?'当前列表':'切换'
  }
  draw();return true
 }
 if(num===32&&a==='同步间隔'){tvSyncInterval63(s);return true}
 if(stem==='feedMenu')return tvFeedMenu63(s,a);
 if((num===86||num===97)&&a==='适配方式'){
  const fits=['覆盖','完整显示','拉伸','按宽度','按高度','原始尺寸','仅缩小'];
  b.value=fits[(fits.indexOf(b.value)+1)%fits.length];draw();return true
 }
 if(num===86&&a==='应用背景'){say('已在本次预览中应用背景。');back();return true}
 if(num===264&&a==='跳过这个构建'){say('已在预览中跳过本次构建');back();return true}
 if(num===265){
  say(a==='刷新'?'已刷新示例配置':a==='保存或复制当前列表'?'预览中不写入文件或剪贴板':a+' · '+b.value);
  return true
 }
 if(s.moving!=null||type==='order'&&a!=='保存顺序'){tvLift63(s);return true}
 if(['取消','关闭','返回','保留','保留全部','继续观看','稍后','结束分享','知道了','退出全屏'].includes(a)){back();return true}
 if(type==='order'&&a==='保存顺序'){
  s.lastSaved=items.slice(0,-1).map(row=>({...row}));say('已在本次预览中保存顺序');back();return true
 }
 if(num===155&&a==='关联房间轮播'){previewGroupRotation63(true);return true}
 if(tvAppointmentAction63(s,a,draw))return true;
 if(a==='缓存回看'){tvTo63('ui.tv.rewind@main');return true}
 if(num===138){
  const now=demoRoom.tvCacheSecond??60;
  if(a==='自定义位置'){
   const child=frame.tvState63('ui.tv.rewind-position@main');
   child.interactive[0].value=String(now);
   child.parent=s;tvDrafts.set(current.key,child);paintTv63(child);return true
  }
  if(a==='返回直播'){tvRewind63(s,100);tvTo63('tv.route.LivePlay@main');return true}
  const step=Number(/^后退 (\d+) 秒$/.exec(a)?.[1]||0);
  if(step>now){say('已到示例缓存边界，可选择缓存起点。');return true}
  tvRewind63(s,a==='缓存起点'?0:now-step);draw();return true
 }
 if(num===139&&a==='跳转'){
  const sec=Number(items[0].value);
  if(!Number.isInteger(sec)||sec<0||sec>100){tvEntry63(s,items[0]);return true}
  demoRoom.tvCacheSecond=sec;
  if(s.parent){
   tvRewind63(s.parent,sec);tvDrafts.set(current.key,s.parent);paintTv63(s.parent)
  }else tvTo63('ui.tv.rewind@main');
  return true
 }
 if(num===144){
  if(a==='完成'){back();return true}
  if(a==='恢复全局默认'){items[2].value='0dB';draw();return true}
  if(a==='静音')items[0].value=(b.value==='开'?(s.lastVolume||100):0)+'%';
  if(a==='播放器音量'||a==='音量增益'){say('按左右方向键调整。');return true}
 }
 if(num===128&&a==='获取播放直链'){previewTo('ui.room.direct');return true}
 if(type==='form'&&b.icon==='edit'){tvEntry63(s,b);return true}
 if(type==='form'&&!['手机输入','批量选择','清空备注'].includes(a)){
  const first=items.find(x=>x.icon==='edit'&&/^(输入|填写|主播、|粘贴)/.test(x.value));
  if(first){s.index=first.index;tvEntry63(s,first);return true}
 }
 if(num===263&&a==='切换声音'){for(const r of items.slice(0,2))r.t=r.t.endsWith(' · 有声')?r.t.slice(0,-5).trim():r.t+' · 有声';draw();return true}
 if(a==='暂停'||a==='播放'&&type==='play'){b.t=b.t==='暂停'?'播放':'暂停';draw();return true}
 if(['关','开'].includes(b.value)){
  const req=items.find(r=>r.action==='同时保存弹幕');
  if(a==='弹幕中包含礼物和醒目留言'&&req?.value==='关'){s.index=req.index;draw();say('先开启同时保存弹幕。');return true}
  b.value=b.value==='开'?'关':'开';draw();return true
 }
 if(['已显示','已隐藏'].includes(b.value)){b.value=b.value==='已显示'?'已隐藏':'已显示';draw();return true}
 if(type==='check'&&(['已选','未选'].includes(b.value)||['清空选择','全部平台'].includes(a))){
  for(const r of items)if(r.value&&(r===b||a==='清空选择'||a==='全部平台'))r.value=r===b&&b.value==='未选'||a==='全部平台'?'已选':'未选';
  draw();return true
 }
 if(stem==='select'||['全选','反选'].includes(a)){
  const selectable=items.filter(r=>r.action.startsWith('select:'));
  for(const r of selectable){
   if(type==='one')r.selected=r===b;
   else if(r===b||stem!=='select')r.selected=a==='全选'||!r.selected;
   r.value=r.selected?'✓':'○'
  }
  const note=s.nodes.find(r=>r.t?.startsWith('已选择 '));
  if(note)note.t='已选择 '+selectable.filter(r=>r.selected).length+' 项　　 确定键选择　　 返回键关闭';
  draw();return true
 }
 if(['matrix','colors','choice'].includes(type)){
  for(const r of items){r.selected=r===b;if(type==='choice')r.value=r.selected?'✓':''}
  draw()
 }
 if(stem==='room'){delete demoRoom.tvStation63;demoRoom.softForRoom63=false;demoRoom.tvCacheSecond=60;demoRoom.tvSelected=Number(a.split(':')[1]);tvDrafts.delete('tv.route.LivePlay--'+current.profile)}
 const route=frame.tvDestination63(num,stem);
 if(route==='tv.shell.Logs@config'){
  const detail=frame.tvState63(route);
  detail.parent=s;tvDrafts.set(current.key,detail);paintTv63(detail);return true
 }
 if(route&&route!==current.id+'@'+current.stage){tvTo63(route);return true}
 if(a==='清空备注'){items[0].value='';draw();return true}
 if(a==='关注'&&type==='play'){b.t=b.t==='关注'?'已关注':'关注';draw();return true}
 if(b.k==='chip'&&type!=='confirm'&&type!=='notice'){
  for(const r of items)if(r.k==='chip')r.selected=r===b;
  draw()
 }
 if(type==='confirm'||type==='notice'){say('预览只确认当前选择。');back();return true}
 say(a+' · 预览操作仅在本地显示。');return true
}
