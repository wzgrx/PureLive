// Utilities use real destinations and local, non-persistent demonstration data.
function utilitySession63(){
 const spec=utilitiesSpec63.pages[id],v={};
 for(const group of spec.groups)for(const item of group.rows)v[item.id]=item.initial;
 return {spec,v,filter:0,query:'',torch:false,front:false,added:false,phase:mode,tab:is('files')?1:0,
  first:is('scroll1','scroll2','scroll3','scroll4')?Number(mode.at(-1)):0,
  tags:[...utilitiesSpec63.tags],pinned:'户外',draft:'',messages:[],done:{},removed:new Set(),more:false}
}
function utilityCommand63(action,html){
 return html.replace(/^<(\w+) /,'<$1 data-utility="'+safe(action)+'" ')
}
function utilityPage63(s=utilitySession63()){
 const {spec,v}=s;
 const doIt=utilityCommand63;
 const tap=(what,title,icon='',style='plain')=>doIt(what,btn(title,icon,style));
 const op=(what,icon,title)=>doIt(what,act(icon,title,'',20));
 const alert=spec.actions.map(x=>op(x.id,x.icon,x.title)).join('');
 const bar=head(spec.title,alert);
 const sub=(values,i,action)=>row(values.map((text,j)=>doIt(action+j,txt(text,'opt'+(j===i?' on':'')))).join(''),'chips uParts');
 const hero=(icon,title,hint,end='')=>row(ic(icon,25)+col(title,hint)+end,'uHero');
 const listPage=(body,extra='',foot='',modifier='')=>shell(bar+extra+box(body,'uScroll')+foot,-1,'ut63 '+modifier);
 const cue=(i,body)=>'<div data-u-part="'+i+'">'+body+'</div>';
 if(has('QrScan')){
  const lens=box(many(4,i=>box('','uEdge a'+i))+box('','uLight')+ic('qr_scan_2',42),'uLens');
  return shell(bar+box(lens+box(txt('将二维码放入框内','strong')+txt(s.front?'前置镜头':s.torch?'照明已开启':'识别后请核对目标地址','uPrompt')+tap('manual','手动输入地址','edit','pale'),'uScanHelp'),'uScan'),-1,'ut63 uCamera')
 }
 if(has('RecordPage','Recorder')){
  const home=has('RecordPage'),file=s.tab===1;
  const rows=Array.from({length:12},(_,i)=>({i,index:s.done[i]??i%6})).filter(z=>!s.removed.has(z.i));
  const lanes=[rows,rows.filter(z=>z.index===1),rows.filter(z=>z.index===2),rows.filter(z=>[3,5].includes(z.index)),rows.filter(z=>[0,4].includes(z.index))];
  const vacant=s.phase==='empty'||(home&&s.phase==='main'&&!s.added);
  const tabs=sub(['任务','已保存文件'],s.tab,'tab');
  const filter=sub(['全部','录制中','待开播','已保存','异常'].map((t,i)=>t+' '+(vacant?0:lanes[i].length)),s.filter,'filter');
  const shown=vacant?[]:(file?lanes[3]:lanes[s.filter]);
  const cols=W<760?1:W>=1200?3:2;
  const tiles=shown.map(({i,index},j)=>{
    const status=utilitiesSpec63.states[index],meta=utilitiesSpec63.notes[index],action=utilitiesSpec63.ops[index],error=index===0||index===4;
    const card=row(media(show(i)[0]+'.jpg','uCover')+col(show(i)[2]+(file?'.mp4':''),file?meta:show(i)[1])+op('task-more'+i,'more_2','任务菜单'),'uTitle');
    const state=row(txt(status,'uStatus'+(error?' err':''))+txt(meta,'uNote'),'uMeta');
    const commands=row(tap('task-detail'+i,error?'查看原因':'查看详情')+spacer+tap('task-op'+i,file?'播放':action,'',error?'primary':'pale'),'uCommands');
    return '<article data-u-part="'+(Math.floor(j/cols))+'" class="uJob">'+card+(file?'':state)+commands+'</article>'
  }).join('');
  const body=shown.length?box(tiles,'uGrid'):box(empty('folder_video',file?'还没有已保存的文件':'暂无录制任务','从直播间打开录制，任务会出现在这里。')+tap('visit','去看直播','play_circle','primary'),'uVacant');
  const title=home?head('录制中心',alert,'menu'):bar;
  return shell(title+tabs+(file?'':filter)+box(body,'uScroll uRecords'),home?3:-1,'ut63 '+(home?'uHome':''))
 }
 if(has('WebDavPage')&&s.phase==='empty')return listPage(box(empty('database_2','还没有 WebDAV 服务器','连接后可备份设置与关注，也可从云端恢复。')+tap('server','添加服务器','add','primary'),'uVacant'));
 let intro='',tail='',groups='',foot='',mod='';
 if(has('Iptv')){
  intro=row(['播放列表','频道','节目单'].map((t,i)=>col([v.playlist?1:0,v.playlist?18:0,v.guide?1:0][i],t)).join(''),'uStats')
 }
 if(has('VersionPage')){
  const error=s.phase==='error';
  intro=hero(error?'error_warning':'information',error?'检查更新失败':'PureLive · Astra 6.3',error?'上次获取失败，检查网络后重试':'本地设计预览 · 尚未检查更新')+tap('check',error?'重新检查':'检查更新','refresh','primary');
  if(s.more)intro+=note('本地演示不请求远端，也不会安装更新。')
 }
 if(has('WebSearch'))intro=hero('global','即将前往平台网页','请核对浏览器将要打开的站点')+box(txt('live.bilibili.com','strong')+txt('哔哩哔哩 · 直播搜索','meta'),'uDomain')+note('从浏览器复制直播间链接，回到搜索栏粘贴即可打开。');
 if(has('RecordSettings'))intro=hero('record_circle','新任务的录制参数','更改后从下一次录制开始生效');
 if(has('WebDavPage'))intro=hero('database_2','家庭云盘','示例连接 · 未开启自动备份');
 if(has('SettingsTags')){
  intro=note('拖动调整顺序。置顶标签优先展示，移除标签将保留关注。');
  tail=list(s.tags.map((t,i)=>'<div class="row uTag" data-u-part="'+Math.floor(i/3)+'" data-tag-index="'+i+'" draggable="true">'+ic('menu',19)+'<span class="uDot" style="--h:'+((i*43+217)%360)+'"></span>'+col(t,(s.pinned===t?'已置顶 · ':'')+(s.counts?.[t]??Math.max(0,18-utilitiesSpec63.tags.indexOf(t)))+' 个直播间')+op('pin'+i,s.pinned===t?'pushpin_2_fill':'pushpin_2','置顶')+op('edit'+i,'edit','编辑')+op('remove'+i,'delete_bin','移除')+'</div>').join(''))
 }
 if(has('Logs')){
  const logs=utilitiesSpec63.lines.flatMap((t,i)=>[i,i+12]).sort((a,b)=>a-b).map(i=>({i,t:utilitiesSpec63.lines[i%12],level:[1,1,1,3,2,1,1,1,2,1,0,1][i%12]}));
  const levels=['调试','信息','警告','错误'];
  const visible=s.cleared?[]:logs.filter(x=>(!s.filter||x.level===s.filter-1)&&x.t.includes(s.query));
  tail=label('本次运行日志',visible.length+' 条')+sub(['全部',...levels],s.filter,'filter')+
    (visible.length?list(visible.map(({i,t,level},j)=>cue(Math.floor(j/5),row(txt('12:28:'+String(59-i).padStart(2,'0'),'uTime')+txt(levels[level],'uLevel level'+level)+txt(t,'words'),'uLog'))).join('')):note('没有匹配的日志'))
 }
 if(has('type'))tail=hero('palette','PureLive',v.accent,'<span class="uSample" style="background:'+({'海蓝':'#3866b4','紫藤':'#9064b7','薄荷':'#299980','珊瑚':'#c85650'}[v.accent])+'"></span>')+label('界面文字')+list(['直播间标题','房间正文','主播与来源','状态和时间'].map((n,i)=>row('<span style="font-size:'+([20,16,14,12][i]+(tv?5:0))+'px">'+n+'</span>'+spacer+txt(([20,16,14,12][i]+(tv?5:0))+' sp','meta'),'item')).join(''));
 if(has('control'))intro=box(media(show(2)[0]+'.jpg','uVideo')+row(op('play',s.paused?'play':'pause',s.paused?'播放':'暂停')+op('danmu','chat_3','弹幕')+op('openDm','settings_3','弹幕设置')+spacer+tap('quality',v.quality,'','pale')+op('expand','fullscreen','全屏'),'uControls'),'uPlayer');
 if(has('media'))tail=label('直播中')+box(many(6,i=>doIt('room'+i,box(box(media(show(i)[0]+'.jpg','uArt')+txt(i===4?'回放':'直播','uBadge'),'uFrame')+row(avatar(i)+col(show(i)[2],show(i)[1]),'uHost'),'uTile'))),'uTiles');
 if(has('nav'))intro=sub(['关注','热门','分区','录制中心'],s.filter,'filter')+sub(['全部','直播中','未开播'],s.tab,'tab')+hero('heart_3',['关注','热门','分区','录制中心'][s.filter],['全部','直播中','未开播'][s.tab]);
 if(has('chat')){
  intro=sub(['弹幕列表','醒目留言'],s.tab,'tab');
  tail=s.tab?empty('chat_3','暂无醒目留言','本场直播的醒目留言会显示在这里。'):list(['北辰　画质清晰，声音也很稳','小屿　这段海浪声真好听','阿杰　送出鲜花 × 6','无声剧场　晚安，明天见',...s.messages.map(m=>'我　'+m)].map((m,i)=>row(avatar(i)+txt(m,'words'),'uChat')).join(''));
  foot=row(doIt('local',row(ic('edit',18)+txt(s.draft||'本地弹幕，仅自己可见','cut'),'uMessage'))+op('send','send_plane_2','发送本地弹幕'),'uCompose')
 }
 if(has('notice'))intro=sub(['空列表','加载失败'],s.tab,'tab')+box(empty(s.tab?'error_warning':'history',s.tab?'暂时没有获取到记录':'还没有观看记录',s.tab?'请稍后再试':'观看直播后，最近浏览的房间会出现在这里。')+tap('visit',s.tab?'重试':'去看直播','','primary'),'uVacant');
 const byId=Object.fromEntries(spec.groups.flatMap(g=>g.rows.map(x=>[x.id,x])));
 const enabled=x=>!x.needs||v[x.needs]&&enabled(byId[x.needs]);
 groups=spec.groups.map((g,i)=>cue(i,label(g.title)+list(g.rows.map((x,j)=>{
  const active=enabled(x);
  if(x.kind==='primary')return tap(x.id,x.title,x.icon,'primary');
  const sub=!active?'先开启「'+byId[x.needs].title+'」':(x.kind==='edit'?v[x.id]:null)||x.detail;
  const end=x.kind==='toggle'?toggle(v[x.id]):row((x.kind==='pick'?txt(v[x.id]+(x.id==='line'&&v.details?' · HLS':''),'uPick'):'')+ic(x.kind==='pick'?'arrow_down_s':'arrow_right_s',18),'uTail');
  let c=doIt(x.id,item(x.icon,x.title,sub,end,'uLine'+(active?'':' uOff')+(x.kind==='danger'?' uWarn':'')));
  if(has('WebDavPage')&&i===1&&j===5)c=cue(2,c);
  return c
 }).join('')))).join('');
 if(has('nav'))return shell(bar+box(intro+groups,'uScroll'),s.filter,'ut63 uHome');
 return listPage(intro+groups+tail,'',foot,has('WebSearch')?'uHandoff':mod)
}
function revealUtility63(){
 const app=document.querySelector('.ut63');if(!app)return;
 const scroll=app.querySelector('.uScroll'),num=Number(mode.at(-1));
 if(scroll&&mode.startsWith('scroll')){
  const target=scroll.querySelector('[data-u-part="'+(has('RecordSettings')?Math.min(4,2*num):num)+'"]');
  if(target){
   target.classList.add('uAnchored');
   const y=target.getBoundingClientRect().top-scroll.getBoundingClientRect().top;
   scroll.scrollTop+=y-8
  }
 }
 if(tv)(app.querySelector('.uAnchored [data-utility],.uAnchored[data-utility]')||app.querySelector('.uScroll [data-utility],.uScroll .opt,.uCompose [data-utility]')||app.querySelector('.back'))?.classList.add('tvfocus')
}
