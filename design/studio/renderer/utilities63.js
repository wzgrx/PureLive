// Utilities use real destinations and local, non-persistent demonstration data.
function utilitySession63(){
 const spec=utilitiesSpec63.pages[id],v={};
 for(const group of spec.groups)for(const item of group.rows)v[item.id]=item.initial;
 return {spec,v,filter:0,query:'',torch:false,front:false,added:false,phase:mode,tab:is('files')?1:0,
  first:is('scroll1','scroll2','scroll3','scroll4')?Number(mode.at(-1)):0,
  tags:[...utilitiesSpec63.tags],pinned:'户外',draft:'',messages:[],done:{},removed:new Set(),more:false}
}
function utilityFault63(index){
 return utilitiesSpec63.faults[index]
}
function utilityCommand63(action,html){
 return html.replace(/^<(\w+) /,'<$1 data-utility="'+safe(action)+'" ')
}
function recordValue63(key,raw){
 const amount=parseInt(raw,10);
 if(!Number.isFinite(amount))return uiText63(raw);
 if(key==='segment'||key==='max')return uiText63('{minutes} 分钟').replace('{minutes}',amount);
 if(key==='tasks')return uiText63('{count} 路').replace('{count}',amount);
 if(['timeout','delay','interval'].includes(key))return uiText63('{seconds} 秒').replace('{seconds}',amount);
 return raw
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
  const step=s.exportStep||0;
  const sampleTask=z=>z.i===3&&s.done[3]==null&&step<3;
  const live=rows.filter(z=>!sampleTask(z));
  const lanes=[rows,live.filter(z=>z.index===1),live.filter(z=>z.index===2),live.filter(z=>[3,5].includes(z.index)),
    rows.filter(z=>[0,4].includes(z.index)||sampleTask(z)&&step===0),rows.filter(z=>sampleTask(z)&&step>0)];
  const files=Array.from({length:12},(_,i)=>({i,index:s.done[i]??i%6})).filter(z=>z.i===3||[3,5].includes(z.index));
  const vacant=s.phase==='empty'||(home&&s.phase==='main'&&!s.added);
  const tabs=sub(['任务','已保存文件'],s.tab,'tab');
  const filter=sub(['全部','录制中','待开播','已保存','异常','正在保存'].map((t,i)=>t+' '+(vacant?0:lanes[i].length)),s.filter,'filter');
  const shown=vacant?[]:(file?files:lanes[s.filter]);
  const cols=W<760?1:W>=1200?3:2;
  const tiles=shown.map(({i,index},j)=>{
    const kept=index===6;
    const status=kept?uiText63('已停止'):utilitiesSpec63.states[index];
    const meta=kept?uiText63('开播自动录制已关闭，任务保留'):utilitiesSpec63.notes[index];
    const action=kept?uiText63('开始录制'):utilitiesSpec63.ops[index],error=index===0||index===4;
    const sample=file&&i===3,paired=!file&&sampleTask({i});
    const card=row(media(show(i)[0]+'.jpg','uCover')+col(show(i)[2]+(sample&&step!==3?'.ts':file?'.mp4':''),sample?utilitiesSpec63.notes[3]:file?meta:show(i)[1])+op('task-more'+i,'more_2','任务菜单'),'uTitle');
    const exportLabel=s.exportClock&&!step?'音视频时间不匹配，已保留原片':
      s.exportMissingAudio&&!step?'MP4 缺少原有音轨，已保留双轨原片':
   s.exportConflict&&!step?'同名 MP4 已存在，请移走后重试。原片已保留':
      ['MP4 转封装未完成，已保留原片','等待转封装','正在转封装','已另存 MP4，原片保留'][step];
    const result=sample?row(txt(uiText63(exportLabel),'uExportHint'+(step?'':' err'))+
      (step?'':op('task-retry'+i,'refresh',uiText63('重试转封装'))),'uRemux'):'';
    const recovered=file&&i===9?row(mediaGlyph('recent',18)+txt(uiText63('来自中断录制，尾部可能不完整'),'uExportHint'),'uRemux'):'';
    const log=sample||file&&i===5;
    const message=log?(sample?'弹幕 128 · 礼物 4 组 · 醒目留言 1':'旧版弹幕 · JSONL'):'';
    const side=log?row(mediaGlyph('dan',19)+txt(message,'uExportHint')+
      op('task-text'+i,'download_2','导出弹幕 '+(sample?'XML':'JSONL')),'uRemux uTranscript'):
      !file&&index===1?txt('已保存弹幕及互动 63 条','uNote'):'';
    const state=paired?row(txt(uiText63(step?exportLabel:'异常'),'uStatus'+(step?'':' err'))+
      txt(uiText63(step?'原片已保留':exportLabel),'uExportHint'),'uRemux'):
      row(txt(status,'uStatus'+(error?' err':''))+txt(meta,'uNote'),'uMeta');
    const primary=paired?(step?txt('680 MB','uNote'):tap('task-retry3',uiText63('重试转封装'),'','primary')):
      tap('task-op'+i,file?'播放':action,'',error?'primary':'pale');
    const commands=row(tap('task-detail'+i,error||paired&&!step?'查看原因':'查看详情')+spacer+primary,'uCommands');
    return '<article data-u-part="'+(Math.floor(j/cols))+'" class="uJob">'+card+(file?result+recovered:state)+side+commands+'</article>'
  }).join('');
  const browse=file?row(tap('oldClips','导入旧版录制','folder_video','pale'),'uOldClips'):'';
  const body=shown.length?box(tiles,'uGrid'):box(empty('folder_video',file?'还没有已保存的文件':'暂无录制任务','从直播间打开录制，任务会出现在这里。')+tap('visit','去看直播','play_circle','primary'),'uVacant');
  const title=home?head('录制中心',alert,'menu'):bar;
  return shell(title+tabs+(file?'':filter)+box(browse+body,'uScroll uRecords'),home?3:-1,'ut63 '+(home?'uHome':''))
 }
 if(has('WebDavPage')&&s.phase==='empty')return listPage(box(empty('database_2','还没有 WebDAV 服务器','连接后可备份设置与关注，也可从云端恢复。')+tap('server','添加服务器','add','primary'),'uVacant'));
 let intro='',tail='',groups='',foot='',mod='';
 if(has('Iptv')){
  const stats=row(['播放列表','频道','节目'].map((t,i)=>col([1,12,48][i],uiText63(t))).join(''),'uStats');
  const source=doIt('iptvMore',item('folder','家庭电视',uiText63('网络订阅')+' · '+uiText63('频道')+' 12',ic('more',20),'uLine'));
  intro=source+doIt('fileGuide',item('folder',uiText63('从文件添加节目源'),
     'XMLTV · GZ · JSON',ic('arrow_right_s',18),'uLine'));
  s.iptvStats=stats
 }
 if(has('VersionPage')){
  const error=s.phase==='error'&&!s.more;
  intro=hero(error?'error_warning':'information',error?'检查更新失败':'PureLive · Astra 6.3',error?'上次获取失败，检查网络后重试':s.more?'本地归档演示':'本地设计预览 · 尚未检查更新')+tap('check',error?'重新检查':'检查更新','refresh','primary');
  if(s.more)intro+=note(uiText63('上次检查结果  {version}').replace('{version}','5.8.0 · 5152'))
 }
 if(has('WebSearch'))intro=hero('global','即将前往平台网页','请核对浏览器将要打开的站点')+box(txt('live.bilibili.com','strong')+txt('哔哩哔哩 · 直播搜索','meta'),'uDomain')+note('从浏览器复制当前平台的直播间地址，粘贴后核对房间。')+
    tap('pasteRoom','粘贴直播链接','file_copy');
 if(has('RecordSettings'))intro=hero('record_circle','新任务的录制参数','更改后从下一次录制开始生效');
 if(has('WebDavPage')){
  const stage=s.davReceipt||0;
  intro=hero('database_2','家庭云盘',['示例连接 · 未开启自动备份','示例连接 · 每 24 小时','示例连接 · 最近成功 11 月 27 日 14:15'][stage])+
    (stage===1?note('上次自动备份失败，最早于 11 月 27 日 14:15 重试。'):'')+
    tap('receiptDemo',['预览自动备份失败','预览重试成功','重置备份示例'][stage],'time')
 }
 if(has('SettingsTags')){
  intro=note('拖动调整顺序。置顶标签优先展示，移除标签将保留关注。');
  tail=list(s.tags.map((t,i)=>'<div class="row uTag" data-u-part="'+Math.floor(i/3)+'" data-tag-index="'+i+'" draggable="true">'+ic('menu',19)+'<span class="uDot" style="--h:'+((i*43+217)%360)+'"></span>'+col(t,(s.pinned===t?'已置顶 · ':'')+(s.counts?.[t]??Math.max(0,18-utilitiesSpec63.tags.indexOf(t)))+' 个直播间')+op('pin'+i,s.pinned===t?'pushpin_2_fill':'pushpin_2','置顶')+op('edit'+i,'edit','编辑')+op('remove'+i,'delete_bin','移除')+'</div>').join(''))
 }
 if(has('Logs')){
  const logs=utilitiesSpec63.lines.flatMap((t,i)=>[i,i+12]).sort((a,b)=>a-b).map(i=>{
   const sample=i%12===3?utilityFault63(Math.floor(i/12)):null;
   return {i,t:sample?.title||utilitiesSpec63.lines[i%12],level:[1,1,1,3,2,1,1,1,2,1,0,1][i%12]}
  });
  // The log view is newest first. Keep the old error rows and their
  // detail actions in place, replacing repeated filler with a seek trace.
  const seekTrace=['确认实际落点','重新打开分片窗口',null,'仍沿旧时间轴播放','在当前媒体定位','向前快进'];
  seekTrace.forEach((step,n)=>{
    const i=5+n;
    logs[i]={i,t:step?'replay-seek · '+step:'回放时钟连续异常，重新定位',level:step?0:2};
  });
  const levels=['调试','信息','警告','错误'];
  if(s.tab===1&&!desktop&&!apple){
   logs.push({i:24,t:'Android · 系统因内存不足回收应用',level:2},
     {i:25,t:'Android · 原生进程崩溃',level:3})
  }
  const visible=s.cleared?[]:logs.filter(x=>(!s.filter||x.level===s.filter-1)&&x.t.includes(s.query));
  tail=label(s.tab?'最近 7 天':'本次运行日志',visible.length+' 条')+
    sub(['本次运行','最近 7 天'],s.tab,'tab')+sub(['全部',...levels],s.filter,'filter')+
    (visible.length?list(visible.map(({i,t,level},j)=>{
      const item=row(txt(i>=24?(i===24?'昨天':'前天'):'12:28:'+String(59-i).padStart(2,'0'),'uTime')+txt(levels[level],'uLevel level'+level)+txt(t,'words'),'uLog');
      return cue(Math.floor(j/5),level===3&&i<24?doIt('fault'+Math.floor(i/12),item):item)
    }).join('')):note('没有匹配的日志'))
 }
 if(has('type'))tail=hero('palette','PureLive',v.accent,'<span class="uSample" style="background:'+({'海蓝':'#3866b4','紫藤':'#9064b7','薄荷':'#299980','珊瑚':'#c85650'}[v.accent])+'"></span>')+label('界面文字')+list(['直播间标题','房间正文','主播与来源','状态和时间'].map((n,i)=>row('<span style="font-size:'+([20,16,14,12][i]+(tv?5:0))+'px">'+n+'</span>'+spacer+txt(([20,16,14,12][i]+(tv?5:0))+' sp','meta'),'item')).join(''));
 if(has('control'))intro=box(media(show(2)[0]+'.jpg','uVideo')+row(op('play',s.paused?'play':'pause',s.paused?'播放':'暂停')+op('danmu','chat_3','弹幕')+op('openDm','settings_3','弹幕设置')+spacer+tap('quality',v.quality,'','pale')+op('expand','fullscreen','全屏'),'uControls'),'uPlayer');
 if(has('media'))tail=label('直播中')+box(many(6,i=>doIt('room'+i,box(box(media(show(i)[0]+'.jpg','uArt')+txt(i===4?'回放':'直播','uBadge'),'uFrame')+row(avatar(i)+col(show(i)[2],show(i)[1]),'uHost'),'uTile'))),'uTiles');
 if(has('nav'))intro=sub(['关注','热门','分区','录制中心'],s.filter,'filter')+sub(['全部','直播中','未开播'],s.tab,'tab')+hero('heart_3',['关注','热门','分区','录制中心'][s.filter],['全部','直播中','未开播'][s.tab]);
 if(has('chat')){
  intro=sub(['弹幕列表','醒目留言'],s.tab,'tab');
  tail=s.tab?empty('chat_3','暂无醒目留言','本场直播的醒目留言会显示在这里。'):list(['北辰　画质清晰，声音也很稳','小屿　这段海浪声真好听','阿杰　送出鲜花 × 6','无声剧场　晚安，明天见',...s.messages.map(m=>'我　'+m)].map((m,i)=>row(avatar(i)+txt(m,'words'),'uChat')).join(''));
  foot=row(doIt('local',row(ic('localTools',18)+txt(s.draft||'仅自己可见','cut'),'uMessage'+(s.draft?' hasDraft':'')))+op('send',s.draft.trim()?'send_plane_2_fill':'send_plane_2','发送本地弹幕'),'uCompose')
 }
 if(has('notice'))intro=sub(['空列表','加载失败'],s.tab,'tab')+box(empty(s.tab?'error_warning':'history',s.tab?'暂时没有获取到记录':'还没有观看记录',s.tab?'请稍后再试':'观看直播后，最近浏览的房间会出现在这里。')+tap('visit',s.tab?'重试':'去看直播','','primary'),'uVacant');
 const byId=Object.fromEntries(spec.groups.flatMap(g=>g.rows.map(x=>[x.id,x])));
 const enabled=x=>has('RecordSettings')&&x.id==='backoff'?v.poll||v.reconnect:
   !x.needs||v[x.needs]&&enabled(byId[x.needs]);
 groups=spec.groups.map((g,i)=>cue(i,label(g.title)+list(g.rows.map((x,j)=>{
  const active=enabled(x);
  if(x.kind==='primary')return tap(x.id,x.title,x.icon,'primary');
  const sub=!active&&x.needs?'先开启「'+byId[x.needs].title+'」':
    (x.kind==='edit'?v[x.id]:null)||uiText63(x.detail);
  const display=has('RecordSettings')&&x.kind==='pick'?recordValue63(x.id,v[x.id]):v[x.id];
  const end=x.kind==='toggle'?toggle(v[x.id]):row((x.kind==='pick'?txt(display+(x.id==='line'&&v.details?' · HLS':''),'uPick'):'')+ic(x.kind==='pick'?'arrow_down_s':'arrow_right_s',18),'uTail');
  let c=doIt(x.id,item(x.icon==='film'?'hd':x.icon,uiText63(x.title),sub,end,'uLine'+(active?'':' uOff')+(x.kind==='danger'?' uWarn':'')));
  if(has('RecordSettings')&&x.id==='tasks'&&!tv){
   const value=parseInt(v.tasks,10);
   const adjust=(act,symbol,disabled)=>disabled?txt(symbol,'uMutedStep'):
    tap(act,symbol,'','plain uTaskStep');
   const steps=row(adjust('tasksLess','−',value<=1)+txt(String(value),'uTaskCount')+
     adjust('tasksMore','+',value>=10),'uTaskSteps');
   c=box(c+steps,'uTaskLine')
  }
  if(has('WebDavPage')&&i===1&&j===5)c=cue(2,c);
  return c
 }).join('')))).join('');
 if(has('nav'))return shell(bar+box(intro+groups,'uScroll'),s.filter,'ut63 uHome');
 return listPage(intro+groups+tail,has('Iptv')?s.iptvStats:'',foot,has('WebSearch')?'uHandoff':mod)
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
